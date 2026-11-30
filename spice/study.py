import bisect
import csv
import itertools
import json
import math
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
RESULTS = HERE / "results"
VDD = 0.9
VMID = VDD / 2
LOAD = 100e-18
HOLD = 400e-12
SLEW = 10e-12
STEP = 1e-12
BITS_PER_TRIT = math.log2(3)

TERNARY = {-1: 0.0, 0: VMID, 1: VDD}
BINARY = {0: 0.0, 1: VDD}


def sum3(a, b):
    return (a + b + 1) % 3 - 1


def cons(a, b):
    return a if a == b else 0


GATES = {
    "pti": dict(kind="ternary", inputs=["in"], outputs={"out": lambda x: -1 if x == 1 else 1}, transistors=2),
    "nti": dict(kind="ternary", inputs=["in"], outputs={"out": lambda x: 1 if x == -1 else -1}, transistors=2),
    "sti": dict(kind="ternary", inputs=["in"], outputs={"out": lambda x: -x}, transistors=6),
    "tnand": dict(kind="ternary", inputs=["a", "b"], outputs={"out": lambda a, b: -min(a, b)}, transistors=10),
    "tnor": dict(kind="ternary", inputs=["a", "b"], outputs={"out": lambda a, b: -max(a, b)}, transistors=10),
    "tmin": dict(kind="ternary", inputs=["a", "b"], outputs={"out": min}, transistors=16),
    "tmax": dict(kind="ternary", inputs=["a", "b"], outputs={"out": max}, transistors=16),
    "thalf": dict(kind="ternary", inputs=["a", "b"], outputs={"sum": sum3, "carry": cons}, transistors=84),
    "binv": dict(kind="binary", inputs=["in"], outputs={"out": lambda x: 1 - x}, transistors=2),
    "bnand": dict(kind="binary", inputs=["a", "b"], outputs={"out": lambda a, b: 1 - (a & b)}, transistors=4),
    "bnor": dict(kind="binary", inputs=["a", "b"], outputs={"out": lambda a, b: 1 - (a | b)}, transistors=4),
    "bhalf": dict(kind="binary", inputs=["a", "b"], outputs={"sum": lambda a, b: a ^ b, "carry": lambda a, b: a & b},
                  transistors=18),
}

TRACED = ("sti", "thalf")
TRACE_SPAN = 24 * HOLD

def levels(gate):
    return TERNARY if GATES[gate]["kind"] == "ternary" else BINARY


def header(gate, nbin, extra=()):
    spec = GATES[gate]
    ports = " ".join(spec["inputs"] + list(spec["outputs"]))
    supplies = "vdd vmid" if gate == "thalf" else "vdd"
    lines = [f"{gate}", f".include {HERE / 'cntfet.lib'}", f".include {HERE / 'gates.lib'}",
             f".param nbin = {nbin}", *extra, f"vdd vdd 0 {VDD}", f"vmid vmid 0 {VMID}",
             f"xdut {ports} {supplies} {gate}"]
    lines += [f"cl_{o} {o} 0 {LOAD}" for o in spec["outputs"]]
    return lines


def ngspice(netlist):
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / "deck.cir"
        path.write_text(netlist.replace("@TMP@", tmp))
        run = subprocess.run(["ngspice", "-b", str(path)], capture_output=True, text=True)
        if "rror" in run.stdout + run.stderr and "simulation(s) aborted" in run.stdout + run.stderr:
            sys.exit(run.stdout + run.stderr)
        data = {}
        for out in pathlib.Path(tmp).glob("*.dat"):
            data[out.stem] = [list(map(float, line.split())) for line in out.read_text().splitlines() if line.strip()]
        return run.stdout, data


def static(gate, nbin, extra=()):
    spec = GATES[gate]
    rows = []
    for combo in itertools.product(sorted(levels(gate)), repeat=len(spec["inputs"])):
        lines = header(gate, nbin, extra)
        lines += [f"v{name} {name} 0 {levels(gate)[value]}" for name, value in zip(spec["inputs"], combo)]
        prints = " ".join(f"v({o})" for o in spec["outputs"])
        lines += [".control", "op", f"print {prints} i(vdd) i(vmid)", ".endc", ".end"]
        out, _ = ngspice("\n".join(lines) + "\n")
        values = {k: float(v) for k, v in re.findall(r"^(\S+) = (\S+)$", out, re.M)}
        power = -values["i(vdd)"] * VDD - values["i(vmid)"] * VMID
        row = {"inputs": combo, "power": power}
        for o, fn in spec["outputs"].items():
            want = fn(*combo)
            got = values[f"v({o})"]
            row[o] = got
            row[f"{o}_ok"] = abs(got - levels(gate)[want]) < 0.1 * VDD
        rows.append(row)
    return rows


def transfer(gate, nbin):
    lines = header(gate, nbin) + ["vin in 0 0", ".control", f"dc vin 0 {VDD} 0.001",
                                  "wrdata @TMP@/dc.dat v(out) i(vdd)", ".endc", ".end"]
    _, data = ngspice("\n".join(lines) + "\n")
    return [(row[0], row[1], -row[3] * VDD) for row in data["dc"]]


def sequence(gate):
    spec = GATES[gate]
    states = list(itertools.product(sorted(levels(gate)), repeat=len(spec["inputs"])))
    order = []
    for s in states:
        for t in states:
            if sum(x != y for x, y in zip(s, t)) == 1:
                order += [s, t, s]
    return order


def transient(gate, nbin, static_rows, extra=()):
    spec = GATES[gate]
    order = sequence(gate)
    lines = header(gate, nbin, extra)
    for i, name in enumerate(spec["inputs"]):
        points = [f"0 {levels(gate)[order[0][i]]}"]
        for k in range(1, len(order)):
            t = k * HOLD
            points.append(f"{t:.4e} {levels(gate)[order[k - 1][i]]}")
            points.append(f"{t + SLEW:.4e} {levels(gate)[order[k][i]]}")
        lines.append(f"v{name} {name} 0 pwl({' '.join(points)})")
    vectors = " ".join([f"v({n})" for n in spec["inputs"]] + [f"v({o})" for o in spec["outputs"]] + ["i(vdd)", "i(vmid)"])
    lines += [".control", f"tran {STEP} {len(order) * HOLD} 0 {STEP}", f"wrdata @TMP@/tran.dat {vectors}", ".endc", ".end"]
    _, data = ngspice("\n".join(lines) + "\n")
    names = spec["inputs"] + list(spec["outputs"])
    rows = data["tran"]
    time = [r[0] for r in rows]
    series = {n: [r[2 * i + 1] for r in rows] for i, n in enumerate(names)}
    power = [-r[2 * len(names) + 1] * VDD - r[2 * len(names) + 3] * VMID for r in rows]
    settled = {tuple(r["inputs"]): r for r in static_rows}
    delays, energies = [], []
    for k in range(1, len(order)):
        before, after = order[k - 1], order[k]
        if sum(x != y for x, y in zip(before, after)) != 1:
            continue
        start, end = k * HOLD, (k + 1) * HOLD
        lo, hi = bisect.bisect_left(time, start), bisect.bisect_left(time, end)
        window = range(lo, hi)
        energy = sum((power[i] + power[i + 1]) / 2 * (time[i + 1] - time[i]) for i in range(lo, hi - 1))
        changed = [n for n, x, y in zip(spec["inputs"], before, after) if x != y][0]
        index = spec["inputs"].index(changed)
        t_in = crossing(time, series[changed], lo, hi, (levels(gate)[before[index]] + levels(gate)[after[index]]) / 2)
        switch = t_in
        for o in spec["outputs"]:
            v0, v1 = settled[before][o], settled[after][o]
            if abs(v1 - v0) < 0.2 * VDD:
                continue
            t_out = crossing(time, series[o], lo, hi, (v0 + v1) / 2)
            if t_in is not None and t_out is not None:
                delays.append(t_out - t_in)
                switch = max(switch, t_out)
        static_energy = settled[before]["power"] * (switch - start) + settled[after]["power"] * (end - switch)
        energies.append(energy - static_energy)
    trace = list(zip(time, *[series[n] for n in names], power))
    return delays, energies, trace, names


def crossing(time, values, lo, hi, level):
    previous = None
    for i in range(lo, hi):
        t, v = time[i], values[i]
        if previous is not None and (previous[1] - level) * (v - level) <= 0 and previous[1] != v:
            return previous[0] + (level - previous[1]) * (t - previous[0]) / (v - previous[1])
        previous = (t, v)
    return None


def write_csv(path, header_row, rows):
    with path.open("w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(header_row)
        writer.writerows(rows)


def evaluate(gate, nbin):
    spec = GATES[gate]
    rows = static(gate, nbin)
    delays, energies, trace, names = transient(gate, nbin, rows)
    correct = all(r[f"{o}_ok"] for r in rows for o in spec["outputs"])
    return {
        "gate": gate,
        "kind": spec["kind"],
        "transistors": spec["transistors"],
        "correct": correct,
        "static_power_avg": sum(r["power"] for r in rows) / len(rows),
        "static_power_max": max(r["power"] for r in rows),
        "delay_max": max(delays) if delays else None,
        "delay_avg": sum(delays) / len(delays) if delays else None,
        "energy_avg": sum(energies) / len(energies),
        "energy_per_op_1ghz": sum(energies) / len(energies) + sum(r["power"] for r in rows) / len(rows) * 1e-9,
        "static": rows,
        "trace": trace,
        "trace_names": names,
    }


def plot(results, curves, nbin):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("matplotlib not available, skipping PNG output")
        return
    fig, ax = plt.subplots(figsize=(6, 4))
    for gate, points in curves.items():
        ax.plot([p[0] for p in points], [p[1] for p in points], label=gate.upper())
    ax.set_xlabel("input (V)")
    ax.set_ylabel("output (V)")
    ax.set_title("DC transfer, behavioral CNTFET, VDD 0.9 V")
    ax.grid(alpha=0.3)
    ax.legend()
    fig.tight_layout()
    fig.savefig(RESULTS / "transfer.png", dpi=150)
    plt.close(fig)
    fig, ax = plt.subplots(figsize=(6, 4))
    for gate, points in curves.items():
        ax.semilogy([p[0] for p in points], [max(abs(p[2]), 1e-12) for p in points], label=gate.upper())
    ax.set_xlabel("input (V)")
    ax.set_ylabel("supply power (W)")
    ax.set_title("Static power along the DC sweep")
    ax.grid(alpha=0.3)
    ax.legend()
    fig.tight_layout()
    fig.savefig(RESULTS / "static_power.png", dpi=150)
    plt.close(fig)
    for gate in (*TRACED, f"bhalf_n{nbin}"):
        r = results[gate]
        names = r["trace_names"]
        fig, axes = plt.subplots(len(names), 1, figsize=(8, 1.4 * len(names)), sharex=True)
        span = [row for row in r["trace"] if row[0] < TRACE_SPAN]
        for i, name in enumerate(names):
            axes[i].plot([row[0] * 1e9 for row in span], [row[i + 1] for row in span])
            axes[i].set_ylabel(name)
            axes[i].set_ylim(-0.1, VDD + 0.1)
        axes[-1].set_xlabel("time (ns)")
        fig.suptitle(f"{gate.split('_')[0].upper()} transient, {LOAD * 1e18:.0f} aF load")
        fig.tight_layout()
        fig.savefig(RESULTS / f"{gate.split('_')[0]}_transient.png", dpi=150)
        plt.close(fig)


def sti_sensitivity(nbin):
    rows = []
    for ndiode, tubes in ((19, 3), (13, 3), (10, 3), (19, 1)):
        extra = (f".param ndiode = {ndiode}", f".param tmid = {tubes}")
        result = static("sti", nbin, extra)
        delays, energies, _, _ = transient("sti", nbin, result, extra)
        middle = result[1]
        rows.append([ndiode, tubes, f"{result[0]['out']:.4f}", f"{middle['out']:.4f}", f"{result[2]['out']:.4f}",
                     f"{middle['power']:.4g}", f"{max(delays) * 1e12:.2f}", f"{sum(energies) / len(energies) * 1e18:.2f}",
                     all(r["out_ok"] for r in result)])
    write_csv(RESULTS / "sti_sensitivity.csv", ["diode_n", "middle_tubes", "out_for_minus", "out_for_zero",
                                                "out_for_plus", "static_power_at_zero", "delay_ps_max",
                                                "switch_energy_aJ_avg", "logic_correct"], rows)
    return rows


def per_bit(r):
    bits = BITS_PER_TRIT if r["kind"] == "ternary" else 1.0
    return {"transistors": r["transistors"] / bits, "energy": r["energy_avg"] / bits,
            "static": r["static_power_avg"] / bits, "energy_per_op_1ghz": r["energy_per_op_1ghz"] / bits}


def main():
    RESULTS.mkdir(exist_ok=True)
    nbins = [int(a) for a in sys.argv[1:]] or [13, 19]
    curves = {}
    for gate in ("pti", "nti", "sti", "binv"):
        curves[gate] = transfer(gate, nbins[0])
        write_csv(RESULTS / f"{gate}_dc.csv", ["vin", "vout", "supply_power"], curves[gate])
    summary = {}
    results = {}
    for nbin in nbins:
        for gate in GATES:
            if GATES[gate]["kind"] == "ternary" and nbin != nbins[0]:
                continue
            r = evaluate(gate, nbin)
            key = gate if GATES[gate]["kind"] == "ternary" else f"{gate}_n{nbin}"
            results[key] = r
            spec = GATES[gate]
            write_csv(RESULTS / f"{key}_static.csv", list(spec["inputs"]) + list(spec["outputs"]) + ["supply_power"],
                      [list(s["inputs"]) + [s[o] for o in spec["outputs"]] + [s["power"]] for s in r["static"]])
            if key in (*TRACED, f"bhalf_n{nbins[0]}"):
                write_csv(RESULTS / f"{gate}_tran.csv", ["time"] + r["trace_names"] + ["supply_power"],
                          [[f"{v:.5g}" for v in row] for row in r["trace"] if row[0] < TRACE_SPAN])
            summary[key] = {k: v for k, v in r.items() if k not in ("static", "trace", "trace_names")}
            summary[key]["per_bit"] = per_bit(r)
    (RESULTS / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    rows = []
    for key, s in summary.items():
        rows.append([key, s["kind"], s["transistors"], s["correct"], f"{s['static_power_avg'] * 1e9:.3f}",
                     f"{s['static_power_max'] * 1e9:.3f}",
                     f"{s['delay_max'] * 1e12:.2f}" if s["delay_max"] is not None else "",
                     f"{s['energy_avg'] * 1e18:.2f}", f"{s['energy_per_op_1ghz'] * 1e18:.1f}",
                     f"{s['per_bit']['transistors']:.1f}", f"{s['per_bit']['energy_per_op_1ghz'] * 1e18:.1f}"])
    write_csv(RESULTS / "summary.csv", ["gate", "kind", "transistors", "logic_correct", "static_nW_avg",
                                        "static_nW_max", "delay_ps_max", "switch_energy_aJ_avg",
                                        "energy_per_op_1ghz_aJ", "transistors_per_bit",
                                        "energy_per_op_1ghz_aJ_per_bit"], rows)
    plot(results, curves, nbins[0])
    print("STI sensitivity (diode chirality n, middle-path tubes, levels, static power at the middle level):")
    for row in sti_sensitivity(nbins[0]):
        print("  " + "  ".join(str(v) for v in row))
    width = max(len(r[0]) for r in rows)
    print(f"{'gate':<{width}}  kind     T  ok    static nW avg/max   delay ps  switch aJ  op@1GHz aJ  T/bit  aJ/bit")
    for r in rows:
        print(f"{r[0]:<{width}}  {r[1]:<7} {r[2]:>3}  {str(r[3]):<5} {r[4]:>9} {r[5]:>9}  {r[6]:>8}  {r[7]:>9}  {r[8]:>10}"
              f"  {r[9]:>5}  {r[10]:>6}")
    if not all(s["correct"] for s in summary.values()):
        sys.exit("some gates do not produce the expected logic levels")


if __name__ == "__main__":
    main()

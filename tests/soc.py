import json
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
TAYLOR_DIR = pathlib.Path(os.environ.get("TAYLOR_DIR", ROOT.parent / "taylor")).resolve()
TAYLOR = os.environ.get("TAYLOR", str(TAYLOR_DIR / "build" / "taylor"))
TERRYC = os.environ.get("TERRYC", str(ROOT.parent / "terryc" / "build" / "terryc"))
JOBS = os.environ.get("JOBS", "2")
DEPTH = 6561
RTL = ["rtl/taylor_core.sv", "rtl/tryte_ram.sv", "rtl/uart_tx.sv", "rtl/uart_rx.sv", "rtl/host_uart.sv",
       "rtl/taylor_soc.sv"]


def native_stdout(ter, values):
    run = subprocess.run([TAYLOR, "run", str(ter), "--memory", str(DEPTH), "--input-values",
                          ",".join(str(v) for v in values)], capture_output=True)
    return run.stdout


CASES = [
    ("hello", ROOT / "programs" / "hello.try", "", None),
    ("output", TAYLOR_DIR / "conformance" / "output.try", "",
     json.loads((TAYLOR_DIR / "conformance" / "output.json").read_text())["stdout"].encode()),
    ("echo", ROOT / "programs" / "echo.try", "é", None),
    ("extremes", ROOT / "programs" / "extremes.try", "", None),
]


def build(name, source):
    work = BUILD / f"soc_{name}"
    work.mkdir(parents=True, exist_ok=True)
    ter = work / "program.ter"
    subprocess.run([TERRYC, str(source), "-o", str(ter)], check=True)
    params = subprocess.run([str(BUILD / "ter2mem"), str(ter), str(work / "program.hex"), str(DEPTH)],
                            check=True, capture_output=True, text=True).stdout.split()
    values = dict(p.split("=") for p in params)
    binary = work / "soc"
    subprocess.run(["verilator", "--cc", "--exe", "--build", "-j", JOBS, "-O3", "-Wall", "-Wno-UNUSED",
                    "-Wno-PROCASSINIT", "-Irtl", "--top-module", "taylor_soc", "-Mdir", str(work / "obj"),
                    "-GCLK_HZ=1000000", "-GBAUD=125000", f"-GDEPTH={DEPTH}",
                    f"-GINIT_FILE=\"{work / 'program.hex'}\"", f"-GENTRY=56'h{values['ENTRY']}",
                    f"-GSTACK_LIMIT={values['STACK_LIMIT']}", "-o", str(binary), *RTL, "sim/soc_main.cpp"],
                   check=True, cwd=ROOT, capture_output=True)
    return ter, binary


def main():
    failures = 0
    for name, source, typed, expected in CASES:
        ter, binary = build(name, source)
        if expected is None:
            expected = native_stdout(ter, [ord(c) for c in typed])
        run = subprocess.run([str(binary), typed], capture_output=True)
        if run.returncode != 0 or run.stdout != expected:
            failures += 1
            print(f"FAIL {name}: status {run.returncode}, UART {run.stdout!r}, expected {expected!r}")
        else:
            print(f"ok {name}: UART {run.stdout!r}")
    print(f"{len(CASES) - failures}/{len(CASES)} SoC programs match over UART")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()

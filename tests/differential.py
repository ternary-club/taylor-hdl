import binascii
import json
import os
import pathlib
import random
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
HDL = os.environ.get("TAYLOR_HDL", str(ROOT / "build" / "taylor-hdl"))
TAYLOR = os.environ.get("TAYLOR", str(ROOT.parent / "taylor" / "build" / "taylor"))
TERRYC = os.environ.get("TERRYC", str(ROOT.parent / "terryc" / "build" / "terryc"))
CORPUS = pathlib.Path(os.environ.get("TAYLOR_DIR", ROOT.parent / "taylor")) / "conformance"

BINARY = ["ADD", "ADC", "SUB", "SBC", "MUL", "DIV", "MOD", "CMP", "MOV", "MIN", "MAX", "NMIN", "NMAX", "XOR",
          "SUM", "CONS", "ANY"]
IMMEDIATE = ["LDI", "ADDI", "CMPI"]
SHIFT = ["SHL", "SHR"]
RELATIONS = ["<", "=", ">", "<=", ">=", "!="]
LABEL_EVERY = 5
WORD_HALF = (3 ** 27 - 1) // 2
MEMORY = 6561
STOPS = {}
STEPS = []


def register(rng):
    if rng.random() < 0.2:
        return "9" + rng.choice("abc")
    return rng.choice("123") + rng.choice("abcdefghi")


def value(rng, name="3a"):
    half = (3 ** min(27, 9 * int(name[0])) - 1) // 2
    return rng.choice([rng.randint(-half, half), rng.randint(-40, 40), rng.randint(-min(half, 9841), min(half, 9841)), 0])


def trytes(name):
    return 9 if name[0] == "9" else int(name[0])


def program(rng, length):
    lines = ["Start"]
    for row in "abcdefghi":
        lines.append(f"    LDI 3{row}, {value(rng)}")
    depth = 0
    labels = (length + LABEL_EVERY - 1) // LABEL_EVERY

    def ahead(i):
        return f"L{rng.randint(i // LABEL_EVERY + 1, labels)}"

    for i in range(length):
        if i % LABEL_EVERY == 0:
            lines.append(f"L{i // LABEL_EVERY}")
        kind = rng.random()
        name = register(rng)
        if kind < 0.1:
            flow = rng.random()
            if flow < 0.35:
                lines.append(f"    CMP {name}, {register(rng)}")
                lines.append(f"    BRT {rng.choice(RELATIONS)}, {ahead(i)}")
            elif flow < 0.5:
                lines.append(f"    JMP {ahead(i)}")
            elif flow < 0.65:
                lines.append(f"    BR3 {ahead(i)}, {ahead(i)}, {ahead(i)}")
            elif flow < 0.8:
                lines.append("    JSR Sub")
            else:
                service = rng.choice([1, 2, 3, 4, 9, 77])
                if service == 1:
                    lines.append(f"    LDI 3b, {rng.choice([0, 1, 2, 3])}")
                if service == 2:
                    lines.append(f"    LDI 3a, {rng.choice([65, 955, 128512, -1, 55296])}")
                lines.append(f"    SYS {service}")
        elif kind < 0.4:
            op = rng.choice(BINARY)
            source = register(rng)
            if op in ("DIV", "MOD") and rng.random() < 0.9:
                lines.append(f"    LDI {source}, {rng.choice([-1, 1]) * rng.randint(1, 9841 if source[0] == '1' else 10 ** 6)}")
            lines.append(f"    {op} {name}, {source}")
        elif kind < 0.5:
            lines.append(f"    {rng.choice(['NEG', 'INC', 'DEC', 'ISF', 'ISU', 'IST', 'CLD', 'CLU'])} {name}")
        elif kind < 0.6:
            if depth >= trytes(name) or rng.random() < 0.03:
                lines.append(f"    POP {name}")
                depth -= trytes(name)
            else:
                lines.append(f"    PUSH {name}")
                depth += trytes(name)
        elif kind < 0.72:
            lines.append(f"    {rng.choice(IMMEDIATE)} {name}, {value(rng, name)}")
        elif kind < 0.82:
            count = rng.choice([0, 1, 2, rng.randint(0, 81), 81]) if rng.random() < 0.97 else rng.choice([82, -1])
            lines.append(f"    {rng.choice(SHIFT)} {name}, {count}")
        elif kind < 0.91:
            address = rng.randint(1000, MEMORY - 9) if rng.random() < 0.97 else rng.choice([MEMORY - 1, MEMORY + 3, -1])
            lines.append(f"    {rng.choice(['LD', 'ST'])} {name}, [{address}]")
        else:
            base = rng.choice("abcdefghi")
            offset = rng.randint(-40, 40)
            if rng.random() < 0.95:
                lines.append(f"    LDI 3{base}, {rng.randint(1100, MEMORY - 60)}")
            lines.append(f"    {rng.choice(['LD', 'ST'])} {name}, [3{base} + {offset}]")
    lines.append(f"L{labels}")
    lines.append("    HALT")
    lines.append("Sub")
    lines.append("    INC 3i")
    lines.append("    RET")
    return "\n".join(lines) + "\n"


def run(binary, ter, workdir):
    dump = pathlib.Path(workdir) / "dump.json"
    events = pathlib.Path(workdir) / "events.jsonl"
    dump.unlink(missing_ok=True)
    events.unlink(missing_ok=True)
    out = subprocess.run([binary, "run", str(ter), "--memory", str(MEMORY), "--budget", "100000", "--dump", str(dump),
                          "--events", str(events), "--input-values", "5,-7"], capture_output=True)
    state = json.loads(dump.read_text().splitlines()[0])
    return state, events.read_text() if events.exists() else "", out.stdout, out.returncode


BADTRIT_CASES = [
    ("data", "word value = 5\nStart\n    LD 3a, [@value]\n    HALT\n", lambda base: base + 9),
    ("instruction", "Start\n    NOP\n    NOP\n    HALT\n", lambda base: base + 4),
    ("immediate", "Start\n    LDI 3a, 1000000000\n    HALT\n", lambda base: base + 3),
]


def corrupt(ter, pick):
    data = bytearray(ter.read_bytes())
    count = int.from_bytes(data[16:20], "little")
    offset = 20 + 32 * count
    for i in range(count):
        entry = data[20 + 32 * i: 52 + 32 * i]
        address = int.from_bytes(entry[8:16], "little", signed=True)
        trytes = int.from_bytes(entry[16:24], "little")
        size = int.from_bytes(entry[24:32], "little")
        if entry[0] == 1:
            target = pick(address) - address
            if 0 <= target < trytes:
                trit = target * 9
                data[offset + trit // 4] |= 3 << (2 * (trit % 4))
        offset += size
    data[-4:] = binascii.crc32(bytes(data[:-4])).to_bytes(4, "little")
    ter.write_bytes(bytes(data))


def compare(source, workdir, label, damage=None):
    ter = pathlib.Path(workdir) / "p.ter"
    built = subprocess.run([TERRYC, str(source), "-o", str(ter)], capture_output=True, text=True)
    if built.returncode != 0:
        return f"{label}: does not assemble: {built.stderr.strip()}"
    if damage:
        corrupt(ter, damage)
    want = run(TAYLOR, ter, workdir)
    got = run(HDL, ter, workdir)
    STOPS[(want[0]["mode"], want[0]["fault"])] = STOPS.get((want[0]["mode"], want[0]["fault"]), 0) + 1
    STEPS.append(want[0]["step"])
    if want != got:
        return f"{label}: native {want} but HDL {got}"
    return None


def main():
    count = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    rng = random.Random(seed)
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        sources = sorted(CORPUS.glob("*.try"))
        for path in sources:
            problem = compare(path, tmp, path.stem)
            if problem:
                failures += 1
                print("FAIL", problem)
        for name, text, damage in BADTRIT_CASES:
            path = pathlib.Path(tmp) / "badtrit.try"
            path.write_text(text)
            problem = compare(path, tmp, f"badtrit {name}", damage)
            if problem:
                failures += 1
                print("FAIL", problem)
        for i in range(count):
            path = pathlib.Path(tmp) / "random.try"
            path.write_text(program(rng, 40))
            problem = compare(path, tmp, f"random {seed}:{i}")
            if problem:
                failures += 1
                print("FAIL", problem)
                print(path.read_text())
                break
    print(f"instructions executed: {sum(STEPS)} in total, median {sorted(STEPS)[len(STEPS) // 2]} per program")
    print("stops (mode, fault code): " + ", ".join(f"{k}: {v}" for k, v in sorted(STOPS.items())))
    total = len(sources) + len(BADTRIT_CASES) + count
    print(f"{total - failures}/{total} programs match native TAYLOR (corpus, BADTRIT cases and {count} random, seed {seed})")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()

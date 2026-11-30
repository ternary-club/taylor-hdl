import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_ISA = ROOT.parent / "taylor" / "spec" / "isa.json"
OUTPUT = ROOT / "rtl" / "taylor_isa.svh"
CODE = {-1: "00", 0: "01", 1: "10"}


def trits(value, count):
    out = []
    for _ in range(count):
        r = ((value + 1) % 3) - 1
        out.append(r)
        value = (value - r) // 3
    return out


def bct(value, count):
    return "".join(CODE[t] for t in reversed(trits(value, count)))


def generate(isa):
    formats = list(isa["formats"])
    instructions = isa["instructions"]
    lines = []
    lines.append("  localparam logic [3:0] FMT_NONE = 4'd0;")
    for i, name in enumerate(formats, 1):
        lines.append(f"  localparam logic [3:0] FMT_{name} = 4'd{i};")
    lines.append("")
    for ins in instructions:
        lines.append(f"  localparam logic [7:0] OP_{ins['mnemonic']} = 8'b{bct(ins['opcode'], 4)};")
    lines.append("")
    for fault in isa["faults"]:
        lines.append(f"  localparam logic [2:0] FAULT_{fault['name']} = 3'd{fault['code']};")
    lines.append("")
    for call in isa["hostCalls"]:
        lines.append(f"  localparam int SYS_{call['name']} = {call['service']};")
    lines.append("")
    lines.append("  function automatic logic [3:0] op_format(input logic [7:0] op);")
    lines.append("    case (op)")
    for ins in instructions:
        lines.append(f"      OP_{ins['mnemonic']}: op_format = FMT_{ins['format']};")
    lines.append("      default: op_format = FMT_NONE;")
    lines.append("    endcase")
    lines.append("  endfunction")
    lines.append("")
    binary = [i for i in instructions if "truthTable" in i and isinstance(i["truthTable"][0], list)]
    unary = [i for i in instructions if "truthTable" in i and not isinstance(i["truthTable"][0], list)]
    for name, group in (("is_tritwise2", binary), ("is_tritwise1", unary)):
        lines.append(f"  function automatic logic {name}(input logic [7:0] op);")
        lines.append("    case (op)")
        lines.append("      " + ", ".join(f"OP_{i['mnemonic']}" for i in group) + f": {name} = 1'b1;")
        lines.append(f"      default: {name} = 1'b0;")
        lines.append("    endcase")
        lines.append("  endfunction")
        lines.append("")
    lines.append("  function automatic logic [1:0] trit_op2(input logic [7:0] op, input logic [1:0] x, input logic [1:0] y);")
    lines.append("    trit_op2 = 2'b01;")
    lines.append("    case (op)")
    for ins in binary:
        lines.append(f"      OP_{ins['mnemonic']}:")
        lines.append("        case ({x, y})")
        for a in (-1, 0, 1):
            for b in (-1, 0, 1):
                lines.append(f"          4'b{CODE[a]}{CODE[b]}: trit_op2 = 2'b{CODE[ins['truthTable'][a + 1][b + 1]]};")
        lines.append("          default: trit_op2 = 2'b01;")
        lines.append("        endcase")
    lines.append("      default: trit_op2 = 2'b01;")
    lines.append("    endcase")
    lines.append("  endfunction")
    lines.append("")
    lines.append("  function automatic logic [1:0] trit_op1(input logic [7:0] op, input logic [1:0] x);")
    lines.append("    trit_op1 = 2'b01;")
    lines.append("    case (op)")
    for ins in unary:
        lines.append(f"      OP_{ins['mnemonic']}:")
        lines.append("        case (x)")
        for a in (-1, 0, 1):
            lines.append(f"          2'b{CODE[a]}: trit_op1 = 2'b{CODE[ins['truthTable'][a + 1]]};")
        lines.append("          default: trit_op1 = 2'b01;")
        lines.append("        endcase")
    lines.append("      default: trit_op1 = 2'b01;")
    lines.append("    endcase")
    lines.append("  endfunction")
    lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def main():
    paths = [a for a in sys.argv[1:] if not a.startswith("--")]
    source = pathlib.Path(paths[0]) if paths else DEFAULT_ISA
    text = generate(json.loads(source.read_text()))
    if "--check" in sys.argv:
        if OUTPUT.read_text() != text:
            sys.exit(f"{OUTPUT} is stale; run python3 tools/gen_isa.py")
        return
    OUTPUT.write_text(text)


if __name__ == "__main__":
    main()

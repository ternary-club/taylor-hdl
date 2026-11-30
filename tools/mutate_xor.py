import pathlib
import sys

source = pathlib.Path(sys.argv[1])
lines = source.read_text().splitlines()
start = lines.index("      OP_XOR:")
for i in range(start, start + 12):
    if lines[i].strip().startswith("4'b1010:"):
        lines[i] = lines[i].replace("2'b00;", "2'b10;")
        break
else:
    sys.exit("XOR entry for (+, +) not found")
source.write_text("\n".join(lines) + "\n")

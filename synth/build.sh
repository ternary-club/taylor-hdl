#!/bin/sh
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PROGRAM=${1:-$ROOT/programs/hello.try}
TERRYC=${TERRYC:-$ROOT/../terryc/build/terryc}
GOWIN_PACK=${GOWIN_PACK:-$(command -v gowin_pack || echo "$ROOT/build/venv/bin/gowin_pack")}
DEVICE=${DEVICE:-GW2AR-LV18QN88C8/I7}
FAMILY=${FAMILY:-GW2A-18C}
CST=${CST:-$ROOT/synth/tangnano20k.cst}
DEPTH=${DEPTH:-6561}
OUT=$ROOT/build/synth

mkdir -p "$OUT"
"$TERRYC" "$PROGRAM" -o "$OUT/program.ter"
PARAMS=$("$ROOT/build/ter2mem" "$OUT/program.ter" "$OUT/program.hex" "$DEPTH")
ENTRY=$(echo "$PARAMS" | sed -n 's/.*ENTRY=\([0-9a-f]*\).*/\1/p')
LIMIT=$(echo "$PARAMS" | sed -n 's/.*STACK_LIMIT=\([0-9]*\).*/\1/p')

cd "$ROOT"
yosys -q -l "$OUT/yosys.log" -p "
  read_verilog -sv -Irtl rtl/taylor_core.sv rtl/tryte_ram.sv rtl/uart_tx.sv rtl/uart_rx.sv rtl/host_uart.sv rtl/taylor_soc.sv synth/tangnano20k.sv
  chparam -set INIT_FILE \"$OUT/program.hex\" -set ENTRY 56'h$ENTRY -set STACK_LIMIT $LIMIT -set DEPTH $DEPTH tangnano20k
  synth_gowin -top tangnano20k -json $OUT/taylor_soc.json
  tee -o $OUT/utilization.txt stat
"
nextpnr-himbaechel --json "$OUT/taylor_soc.json" --write "$OUT/taylor_soc_pnr.json" --device "$DEVICE" \
  --vopt family="$FAMILY" --vopt cst="$CST" --freq 3.375 --report "$OUT/report.json" \
  -l "$OUT/nextpnr.log"
"$GOWIN_PACK" -d "$FAMILY" -o "$OUT/taylor_soc.fs" "$OUT/taylor_soc_pnr.json"
echo "bitstream: $OUT/taylor_soc.fs"

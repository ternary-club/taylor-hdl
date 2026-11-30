# TAYLOR HDL

The TAYLOR v1 ternary processor as a synthesizable SystemVerilog core, its Verilator testbench, an FPGA
SoC wrapper and a SPICE study of CNTFET ternary gates.

## Contract

The machine contract belongs to TAYLOR (`ternary-club/taylor`). This repository conforms to it and
copies none of it:

- `../taylor/spec/contract.md`: the v1 machine contract.
- `../taylor/spec/isa.json`: the single source of truth for opcodes, formats, truth tables, faults and
  host calls.
- `../taylor/spec/taylor.qnt`: the executable model. When the prose and the model disagree, the model
  wins.
- `../taylor/conformance/`: the corpus. Its expectations are written from the contract, never
  recorded from an implementation.
- Requirements: `~/dev/projects/ternary-club/SPEC.md` (Hardware track, user stories 70 to 73, Testing
  Decisions, Done when).

Coverage boundary:

- **Conformance corpus.** The HDL core is checked by the conformance corpus through the same
  observation as every runtime: the host-call event stream, how the run stopped, and the final
  registers and status.
- **Differential check.** `tests/differential.py` adds a check that is evidence, not contract. It
  compares the complete final state and event stream with native TAYLOR, on the corpus, on three
  BADTRIT programs and on random programs.
  - The random programs cover every data-processing, memory and stack instruction at every view, plus
    forward branches (`BRT` after `CMP`, `JMP`, `BR3`), `JSR` and `RET`, and host calls other than files.
- **Not covered.** File services, and memories larger than the testbench RAM (29,000 trytes).

## Layout

- `rtl/taylor_core.sv`: the core. Trits are BCT (`00` minus, `01` zero, `10` plus; `11` is a
  BADTRIT).
  - It uses one shared 82-trit ripple adder.
  - Multiply is 81 shift-and-add steps, divide is 81-digit long division in balanced ternary, and
    tritwise operators run one tryte per cycle.
  - Memory is an external tryte RAM with one-cycle reads.
  - Host calls use a request and acknowledge port: the service and `3a` to `3c` go out as BCT words,
    and the result and error come back as BCT words.
- `rtl/taylor_trit.svh`: trit helpers (adder, negate, mask, sign), included into modules.
- `rtl/taylor_isa.svh`: generated from `isa.json` by `tools/gen_isa.py`. Never edit it by hand.
- `rtl/tryte_ram.sv`, `rtl/uart_tx.sv`, `rtl/uart_rx.sv`, `rtl/host_uart.sv`, `rtl/taylor_soc.sv`:
  the SoC.
  - The UART host serves `EXIT`, `WRITE_INT`, `WRITE_CHAR`, `READ_CHAR` (UTF-8) and `TICKS`.
  - It denies `READ_INT` and the file services with `-2`, and answers unknown services with `-3`.
- `sim/main.cpp`: the testbench CLI, `build/taylor-hdl run PROGRAM.ter [--memory N] [--budget N]
  [--events FILE] [--dump FILE] [--input-values V,...]`.
  - Its output matches `taylor run`. It links TAYLOR's shared core for `.ter` decoding and serves each
    host call through the core's `tc_host_call`, so validation, wrapping and rendering are the core's.
  - Without `--input-values`, reads see end of input.
- `sim/soc_main.cpp`: SoC testbench with a UART model.
- `tools/ter2mem.c`: `.ter` to a `$readmemh` image, printing the entry and stack limit parameters.

Yosys does not import package functions with `import pkg::*`, so shared functions live in `.svh`
files included inside each module. Keep the RTL inside the SystemVerilog subset that both Verilator
and `yosys read_verilog -sv` accept.

## Build and simulate

Needs Verilator, Yosys, nextpnr-himbaechel and ngspice (`brew install verilator yosys
nextpnr-himbaechel ngspice`). It also needs TAYLOR and TERRYC checked out next to this repository,
both built:

```sh
cmake -S ../taylor -B ../taylor/build -DCMAKE_BUILD_TYPE=Release && cmake --build ../taylor/build
cmake -S ../terryc -B ../terryc/build -DFETCHCONTENT_SOURCE_DIR_TAYLOR=$PWD/../taylor && cmake --build ../terryc/build
make venv               # once: Apicula (gowin_pack), matplotlib and numpy in build/venv
```

| Command | What it does |
|---|---|
| `make gen` | Regenerate `rtl/taylor_isa.svh` from `../taylor/spec/isa.json` |
| `make lint` | Check the generated tables are current and lint the core and the SoC with Verilator |
| `make conformance` | Build `build/taylor-hdl` and run TAYLOR's conformance corpus on it |
| `make differential` | Compare full final state with native TAYLOR on 400 random programs |
| `make negative-control` | Swap one XOR truth-table entry in a scratch copy and confirm the corpus catches it |
| `make soc-sim` | Simulate the SoC and check its UART output against native TAYLOR and the corpus |
| `make synth [PROGRAM=file.try]` | Bitstream for the Tang Nano 20K in `build/synth/` |
| `make spice` | Run the CNTFET study and rewrite `spice/results/` |

Builds use two parallel jobs (`JOBS=2`) because the Mac has 16 GB. Check memory headroom before
synthesis. Synthesis takes about five minutes, and place and route for the board takes longer.

## Synthesis

- **Default target.** The Sipeed Tang Nano 20K (Gowin GW2AR-18, 20,736 LUT4, 46 BSRAM).
  - Its open flow is fully packaged: Yosys `synth_gowin`, `nextpnr-himbaechel` and Apicula's
    `gowin_pack`.
  - ECP5 was the first choice, but `nextpnr-ecp5` is not a Homebrew formula.
  - iCE40 parts are too small: the largest has 7,680 LUT4 and the core needs about 15,000.
- **Constraints.** `synth/tangnano20k.cst` has the clock, UART and LED pins from Sipeed's examples
  (clock 4, UART TX 69 and RX 70, LEDs 15 to 20). Check them against the board's schematic before
  flashing.
- **Clock.** The core's critical path is the 82-trit ripple adder, about 4 MHz after routing.
  - `synth/tangnano20k.sv` is the board top. Its rPLL takes the 27 MHz crystal to 3.375 MHz on
    `CLKOUTD` (27 MHz divided by 8) and holds the SoC in reset until the PLL locks.
  - The whole SoC, UART included, runs in that one clock domain, at 115200 baud (about 1% fast).
  - nextpnr does not derive the PLL output frequency, so the build passes `--freq 3.375` for every
    clock. That is exact, because no logic runs at 27 MHz apart from the PLL input.
  - A fabric-divided clock is not an option: it routes on general interconnect and fails hold
    timing.
  - For another Gowin board, set `DEVICE`, `FAMILY` and `CST` and adapt the board top.
- **Program.** It comes from `PROGRAM` (default `programs/hello.try`). It is baked into the
  bitstream's block RAM. Flash with `openFPGALoader -b tangnano20k build/synth/taylor_soc.fs`.
- **LEDs** (active low): 0 running, 1 exited, 2 faulted, 3 to 5 the fault code.

## SPICE study

`spice/study.py` drives ngspice 47 over `spice/cntfet.lib` (a behavioral ballistic CNTFET) and
`spice/gates.lib`. `spice/README.md` is the write-up, and it states why the Stanford CNFET model is
not used:

- Its license forbids redistribution and modification and binds a single user and computer.
- OpenVAF has no macOS build.

Accepting that license is Pedro's call. A Stanford-model run would swap only `cntfet.lib` and must
never be committed. Update `spice/README.md` whenever the results change.

## Branching and releases

`main` is the released line. Changes land through a branch and a pull request, and CI runs on pull
requests and on `main`. A release is a `vX.Y.Z` tag on `main`. Sibling Ternary Club repositories are
consumed at their release tags (currently `v1.0.0`).
CI (`.github/workflows/ci.yml`) runs lint, conformance, differential, negative control, SoC simulation,
synthesis and the SPICE study, against `ternary-club/taylor` and `ternary-club/terryc` at their release
tags.

## Repository rules

- No code comments in HDL, C++, Python, scripts or netlists. Only toolchain-read lines are allowed.
- No em dashes anywhere.
- The README is the product showcase. Update it and the GitHub description, topics and homepage
  (`https://ternary.cdias.dev`) whenever a user-facing feature, the board, the stack or the release
  status changes.
- Behavior changes to the machine go to TAYLOR's contract first (`isa.json`, the model, the corpus),
  then here through `make gen`.

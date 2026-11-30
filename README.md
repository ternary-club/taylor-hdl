# TAYLOR HDL

**A ternary processor in real logic: the TAYLOR v1 machine as a SystemVerilog core.**

https://ternary.cdias.dev

TAYLOR HDL is the hardware track of Ternary Club. It implements the TAYLOR v1 ternary processor as
synthesizable logic, runs the same conformance programs as every other TAYLOR runtime, and fits on an
inexpensive open-toolchain FPGA board. A companion SPICE study simulates ternary gates built from
carbon nanotube transistors. It compares them with binary gates on the same devices, so claims about
ternary hardware efficiency rest on measurements.

It is for hardware learners who want to see that a balanced-ternary architecture is implementable in
gates, and for researchers who want reproducible evidence about ternary circuits.

## Features

**The core**
- The full TAYLOR v1 instruction set: all 43 instructions, including Jones's tritwise operators from
  their truth tables.
- Every architectural value (registers, instruction pointer, immediates, memory) is carried as
  binary-coded trits, two wires per trit. Arithmetic works on trits directly; only the stack pointer,
  the step counter and the memory index are binary counters.
- Every register view (`1x`, `2x`, `3x`, `9x`) and the status trits `s`, `c` and `v`.
- Tryte-addressed memory, a downward-growing stack, and precise faults.
- 81-trit multiply and divide in native balanced ternary.
- The instruction decoder and operator tables are generated from TAYLOR's machine-readable ISA
  definition, so an instruction is defined exactly once.

**Simulation**
- A Verilator testbench that runs `.ter` programs with the same command line, event log and final
  state dump as the `taylor` CLI.
- The full TAYLOR conformance corpus, plus a differential check of complete machine state against
  native TAYLOR on random programs.

**On a board**
- A system-on-chip wrapper with program memory initialized from a `.ter` file.
- Host calls served over a serial port: characters and numbers out (decimal, balanced trits or
  heptavintimal), characters in, and the tick counter.
- A one-command bitstream build for the Sipeed Tang Nano 20K with Yosys, nextpnr and Apicula.

**The CNTFET study**
- SPICE netlists for the standard, positive and negative ternary inverters, ternary NAND, NOR, MIN
  and MAX, and a ternary half adder.
- Binary references built from the same devices, with DC transfer curves, transient traces, delay,
  energy and static power.
- A write-up of honest conclusions, citing Risto 2020 and Etiemble 2019.

## Parts

| Part | What it is |
|---|---|
| `rtl/` | The core, its generated ISA tables, memory, UART host and SoC wrapper |
| `sim/` | Verilator testbenches for the core and the SoC |
| `tests/` | Conformance, differential and SoC runners |
| `tools/` | The ISA table generator and the `.ter` to memory image converter |
| `synth/` | Board constraints and the bitstream build |
| `programs/` | Demo programs for the board |
| `spice/` | The CNTFET gate study, its results and its write-up |

## Status

v1 in development. The core passes the conformance corpus in simulation and builds a bitstream for
the Tang Nano 20K. It has not yet run on a physical board.

## Working on it

Building, simulating, synthesizing, the SPICE study and the repository rules are in
[AGENTS.md](AGENTS.md).

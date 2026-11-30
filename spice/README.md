# CNTFET ternary gates: a SPICE study

This study simulates basic ternary gates built from carbon nanotube FETs (CNTFETs) and compares them
with binary gates built from the same devices. It asks a narrow question: at the gate level, does a
ternary CNTFET circuit beat its binary equivalent? The thesis behind Ternary Club claimed that ternary
hardware is more efficient. This study treats that claim as an open question and gathers evidence on it.

Everything here is reproducible with open tools: `make spice` runs ngspice and writes every number,
CSV and plot in `results/`.

## Device model and its provenance

### The Stanford CNFET model was not used

The project spec asks for the Stanford CNFET model (Deng and Wong 2007). Here is what was checked:

- **Availability.** The Verilog-A package (version 2.1.1, 2008) downloads from
  https://nano.stanford.edu/downloads/stanford-cnfet-model without registration.
- **License.** The package's own `license.doc` grants "a non-transferable license to use this Model on
  a single computer for a single user". It forbids copying or redistributing the files, forbids
  modifying them without Stanford's prior approval, and limits use to non-commercial research.
  - Those terms rule out committing the model to this MIT-licensed repository.
  - They rule out running it in CI, which is a different computer, arguably used by a third party.
  - They rule out patching it, which Verilog-A compilers often need on 2008-era sources.
  - Accepting them is a decision for the person who will use the model. An agent cannot accept them
    on Pedro's behalf. The downloaded copy was deleted unused.
- **Simulator path.** ngspice 47 (Homebrew) is built with OSDI support, so it can load compiled
  Verilog-A. The compiler is the problem.
  - OpenVAF-reloaded (https://fides.fe.uni-lj.si/openvaf/download/) publishes binaries only for
    Linux x64 and Windows x64.
  - There is no macOS arm64 build and no Homebrew formula. Building it means Rust plus LLVM 18 from
    source.
  - Whether the 2008 Stanford sources compile under OpenVAF at all is untested.
- **Recommended path.** Risto 2020 used the HSPICE version under commercial HSPICE. It reports that
  the newer VS-CNFET model under T-Spice "did not produce sufficient correctness".

What is missing for a Stanford-model run:

1. Pedro accepts the license himself.
2. A Linux x64 machine (or a local OpenVAF build) compiles `NCNFET_L1.va` and `PCNFET_L1.va` to
   OSDI.
3. A local replacement for `cntfet.lib` defines `ncnt` and `pcnt` with the same ports and chirality
   parameter `n`, wrapping the compiled models. `gates.lib` and `study.py` stay as they are.

The model files and any results from them must stay on that machine and must not be committed.

### The behavioral model used instead (clearly an approximation)

`cntfet.lib` is a behavioral ballistic CNTFET written for this study as ngspice B-sources. It
combines three published ingredients:

- **Landauer ballistic transport** through a semiconducting tube with four conducting channels (spin
  and valley), giving `I = (4 q kT / h) [F(η_s) - F(η_d)]` with `F(η) = ln(1 + e^η)`. This is the
  top-of-the-barrier picture of Rahman, Guo, Datta and Lundstrom, "Theory of ballistic
  nanotransistors", IEEE T-ED 50(9), 2003.
- **Diameter-dependent threshold.** The band gap is `Eg = 2 a_cc V_π / d ≈ 0.86 eV·nm / d`, so
  `Vth ≈ Eg / 2q ≈ 0.43 V·nm / d`, with `d = 0.0783 n` nm for a zigzag `(n, 0)` tube. These are the
  relations Risto 2020 (sections 2.2.2 to 2.2.4) uses to get multiple thresholds without resistors,
  as summarized in the project's research notes.
- **Gate coupling.** Below threshold the gate moves the barrier one to one, giving 60 mV per decade.
  Above threshold the quantum capacitance of the tube (about 400 aF/µm) in series with the gate
  insulator (about 380 aF/µm for 4 nm of k = 16) reduces the coupling to 0.49. A second subband sits
  at twice the first band edge.

Each transistor has 3 tubes, a 32 nm gate and a gate capacitance of 6.2 aF per tube, matching Risto's
Table 1.1 (Lch 32 nm, Tox 4 nm, Kox 16, 3 tubes, VDD 0.9 V). The model is symmetric in source and
drain, so transmission gates and diode-connected devices behave sensibly.

What it leaves out, and in which direction each omission biases the results:

- **Contact and series resistance, scattering.** Currents are the ballistic upper bound, about 50 µA
  per tube at full gate drive, while published devices are lower. This makes every gate faster than
  reality.
  - It also inflates the static current that ternary gates draw at the middle level, because that
    current is an on-current.
  - Binary static power is leakage, which this model also simplifies.
- **Band-to-band tunnelling, ambipolar conduction, Schottky contacts.** Off-state currents are
  idealized.
- **Interconnect and layout parasitics, and device variability.**

Treat absolute numbers as indicative. The comparison is meaningful because both sides use the same
device equations, supply, tube count, load and measurement code. Even so, it is not a substitute for
a calibrated model.

## Circuits

Logic levels are balanced ternary on a 0.9 V supply: `-` is 0 V, `0` is 0.45 V, `+` is 0.9 V.
Three tube chiralities give three thresholds:

| Tube | Diameter | Threshold | Used for |
|---|---|---|---|
| (19, 0) | 1.49 nm | 0.29 V | low-threshold devices, transmission gates, diodes |
| (13, 0) | 1.02 nm | 0.42 V | binary gates (also run with (19, 0)) |
| (10, 0) | 0.78 nm | 0.55 V | high-threshold devices |

- **PTI and NTI** (2 transistors each) are inverters with skewed thresholds. PTI pairs a
  low-threshold p device with a high-threshold n device; NTI does the opposite.
- **STI** (6 transistors) is the multi-threshold standard inverter in the style attributed to Lin,
  Kim and Lombardi 2011 (IEEE T-Nano 10(2)). Its full text was not read, so the topology is
  reconstructed, not copied.
  - High-threshold devices drive the rails.
  - Low-threshold devices in series with two diode-connected devices pull the output to the middle
    when the input is in the middle.
  - The diodes use the high-threshold (10, 0) tube, the best of the four variants tried (see
    sensitivity below).
- **TNAND and TNOR** (10 each) extend the STI to two inputs. The pull-up and pull-down networks are
  series and parallel, as in CMOS. They compute `-min` and `-max`.
- **MIN and MAX** (16 each) are TNAND and TNOR followed by an STI.
- **Ternary half adder** (84 transistors):
  - Sum is `(a + b) mod 3` (balanced). Carry is the consensus of `a` and `b`, which is exactly the
    balanced carry.
  - It is built in the multiplexer style Risto describes. NTI and PTI decoders turn each input into
    one-hot selects.
  - Transmission-gate multiplexers pick the cyclic successor or predecessor of `b` (or `b` itself)
    by `a`, and build the consensus the same way. Each output is restored by two STIs.
  - It needs a 0.45 V middle rail, whose power is counted.
- **Binary references** on the same devices:
  - an inverter (2 transistors);
  - NAND2 and NOR2 (4 each);
  - a half adder made of four NAND2 for XOR plus one inverter for carry (18).

## Method

`study.py` drives ngspice 47 in batch mode:

- **Static.** An operating point for every input combination. It checks that every output is within
  10% of VDD of the expected level and records supply power, including the middle rail.
- **DC transfer.** A 1 mV sweep for PTI, NTI, STI and the binary inverter.
- **Transient.** Every output drives 100 aF. Every single-input transition is applied with 10 ps edges
  and held 400 ps.
  - *Delay* runs from the input's midpoint crossing to the output's midpoint crossing between its
    settled levels.
  - *Switching energy* is the supply energy in the transition window minus the static energy of the
    states before and after the output switches.
  - *Energy per operation at 1 GHz* adds 1 ns of the gate's average static power to the switching
    energy.
- **Per bit.** A trit carries log2 3 = 1.585 bits. Per-bit figures divide ternary transistor counts
  and energies by 1.585, which is the most favourable normalization for ternary.

## Results

All 16 configurations produce the correct logic level for every input combination.

![DC transfer curves](results/transfer.png)

PTI switches at 0.58 V and NTI at 0.32 V. The STI holds a middle plateau of about 0.45 V for inputs
between about 0.42 V and 0.50 V. That plateau is only about 80 mV wide, so the middle level has far
smaller noise margins than the binary inverter, which switches once at 0.45 V.

| Gate | Transistors | Static power, avg / max | Worst delay | Switching energy | Energy per op at 1 GHz | Transistors per bit | Energy per bit at 1 GHz |
|---|---|---|---|---|---|---|---|
| PTI | 2 | 74 nW / 221 nW | 4.7 ps | 32 aJ | 106 aJ | 1.3 | 67 aJ |
| NTI | 2 | 74 nW / 221 nW | 4.7 ps | 33 aJ | 106 aJ | 1.3 | 67 aJ |
| STI | 6 | 144 nW / 433 nW | 4.3 ps | 38 aJ | 182 aJ | 3.8 | 115 aJ |
| TNAND | 10 | 155 nW / 537 nW | 5.6 ps | 23 aJ | 178 aJ | 6.3 | 112 aJ |
| TNOR | 10 | 155 nW / 537 nW | 5.6 ps | 23 aJ | 178 aJ | 6.3 | 112 aJ |
| MIN | 16 | 316 nW / 1.12 µW | 11.0 ps | 54 aJ | 370 aJ | 10.1 | 234 aJ |
| MAX | 16 | 316 nW / 1.12 µW | 10.9 ps | 53 aJ | 370 aJ | 10.1 | 233 aJ |
| Ternary half adder | 84 | 1.26 µW / 2.61 µW | 14.6 ps | 496 aJ | 1,753 aJ | 53.0 | 1,106 aJ |
| Binary inverter (13,0) | 2 | 0.8 pW | 2.0 ps | 42 aJ | 42 aJ | 2 | 42 aJ |
| Binary NAND2 (13,0) | 4 | 0.9 pW / 1.7 pW | 3.1 ps | 26 aJ | 26 aJ | 4 | 26 aJ |
| Binary NOR2 (13,0) | 4 | 0.9 pW / 1.7 pW | 3.1 ps | 27 aJ | 27 aJ | 4 | 27 aJ |
| Binary half adder (13,0) | 18 | 5.2 pW / 5.9 pW | 6.3 ps | 183 aJ | 183 aJ | 18 | 183 aJ |
| Binary inverter (19,0) | 2 | 0.15 nW | 1.3 ps | 93 aJ | 93 aJ | 2 | 93 aJ |
| Binary NAND2 (19,0) | 4 | 0.17 nW / 0.30 nW | 2.3 ps | 46 aJ | 46 aJ | 4 | 46 aJ |
| Binary NOR2 (19,0) | 4 | 0.17 nW / 0.30 nW | 2.3 ps | 47 aJ | 47 aJ | 4 | 47 aJ |
| Binary half adder (19,0) | 18 | 0.9 nW / 1.0 nW | 4.7 ps | 261 aJ | 262 aJ | 18 | 262 aJ |

The exact values are in `results/summary.csv` and `results/summary.json`. Per-state levels and powers
are in `results/*_static.csv`, transfer curves in `results/*_dc.csv`, and transient traces in
`results/sti_tran.csv`, `results/thalf_tran.csv` and `results/bhalf_tran.csv`.

![Ternary half adder transient](results/thalf_transient.png)

**Sensitivity of the STI to its middle path** (`results/sti_sensitivity.csv`). Every variant produces
correct levels. The diode tube sets the static power at the middle level almost on its own:

| Diode tube | Middle-path tubes | Static power at the middle level | Worst delay | Switching energy |
|---|---|---|---|---|
| (19, 0), low threshold | 3 | 16.9 µW | 4.1 ps | 23 aJ |
| (13, 0) | 3 | 5.75 µW | 4.1 ps | 33 aJ |
| (19, 0), low threshold | 1 | 8.57 µW | 4.1 ps | 30 aJ |
| (10, 0), high threshold (used) | 3 | 0.43 µW | 4.3 ps | 38 aJ |

With low-threshold diodes, each diode sits well above threshold at the middle level (internal nodes at
0.81 V and 0.09 V), which explains the large current.

## Conclusions

1. **The middle level costs static power.** Every gate that drives a middle level does so through a
   conducting path from VDD to ground.
   - With the best diode choice found, an STI draws 0.43 µW at the middle level. Other reasonable
     choices draw 5.8 to 16.9 µW.
   - The binary gates draw 1 pW to 1 nW of leakage, three to five orders of magnitude less.
   - At 1 GHz, the ternary gates with a middle level spend 2.5 to 7 times their switching energy on
     static power. The binary gates spend under 1%.
   - The ballistic model overstates on-currents, so the absolute number is too high. The mechanism
     is structural, though: the project's reading of Risto 2020 (sections 2.2.2 to 2.2.4) records
     the same cost, a static current path for the middle level.
2. **Ternary does not win per bit here, even before static power.**
   - Switching energy alone: 496 aJ for the ternary half adder is 313 aJ per bit, against 183 aJ
     (13, 0) and 262 aJ (19, 0) for the binary half adder.
   - With static power at 1 GHz: 1,106 aJ per bit against 183 aJ.
   - Transistors: 53 per bit against 18.
   - Delay: 14.6 ps against 6.3 ps (13, 0) and 4.7 ps (19, 0).
   - The single-input gates are closer: an STI is 3.8 transistors per bit against 2.
3. **The design space was barely searched.** This study uses one reconstructed STI topology, one
   multiplexer half adder, four middle-path variants and no transistor sizing.
   - Risto 2020 (Ch. 7) explores more designs with the Stanford model and reports a hybrid balanced
     full adder that cuts the power-delay product by more than a third.
   - Even so, Risto concludes that "the CNTFET circuit ternary-valued multi-trit adders identified
     in this thesis do not outperform the binary equivalent for the purpose of arithmetic addition."
   - Etiemble 2019 (arXiv:1908.06841) reaches the same conclusion from transistor counts. With CNTFET
     circuits, the ternary-to-binary transistor ratio is generally larger than log 3 / log 2, and
     adders and multipliers "are always outperformed by the binary ones using the same technology."
   - This study agrees with both on the one adder it built.
4. **What this study does not show.** It does not show that ternary CNTFET logic is useless.
   Interconnect, where fewer wires per value can matter, and memory density are outside a gate-level
   study. A calibrated device model could move every number.
   - The honest statement is narrower: at the gate level, with matched devices and the most
     favourable per-bit normalization, these ternary circuits do not beat binary in area, delay or
     energy.
   - The radix-economy argument does not change that, because its cost metric is not a hardware
     metric.

## Reproducing

```sh
make venv     # once: a Python environment with matplotlib for the plots
make spice    # about three minutes
```

Without matplotlib the script still writes every CSV and the summary, and skips the PNGs. CI runs the
same command and fails if any gate produces a wrong logic level.

## References

- Halvor Nybø Risto, "A study of CNTFET implementations for ternary logic and data radix conversion",
  master's thesis, University of South-Eastern Norway, 2020, https://hdl.handle.net/11250/2730022.
- Daniel Etiemble, "Ternary circuits: why R=3 is not the Optimal Radix for Computation", 2019,
  https://arxiv.org/abs/1908.06841.
- J. Deng and H.-S. P. Wong, "A Compact SPICE Model for Carbon-Nanotube Field-Effect Transistors
  Including Nonidealities and Its Application", Parts I and II, IEEE T-ED 54(12), 2007 (the Stanford
  model; not used, see above).
- A. Rahman, J. Guo, S. Datta and M. Lundstrom, "Theory of ballistic nanotransistors", IEEE T-ED
  50(9), 2003 (the transport picture the model follows; not consulted for this study, nor were the
  sources of the capacitance figures, which are textbook order-of-magnitude values).
- S. Lin, Y.-B. Kim and F. Lombardi, "CNTFET-Based Design of Ternary Logic Gates and Arithmetic
  Circuits", IEEE T-Nano 10(2), 2011 (topology reference; full text not read).

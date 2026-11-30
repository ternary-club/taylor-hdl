TAYLOR ?= ../taylor
TERRYC ?= ../terryc/build/terryc
BUILD ?= build
JOBS ?= 2
PYTHON ?= $(if $(wildcard $(BUILD)/venv/bin/python),$(BUILD)/venv/bin/python,python3)

RTL_CORE := rtl/taylor_core.sv rtl/tryte_ram.sv
RTL_INCLUDES := rtl/taylor_trit.svh rtl/taylor_isa.svh
TERNARY_SRC := $(addprefix $(TAYLOR)/core/src/,big.c trit.c isa.c isa_table.c machine.c ter.c)
TERNARY_LIB := $(abspath $(BUILD)/libternary.a)
VERILATOR_FLAGS := -Wall -Wno-UNUSED -Wno-PROCASSINIT -Irtl

.PHONY: all gen check-gen lint sim conformance differential negative-control soc-sim synth spice venv clean

all: sim

gen:
	python3 tools/gen_isa.py $(TAYLOR)/spec/isa.json

check-gen:
	python3 tools/gen_isa.py $(TAYLOR)/spec/isa.json --check

lint: check-gen
	verilator --lint-only $(VERILATOR_FLAGS) $(RTL_CORE) sim/tb_top.sv --top-module tb_top
	verilator --lint-only $(VERILATOR_FLAGS) $(RTL_CORE) rtl/uart_tx.sv rtl/uart_rx.sv rtl/host_uart.sv rtl/taylor_soc.sv --top-module taylor_soc

$(BUILD)/ternary/%.o: $(TAYLOR)/core/src/%.c
	@mkdir -p $(dir $@)
	cc -std=c17 -O2 -I$(TAYLOR)/core/include -c $< -o $@

$(TERNARY_LIB): $(patsubst $(TAYLOR)/core/src/%.c,$(BUILD)/ternary/%.o,$(TERNARY_SRC))
	ar rcs $@ $^

sim: $(BUILD)/taylor-hdl

$(BUILD)/taylor-hdl: $(RTL_CORE) $(RTL_INCLUDES) sim/tb_top.sv sim/main.cpp $(TERNARY_LIB)
	verilator --cc --exe --build -j $(JOBS) -O3 $(VERILATOR_FLAGS) --top-module tb_top -Mdir $(BUILD)/obj_tb \
		-CFLAGS "-O2 -I$(abspath $(TAYLOR))/core/include" -LDFLAGS "$(TERNARY_LIB)" \
		-o $(abspath $@) $(RTL_CORE) sim/tb_top.sv sim/main.cpp

conformance: sim
	python3 tests/conformance.py

differential: sim
	python3 tests/differential.py 400 1

$(BUILD)/ter2mem: tools/ter2mem.c $(TERNARY_LIB)
	cc -std=c17 -O2 -I$(TAYLOR)/core/include $< $(TERNARY_LIB) -o $@

soc-sim: $(BUILD)/ter2mem
	python3 tests/soc.py

synth: $(BUILD)/ter2mem
	sh synth/build.sh $(PROGRAM)

spice:
	$(PYTHON) spice/study.py

venv:
	python3 -m venv $(BUILD)/venv
	$(BUILD)/venv/bin/pip install apycula matplotlib numpy

clean:
	rm -rf $(BUILD)

negative-control: $(TERNARY_LIB)
	rm -rf $(BUILD)/mutant && mkdir -p $(BUILD)/mutant && cp rtl/* $(BUILD)/mutant/
	python3 tools/mutate_xor.py $(BUILD)/mutant/taylor_isa.svh
	verilator --cc --exe --build -j $(JOBS) -O3 -Wall -Wno-UNUSED -I$(BUILD)/mutant --top-module tb_top -Mdir $(BUILD)/obj_mutant \
		-CFLAGS "-O2 -I$(abspath $(TAYLOR))/core/include" -LDFLAGS "$(TERNARY_LIB)" \
		-o $(abspath $(BUILD)/taylor-hdl-mutant) $(BUILD)/mutant/taylor_core.sv $(BUILD)/mutant/tryte_ram.sv sim/tb_top.sv sim/main.cpp
	! TAYLOR_HDL=$(abspath $(BUILD)/taylor-hdl-mutant) python3 tests/conformance.py

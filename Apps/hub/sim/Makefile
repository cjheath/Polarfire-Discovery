# Apps/hub/sim/Makefile builds the hub's HDL into a Verilator model and runs ../hub_tests.hpp on it with the C++ harness in
# hub_harness.cpp. It needs Verilator 5 and a C++ compiler on this computer, and no Docker.
#
#   make              build the model and run the tests
#   make selftest     build a model with a deliberate fault in the interrupt clear, and check that the tests fail on it

RTL       := ../../../Lib/rtl
HUB_REGS  ?= $(RTL)/hub_regs.sv
BUILD     ?= build/normal
VERILATOR ?= verilator

SOURCES := $(RTL)/apb_if.sv $(RTL)/dip_switch_if.sv $(RTL)/push_button_if.sv $(HUB_REGS) hub_sim_top.sv

.PHONY: all model run selftest clean

all: run

model: $(BUILD)/Vhub_sim_top

$(BUILD)/Vhub_sim_top: $(SOURCES) hub_harness.cpp ../hub_tests.hpp ../hub.hpp
	mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -Wno-TIMESCALEMOD -Wno-DECLFILENAME --top-module hub_sim_top -Mdir $(BUILD) \
	    -CFLAGS "-std=c++20 -O2" $(SOURCES) hub_harness.cpp

run: model
	$(BUILD)/Vhub_sim_top

selftest:
	mkdir -p build/mutated
	sed 's/status_d = status_d & ~apb.pwdata\[3:0\];/status_d = status_d | apb.pwdata[3:0];/' $(RTL)/hub_regs.sv >build/mutated/hub_regs.sv
	grep -q 'status_d | apb.pwdata' build/mutated/hub_regs.sv
	$(MAKE) HUB_REGS=build/mutated/hub_regs.sv BUILD=build/mutated model
	@if build/mutated/Vhub_sim_top >build/mutated/run.log 2>&1; then echo "selftest FAILED: the tests passed on a model with a broken interrupt clear"; exit 1; \
	    else echo "selftest passed: the tests fail on a broken interrupt clear ($$(grep -c '^FAIL' build/mutated/run.log) checks failed)"; fi

clean:
	rm -rf build

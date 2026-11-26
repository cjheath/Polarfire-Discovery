# AN5165.hdl/Makefile builds and tests the AN5165 demo's gateware: the SystemVerilog rewrite in
# this folder, and Microchip's original design, which you can fetch and rebuild with Libero.
# You can run "make" here to list the targets, after you set up the Python environment from
# the top folder with "make venv". README.md explains each target.

include ../tools/common.mk

# The simulation drivers are Python scripts in test/. FILTER is not needed here.
HDL_DRIVER   := $(PYTHON) test/run_simulation.py
CLONE_DRIVER := $(PYTHON) test/run_clone_tests.py

# Microchip's design files for the demo. "make fetch-microchip" downloads and checks them.
MICROCHIP    := microchip
AN5165_ZIP   := mpfs_an5165_v2024p1_df
AN5165_URL   := https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/SOCDesignFiles/$(AN5165_ZIP).zip
AN5165_SHA   := 796f5a7c0f97ccb31e081ad0e0fc7aa7f52102cee328c4d2c00c3000a71d2dc1
AN5165_DF    := $(MICROCHIP)/$(AN5165_ZIP)

# STOCK_BUILD is the short-path copy where Libero builds Microchip's design (Libero fails on
# long paths), and the programming job it makes is the default job for "make program".
STOCK_BUILD  ?= build/stock
DEFAULT_JOB  := $(STOCK_BUILD)/TCL_Scripts/Libero_Project/designer/top/export/top.job

# REWRITE_BUILD is where Libero builds this folder's SystemVerilog, in Microchip's flow.
REWRITE_BUILD ?= build/rewrite
REWRITE_JOB   := $(REWRITE_BUILD)/TCL_Scripts/Libero_Project/designer/top/export/top.job
REWRITE_SV    := Debounce.sv FILTER_CONTROL_FSM.sv UART_BYTE_RECEIVER.sv UART_BYTE_SENDER.sv UART_IF.sv PFSOC_DSP_FLOW_TOP.sv

include ../Libero/libero.mk
PROGRAM_GATE := stock-check-build

.PHONY: help local-help check test-hdl test-all hdl-sim hdl-original hdl-clone hdl-lockstep hdl-fullspeed \
        hdl-lint hdl-selftest clone-system clone-demo clone-lint \
        fetch-microchip stock-build stock-check-build stock-job stock-clean \
        rewrite-build rewrite-check-build rewrite-job rewrite-clean clean

help: local-help libero-help

local-help:
	@echo "Gateware simulation (needs Verilator 5; none needs the board)"
	@echo "  make check          strict lint of the design and of dsp_demo_top (a few seconds)"
	@echo "  make test-hdl       the gateware, through pytest (~5 min)"
	@echo "  make hdl-sim        the design against the Python emulation"
	@echo "  make hdl-original   Microchip's original RTL on the same models (needs make fetch-microchip)"
	@echo "  make hdl-clone      the design on the synthesizable cores of ../CoreIP"
	@echo "  make hdl-lockstep   rewritten sequencer and debouncer vs the originals (needs fetch-microchip)"
	@echo "  make hdl-fullspeed  one run at the board's real baud rate (~90 s)"
	@echo "  make hdl-lint       strict Verilator lint of the design files"
	@echo "  make hdl-selftest   check that the HDL tests fail when they should"
	@echo "  make clone-system   the design on the CoreIP cores, several runs"
	@echo "  make clone-demo     dsp_demo_top, the whole design on two serial pins"
	@echo "  make clone-lint     strict lint of dsp_demo_top"
	@echo "  make clean          remove simulation builds"
	@echo ""
	@echo "Microchip's own design (for comparison; Libero builds it, the files stay out of git)"
	@echo "  make fetch-microchip     download the AN5165 design files into $(MICROCHIP)/ (no GUI installer)"
	@echo "  make stock-build         rebuild it with Libero in $(STOCK_BUILD) (about 12 minutes)"
	@echo "  make stock-check-build   check the last build's log for success, timing and simulation"
	@echo "  make stock-job           show the built programming job's size and checksum"
	@echo "  make stock-clean         remove $(STOCK_BUILD) and the FlashPro files"
	@echo ""
	@echo "The rewrite (this folder's SystemVerilog, built with Libero in $(REWRITE_BUILD))"
	@echo "  make rewrite-build       build it in Microchip's flow, with its vendor cores and pins (about 12 minutes)"
	@echo "  make rewrite-check-build check the last build's log for success and timing"
	@echo "  make rewrite-job         show the built programming job's size and checksum"
	@echo "  make rewrite-clean       remove $(REWRITE_BUILD)"
	@echo "  Program it with: make program JOB=$(REWRITE_JOB) CONFIRM=yes"
	@echo ""

check: hdl-lint clone-lint

test-hdl:
	$(PYTHON) -m pytest test/test_hdl.py -q

test-all: test-hdl

# ---------------------------------------------------------------------------
# Gateware simulation. test/run_simulation.py drives these targets, and you can run it
# with --help to list every option.
# ---------------------------------------------------------------------------

hdl-sim:
	$(HDL_DRIVER)

hdl-original:
	$(HDL_DRIVER) --original

hdl-clone:
	$(HDL_DRIVER) --clone-cores

hdl-lockstep:
	$(HDL_DRIVER) --lockstep --cycles 3000000

hdl-fullspeed:
	$(HDL_DRIVER) --serial-speed full --runs 1

HDL_DESIGN_FILES := Debounce.sv FILTER_CONTROL_FSM.sv UART_IF.sv \
                    UART_BYTE_RECEIVER.sv UART_BYTE_SENDER.sv \
                    PFSOC_DSP_FLOW_TOP.sv

hdl-lint:
	verilator --lint-only -Wall --top-module PFSOC_DSP_FLOW_TOP \
	    $(HDL_DESIGN_FILES) $(wildcard $(ROOT)/CoreIP/model/*.sv) $(wildcard model/*.sv)

# Each of these two commands runs a test that is meant to fail, and succeeds only if the test
# fails with the message that shows the check caught the fault, so a build error does not count.
hdl-selftest:
	@out=$$($(HDL_DRIVER) --runs 1 --corrupt-golden 2>&1); \
	    echo "$$out" | grep -q "differ from the expected results" \
	    || { echo "FAIL: a corrupted expected result was not detected"; exit 1; }
	@out=$$($(HDL_DRIVER) --lockstep --cycles 200000 --mutate-sequencer 2>&1); \
	    echo "$$out" | grep -q "differs from the original" \
	    || { echo "FAIL: a changed sequencer was not detected"; exit 1; }
	@echo "hdl-selftest: both tests failed as they should"

clone-system:
	$(CLONE_DRIVER) system

clone-demo:
	$(CLONE_DRIVER) demo

clone-lint:
	$(CLONE_DRIVER) lint

clean:
	rm -rf test/build

# ---------------------------------------------------------------------------
# Microchip's design: fetch it, rebuild it, check it. Everything here needs Libero, and
# none of it uses a programming cycle until you run "make program".
# ---------------------------------------------------------------------------

# The zip is 255 MB, mostly a Windows GUI installer that "unzip -x" leaves out.
fetch-microchip: $(AN5165_DF)/TCL_Scripts/script.tcl

$(AN5165_DF)/TCL_Scripts/script.tcl:
	mkdir -p $(MICROCHIP)
	curl -fL --progress-bar -o $(MICROCHIP)/$(AN5165_ZIP).zip $(AN5165_URL)
	echo "$(AN5165_SHA)  $(MICROCHIP)/$(AN5165_ZIP).zip" | $(SHA256) -c - \
	    || { rm -f $(MICROCHIP)/$(AN5165_ZIP).zip; echo "The download does not match the recorded checksum"; exit 1; }
	unzip -q -d $(MICROCHIP) $(MICROCHIP)/$(AN5165_ZIP).zip -x '$(AN5165_ZIP)/GUI_Installer/*'
	rm $(MICROCHIP)/$(AN5165_ZIP).zip

# Libero 2025.2 rejects PFSOC_INIT_MONITOR 1.0.307, which common.tcl pins; 1.0.309 is the same
# core with a newer date. The sed below makes that one change in the build copy, and the
# fetched files stay as Microchip wrote them.
stock-build: libero-check fetch-microchip
	@test "$(JOB)" = "$(DEFAULT_JOB)" || { echo "stock-build always makes $(DEFAULT_JOB): JOB selects a job for verify and program only"; exit 1; }
	@test ! -e $(STOCK_BUILD) || { echo "$(STOCK_BUILD) holds an earlier build, and stock-build replaces it. To discard it: make stock-clean"; exit 1; }
	mkdir -p $(STOCK_BUILD)
	cp -R $(AN5165_DF)/TCL_Scripts $(STOCK_BUILD)/
	sed 's/PFSOC_INIT_MONITORver {1.0.307}/PFSOC_INIT_MONITORver {1.0.309}/' $(AN5165_DF)/TCL_Scripts/common.tcl >$(STOCK_BUILD)/TCL_Scripts/common.tcl
	grep -q 'PFSOC_INIT_MONITORver {1.0.309}' $(STOCK_BUILD)/TCL_Scripts/common.tcl \
	    || { echo "common.tcl no longer pins PFSOC_INIT_MONITOR 1.0.307: update this rule"; exit 1; }
	@echo "Building: about 12 minutes. Follow it with: tail -f $(STOCK_BUILD)/TCL_Scripts/build.out"
	-cd $(STOCK_BUILD)/TCL_Scripts && $(LIBERO) script:script.tcl logfile:build.log >build.out 2>&1
	@$(MAKE) --no-print-directory stock-check-build

stock-check-build:
	@grep -q 'Full design flow passed execution' $(STOCK_BUILD)/TCL_Scripts/build.out || { echo "FAILED: the flow did not finish; read $(STOCK_BUILD)/TCL_Scripts/build.out"; exit 1; }
	@grep -q 'Timing constraints have been met' $(STOCK_BUILD)/TCL_Scripts/build.out || { echo "FAILED: timing is not met"; exit 1; }
	@grep -q 'Test Completed succesfully' $(STOCK_BUILD)/TCL_Scripts/Libero_Project/simulation/testbench_presynth_simulation.log || { echo "FAILED: the testbench did not pass (Libero reports success regardless)"; exit 1; }
	@echo "Build OK: flow finished, timing met, testbench passed."

stock-job:
	@ls -l $(JOB) && $(SHA256) $(JOB)

stock-clean:
	rm -rf $(STOCK_BUILD) fp_job fp.tcl fp.log

# The rewrite builds in a copy of Microchip's flow. It keeps their project settings, vendor cores,
# pin constraints, synthesis, place and route, and job export, and replaces three things: the
# design creation (libero/1_create_design.tcl), the board-level top (libero/top.tcl) and the
# simulation stage (libero/3_sim_flow.tcl), plus the SystemVerilog files. The sed makes the same
# change to common.tcl as stock-build.
rewrite-build: libero-check fetch-microchip
	@test ! -e $(REWRITE_BUILD) || { echo "$(REWRITE_BUILD) holds an earlier build, and rewrite-build replaces it. To discard it: make rewrite-clean"; exit 1; }
	mkdir -p $(REWRITE_BUILD)
	cp -R $(AN5165_DF)/TCL_Scripts $(REWRITE_BUILD)/
	sed 's/PFSOC_INIT_MONITORver {1.0.307}/PFSOC_INIT_MONITORver {1.0.309}/' $(AN5165_DF)/TCL_Scripts/common.tcl >$(REWRITE_BUILD)/TCL_Scripts/common.tcl
	grep -q 'PFSOC_INIT_MONITORver {1.0.309}' $(REWRITE_BUILD)/TCL_Scripts/common.tcl \
	    || { echo "common.tcl no longer pins PFSOC_INIT_MONITOR 1.0.307: update this rule"; exit 1; }
	cp libero/1_create_design.tcl libero/3_sim_flow.tcl $(REWRITE_BUILD)/TCL_Scripts/src/
	cp libero/top.tcl $(REWRITE_BUILD)/TCL_Scripts/src/src_components/top.tcl
	cp $(REWRITE_SV) $(REWRITE_BUILD)/TCL_Scripts/src/src_hdl/
	@echo "Building: about 12 minutes. Follow it with: tail -f $(REWRITE_BUILD)/TCL_Scripts/build.out"
	-cd $(REWRITE_BUILD)/TCL_Scripts && $(LIBERO) script:script.tcl logfile:build.log >build.out 2>&1
	@$(MAKE) --no-print-directory rewrite-check-build

rewrite-check-build:
	@grep -q 'Full design flow passed execution' $(REWRITE_BUILD)/TCL_Scripts/build.out || { echo "FAILED: the flow did not finish; read $(REWRITE_BUILD)/TCL_Scripts/build.out"; exit 1; }
	@grep -q 'Timing constraints have been met' $(REWRITE_BUILD)/TCL_Scripts/build.out || { echo "FAILED: timing is not met"; exit 1; }
	@echo "Build OK: flow finished and timing met. This is not a hardware test: program it and run the host tools."

rewrite-job:
	@ls -l $(REWRITE_JOB) && $(SHA256) $(REWRITE_JOB)

rewrite-clean:
	rm -rf $(REWRITE_BUILD)

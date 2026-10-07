# AN5165/Makefile builds and tests the AN5165 demo, whose Python driver is in driver/ and
# whose gateware rewrite is in HDL/. You can run "make" here to list the targets, after you
# set up the Python environment from the top folder with "make venv".

include ../tools/common.mk

# FTDI_URL names the board's USB-to-UART bridge, which libusb and pyftdi reach because
# macOS has no serial driver for it. The ID 0x1514:0x2008 is the Microsemi "Embedded
# FlashPro5" on the Discovery Kit, and the final /4 selects its fourth interface, which
# carries the design's UART (interface 3 is a separate factory test console). On Linux you
# can use /dev/ttyACM0 or /dev/ttyUSB0 instead, like this:  make hw-run FTDI_URL=/dev/ttyACM0
FTDI_URL ?= ftdi://0x1514:0x2008/4

# FILTER names the filter that the command-line run designs: lowpass, highpass, bandpass or bandstop.
FILTER ?= lowpass

# STRIDE selects which of the 303 stored FFT vectors hw-replay sends: every STRIDE-th one.
STRIDE ?= 1

HDL_DRIVER   := $(PYTHON) HDL/test/run_simulation.py
CLONE_DRIVER := $(PYTHON) HDL/test/run_clone_tests.py

.PHONY: help check test test-hdl test-all mock hw-run hw-replay gui \
        hdl-sim hdl-original hdl-clone hdl-lockstep hdl-fullspeed hdl-lint hdl-selftest \
        clone-system clone-demo clone-lint clean

help:
	@echo "Tests (none needs the board)"
	@echo "  make check          Python tests and lint of the gateware (~10 s)"
	@echo "  make test           Python tests: emulation, protocol, FFT model, GUI worker"
	@echo "  make test-hdl       the gateware, through pytest (needs Verilator, ~5 min)"
	@echo "  make test-all       both"
	@echo "  make mock           command-line run against the built-in fake board"
	@echo ""
	@echo "Gateware simulation, one piece at a time (needs Verilator)"
	@echo "  make hdl-sim        the design against the Python emulation"
	@echo "  make hdl-original   Microchip's original RTL on the same models (needs the AN5165 files)"
	@echo "  make hdl-clone      the design on the synthesizable cores of CoreIP/"
	@echo "  make hdl-lockstep   rewritten sequencer and debouncer vs the originals"
	@echo "  make hdl-fullspeed  one run at the board's real baud rate (~90 s)"
	@echo "  make hdl-lint       strict Verilator lint of the design files"
	@echo "  make hdl-selftest   check that the HDL tests fail when they should"
	@echo "  make clone-system   the design on the CoreIP cores, several runs"
	@echo "  make clone-demo     dsp_demo_top, the whole design on two serial pins"
	@echo "  make clone-lint     strict lint of dsp_demo_top"
	@echo ""
	@echo "The real board (reset it first: user switch on pin T19, or power-cycle)"
	@echo "  make hw-run         one run on the board, checked against the emulation"
	@echo "  make hw-replay      replay the stored FFT test vectors on the board"
	@echo "  make gui            open the GUI; type $(FTDI_URL) in its port box"
	@echo ""
	@echo "  make clean          remove simulation builds, test output and Python caches"

check: test hdl-lint clone-lint

# Setting QT_QPA_PLATFORM=offscreen lets the GUI tests run without a display.
test:
	QT_QPA_PLATFORM=offscreen $(PYTHON) -m pytest driver/tests -q -m "not hdl"

test-hdl:
	$(PYTHON) -m pytest HDL/test/test_hdl.py -q

test-all: test test-hdl

mock:
	cd driver && $(PYTHON) cli.py --mock --filter $(FILTER)

hw-run:
	cd driver && $(PYTHON) cli.py --port $(FTDI_URL) --filter $(FILTER)

# This target sends the stored FFT test vectors through the board and compares each with the model.
hw-replay:
	cd driver && $(PYTHON) probes/replay_corefft_golden.py $(FTDI_URL) $(STRIDE)

gui:
	cd driver && $(PYTHON) gui.py

# ---------------------------------------------------------------------------
# Gateware simulation. HDL/test/run_simulation.py drives these targets, and you can run it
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

HDL_DESIGN_FILES := HDL/Debounce.sv HDL/FILTER_CONTROL_FSM.sv HDL/UART_IF.sv \
                    HDL/UART_BYTE_RECEIVER.sv HDL/UART_BYTE_SENDER.sv \
                    HDL/PFSOC_DSP_FLOW_TOP.sv

hdl-lint:
	verilator --lint-only -Wall --top-module PFSOC_DSP_FLOW_TOP \
	    $(HDL_DESIGN_FILES) $(wildcard $(ROOT)/CoreIP/model/*.sv) $(wildcard HDL/model/*.sv)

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
	rm -rf HDL/test/build

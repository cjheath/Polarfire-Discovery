# Makefile: every way to build, test, run and clean this project.
#
#   make              list the targets (same as "make help")
#   make check        the fast checks: Python tests and lint (about 10 seconds)
#   make test-all     every test there is, except the ones that need the board
#
# ---------------------------------------------------------------------------
# Python environment (for anyone new to Python)
# ---------------------------------------------------------------------------
# The project's Python packages live in a "virtual environment", a private
# folder called .venv, so they do not touch the rest of your machine. "make
# venv" below sets it up once. To do the same by hand:
#
#     python3 -m venv .venv
#     source .venv/bin/activate
#     python3 -m pip install -r requirements.txt
#
# In every new terminal, "activate" it again before running anything by hand
# (your prompt then starts with "(.venv)"):
#
#     source .venv/bin/activate
#
# This Makefile uses .venv/bin/python when the folder exists, so the targets
# work whether or not you have activated the environment.
#
# The HDL and CoreDSP targets also need Verilator 5 (https://verilator.org) on
# your PATH.
#
# Build products
# ---------------------------------------------------------------------------
# Nothing is built in the source folders. The simulations build into
# HDL/test/build/ and CoreDSP/test/build/, and Python writes __pycache__ and
# .pytest_cache. Git ignores all of those, and "make clean" removes them.
# ---------------------------------------------------------------------------

PYTHON ?= $(if $(wildcard .venv/bin/python),.venv/bin/python,python3)

# The board's USB-to-UART bridge, reached through libusb and pyftdi because
# macOS has no serial driver for it. 0x1514:0x2008 is the Microsemi
# "Embedded FlashPro5" on the Discovery Kit; the final /4 selects its fourth
# interface, which carries the design's UART (interface 3 is a separate
# factory test console). On Linux you can use /dev/ttyACM0 or /dev/ttyUSB0
# instead. Override it like this:  make hw-run FTDI_URL=/dev/ttyACM0
FTDI_URL ?= ftdi://0x1514:0x2008/4

# Which filter the command-line run designs (lowpass, highpass, bandpass,
# bandstop).
FILTER ?= lowpass

# How many of the 303 stored FFT vectors hw-replay sends: every STRIDE-th one.
STRIDE ?= 1

HDL_DRIVER  := $(PYTHON) HDL/test/run_simulation.py
CORE_DRIVER := $(PYTHON) CoreDSP/test/run_core_tests.py

.DEFAULT_GOAL := help
.PHONY: help venv \
        check test test-hdl test-cores test-all \
        mock \
        hdl-sim hdl-original hdl-clone hdl-lockstep hdl-fullspeed hdl-lint hdl-selftest \
        core-fft core-fir core-uart core-system core-demo core-lint core-all \
        core-rom core-rom-check core-selftest \
        hw-run hw-replay gui \
        clean distclean

help:
	@echo "Set up"
	@echo "  make venv           create .venv and install the Python packages (once)"
	@echo ""
	@echo "Tests, in order of cost (none needs the board)"
	@echo "  make check          Python tests, ROM check and lint of all the HDL (~10 s)"
	@echo "  make test           Python tests: emulation, protocol, FFT model, GUI worker"
	@echo "  make test-hdl       SystemVerilog design, through pytest (needs Verilator, ~4 min)"
	@echo "  make test-cores     synthesizable cores, through pytest (needs Verilator, ~5 min)"
	@echo "  make test-all       all of the above"
	@echo "  make mock           command-line run against the built-in fake board"
	@echo ""
	@echo "HDL/ simulation, one piece at a time (needs Verilator)"
	@echo "  make hdl-sim        the design against the Python emulation"
	@echo "  make hdl-original   Microchip's original RTL on the same models"
	@echo "  make hdl-clone      the design on the synthesizable cores of CoreDSP/"
	@echo "  make hdl-lockstep   rewritten sequencer and debouncer vs the originals"
	@echo "  make hdl-fullspeed  one run at the board's real baud rate (~90 s)"
	@echo "  make hdl-lint       strict Verilator lint of the design files"
	@echo "  make hdl-selftest   check that the HDL tests fail when they should"
	@echo ""
	@echo "CoreDSP/ synthesizable cores, one piece at a time (needs Verilator)"
	@echo "  make core-fft       core_fft against the Python FFT model (461 vectors)"
	@echo "  make core-fir       core_fir against the behavioural FIR model"
	@echo "  make core-uart      core_uart against the behavioural UART model"
	@echo "  make core-system    the HDL/ design built on these cores"
	@echo "  make core-demo      dsp_demo_top, the whole design on two serial pins"
	@echo "  make core-lint      strict lint of the cores"
	@echo "  make core-all       all six of the above"
	@echo "  make core-rom       regenerate the FFT twiddle ROM from the Python model"
	@echo "  make core-rom-check fail if the twiddle ROM is out of date"
	@echo "  make core-selftest  check that the core tests fail when they should"
	@echo ""
	@echo "With the board connected (FTDI_URL=$(FTDI_URL))"
	@echo "  make hw-run         one run on the board, checked against the emulation"
	@echo "  make hw-replay      replay the stored FFT test vectors on the board"
	@echo "  make gui            open the GUI; type $(FTDI_URL) in its port box"
	@echo ""
	@echo "Cleaning"
	@echo "  make clean          remove simulation builds, test output and Python caches"
	@echo "  make distclean      clean, and also remove the .venv environment"
	@echo ""
	@echo "Reset the board first (user switch on pin T19, or power-cycle): it only"
	@echo "answers the first connect after a reset. See CoreDSP.md section 3."

# ---------------------------------------------------------------------------
# Set up
# ---------------------------------------------------------------------------

venv:
	python3 -m venv .venv
	.venv/bin/python -m pip install -r requirements.txt

# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

# The fast ones. QT_QPA_PLATFORM=offscreen lets the GUI tests run without a
# display.
test:
	QT_QPA_PLATFORM=offscreen $(PYTHON) -m pytest tests -q -m "not hdl"

check: test core-rom-check hdl-lint core-lint

test-hdl:
	$(PYTHON) -m pytest tests/test_hdl.py -q

test-cores:
	$(PYTHON) -m pytest tests/test_cores.py -q

test-all: test test-hdl test-cores

mock:
	$(PYTHON) cli.py --mock --filter $(FILTER)

# ---------------------------------------------------------------------------
# HDL/ simulation. The driver is HDL/test/run_simulation.py; run it with --help
# for every option.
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
	    $(HDL_DESIGN_FILES) $(wildcard HDL/model/*.sv)

# Each of these runs a test that is meant to fail, and succeeds only if it
# fails with the message that shows the check caught the fault (a build error
# would not count).
hdl-selftest:
	@out=$$($(HDL_DRIVER) --runs 1 --corrupt-golden 2>&1); \
	    echo "$$out" | grep -q "differ from the expected results" \
	    || { echo "FAIL: a corrupted expected result was not detected"; exit 1; }
	@out=$$($(HDL_DRIVER) --lockstep --cycles 200000 --mutate-sequencer 2>&1); \
	    echo "$$out" | grep -q "differs from the original" \
	    || { echo "FAIL: a changed sequencer was not detected"; exit 1; }
	@echo "hdl-selftest: both tests failed as they should"

# ---------------------------------------------------------------------------
# CoreDSP/ synthesizable cores. The driver is CoreDSP/test/run_core_tests.py.
# ---------------------------------------------------------------------------

core-fft:
	$(CORE_DRIVER) fft

core-fir:
	$(CORE_DRIVER) fir

core-uart:
	$(CORE_DRIVER) uart

core-system:
	$(CORE_DRIVER) system

core-demo:
	$(CORE_DRIVER) demo

core-lint:
	$(CORE_DRIVER) lint

core-all:
	$(CORE_DRIVER) all

# The FFT twiddle ROM is generated from an5165/corefft.py.
core-rom:
	$(PYTHON) CoreDSP/tools/generate_twiddle_rom.py

core-rom-check:
	$(PYTHON) CoreDSP/tools/generate_twiddle_rom.py --check

core-selftest:
	@for fault in fft fir uart; do \
	    out=$$($(CORE_DRIVER) $$fault --mutate $$fault --cycles 200000 2>&1); \
	    echo "$$out" | grep -qE "FAIL:|DIFFERENCE" \
	        || { echo "FAIL: a broken $$fault core was not detected"; exit 1; }; \
	done
	@echo "core-selftest: all three tests failed as they should"

# ---------------------------------------------------------------------------
# The real board. Run "make hw-run" after resetting the board.
# ---------------------------------------------------------------------------

hw-run:
	$(PYTHON) cli.py --port $(FTDI_URL) --filter $(FILTER)

# Sends the stored FFT test vectors through the board and compares each with
# the model.
hw-replay:
	$(PYTHON) probes/replay_corefft_golden.py $(FTDI_URL) $(STRIDE)

gui:
	$(PYTHON) gui.py

# ---------------------------------------------------------------------------
# Cleaning
# ---------------------------------------------------------------------------

clean:
	rm -rf HDL/test/build CoreDSP/test/build obj_dir
	rm -rf .pytest_cache .mypy_cache .ruff_cache .coverage htmlcov
	find . -name __pycache__ -not -path "./.venv/*" -prune -exec rm -rf {} +

distclean: clean
	rm -rf .venv

# Makefile: every way to test and run this project.
#
#   make            list the targets (same as "make help")
#   make test       the quick Python tests
#   make test-hdl   the SystemVerilog design, simulated (about 4 minutes)
#
# ---------------------------------------------------------------------------
# Python environment (for anyone new to Python)
# ---------------------------------------------------------------------------
# The project's Python packages live in a "virtual environment", a private
# folder called .venv, so they do not touch the rest of your machine. Set it
# up once:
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
# below work whether or not you have activated the environment.
#
# The HDL targets also need Verilator 5 (https://verilator.org) on your PATH.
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

.DEFAULT_GOAL := help
.PHONY: help test test-hdl test-all mock gui hw-run hw-replay \
        hdl-sim hdl-original hdl-lockstep hdl-fullspeed hdl-lint clean

help:
	@echo "Tests (no hardware needed)"
	@echo "  make test           Python tests (emulation, protocol, FFT model, GUI worker)"
	@echo "  make test-hdl       SystemVerilog tests through pytest (needs Verilator, ~4 min)"
	@echo "  make test-all       both of the above"
	@echo "  make mock           command-line run against the built-in fake board"
	@echo ""
	@echo "HDL simulation, one piece at a time (needs Verilator)"
	@echo "  make hdl-sim        the SystemVerilog design against the Python emulation"
	@echo "  make hdl-original   Microchip's original RTL on the same models"
	@echo "  make hdl-lockstep   rewritten sequencer and debouncer vs the originals"
	@echo "  make hdl-fullspeed  one run at the board's real baud rate (~90 s)"
	@echo "  make hdl-lint       strict Verilator lint of the design files"
	@echo ""
	@echo "With the board connected (FTDI_URL=$(FTDI_URL))"
	@echo "  make hw-run         one run on the board, checked against the emulation"
	@echo "  make hw-replay      replay the stored FFT test vectors on the board"
	@echo "  make gui            open the GUI; type $(FTDI_URL) in its port box"
	@echo ""
	@echo "  make clean          remove simulation build folders and Python caches"
	@echo ""
	@echo "Reset the board first (user switch on pin T19, or power-cycle): it only"
	@echo "answers the first connect after a reset. See CoreDSP.md section 3."

# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

# QT_QPA_PLATFORM=offscreen lets the GUI tests run without a display.
test:
	QT_QPA_PLATFORM=offscreen $(PYTHON) -m pytest tests -q -m "not hdl"

test-hdl:
	$(PYTHON) -m pytest tests/test_hdl.py -q

test-all: test test-hdl

mock:
	$(PYTHON) cli.py --mock --filter $(FILTER)

# ---------------------------------------------------------------------------
# HDL simulation. The driver is HDL/test/run_simulation.py; run it with --help
# for every option. Builds go in HDL/test/build/.
# ---------------------------------------------------------------------------

hdl-sim:
	$(PYTHON) HDL/test/run_simulation.py

hdl-original:
	$(PYTHON) HDL/test/run_simulation.py --original

hdl-lockstep:
	$(PYTHON) HDL/test/run_simulation.py --lockstep --cycles 3000000

hdl-fullspeed:
	$(PYTHON) HDL/test/run_simulation.py --serial-speed full --runs 1

HDL_DESIGN_FILES := HDL/Debounce.v HDL/FILTER_CONTROL_FSM.v HDL/UART_IF.v \
                    HDL/UART_BYTE_RECEIVER.v HDL/UART_BYTE_SENDER.v \
                    HDL/PFSOC_DSP_FLOW_TOP.v

hdl-lint:
	verilator --lint-only -Wall --top-module PFSOC_DSP_FLOW_TOP \
	    $(HDL_DESIGN_FILES) $(wildcard HDL/model/*.v)

# ---------------------------------------------------------------------------
# The real board. Run "make hw-run" after resetting the board.
# ---------------------------------------------------------------------------

hw-run:
	$(PYTHON) cli.py --port $(FTDI_URL) --filter $(FILTER)

# Sends the 303 stored FFT test vectors through the board and compares each
# with the model. Add STRIDE=2 to send every second one.
STRIDE ?= 1
hw-replay:
	$(PYTHON) probes/replay_corefft_golden.py $(FTDI_URL) $(STRIDE)

gui:
	$(PYTHON) gui.py

# ---------------------------------------------------------------------------

clean:
	rm -rf HDL/test/build .pytest_cache
	find . -name __pycache__ -not -path "./.venv/*" -prune -exec rm -rf {} +

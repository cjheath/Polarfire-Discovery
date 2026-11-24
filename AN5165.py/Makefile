# AN5165.py/Makefile tests and runs the AN5165 demo's Python host app, which is in driver/. The
# gateware that it talks to is in ../AN5165.hdl. You can run "make" here to list the targets,
# after you set up the Python environment from the top folder with "make venv".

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

.PHONY: help check test test-all mock hw-run hw-replay gui clean

help:
	@echo "Tests (none needs the board)"
	@echo "  make check          the Python tests (~10 s)"
	@echo "  make test           Python tests: emulation, protocol, FFT model, GUI worker"
	@echo "  make test-all       the same (the gateware tests are in ../AN5165.hdl)"
	@echo "  make mock           command-line run against the built-in fake board"
	@echo ""
	@echo "The real board (reset it first: user switch on pin T19, or power-cycle)"
	@echo "  make hw-run         one run on the board, checked against the emulation"
	@echo "  make hw-replay      replay the stored FFT test vectors on the board"
	@echo "  make gui            open the GUI; type $(FTDI_URL) in its port box"
	@echo ""
	@echo "  make clean          remove Python caches"

check: test

# Setting QT_QPA_PLATFORM=offscreen lets the GUI tests run without a display.
test:
	QT_QPA_PLATFORM=offscreen $(PYTHON) -m pytest driver/tests -q -m "not hdl"

test-all: test

mock:
	cd driver && $(PYTHON) cli.py --mock --filter $(FILTER)

hw-run:
	cd driver && $(PYTHON) cli.py --port $(FTDI_URL) --filter $(FILTER)

# This target sends the stored FFT test vectors through the board and compares each with the model.
hw-replay:
	cd driver && $(PYTHON) probes/replay_corefft_golden.py $(FTDI_URL) $(STRIDE)

gui:
	cd driver && $(PYTHON) gui.py

# The top-level "make clean" removes the Python caches of the whole repository.
clean:
	@true

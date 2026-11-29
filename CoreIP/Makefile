# This Makefile builds and tests the synthesizable clones of Microchip's CoreUART,
# CoreFIR and CoreFFT. test/run_core_tests.py is the driver. You can run "make" here
# to list the targets.

include ../tools/common.mk

CORE_DRIVER := $(PYTHON) test/run_core_tests.py

.PHONY: help check test test-all fft fir uart stream lint all rom rom-check selftest clean

help:
	@echo "  make check      model tests, ROM check and lint (~10 s)"
	@echo "  make test       Python tests of the FFT model"
	@echo "  make test-all   every test, through pytest (needs Verilator, ~5 min)"
	@echo "  make fft        core_fft against the Python FFT model (461 vectors)"
	@echo "  make fir        core_fir against the behavioural FIR model"
	@echo "  make uart       core_uart against the behavioural UART model"
	@echo "  make stream     core_fft_stream against the captures of Microchip's streaming CoreFFT (~30 s)"
	@echo "  make lint       strict lint of the cores and their Libero-name wrappers"
	@echo "  make all        fft, fir, uart, stream and lint"
	@echo "  make rom        regenerate the FFT twiddle ROM from the Python model"
	@echo "  make rom-check  fail if the twiddle ROM is out of date"
	@echo "  make selftest   check that the core tests fail when they should"
	@echo "  make clean      remove simulation builds and Python caches"

check: test rom-check lint

test:
	$(PYTHON) -m pytest test/test_corefft.py test/test_corefft_stream.py -q

test-all:
	$(PYTHON) -m pytest test -q

fft:
	$(CORE_DRIVER) fft

fir:
	$(CORE_DRIVER) fir

uart:
	$(CORE_DRIVER) uart

stream:
	$(CORE_DRIVER) stream

lint:
	$(CORE_DRIVER) lint

all:
	$(CORE_DRIVER) all

# tools/generate_twiddle_rom.py generates the FFT twiddle ROM from model/corefft.py.
rom:
	$(PYTHON) tools/generate_twiddle_rom.py
	$(PYTHON) tools/generate_stream_twiddle_rom.py

rom-check:
	$(PYTHON) tools/generate_twiddle_rom.py --check
	$(PYTHON) tools/generate_stream_twiddle_rom.py --check

selftest:
	@for fault in fft fir uart stream; do \
	    out=$$($(CORE_DRIVER) $$fault --mutate $$fault --cycles 200000 2>&1); \
	    echo "$$out" | grep -qE "FAIL:|DIFFERENCE" \
	        || { echo "FAIL: a broken $$fault core was not detected"; exit 1; }; \
	done
	@echo "selftest: all four tests failed as they should"

clean:
	rm -rf test/build

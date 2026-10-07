# This Makefile builds and tests the PolarFire SoC Discovery Kit's pins, constraints and
# demo design through test/run_board_tests.py. Run "make" here to list the targets.

include ../tools/common.mk

BOARD_DRIVER := $(PYTHON) test/run_board_tests.py

.PHONY: help check test-all demo owned lint pdc pdc-write all clean

help:
	@echo "  make check      lint, constraints check and the ownership check (a few seconds)"
	@echo "  make test-all   every test, through pytest (needs Verilator)"
	@echo "  make demo       discovery_demo_top on its pads"
	@echo "  make owned      header adapters refuse pins the MSS owns on this board"
	@echo "  make lint       strict lint of discovery_demo_top"
	@echo "  make pdc        fail if constraints/*.pdc is out of date"
	@echo "  make pdc-write  regenerate the constraints from pins.csv"
	@echo "  make all        demo, owned, lint and pdc"
	@echo "  make clean      remove simulation builds and Python caches"

check: lint pdc owned

test-all:
	$(PYTHON) -m pytest test -q

demo:
	$(BOARD_DRIVER) demo

owned:
	$(BOARD_DRIVER) owned

lint:
	$(BOARD_DRIVER) lint

pdc:
	$(BOARD_DRIVER) pdc

pdc-write:
	$(PYTHON) tools/make_pdc.py

all:
	$(BOARD_DRIVER) all

clean:
	rm -rf test/build

# Lib/Makefile: portable SystemVerilog interfaces and drivers, and their tests. The driver
# is test/run_lib_tests.py. Run "make" here to list the targets.

include ../tools/common.mk

LIB_DRIVER := $(PYTHON) test/run_lib_tests.py

.PHONY: help check test-all sim eeprom apb headers hub block lint all selftest clean

help:
	@echo "  make check      strict lint of every module (a few seconds)"
	@echo "  make test-all   every test, through pytest (needs Verilator, ~7 min)"
	@echo "  make sim        LED, DIP switch and push button blocks"
	@echo "  make eeprom     PHY EEPROM driver, MDIO master and bus-sharing mux"
	@echo "  make apb        the EEPROM driver's APB registers"
	@echo "  make headers    mikroBUS and Raspberry Pi header adapters and pads"
	@echo "  make hub        the hub's register block"
	@echo "  make block      the hub with its input conditioning, as Libero uses it"
	@echo "  make lint       strict Verilator lint"
	@echo "  make all        all of the above"
	@echo "  make selftest   check that the tests fail when they should (~2 min)"
	@echo "  make clean      remove simulation builds and Python caches"

check: lint

test-all:
	$(PYTHON) -m pytest test -q

sim:
	$(LIB_DRIVER) sim

eeprom:
	$(LIB_DRIVER) eeprom

apb:
	$(LIB_DRIVER) apb

headers:
	$(LIB_DRIVER) headers

hub:
	$(LIB_DRIVER) hub

block:
	$(LIB_DRIVER) block

lint:
	$(LIB_DRIVER) lint

all:
	$(LIB_DRIVER) all

selftest:
	@for fault in debounce dip led; do \
	    out=$$($(LIB_DRIVER) sim --mutate $$fault 2>&1); \
	    echo "$$out" | grep -q "FAIL" \
	        || { echo "FAIL: a broken $$fault block was not detected"; exit 1; }; \
	done
	@for fault in guard recheck page mode mux recovery; do \
	    out=$$($(LIB_DRIVER) eeprom --mutate $$fault 2>&1); \
	    echo "$$out" | grep -q "FAIL" \
	        || { echo "FAIL: a broken $$fault in the EEPROM driver was not detected"; exit 1; }; \
	done
	@out=$$($(LIB_DRIVER) apb --mutate overrun 2>&1); \
	    echo "$$out" | grep -q "FAIL" \
	    || { echo "FAIL: a broken overrun flag was not detected"; exit 1; }
	@for fault in spi_pins pad_order mb_i2c; do \
	    out=$$($(LIB_DRIVER) headers --mutate $$fault 2>&1); \
	    echo "$$out" | grep -q "FAIL" \
	        || { echo "FAIL: a broken $$fault in the header adapters was not detected"; exit 1; }; \
	done
	@echo "selftest: all thirteen faults were detected"

clean:
	rm -rf test/build

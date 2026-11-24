# This Makefile builds and tests the PolarFire SoC Discovery Kit's pins, constraints and
# demo design through test/run_board_tests.py. Run "make" here to list the targets.

include ../tools/common.mk

BOARD_DRIVER := $(PYTHON) test/run_board_tests.py

# "make fetch" downloads what Microchip publishes about the Discovery Kit into vendor/, which
# git ignores, so that you can read it and rebuild pins.csv (see README.md). It skips files you
# already have. Microchip's Rev 2 schematic and board files are not fetched: no download address
# for them is recorded here yet.
VENDOR     := vendor
MCHP_DOCS  := https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments
DOC_URLS   := $(MCHP_DOCS)/UserGuides/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf \
              $(MCHP_DOCS)/ReferenceManuals/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf \
              $(MCHP_DOCS)/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf \
              $(MCHP_DOCS)/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf \
              $(MCHP_DOCS)/UserGuides/PolarFire_PolarFire_SoC_FPGA_Fabric_User_Guide_VB.pdf \
              $(MCHP_DOCS)/UserGuides/Microchip_PolarFire_FPGA_and_PolarFire_SoC_FPGA_Clocking_Resources_User_Guide_VB.pdf
REF_DESIGN := https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design

.PHONY: help check test-all demo owned lint pdc pdc-write all clean fetch

help:
	@echo "  make check      lint, constraints check and the ownership check (a few seconds)"
	@echo "  make test-all   every test, through pytest (needs Verilator)"
	@echo "  make demo       discovery_demo_top on its pads"
	@echo "  make owned      header adapters refuse pins the MSS owns on this board"
	@echo "  make lint       strict lint of discovery_demo_top"
	@echo "  make pdc        fail if constraints/*.pdc is out of date"
	@echo "  make pdc-write  regenerate the constraints from pins.csv"
	@echo "  make all        demo, owned, lint and pdc"
	@echo "  make fetch      download Microchip's Discovery Kit documents and reference design into vendor/"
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

fetch:
	mkdir -p $(VENDOR)
	for u in $(DOC_URLS); do f=$(VENDOR)/$${u##*/}; test -s $$f || curl -fL --progress-bar -o $$f $$u || exit 1; done
	test -d $(VENDOR)/discovery-kit-reference-design || git clone -q --depth 1 $(REF_DESIGN) $(VENDOR)/discovery-kit-reference-design
	$(SHA256) $(VENDOR)/*.pdf

clean:
	rm -rf test/build

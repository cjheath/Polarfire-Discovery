# This Makefile builds and tests the PolarFire SoC Discovery Kit's pins, constraints and
# demo design through test/run_board_tests.py, and it builds Microchip's reference design for the kit
# with Libero. Run "make" here to list the targets.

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
REF_TAG    := v2026.10
REF_DIR    := $(VENDOR)/discovery-kit-reference-design

# "make ref-build" builds Microchip's FIR demo for the kit (the design the kit ships with: fabric only, no MSS)
# from the reference design at REF_TAG. REF_DEMO selects another design of that repository (I2C_LOOPBACK,
# MIV_RV32_CFG1 and so on; empty for the base design, which boots Linux). REF_HSS=yes also puts the HSS boot
# loader in eNVM, which only designs with an MSS can use. The HSS comes from the release with the same tag,
# because the design script otherwise downloads whatever release is the latest.
REF_DEMO   ?= FIR_DEMO
REF_HSS    ?=
SPACE      := $(subst ,, )
REF_ARGS    = $(subst $(SPACE),+,$(strip $(REF_DEMO) $(if $(REF_HSS),HSS_UPDATE) VERIFY_TIMING EXPORT_FPE:$(abspath $(REF_BUILD))/job))
REF_BUILD  ?= build/ref
REF_SCRIPT := MPFS_DISCOVERY_KIT_REFERENCE_DESIGN.tcl
HSS_HEX    := hss-envm-wrapper.mpfs-disco-kit.hex
HSS_URL    := https://github.com/polarfire-soc/hart-software-services/releases/download/$(REF_TAG)/$(HSS_HEX)
HSS_SHA    := b551544a3562804fadd7a4d8c3a7d32e1a4878e45c81f94429bccdb04b587dd4
DEFAULT_JOB = $(firstword $(wildcard $(REF_BUILD)/job/*.job))
include ../Libero/libero.mk
PROGRAM_GATE := ref-check-build

.PHONY: help local-help check test-all demo owned lint pdc pdc-write all clean fetch fetch-hss ref-build ref-check-build ref-job ref-clean

help: local-help libero-help

local-help:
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
	@echo ""
	@echo "Microchip's reference design ($(REF_TAG)), built with Libero; the build stays out of git"
	@echo "  make fetch-hss         download the HSS boot loader of $(REF_TAG), for REF_HSS=yes builds"
	@echo "  make ref-build         build $(REF_DEMO) with Libero in $(REF_BUILD) and export its programming job (REF_HSS=yes adds the HSS)"
	@echo "  make ref-check-build   check the last build's log: flow finished, timing met, job exported"
	@echo "  make ref-job           show the exported job's size and checksum"
	@echo "  make ref-clean         remove $(REF_BUILD)"
	@echo ""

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
	test -d $(REF_DIR) || git clone -q --depth 1 -b $(REF_TAG) $(REF_DESIGN) $(REF_DIR)
	@test "$$(git -C $(REF_DIR) describe --tags --exact-match 2>/dev/null)" = $(REF_TAG) \
	    || { echo "$(REF_DIR) is not at $(REF_TAG): remove it and run make fetch again"; exit 1; }
	$(SHA256) $(VENDOR)/*.pdf

clean:
	rm -rf test/build

# ---------------------------------------------------------------------------
# Microchip's reference design: fetch the HSS, build with Libero, check the build. Everything here
# needs Libero 2026.1 or later, and none of it uses a programming cycle until you run "make program".
# ---------------------------------------------------------------------------

fetch-hss: $(REF_DIR)/script_support/$(HSS_HEX)

$(REF_DIR)/script_support/$(HSS_HEX):
	test -d $(REF_DIR) || $(MAKE) fetch
	curl -fL --progress-bar -o $@.part $(HSS_URL)
	echo "$(HSS_SHA)  $@.part" | $(SHA256) -c - || { rm -f $@.part; echo "The download does not match the recorded checksum"; exit 1; }
	mv $@.part $@

# The build copy keeps the fetched files as Microchip wrote them, except that the sed makes the script's exec
# of the MSS Configurator ignore stderr: Microchip's launcher scripts print "cat: /etc/redhat-release" there on
# Ubuntu, and Tcl's exec counts any stderr text as a failure. EXPORT_FPE writes the programming job
# (fabric, sNVM and, with REF_HSS=yes, the HSS in eNVM) into $(REF_BUILD)/job. The design script tries to
# download cores that the vault already holds and reports that failure as an error: it is not one.
ref-build: libero-check $(if $(REF_HSS),fetch-hss,fetch)
	@test ! -e $(REF_BUILD) || { echo "$(REF_BUILD) holds an earlier build, and ref-build replaces it. To discard it: make ref-clean"; exit 1; }
	mkdir -p $(REF_BUILD)/job
	cp -R $(REF_DIR) $(REF_BUILD)/src
	sed 's/exec \$$mss_config_loc/exec -ignorestderr \$$mss_config_loc/' $(REF_DIR)/$(REF_SCRIPT) >$(REF_BUILD)/src/$(REF_SCRIPT)
	@grep -q 'exec -ignorestderr' $(REF_BUILD)/src/$(REF_SCRIPT) || { echo "$(REF_SCRIPT) no longer calls the MSS Configurator with exec: update this rule"; exit 1; }
	@echo "Building: allow an hour. Follow it with: tail -f $(REF_BUILD)/src/build.out"
	-cd $(REF_BUILD)/src && $(LIBERO) script:$(REF_SCRIPT) \
	    SCRIPT_ARGS:$(REF_ARGS) logfile:build.log >build.out 2>&1
	@$(MAKE) --no-print-directory ref-check-build

ref-check-build:
	@test -f $(REF_BUILD)/src/build.out || { echo "No build in $(REF_BUILD): run make ref-build"; exit 1; }
	@! grep '^Error:' $(REF_BUILD)/src/build.out | grep -qv "'download_core' failed" || { echo "FAILED: Libero reported errors; read $(REF_BUILD)/src/build.out"; exit 1; }
	@grep -q 'Timing constraints have been met' $(REF_BUILD)/src/build.out || { echo "FAILED: timing is not met, or the flow did not get that far"; exit 1; }
	@grep -q 'TCL_END' $(REF_BUILD)/src/build.out || { echo "FAILED: the design script did not finish"; exit 1; }
	@test -n "$(DEFAULT_JOB)" -a -s "$(DEFAULT_JOB)" || { echo "FAILED: no programming job in $(REF_BUILD)/job"; exit 1; }
	@echo "Build OK: flow finished, timing met, job exported: $(DEFAULT_JOB)"

ref-job:
	@ls -l $(DEFAULT_JOB) && $(SHA256) $(DEFAULT_JOB)

ref-clean:
	rm -rf $(REF_BUILD) fp_job fp.tcl fp.log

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
HUB        ?=
DSP        ?=
DSP_MUX    ?= yes
DSP_STREAM ?=
DSP_DMA    ?=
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

.PHONY: help local-help check test-all demo owned lint pdc pdc-write all clean fetch fetch-hss ref-build ref-hub-patch ref-dsp-patch ref-check-build ref-job ref-clean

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
	@echo "                         HUB=yes (with REF_DEMO= and REF_HSS=yes) adds the hub of ../Lib/rtl/hub_block.sv at 0x4000_0500"
	@echo "                         DSP=yes (likewise) adds the DSP port at 0x4000_0600: the FIR and FFT cores, which software or the AN5165 logic owns"
	@echo "                         (DSP_DMA=yes adds the AXI4 window for the DMA controller at 0x6002_0000, see ../Apps/dsp/README.md)"
	@echo "                         (DSP_MUX=no leaves the FTDI channel D pins on MMUART_0 and the demo's UART unconnected; DSP_STREAM=yes adds the streaming FFT)"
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
	$(if $(HUB),@$(MAKE) --no-print-directory ref-hub-patch)
	$(if $(DSP),@$(MAKE) --no-print-directory ref-dsp-patch)
	@echo "Building: allow an hour. Follow it with: tail -f $(REF_BUILD)/src/build.out"
	-cd $(REF_BUILD)/src && $(LIBERO) script:$(REF_SCRIPT) \
	    SCRIPT_ARGS:$(REF_ARGS) logfile:build.log >build.out 2>&1
	@$(MAKE) --no-print-directory ref-check-build

# ref-hub-patch adds the hub to the base design in the build copy: the hub's SystemVerilog and Tcl snippets (hub/) go into Microchip's
# generator scripts, which stay as Microchip wrote them in vendor/. APB slot 5 of FIC3 is enabled, the hub takes it, and its interrupt
# takes MSS_INT_F2M[5]. Each insertion lands before the line that ends each script, and the check at the end fails if a script changed.
HUB_RTL  := apb_if.sv dip_switch_if.sv push_button_if.sv dip_switch_reader.sv push_button_debouncer.sv hub_regs.sv hub_block.sv
HUB_COMP  = $(REF_BUILD)/src/script_support/components

ref-hub-patch:
	@test -z "$(REF_DEMO)" || { echo "HUB=yes adds the hub to the base design: use REF_DEMO="; exit 1; }
	cp $(addprefix ../Lib/rtl/,$(HUB_RTL)) $(REF_BUILD)/src/script_support/hdl/
	cat hub/hdl.tcl >>$(REF_BUILD)/src/script_support/hdl_source.tcl
	sed -i 's/"APBSLOT5ENABLE:false"/"APBSLOT5ENABLE:true"/' $(HUB_COMP)/FIC_3_0x4000_0xxx.tcl
	sed -i '/MSS_INT_F2M\[5:5\]} -value {GND}/d' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl
	for p in FIC_3_ADDRESS_GENERATION:addrgen FIC_3_PERIPHERALS:peripherals MPFS_DISCOVERY_KIT:top; do \
	    sed -i "/^# Re-enable auto promotion of pins of type .pad.$$/i __HUB_INSERT__" $(HUB_COMP)/$${p%%:*}.tcl; \
	    sed -i -e "/^__HUB_INSERT__$$/{r hub/$${p##*:}.tcl" -e 'd}' $(HUB_COMP)/$${p%%:*}.tcl; done
	@grep -q '"APBSLOT5ENABLE:true"' $(HUB_COMP)/FIC_3_0x4000_0xxx.tcl && ! grep -q 'MSS_INT_F2M\[5:5\]} -value {GND}' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl \
	    && grep -q 'FIC_3_0x4000_05xx' $(HUB_COMP)/FIC_3_ADDRESS_GENERATION.tcl && grep -q 'HUB_0' $(HUB_COMP)/FIC_3_PERIPHERALS.tcl \
	    && grep -q 'HUB_IRQ' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl && ! grep -q '__HUB_INSERT__' $(HUB_COMP)/*.tcl \
	    || { echo "Microchip's scripts no longer look as ref-hub-patch expects: update the rule and the snippets in hub/"; exit 1; }

DSP_LIB_RTL    := apb_cdc_bridge.sv sync_fifo.sv async_fifo.sv dsp_stats.sv dsp_fir_port.sv dsp_fft_port.sv dsp_sfft_port.sv dsp_dma_port.sv dsp_access.sv
DSP_HDL        := UART_BYTE_RECEIVER.sv UART_BYTE_SENDER.sv UART_IF.sv FILTER_CONTROL_FSM.sv PFSOC_DSP_SHARED_TOP.sv dsp_block.sv
DSP_CORES      := PF_CCC_C0 COREFFT_C0 COREFIR_PF_C0 COREUART_C0 PF_COEF_BUF PF_FFT_IM_BUF PF_FFT_RE_BUF PF_FIR_IN_BUF PF_FIR_OUT_BUF
AN5165_CORES   := ../AN5165.hdl/microchip/mpfs_an5165_v2024p1_df/TCL_Scripts/src/src_components
DSP_COMP        = $(REF_BUILD)/src/script_support/dsp_components

# ref-dsp-patch adds the DSP port to the base design in the build copy, as ref-hub-patch adds the hub: APB slot 6 of FIC3 (0x4000_0600),
# the interrupt MSS_INT_F2M[16] (split from the tied-off slice [58:16]), a clock-group constraint (dsp/sdc.tcl), the FTDI channel D pins between MMUART_0 and the demo's UART, and the vendor cores of the AN5165 design
# (their generator scripts come from its download: make -C ../AN5165.hdl fetch-microchip). The clock generator is generated as DSP_CCC.
ref-dsp-patch:
	@test -z "$(REF_DEMO)" || { echo "DSP=yes adds the DSP port to the base design: use REF_DEMO="; exit 1; }
	test -d $(AN5165_CORES) || $(MAKE) -C ../AN5165.hdl fetch-microchip
	mkdir -p $(DSP_COMP)
	for c in $(DSP_CORES); do cp $(AN5165_CORES)/$$c.tcl $(DSP_COMP)/; done
	sed -i 's/PF_CCC_C0/DSP_CCC/g' $(DSP_COMP)/PF_CCC_C0.tcl
	mv $(DSP_COMP)/PF_CCC_C0.tcl $(DSP_COMP)/DSP_CCC.tcl
	cp $(addprefix ../Lib/rtl/,$(DSP_LIB_RTL)) $(addprefix ../AN5165.hdl/,$(DSP_HDL)) $(REF_BUILD)/src/script_support/hdl/
	$(if $(filter no,$(DSP_MUX)),sed -i "s/parameter bit UartMux = 1'b1/parameter bit UartMux = 1'b0/" $(REF_BUILD)/src/script_support/hdl/dsp_block.sv)
	$(if $(DSP_STREAM),cp ../AN5165.hdl/libero/COREFFT_S0.tcl $(DSP_COMP)/)
	$(if $(DSP_STREAM),sed -i "s/parameter bit StreamFft = 1'b0/parameter bit StreamFft = 1'b1/" $(REF_BUILD)/src/script_support/hdl/dsp_block.sv)
	$(if $(DSP_DMA),sed -i "s/parameter bit DmaPort   = 1'b0/parameter bit DmaPort   = 1'b1/" $(REF_BUILD)/src/script_support/hdl/dsp_block.sv)
	cat dsp/hdl.tcl >>$(REF_BUILD)/src/script_support/hdl_source.tcl
	$(if $(DSP_STREAM),sed -i 's/{DSP_CCC COREFFT_C0 /{DSP_CCC COREFFT_C0 COREFFT_S0 /' $(REF_BUILD)/src/script_support/hdl_source.tcl)
	sed -i 's/"APBSLOT6ENABLE:false"/"APBSLOT6ENABLE:true"/' $(HUB_COMP)/FIC_3_0x4000_0xxx.tcl
	sed -i 's/MSS_INT_F2M\[58:16\]} -value {GND}/MSS_INT_F2M[58:17]} -value {GND}/' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl
	sed -i 's/^\(sd_create_pin_slices .*\)-pin_slices {\[58:16\]}$$/\1-pin_slices {[16:16]}\n\1-pin_slices {[58:17]}/' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl
	sed -i -e '/"FTDI_UART_D_RXD" "MSS_WRAPPER_0:MMUART_0_TXD_M2F"/d' -e '/"FTDI_UART_D_TXD" "MSS_WRAPPER_0:MMUART_0_RXD_F2M"/d' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl
	for p in FIC_3_ADDRESS_GENERATION:addrgen FIC_3_PERIPHERALS:peripherals MPFS_DISCOVERY_KIT:top; do \
	    sed -i "/^# Re-enable auto promotion of pins of type .pad.$$/i __DSP_INSERT__" $(HUB_COMP)/$${p%%:*}.tcl; \
	    sed -i -e "/^__DSP_INSERT__$$/{r dsp/$${p##*:}.tcl" -e 'd}' $(HUB_COMP)/$${p%%:*}.tcl; done
	@# The DMA window: slave 2 of the FIC0 interconnect (an unused placeholder, AXI4-Lite and 0x470 bytes) becomes an AXI4 slave of 16 KB at 0x6002_0000,
	@# carried to the DSP port. Without DSP_DMA the DSP port's AXI4 pins are tied off.
	$(if $(DSP_DMA),sed -i -e 's/"NUM_SLAVES:2"/"NUM_SLAVES:3"/' -e 's/"SLAVE2_END_ADDR:0x60020470"/"SLAVE2_END_ADDR:0x60023fff"/' -e 's/"SLAVE2_TYPE:1"/"SLAVE2_TYPE:0"/' $(HUB_COMP)/FIC0_INITIATOR.tcl)
	$(if $(DSP_DMA),for p in FIC_0_PERIPHERALS:dma_fic0 MPFS_DISCOVERY_KIT:dma_top; do \
	    sed -i "/^# Re-enable auto promotion of pins of type .pad.$$/i __DSP_INSERT__" $(HUB_COMP)/$${p%%:*}.tcl; \
	    sed -i -e "/^__DSP_INSERT__$$/{r dsp/$${p##*:}.tcl" -e 'd}' $(HUB_COMP)/$${p%%:*}.tcl; done)
	$(if $(DSP_DMA),sed -i -e '/^__DSP_DMA_BIF__$$/{r dsp/dma_bif.tcl' -e 'd}' -e '/^__DSP_DMA_CONNECT__$$/{r dsp/dma_fic3.tcl' -e 'd}' $(HUB_COMP)/FIC_3_PERIPHERALS.tcl,\
	    sed -i -e '/^__DSP_DMA_BIF__$$/d' -e '/^__DSP_DMA_CONNECT__$$/{r dsp/dma_off.tcl' -e 'd}' $(HUB_COMP)/FIC_3_PERIPHERALS.tcl)
	sed -i '0,/^configure_tool \\$$/s//__DSP_INSERT__\n&/' $(REF_BUILD)/src/$(REF_SCRIPT)
	sed -i -e '/^__DSP_INSERT__$$/{r dsp/sdc.tcl' -e 'd}' $(REF_BUILD)/src/$(REF_SCRIPT)
	@grep -q 'dsp_sdc_file' $(REF_BUILD)/src/$(REF_SCRIPT) && ! grep -q '__DSP_INSERT__' $(REF_BUILD)/src/$(REF_SCRIPT) \
	    && grep -q '"APBSLOT6ENABLE:true"' $(HUB_COMP)/FIC_3_0x4000_0xxx.tcl && grep -q 'MSS_INT_F2M\[58:17\]} -value {GND}' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl \
	    && grep -q 'pin_slices {\[16:16\]}' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl \
	    && ! grep -q '"FTDI_UART_D_RXD" "MSS_WRAPPER_0:MMUART_0_TXD_M2F"' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl \
	    && grep -q 'FIC_3_0x4000_06xx' $(HUB_COMP)/FIC_3_ADDRESS_GENERATION.tcl && grep -q 'DSP_0' $(HUB_COMP)/FIC_3_PERIPHERALS.tcl \
	    && grep -q 'DSP_IRQ' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl && ! grep -q '__DSP_INSERT__' $(HUB_COMP)/*.tcl && ! grep -q '__DSP_DMA_' $(HUB_COMP)/*.tcl \
	    && $(if $(DSP_DMA),grep -q '"NUM_SLAVES:3"' $(HUB_COMP)/FIC0_INITIATOR.tcl && grep -q 'DSP_AXI4mslave2' $(HUB_COMP)/FIC_0_PERIPHERALS.tcl && grep -q 'DSP_AXI' $(HUB_COMP)/MPFS_DISCOVERY_KIT.tcl,true) \
	    || { echo "Microchip's scripts no longer look as ref-dsp-patch expects: update the rule and the snippets in dsp/"; exit 1; }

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

# CoreIP/stream_capture captures the behaviour of Microchip's streaming CoreFFT (COREFFT_S0) pin by pin, in Libero's ModelSim, for a corpus of frames. The
# clone of the core (core_fft_stream.sv) and its model (../model/corefft_stream.py) are checked against this capture. It needs Libero 2026.1, its licences
# and the AN5165 design files (make fetch-microchip in ../../AN5165.hdl).
#
#   make capture   write the corpus, simulate Microchip's core, and write $(BUILD)/capture_out.txt (about 15 minutes)
#   make corpus    write $(BUILD)/stim.txt only
#   make clean     remove $(BUILD)/
#
# BUILD names the folder (default build), JUNK what the data pins carry between samples (zero, hold or random) and SHORT=short leaves out the reset tests.

include ../../tools/common.mk

AN5165_DF := ../../AN5165.hdl/microchip/mpfs_an5165_v2024p1_df
DEFAULT_JOB :=
include ../../Libero/libero.mk

BUILD ?= build
JUNK  ?= zero
SHORT ?=

.DEFAULT_GOAL := capture
.PHONY: capture corpus clean

corpus:
	mkdir -p $(BUILD)
	$(PYTHON) gen_corpus.py $(BUILD)/stim.txt $(JUNK) $(SHORT)

capture: libero-check corpus
	mkdir -p $(BUILD)/hdl
	cp -R $(AN5165_DF)/TCL_Scripts/src/src_components $(BUILD)/
	sed 's/PFSOC_INIT_MONITORver {1.0.307}/PFSOC_INIT_MONITORver {1.0.309}/' $(AN5165_DF)/TCL_Scripts/common.tcl >$(BUILD)/common.tcl
	cp stream_capture_tb.sv $(BUILD)/hdl/
	cp ../../AN5165.hdl/libero/COREFFT_S0.tcl $(BUILD)/src_components/
	cp capture.tcl $(BUILD)/
	cd $(BUILD) && $(LIBERO) script:capture.tcl logfile:build.log >build.out 2>&1 || true
	@test -s $(BUILD)/capture_out.txt || { echo "FAILED: no capture_out.txt: read $(BUILD)/build.out and $(BUILD)/Libero_Project/simulation/"; exit 1; }
	@wc -l $(BUILD)/capture_out.txt

clean:
	rm -rf $(BUILD)

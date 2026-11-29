# Apps/dsp/vendor_sim runs the DSP port's HDL together with Microchip's own COREFIR_PF and COREFFT, in Libero's ModelSim. The
# simulation of ../sim uses the clones of ../../../CoreIP; this one uses the cores that the board has, so it checks what the clones
# only copy: the timing of the FIR's results, the order of the FFT's bins, and the cores' handshakes. It needs Libero 2026.1, its
# licences and the AN5165 design files (make fetch-microchip in ../../../AN5165.hdl).
#
#   make run        simulate the in-place FFT and the FIR with Microchip's cores, and check the log (about 10 minutes)
#   make run-stream the same for the streaming FFT
#   make run-both   both FFT cores in one project, and both sets of tests
#   make check      check the last run's log again
#   make clean      remove build/

include ../../../tools/common.mk

AN5165_DF := ../../../AN5165.hdl/microchip/mpfs_an5165_v2024p1_df
HDL       := ../../../Lib/rtl/apb_cdc_bridge.sv ../../../Lib/rtl/sync_fifo.sv ../../../Lib/rtl/dsp_fir_port.sv ../../../Lib/rtl/dsp_fft_port.sv ../../../Lib/rtl/dsp_sfft_port.sv ../../../Lib/rtl/dsp_stats.sv \
             ../../../Lib/rtl/dsp_access.sv ../../../AN5165.hdl/UART_BYTE_RECEIVER.sv ../../../AN5165.hdl/UART_BYTE_SENDER.sv ../../../AN5165.hdl/UART_IF.sv ../../../AN5165.hdl/FILTER_CONTROL_FSM.sv \
             ../../../AN5165.hdl/PFSOC_DSP_SHARED_TOP.sv vendor_sim_tb.sv stub_COREFFT_C0.sv stub_COREFFT_S0.sv
DEFAULT_JOB :=
include ../../../Libero/libero.mk

.DEFAULT_GOAL := run
.PHONY: run run-stream run-both check clean

MODE ?= inplace

run-stream:
	$(MAKE) run MODE=stream

run-both:
	$(MAKE) run MODE=both

run: libero-check
	rm -rf build
	mkdir -p build/hdl
	cp -R $(AN5165_DF)/TCL_Scripts/src/src_components build/
	sed 's/PFSOC_INIT_MONITORver {1.0.307}/PFSOC_INIT_MONITORver {1.0.309}/' $(AN5165_DF)/TCL_Scripts/common.tcl >build/common.tcl
	cp $(HDL) build/hdl/
	cp ../../../AN5165.hdl/libero/COREFFT_S0.tcl build/src_components/
	cp vendor_sim.tcl build/
	$(PYTHON) vendor_sim.py commands build/dsp_cmds.txt --$(MODE)
	cd build && $(LIBERO) script:vendor_sim.tcl $(if $(filter stream,$(MODE)),SCRIPT_ARGS:STREAM)$(if $(filter both,$(MODE)),SCRIPT_ARGS:BOTH) logfile:build.log >build.out 2>&1 || true
	@$(MAKE) --no-print-directory check

check:
	@test -s build/dsp_out.txt || { echo "FAILED: the testbench wrote no dsp_out.txt: read build/build.out and build/Libero_Project/simulation/"; exit 1; }
	$(PYTHON) vendor_sim.py compare build/dsp_out.txt --$(MODE)

clean:
	rm -rf build

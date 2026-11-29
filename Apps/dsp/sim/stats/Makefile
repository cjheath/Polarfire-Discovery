# Apps/dsp/sim/stats builds the DSP design with the streaming FFT (a core that raises its overflow flag on demand) into a Verilator model, and runs stats_harness.cpp on it: the counters
# of the FIR and of the streaming FFT, their snapshots and windows, and the flags that the windows set.
#
#   make              build the model and run the tests
#   make clean

ROOT      := ../../../..
RTL       := $(ROOT)/Lib/rtl
CORE      := $(ROOT)/CoreIP
HDL       := $(ROOT)/AN5165.hdl
BUILD     ?= build
VERILATOR ?= verilator

SOURCES := $(RTL)/sync_fifo.sv $(RTL)/async_fifo.sv $(RTL)/dsp_stats.sv $(RTL)/apb_cdc_bridge.sv $(RTL)/dsp_fir_port.sv $(RTL)/dsp_fft_port.sv $(RTL)/dsp_sfft_port.sv \
    $(RTL)/dsp_dma_port.sv $(RTL)/dsp_access.sv $(HDL)/PFSOC_DSP_SHARED_TOP.sv $(HDL)/UART_IF.sv $(HDL)/UART_BYTE_RECEIVER.sv $(HDL)/UART_BYTE_SENDER.sv \
    $(HDL)/FILTER_CONTROL_FSM.sv $(CORE)/core_ram_sdp.sv $(CORE)/core_fft_twiddle_rom.sv $(CORE)/core_fft.sv $(CORE)/core_fir.sv \
    $(CORE)/compat/COREFIR_PF_C0.sv $(CORE)/compat/COREFFT_C0.sv $(HDL)/clones/PF_BUFFERS.sv COREFFT_S0_overflow.sv stats_sim_top.sv

.PHONY: all clean
all: $(BUILD)/Vstats_sim_top
	$(BUILD)/Vstats_sim_top

$(BUILD)/Vstats_sim_top: $(SOURCES) stats_harness.cpp ../../dsp.hpp
	mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -Wno-TIMESCALEMOD -Wno-DECLFILENAME --top-module stats_sim_top -Mdir $(BUILD) \
	    -CFLAGS "-std=c++20 -O2" $(SOURCES) stats_harness.cpp

clean:
	rm -rf $(BUILD)

# Apps/dsp/sim/dma_link builds the DSP design with the streaming FFT, the DMA window and the link (the shared top, the clone cores, and a streaming FFT core
# that records its samples) into a Verilator model, and runs dma_link_harness.cpp on it: the window against the register path, the link, and bus and
# window accesses at the same time.
#
#   make              build the model and run the tests, then the same kind of tests with the clone of the streaming FFT core (make stream)
#   make stream       the DMA window and the link with the clone of the streaming FFT core (CoreIP/core_fft_stream.sv) in place of that core
#   make clean

ROOT      := ../../../..
RTL       := $(ROOT)/Lib/rtl
CORE      := $(ROOT)/CoreIP
HDL       := $(ROOT)/AN5165.hdl
BUILD     ?= build
VERILATOR ?= verilator

SOURCES := $(RTL)/sync_fifo.sv $(RTL)/async_fifo.sv $(RTL)/apb_cdc_bridge.sv $(RTL)/dsp_fir_port.sv $(RTL)/dsp_fft_port.sv $(RTL)/dsp_sfft_port.sv \
    $(RTL)/dsp_dma_port.sv $(RTL)/dsp_stats.sv $(RTL)/dsp_access.sv $(HDL)/PFSOC_DSP_SHARED_TOP.sv $(HDL)/UART_IF.sv $(HDL)/UART_BYTE_RECEIVER.sv $(HDL)/UART_BYTE_SENDER.sv \
    $(HDL)/FILTER_CONTROL_FSM.sv $(CORE)/core_ram_sdp.sv $(CORE)/core_fft_twiddle_rom.sv $(CORE)/core_fft.sv $(CORE)/core_fir.sv \
    $(CORE)/compat/COREFIR_PF_C0.sv $(CORE)/compat/COREFFT_C0.sv $(HDL)/clones/PF_BUFFERS.sv COREFFT_S0_capture.sv dma_link_sim_top.sv

STREAM_SOURCES := $(filter-out COREFFT_S0_capture.sv dma_link_sim_top.sv,$(SOURCES)) $(CORE)/core_fft_stream_twiddle_rom.sv $(CORE)/core_fft_stream.sv \
    $(CORE)/compat/COREFFT_S0.sv dma_link_stream_top.sv

.PHONY: all stream clean
all: $(BUILD)/Vdma_link_sim_top
	$(BUILD)/Vdma_link_sim_top
	$(MAKE) stream

stream: $(BUILD)/Vdma_link_stream_top
	$(BUILD)/Vdma_link_stream_top

$(BUILD)/Vdma_link_sim_top: $(SOURCES) dma_link_harness.cpp ../../dsp.hpp
	mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -Wno-TIMESCALEMOD -Wno-DECLFILENAME --top-module dma_link_sim_top -Mdir $(BUILD) \
	    -CFLAGS "-std=c++20 -O2" $(SOURCES) dma_link_harness.cpp

$(BUILD)/Vdma_link_stream_top: $(STREAM_SOURCES) dma_link_stream_harness.cpp ../../dsp.hpp ../../dsp_tests.hpp
	mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -Wno-TIMESCALEMOD -Wno-DECLFILENAME --top-module dma_link_stream_top -Mdir $(BUILD)/stream \
	    -CFLAGS "-std=c++20 -O2" $(STREAM_SOURCES) dma_link_stream_harness.cpp
	cp $(BUILD)/stream/Vdma_link_stream_top $(BUILD)/Vdma_link_stream_top

clean:
	rm -rf $(BUILD)

# Lib/rtl bridge test: builds dsp_dma_port with two stream-port models into a Verilator model and runs the C++ harness on it.
ROOT      := ../../../..
RTL       := $(ROOT)/Lib/rtl
BUILD     ?= build
VERILATOR ?= verilator
SOURCES   := $(RTL)/sync_fifo.sv $(RTL)/async_fifo.sv $(RTL)/dsp_dma_port.sv dma_port_sim_top.sv

.PHONY: all clean
all: $(BUILD)/Vdma_port_sim_top
	$(BUILD)/Vdma_port_sim_top

$(BUILD)/Vdma_port_sim_top: $(SOURCES) dma_port_harness.cpp
	mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -Wno-TIMESCALEMOD -Wno-DECLFILENAME --top-module dma_port_sim_top -Mdir $(BUILD) \
	    -CFLAGS "-std=c++20 -O2" $(SOURCES) dma_port_harness.cpp

clean:
	rm -rf $(BUILD)

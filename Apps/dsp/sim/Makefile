# Apps/dsp/sim/Makefile builds the DSP design (the demo's logic, the clone cores and the software port) into a Verilator model, and runs
# ../dsp_tests.hpp on it with the C++ harness in dsp_harness.cpp, after checks of the demo's own UART protocol. It needs Verilator 5, a C++
# compiler and the repository's Python environment (for the vectors), and no Docker.
#
#   make              build the model and run the tests, then the same on the model with the streaming FFT (make stream)
#   make selftest     build three models, each with a deliberate fault, and check that the tests fail on every one

ROOT      := ../../..
RTL       := $(ROOT)/Lib/rtl
CORE      := $(ROOT)/CoreIP
HDL       := $(ROOT)/AN5165.hdl
BUILD     ?= build/normal
VERILATOR ?= verilator
PYTHON    ?= $(ROOT)/.venv/bin/python
VECTORS   := build/dsp_vectors.bin

FIR_RTL    ?= $(RTL)/dsp_fir_port.sv
FFT_RTL    ?= $(RTL)/dsp_fft_port.sv
SHARED_RTL ?= $(HDL)/PFSOC_DSP_SHARED_TOP.sv
SOURCES := $(RTL)/sync_fifo.sv $(RTL)/dsp_stats.sv $(RTL)/apb_cdc_bridge.sv $(FIR_RTL) $(FFT_RTL) $(RTL)/dsp_sfft_port.sv $(RTL)/dsp_access.sv \
    $(CORE)/core_fft_stream_twiddle_rom.sv $(CORE)/core_fft_stream.sv $(CORE)/compat/COREFFT_S0.sv \
    $(SHARED_RTL) $(HDL)/UART_IF.sv $(HDL)/UART_BYTE_RECEIVER.sv $(HDL)/UART_BYTE_SENDER.sv $(HDL)/FILTER_CONTROL_FSM.sv \
    $(CORE)/core_ram_sdp.sv $(CORE)/core_fft_twiddle_rom.sv $(CORE)/core_fft.sv $(CORE)/core_fir.sv \
    $(CORE)/compat/COREFIR_PF_C0.sv $(CORE)/compat/COREFFT_C0.sv $(HDL)/clones/PF_BUFFERS.sv dsp_sim_top.sv

.PHONY: all model run stream selftest clean

all: run

model: $(BUILD)/Vdsp_sim_top

$(BUILD)/Vdsp_sim_top: $(SOURCES) dsp_harness.cpp ../dsp_tests.hpp ../dsp.hpp
	mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j 0 -Wall -Wno-TIMESCALEMOD -Wno-DECLFILENAME --top-module dsp_sim_top -Mdir $(BUILD) \
	    -CFLAGS "-std=c++20 -O2" $(VFLAGS) $(SOURCES) dsp_harness.cpp

$(VECTORS): ../tools/export_vectors.py $(ROOT)/CoreIP/test/data/corefft_golden.npz
	mkdir -p build
	$(PYTHON) ../tools/export_vectors.py $(VECTORS)

run: model $(VECTORS)
	$(BUILD)/Vdsp_sim_top $(VECTORS)
	$(MAKE) stream

# The same tests on the design with the streaming FFT, which uses the clone of its core (CoreIP/core_fft_stream.sv).
stream: $(VECTORS)
	$(MAKE) BUILD=build/stream VFLAGS=-GStreamFft=1 model
	build/stream/Vdsp_sim_top $(VECTORS)

# $(call MUTATE,name (no spaces),file,sed expression,text that must be in the changed file,variable that names the file): builds a model with the
# change, and succeeds only if the tests fail on it.
define MUTATE
	mkdir -p build/mutated/$(1)
	sed '$(3)' $(2) >build/mutated/$(1)/$(notdir $(2))
	grep -q '$(4)' build/mutated/$(1)/$(notdir $(2))
	$(MAKE) $(5)=build/mutated/$(1)/$(notdir $(2)) BUILD=build/mutated/$(1) VFLAGS=-Wno-fatal model
	@if build/mutated/$(1)/Vdsp_sim_top $(VECTORS) >build/mutated/$(1)/run.log 2>&1; then echo "selftest FAILED: the tests passed on the model $(1)"; exit 1; \
	    else echo "selftest passed: the tests fail on the model $(1) ($$(grep -c '^FAIL' build/mutated/$(1)/run.log) checks failed)"; fi
endef

selftest: $(VECTORS)
	$(call MUTATE,fir_result_inverted,$(RTL)/dsp_fir_port.sv,s/\.push_data_i(result_i)/.push_data_i(~result_i)/,push_data_i(~result_i),FIR_RTL)
	$(call MUTATE,fft_no_guard,$(RTL)/dsp_fft_port.sv,s/GuardClocks   = 4;/GuardClocks   = 0;/,GuardClocks   = 0;,FFT_RTL)
	$(call MUTATE,fir_owner_mux_missing,$(HDL)/PFSOC_DSP_SHARED_TOP.sv,s/(linux_owns_o ? sw_sample       : sample_read_data)/(sample_read_data)/,(sample_read_data),SHARED_RTL)

clean:
	rm -rf build

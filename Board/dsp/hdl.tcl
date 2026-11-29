# Appended to script_support/hdl_source.tcl in the build copy of Microchip's reference design (make ref-build DSP=yes, see Board/README.md).
# It generates the vendor cores of the AN5165 design under the names that PFSOC_DSP_SHARED_TOP uses (the Makefile copied their scripts
# into script_support/dsp_components, and made the clock generator's DSP_CCC so that it does not clash with the base design's PF_CCC_C0),
# and it imports the SystemVerilog of the DSP port. The files have interfaces, so the project reads .sv files as SystemVerilog.
project_settings -verilog_mode SYSTEM_VERILOG
set PF_CCCver {2.2.222}
set COREUARTver {5.7.100}
set PF_TPSRAMver {1.1.108}
set COREFIR_PFver {3.0.121}
set COREFFTver {8.0.107}
set COREFFT_STRMver {8.1.100}
foreach c {DSP_CCC COREFFT_C0 COREFIR_PF_C0 COREUART_C0 PF_COEF_BUF PF_FFT_IM_BUF PF_FFT_RE_BUF PF_FIR_IN_BUF PF_FIR_OUT_BUF} {
    source ./dsp_components/$c.tcl
}
foreach f {apb_cdc_bridge sync_fifo async_fifo dsp_stats dsp_fir_port dsp_fft_port dsp_sfft_port dsp_dma_port dsp_access UART_BYTE_RECEIVER UART_BYTE_SENDER UART_IF FILTER_CONTROL_FSM PFSOC_DSP_SHARED_TOP dsp_block} {
    import_files -library work -hdl_source hdl/$f.sv
}

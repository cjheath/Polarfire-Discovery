# Inserted into MPFS_DISCOVERY_KIT_REFERENCE_DESIGN.tcl before its "configure_tool" lines (make ref-build DSP=yes). The derived constraints name the
# clocks of the clock generators; this adds one line to them: the bus clock (FIC3), the FIC0 clock (the DMA window's AXI clock, from the same PLL) and the DSP port's clocks have no timing
# relation, because the port crosses between them with handshakes and synchronisers (Lib/rtl/apb_cdc_bridge.sv) and the asynchronous queues of Lib/rtl/async_fifo.sv. The 200 MHz clock and the 25 MHz clock come
# from one PLL, so they stay in one group.
foreach dsp_sdc_file [glob ${project_dir}/constraint/*_derived_constraints.sdc] {
    set dsp_sdc [open $dsp_sdc_file a]
    puts $dsp_sdc "set_clock_groups -name {DSP_port_clocks} -asynchronous \\"
    puts $dsp_sdc "    -group \[ get_clocks { CLOCKS_AND_RESETS_0/CCC_FIC_x_CLK/PF_CCC_C0_0/pll_inst_0/OUT3 CLOCKS_AND_RESETS_0/CCC_FIC_x_CLK/PF_CCC_C0_0/pll_inst_0/OUT0 } \] \\"
    puts $dsp_sdc "    -group \[ get_clocks { FIC_3_PERIPHERALS_0/DSP_0/u_clocks/DSP_CCC_0/pll_inst_0/OUT0 FIC_3_PERIPHERALS_0/DSP_0/u_clocks/DSP_CCC_0/pll_inst_0/OUT1 } \]"
    close $dsp_sdc
}

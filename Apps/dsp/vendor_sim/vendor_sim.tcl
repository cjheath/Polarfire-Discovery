# vendor_sim.tcl runs vendor_sim_tb.sv in Libero's ModelSim, on PFSOC_DSP_SHARED_TOP with Microchip's COREFIR_PF and COREFFT cores. The
# Makefile prepares the folder this script runs in: common.tcl and src_components/ from Microchip's AN5165 flow, hdl/ with the
# SystemVerilog, and dsp_cmds.txt, the script of bus accesses that the testbench plays.

source ./common.tcl
set Prjname "Libero_Project"
set PrjLocation "./$Prjname"

file delete -force ${PrjLocation}

new_project \
    -name "$Prjname" \
    -location "$PrjLocation" \
    -family $family \
    -die $die_eval_SoC \
    -package $eval_SoC_package \
    -die_voltage "1.0" \
    -speed "-1" \
    -part_range $eval_Soc_part_range \
    -hdl "VERILOG"

select_profile -name $synprofile1
select_profile -name $simuprofile1

project_settings -verilog_mode SYSTEM_VERILOG

# The cores and the memories around them, generated as in the AN5165 design.
# The in-place core is CoreFFT 8.0.107 and the streaming core 8.1.100: Libero 2026.1 keeps the package files of one version of a core only, and
# fails when one project holds two architectures of one version. SCRIPT_ARGS:BOTH generates both cores; SCRIPT_ARGS:STREAM only the streaming
# one, and SCRIPT_ARGS:INPLACE (or none) only the in-place one, each with a stub for the other.
set COREFFT_STRMver {8.1.100}
set want_stream [expr {$::argc > 0 && ([lsearch -exact $::argv STREAM] >= 0 || [lsearch -exact $::argv BOTH] >= 0)}]
set want_inplace [expr {!($::argc > 0 && [lsearch -exact $::argv STREAM] >= 0)}]
if {$want_stream} {
    source ./src_components/COREFFT_S0.tcl
} else {
    import_files -hdl_source ./hdl/stub_COREFFT_S0.sv
}
if {$want_inplace} {
    source ./src_components/COREFFT_C0.tcl
} else {
    import_files -hdl_source ./hdl/stub_COREFFT_C0.sv
}
source ./src_components/COREFIR_PF_C0.tcl
source ./src_components/PF_COEF_BUF.tcl
source ./src_components/PF_FFT_IM_BUF.tcl
source ./src_components/PF_FFT_RE_BUF.tcl
source ./src_components/PF_FIR_IN_BUF.tcl
source ./src_components/PF_FIR_OUT_BUF.tcl

foreach f {apb_cdc_bridge sync_fifo dsp_stats dsp_fir_port dsp_fft_port dsp_sfft_port dsp_access UART_BYTE_RECEIVER UART_BYTE_SENDER UART_IF FILTER_CONTROL_FSM PFSOC_DSP_SHARED_TOP} {
    import_files -hdl_source ./hdl/$f.sv
}
build_design_hierarchy
set_root -module {PFSOC_DSP_SHARED_TOP::work}

import_files -stimulus ./hdl/vendor_sim_tb.sv
build_design_hierarchy
file copy -force ./dsp_cmds.txt ./$Prjname/simulation/dsp_cmds.txt
organize_tool_files -tool {SIM_PRESYNTH} -file ./${Prjname}/stimulus/vendor_sim_tb.sv -module {PFSOC_DSP_SHARED_TOP::work} -input_type {stimulus}
set_modelsim_options -use_automatic_do_file 1 -sim_runtime 40ms \
                     -tb_module_name {vendor_sim_tb} \
                     -log_all_signals 0 \
                     -include_do_file 0 \
                     -disable_pulse_filtering 1 \
                     -resolution {1ps} \
                     -timeunit 1 \
                     -timeunit_base {ns} \
                     -precision 1 \
                     -precision_base {ps}

catch [run_tool -name {SIM_PRESYNTH}]
file copy -force ./$Prjname/simulation/dsp_out.txt ./dsp_out.txt
save_project
puts "vendor_sim.tcl finished\n"
close_project -save 1

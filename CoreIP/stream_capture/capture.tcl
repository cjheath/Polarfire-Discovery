# capture.tcl runs stream_capture_tb.sv in Libero's ModelSim on Microchip's streaming CoreFFT (COREFFT_S0) alone. The Makefile prepares the folder that this script runs in:
# common.tcl and src_components/ from Microchip's AN5165 flow, hdl/stream_capture_tb.sv, and stim.txt, the script of pin values.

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

set COREFFT_STRMver {8.1.100}
source ./src_components/COREFFT_S0.tcl

build_design_hierarchy
set_root -module {COREFFT_S0::work}

import_files -stimulus ./hdl/stream_capture_tb.sv
build_design_hierarchy
file copy -force ./stim.txt ./$Prjname/simulation/stim.txt
organize_tool_files -tool {SIM_PRESYNTH} -file ./${Prjname}/stimulus/stream_capture_tb.sv -module {COREFFT_S0::work} -input_type {stimulus}
set_modelsim_options -use_automatic_do_file 1 -sim_runtime 200ms \
                     -tb_module_name {stream_capture_tb} \
                     -log_all_signals 0 \
                     -include_do_file 0 \
                     -disable_pulse_filtering 1 \
                     -resolution {1ps} \
                     -timeunit 1 \
                     -timeunit_base {ns} \
                     -precision 1 \
                     -precision_base {ps}

catch [run_tool -name {SIM_PRESYNTH}]
file copy -force ./$Prjname/simulation/capture_out.txt ./capture_out.txt
save_project
puts "capture.tcl finished\n"
close_project -save 1

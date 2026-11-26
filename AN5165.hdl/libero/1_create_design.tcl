# Replaces Microchip's src/1_create_design.tcl in the build copy of the AN5165 flow. It imports the
# SystemVerilog of this repository where Microchip's script imports Verilog, generates the same
# vendor cores, and builds the board-level top from libero/top.tcl.

project_settings -verilog_mode SYSTEM_VERILOG

import_files -hdl_source {./src/src_hdl/Debounce.sv}
import_files -hdl_source {./src/src_hdl/FILTER_CONTROL_FSM.sv}
import_files -hdl_source {./src/src_hdl/UART_BYTE_RECEIVER.sv}
import_files -hdl_source {./src/src_hdl/UART_BYTE_SENDER.sv}
import_files -hdl_source {./src/src_hdl/UART_IF.sv}

build_design_hierarchy

# Create, configure and generate the vendor cores
source ./src/src_components/PF_CCC_C0.tcl
source ./src/src_components/COREFFT_C0.tcl
source ./src/src_components/COREFIR_PF_C0.tcl
source ./src/src_components/COREUART_C0.tcl
source ./src/src_components/PFSOC_INIT_MONITOR_C0.tcl
source ./src/src_components/PF_COEF_BUF.tcl
source ./src/src_components/PF_FFT_IM_BUF.tcl
source ./src/src_components/PF_FFT_RE_BUF.tcl
source ./src/src_components/PF_FIR_IN_BUF.tcl
source ./src/src_components/PF_FIR_OUT_BUF.tcl
source ./src/src_components/CORERESET_PF_C0.tcl

# PFSOC_DSP_FLOW_TOP is a SystemVerilog module here, not a SmartDesign, and it needs the cores above.
import_files -hdl_source {./src/src_hdl/PFSOC_DSP_FLOW_TOP.sv}
build_design_hierarchy

source ./src/src_components/top.tcl

build_design_hierarchy
set_root -module {top::work}

save_project
puts "Design generated successfully\n"

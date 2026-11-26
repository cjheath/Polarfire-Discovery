# Appended to script_support/hdl_source.tcl in the build copy of Microchip's reference design (make ref-build HUB=yes, see
# Board/README.md). It imports the hub's SystemVerilog. The files have interfaces, so the project reads .sv files as SystemVerilog.
project_settings -verilog_mode SYSTEM_VERILOG
import_files -library work -hdl_source hdl/apb_if.sv
import_files -library work -hdl_source hdl/dip_switch_if.sv
import_files -library work -hdl_source hdl/push_button_if.sv
import_files -library work -hdl_source hdl/dip_switch_reader.sv
import_files -library work -hdl_source hdl/push_button_debouncer.sv
import_files -library work -hdl_source hdl/hub_regs.sv
import_files -library work -hdl_source hdl/hub_block.sv

# Inserted into script_support/components/FIC_3_PERIPHERALS.tcl before its last lines (make ref-build HUB=yes): the hub as an HDL core
# with an APB slave interface, its ports for the DIP switches, the buttons and the interrupt, and its connections.
create_hdl_core -file {hdl/hub_block.sv} -module {hub_block} -library {work} -package {}
hdl_core_add_bif -hdl_core_name {hub_block} -bif_definition {APB:AMBA:AMBA2:slave} -bif_name {APB_TARGET} -signal_map {\
"PADDR:PADDR" \
"PENABLE:PENABLE" \
"PWRITE:PWRITE" \
"PRDATA:PRDATA" \
"PWDATA:PWDATA" \
"PREADY:PREADY" \
"PSLVERR:PSLVERR" \
"PSELx:PSEL" }

sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP1} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP2} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP3} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP4} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP5} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP6} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP7} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_DIP8} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_SW1} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_SW2_N} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {HUB_IRQ} -port_direction {OUT}

sd_instantiate_hdl_core -sd_name ${sd_name} -hdl_core_name {hub_block} -instance_name {HUB_0}

sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:APB_TARGET" "FIC_3_ADDRESS_GENERATION_1:FIC_3_0x4000_05xx" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:PCLK" "PCLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:PRESETN" "PRESETN" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP1_I" "HUB_DIP1" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP2_I" "HUB_DIP2" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP3_I" "HUB_DIP3" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP4_I" "HUB_DIP4" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP5_I" "HUB_DIP5" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP6_I" "HUB_DIP6" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP7_I" "HUB_DIP7" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:DIP8_I" "HUB_DIP8" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:SW1_I" "HUB_SW1" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:SW2_N_I" "HUB_SW2_N" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"HUB_0:IRQ_O" "HUB_IRQ" }

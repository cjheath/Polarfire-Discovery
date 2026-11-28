# Inserted into script_support/components/FIC_3_ADDRESS_GENERATION.tcl before its last lines (make ref-build DSP=yes): the port of
# APB slot 6, at 0x4000_0600, in the pattern of slot 4 above it. CoreAPB3 enables the slot (FIC_3_0x4000_0xxx.tcl).
sd_create_scalar_port -sd_name ${sd_name} -port_name {FIC_3_0x4000_06xx_PREADYS6} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {FIC_3_0x4000_06xx_PSLVERRS6} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {FIC_3_0x4000_06xx_PSELS6} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {FIC_3_0x4000_06xx_PRDATAS6} -port_direction {IN} -port_range {[31:0]}
sd_create_bif_port -sd_name ${sd_name} -port_name {FIC_3_0x4000_06xx} -port_bif_vlnv {AMBA:AMBA2:APB:r0p0} -port_bif_role {mirroredSlave} -port_bif_mapping {\
"PADDR:APBmslave0_PADDRS" \
"PSELx:FIC_3_0x4000_06xx_PSELS6" \
"PENABLE:APBmslave0_PENABLES" \
"PWRITE:APBmslave0_PWRITES" \
"PRDATA:FIC_3_0x4000_06xx_PRDATAS6" \
"PWDATA:APBmslave0_PWDATAS" \
"PREADY:FIC_3_0x4000_06xx_PREADYS6" \
"PSLVERR:FIC_3_0x4000_06xx_PSLVERRS6" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"FIC_3_0x4000_06xx" "FIC_3_0x4000_0xxx_0:APBmslave6" }

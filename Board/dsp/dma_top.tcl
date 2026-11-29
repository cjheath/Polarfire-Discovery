# Inserted into script_support/components/MPFS_DISCOVERY_KIT.tcl before its last lines (make ref-build DSP=yes DSP_DMA=yes): the DMA window's AXI4 interface, from
# the FIC0 interconnect to the DSP port, on the FIC0 clock.
sd_connect_pins -sd_name ${sd_name} -pin_names {"FIC_0_PERIPHERALS_0:DSP_AXI4mslave2" "FIC_3_PERIPHERALS_0:DSP_AXI" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"CLOCKS_AND_RESETS_0:FIC_0_CLK" "FIC_3_PERIPHERALS_0:DSP_ACLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"CLOCKS_AND_RESETS_0:RESETN_FIC_0_CLK" "FIC_3_PERIPHERALS_0:DSP_ARESETN" }

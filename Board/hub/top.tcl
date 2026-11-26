# Inserted into script_support/components/MPFS_DISCOVERY_KIT.tcl before its last lines (make ref-build HUB=yes): the hub's inputs are
# the same nets as the DIP switches and the buttons already use, and its interrupt takes MSS_INT_F2M[5] (PLIC 123), which the
# reference design ties to ground (the Makefile removes that line). SWITCH2 is also the design's reset button, so the hub reads
# it as an active-low level.
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP1" "FIC_3_PERIPHERALS_0:HUB_DIP1" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP2" "FIC_3_PERIPHERALS_0:HUB_DIP2" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP3" "FIC_3_PERIPHERALS_0:HUB_DIP3" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP4" "FIC_3_PERIPHERALS_0:HUB_DIP4" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP5" "FIC_3_PERIPHERALS_0:HUB_DIP5" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP6" "FIC_3_PERIPHERALS_0:HUB_DIP6" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP7" "FIC_3_PERIPHERALS_0:HUB_DIP7" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DIP8" "FIC_3_PERIPHERALS_0:HUB_DIP8" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"SWITCH1" "FIC_3_PERIPHERALS_0:HUB_SW1" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"SWITCH2" "FIC_3_PERIPHERALS_0:HUB_SW2_N" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"FIC_3_PERIPHERALS_0:HUB_IRQ" "MSS_WRAPPER_0:MSS_INT_F2M[5:5]" }

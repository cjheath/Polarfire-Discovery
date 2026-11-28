# Inserted into script_support/components/MPFS_DISCOVERY_KIT.tcl before its last lines (make ref-build DSP=yes): the DSP port takes
# the reference clock, sits between the FTDI channel D pins and MMUART_0 (the Makefile removes the base design's direct connection
# of the two), and its interrupt takes MSS_INT_F2M[16] (PLIC 134), which the reference design ties to ground (the Makefile
# narrows that tie to [58:17]).
sd_connect_pins -sd_name ${sd_name} -pin_names {"REF_CLK_50MHz" "FIC_3_PERIPHERALS_0:DSP_REF_CLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"FTDI_UART_D_TXD" "FIC_3_PERIPHERALS_0:DSP_PAD_RX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"FTDI_UART_D_RXD" "FIC_3_PERIPHERALS_0:DSP_PAD_TX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"MSS_WRAPPER_0:MMUART_0_TXD_M2F" "FIC_3_PERIPHERALS_0:DSP_MSS_TX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"MSS_WRAPPER_0:MMUART_0_RXD_F2M" "FIC_3_PERIPHERALS_0:DSP_MSS_RX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"FIC_3_PERIPHERALS_0:DSP_IRQ" "MSS_WRAPPER_0:MSS_INT_F2M[16:16]" }

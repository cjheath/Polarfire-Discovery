# Inserted into script_support/components/FIC_3_PERIPHERALS.tcl before its last lines (make ref-build DSP=yes): the DSP port as an HDL
# core with an APB slave interface, its ports for the reference clock, the FTDI channel D pins, MMUART_0 and the interrupt, and its connections.
create_hdl_core -file {hdl/dsp_block.sv} -module {dsp_block} -library {work} -package {}
hdl_core_add_bif -hdl_core_name {dsp_block} -bif_definition {APB:AMBA:AMBA2:slave} -bif_name {APB_TARGET} -signal_map {\
"PADDR:PADDR" \
"PENABLE:PENABLE" \
"PWRITE:PWRITE" \
"PRDATA:PRDATA" \
"PWDATA:PWDATA" \
"PREADY:PREADY" \
"PSLVERR:PSLVERR" \
"PSELx:PSEL" }
__DSP_DMA_BIF__

sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_REF_CLK} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_PAD_RX} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_PAD_TX} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_MSS_TX} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_MSS_RX} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_IRQ} -port_direction {OUT}

sd_instantiate_hdl_core -sd_name ${sd_name} -hdl_core_name {dsp_block} -instance_name {DSP_0}

sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:APB_TARGET" "FIC_3_ADDRESS_GENERATION_1:FIC_3_0x4000_06xx" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:PCLK" "PCLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:PRESETN" "PRESETN" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:REF_CLK_I" "DSP_REF_CLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:PAD_RX_I" "DSP_PAD_RX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:PAD_TX_O" "DSP_PAD_TX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:MSS_TX_I" "DSP_MSS_TX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:MSS_RX_O" "DSP_MSS_RX" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_0:IRQ_O" "DSP_IRQ" }
__DSP_DMA_CONNECT__

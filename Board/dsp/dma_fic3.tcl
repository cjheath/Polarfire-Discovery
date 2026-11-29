# Inserted into script_support/components/FIC_3_PERIPHERALS.tcl at the second DMA marker of peripherals.tcl (make ref-build DSP=yes DSP_DMA=yes): the ports
# that bring the DMA window's AXI4 slave interface and its clock and reset to the DSP port.
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_ACLK} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_ARESETN} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWID} -port_direction {IN} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWADDR} -port_direction {IN} -port_range {[37:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWLEN} -port_direction {IN} -port_range {[7:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWSIZE} -port_direction {IN} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWBURST} -port_direction {IN} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWLOCK} -port_direction {IN} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWCACHE} -port_direction {IN} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWPROT} -port_direction {IN} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWQOS} -port_direction {IN} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWREGION} -port_direction {IN} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_AWUSER} -port_direction {IN} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_AWVALID} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_AWREADY} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_WDATA} -port_direction {IN} -port_range {[31:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_WSTRB} -port_direction {IN} -port_range {[3:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_WLAST} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_WUSER} -port_direction {IN} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_WVALID} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_WREADY} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_BID} -port_direction {OUT} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_BRESP} -port_direction {OUT} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_BUSER} -port_direction {OUT} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_BVALID} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_BREADY} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARID} -port_direction {IN} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARADDR} -port_direction {IN} -port_range {[37:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARLEN} -port_direction {IN} -port_range {[7:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARSIZE} -port_direction {IN} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARBURST} -port_direction {IN} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARLOCK} -port_direction {IN} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARCACHE} -port_direction {IN} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARPROT} -port_direction {IN} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARQOS} -port_direction {IN} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARREGION} -port_direction {IN} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_ARUSER} -port_direction {IN} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_ARVALID} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_ARREADY} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_RID} -port_direction {OUT} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_RDATA} -port_direction {OUT} -port_range {[31:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_RRESP} -port_direction {OUT} -port_range {[1:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_RLAST} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI_RUSER} -port_direction {OUT} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_RVALID} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI_RREADY} -port_direction {IN}
sd_create_bif_port -sd_name ${sd_name} -port_name {DSP_AXI} -port_bif_vlnv {AMBA:AMBA4:AXI4:r0p0_0} -port_bif_role {slave} -port_bif_mapping {\
"AWID:DSP_AXI_AWID" \
"AWADDR:DSP_AXI_AWADDR" \
"AWLEN:DSP_AXI_AWLEN" \
"AWSIZE:DSP_AXI_AWSIZE" \
"AWBURST:DSP_AXI_AWBURST" \
"AWLOCK:DSP_AXI_AWLOCK" \
"AWCACHE:DSP_AXI_AWCACHE" \
"AWPROT:DSP_AXI_AWPROT" \
"AWQOS:DSP_AXI_AWQOS" \
"AWREGION:DSP_AXI_AWREGION" \
"AWUSER:DSP_AXI_AWUSER" \
"AWVALID:DSP_AXI_AWVALID" \
"AWREADY:DSP_AXI_AWREADY" \
"WDATA:DSP_AXI_WDATA" \
"WSTRB:DSP_AXI_WSTRB" \
"WLAST:DSP_AXI_WLAST" \
"WUSER:DSP_AXI_WUSER" \
"WVALID:DSP_AXI_WVALID" \
"WREADY:DSP_AXI_WREADY" \
"BID:DSP_AXI_BID" \
"BRESP:DSP_AXI_BRESP" \
"BUSER:DSP_AXI_BUSER" \
"BVALID:DSP_AXI_BVALID" \
"BREADY:DSP_AXI_BREADY" \
"ARID:DSP_AXI_ARID" \
"ARADDR:DSP_AXI_ARADDR" \
"ARLEN:DSP_AXI_ARLEN" \
"ARSIZE:DSP_AXI_ARSIZE" \
"ARBURST:DSP_AXI_ARBURST" \
"ARLOCK:DSP_AXI_ARLOCK" \
"ARCACHE:DSP_AXI_ARCACHE" \
"ARPROT:DSP_AXI_ARPROT" \
"ARQOS:DSP_AXI_ARQOS" \
"ARREGION:DSP_AXI_ARREGION" \
"ARUSER:DSP_AXI_ARUSER" \
"ARVALID:DSP_AXI_ARVALID" \
"ARREADY:DSP_AXI_ARREADY" \
"RID:DSP_AXI_RID" \
"RDATA:DSP_AXI_RDATA" \
"RRESP:DSP_AXI_RRESP" \
"RLAST:DSP_AXI_RLAST" \
"RUSER:DSP_AXI_RUSER" \
"RVALID:DSP_AXI_RVALID" \
"RREADY:DSP_AXI_RREADY" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_AXI" "DSP_0:AXI_TARGET" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_ACLK" "DSP_0:AXI_ACLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_ARESETN" "DSP_0:AXI_ARESETN" }

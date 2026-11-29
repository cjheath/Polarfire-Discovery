# Inserted into script_support/components/FIC_0_PERIPHERALS.tcl before its last lines (make ref-build DSP=yes DSP_DMA=yes): slave 2 of FIC0_INITIATOR, at
# 0x6002_0000, brought out as an AXI4 interface for the DSP port's DMA window.
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWID} -port_direction {OUT} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWADDR} -port_direction {OUT} -port_range {[37:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWLEN} -port_direction {OUT} -port_range {[7:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWSIZE} -port_direction {OUT} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWBURST} -port_direction {OUT} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWLOCK} -port_direction {OUT} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWCACHE} -port_direction {OUT} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWPROT} -port_direction {OUT} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWQOS} -port_direction {OUT} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWREGION} -port_direction {OUT} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWUSER} -port_direction {OUT} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWVALID} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_AWREADY} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_WDATA} -port_direction {OUT} -port_range {[31:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_WSTRB} -port_direction {OUT} -port_range {[3:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_WLAST} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_WUSER} -port_direction {OUT} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_WVALID} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_WREADY} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_BID} -port_direction {IN} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_BRESP} -port_direction {IN} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_BUSER} -port_direction {IN} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_BVALID} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_BREADY} -port_direction {OUT}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARID} -port_direction {OUT} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARADDR} -port_direction {OUT} -port_range {[37:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARLEN} -port_direction {OUT} -port_range {[7:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARSIZE} -port_direction {OUT} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARBURST} -port_direction {OUT} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARLOCK} -port_direction {OUT} -port_range {[1:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARCACHE} -port_direction {OUT} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARPROT} -port_direction {OUT} -port_range {[2:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARQOS} -port_direction {OUT} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARREGION} -port_direction {OUT} -port_range {[3:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARUSER} -port_direction {OUT} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARVALID} -port_direction {OUT}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_ARREADY} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RID} -port_direction {IN} -port_range {[8:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RDATA} -port_direction {IN} -port_range {[31:0]}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RRESP} -port_direction {IN} -port_range {[1:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RLAST} -port_direction {IN}
sd_create_bus_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RUSER} -port_direction {IN} -port_range {[0:0]}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RVALID} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2_SLAVE2_RREADY} -port_direction {OUT}
sd_create_bif_port -sd_name ${sd_name} -port_name {DSP_AXI4mslave2} -port_bif_vlnv {AMBA:AMBA4:AXI4:r0p0_0} -port_bif_role {mirroredSlave} -port_bif_mapping {\
"AWID:DSP_AXI4mslave2_SLAVE2_AWID" \
"AWADDR:DSP_AXI4mslave2_SLAVE2_AWADDR" \
"AWLEN:DSP_AXI4mslave2_SLAVE2_AWLEN" \
"AWSIZE:DSP_AXI4mslave2_SLAVE2_AWSIZE" \
"AWBURST:DSP_AXI4mslave2_SLAVE2_AWBURST" \
"AWLOCK:DSP_AXI4mslave2_SLAVE2_AWLOCK" \
"AWCACHE:DSP_AXI4mslave2_SLAVE2_AWCACHE" \
"AWPROT:DSP_AXI4mslave2_SLAVE2_AWPROT" \
"AWQOS:DSP_AXI4mslave2_SLAVE2_AWQOS" \
"AWREGION:DSP_AXI4mslave2_SLAVE2_AWREGION" \
"AWUSER:DSP_AXI4mslave2_SLAVE2_AWUSER" \
"AWVALID:DSP_AXI4mslave2_SLAVE2_AWVALID" \
"AWREADY:DSP_AXI4mslave2_SLAVE2_AWREADY" \
"WDATA:DSP_AXI4mslave2_SLAVE2_WDATA" \
"WSTRB:DSP_AXI4mslave2_SLAVE2_WSTRB" \
"WLAST:DSP_AXI4mslave2_SLAVE2_WLAST" \
"WUSER:DSP_AXI4mslave2_SLAVE2_WUSER" \
"WVALID:DSP_AXI4mslave2_SLAVE2_WVALID" \
"WREADY:DSP_AXI4mslave2_SLAVE2_WREADY" \
"BID:DSP_AXI4mslave2_SLAVE2_BID" \
"BRESP:DSP_AXI4mslave2_SLAVE2_BRESP" \
"BUSER:DSP_AXI4mslave2_SLAVE2_BUSER" \
"BVALID:DSP_AXI4mslave2_SLAVE2_BVALID" \
"BREADY:DSP_AXI4mslave2_SLAVE2_BREADY" \
"ARID:DSP_AXI4mslave2_SLAVE2_ARID" \
"ARADDR:DSP_AXI4mslave2_SLAVE2_ARADDR" \
"ARLEN:DSP_AXI4mslave2_SLAVE2_ARLEN" \
"ARSIZE:DSP_AXI4mslave2_SLAVE2_ARSIZE" \
"ARBURST:DSP_AXI4mslave2_SLAVE2_ARBURST" \
"ARLOCK:DSP_AXI4mslave2_SLAVE2_ARLOCK" \
"ARCACHE:DSP_AXI4mslave2_SLAVE2_ARCACHE" \
"ARPROT:DSP_AXI4mslave2_SLAVE2_ARPROT" \
"ARQOS:DSP_AXI4mslave2_SLAVE2_ARQOS" \
"ARREGION:DSP_AXI4mslave2_SLAVE2_ARREGION" \
"ARUSER:DSP_AXI4mslave2_SLAVE2_ARUSER" \
"ARVALID:DSP_AXI4mslave2_SLAVE2_ARVALID" \
"ARREADY:DSP_AXI4mslave2_SLAVE2_ARREADY" \
"RID:DSP_AXI4mslave2_SLAVE2_RID" \
"RDATA:DSP_AXI4mslave2_SLAVE2_RDATA" \
"RRESP:DSP_AXI4mslave2_SLAVE2_RRESP" \
"RLAST:DSP_AXI4mslave2_SLAVE2_RLAST" \
"RUSER:DSP_AXI4mslave2_SLAVE2_RUSER" \
"RVALID:DSP_AXI4mslave2_SLAVE2_RVALID" \
"RREADY:DSP_AXI4mslave2_SLAVE2_RREADY" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"DSP_AXI4mslave2" "FIC0_INITIATOR:AXI4mslave2" }

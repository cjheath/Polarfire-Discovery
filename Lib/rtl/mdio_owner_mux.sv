// mdio_owner_mux.sv
//
// Shares one MDIO bus between the fabric (a phy_eeprom driver) and the MSS Ethernet
// controller. Without a request the MSS side is connected. The fabric side is
// connected, and fabric_grant_o goes high, on the clock after fabric_request_i and
// select_fabric_i are both high. The grant lasts until fabric_request_i drops,
// whatever select_fabric_i does in between. While the fabric holds the bus, the MSS
// side sees an idle bus (mdio_i high) and nothing it drives reaches the PHY.
// The mux cannot tell whether the MSS side is in the middle of a frame when it
// switches. The software that sets select_fabric_i must have the MSS Ethernet
// controller idle first.

module mdio_owner_mux (
  input  logic    clk_i,
  input  logic    rst_ni,
  mdio_if.bus     fabric,
  mdio_if.bus     mss,
  mdio_if.manager pads,
  input  logic    fabric_request_i,
  input  logic    select_fabric_i,
  output logic    fabric_grant_o
);

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      fabric_grant_o <= 1'b0;
    end else if (!fabric_request_i) begin
      fabric_grant_o <= 1'b0;
    end else if (select_fabric_i) begin
      fabric_grant_o <= 1'b1;
    end
  end

  assign pads.mdc     = fabric_grant_o ? fabric.mdc     : mss.mdc;
  assign pads.mdio_o  = fabric_grant_o ? fabric.mdio_o  : mss.mdio_o;
  assign pads.mdio_oe = fabric_grant_o ? fabric.mdio_oe : mss.mdio_oe;

  assign fabric.mdio_i = fabric_grant_o ? pads.mdio_i : 1'b1;
  assign mss.mdio_i    = fabric_grant_o ? 1'b1        : pads.mdio_i;

endmodule

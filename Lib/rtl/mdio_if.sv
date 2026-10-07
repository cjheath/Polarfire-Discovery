// mdio_if.sv
//
// This interface is the two-wire management bus of an Ethernet PHY, with the data line split into
// input, output and output-enable. The manager modport is the station manager that
// drives mdc; the bus modport is the view from whatever carries the signals.

interface mdio_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic mdc;
  logic mdio_i;
  logic mdio_o;
  logic mdio_oe;

  modport manager (output mdc, mdio_o, mdio_oe, input  mdio_i);
  modport bus     (input  mdc, mdio_o, mdio_oe, output mdio_i);

endinterface

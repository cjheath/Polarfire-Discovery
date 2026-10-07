// dip_switch_if.sv
//
// This interface carries a bank of DIP switches. Bit n of on is 1 when switch n is in its ON position,
// whatever the board's logic level. The value is synchronous to the clock of
// the module on the source modport.

interface dip_switch_if #(
  parameter int unsigned Count = 8
);
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic [Count-1:0] on;

  modport source (output on);
  modport sink   (input  on);

endinterface

// led_if.sv
//
// This interface carries a row of LEDs. Bit n of lit is 1 when LED n is lit, whatever the board's
// drive polarity. The module on the source modport owns the LEDs.

interface led_if #(
  parameter int unsigned Count = 8
);
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic [Count-1:0] lit;

  modport source (output lit);
  modport sink   (input  lit);

endinterface

// i2c_if.sv
//
// This interface is an I2C bus as a controller sees it, with each line split into
// input, output and output-enable. The lines are open drain: a controller pulls a line low with
// oe = 1 and o = 0, and releases it with oe = 0 or o = 1. The bus modport is the
// view from whatever carries the signals.

interface i2c_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic scl_i;
  logic scl_o;
  logic scl_oe;
  logic sda_i;
  logic sda_o;
  logic sda_oe;

  modport controller (output scl_o, scl_oe, sda_o, sda_oe, input  scl_i, sda_i);
  modport bus        (input  scl_o, scl_oe, sda_o, sda_oe, output scl_i, sda_i);

endinterface

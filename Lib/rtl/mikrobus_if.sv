// mikrobus_if.sv
//
// This interface is a mikroBUS socket (MIKROE specification), named from the host's
// side. The spi,
// i2c, uart and gpio modports each give a group of the signals to one module, and
// the pads modport is the view of the pad buffers. Directions are the host's:
//   spi    sck, mosi and cs are outputs, miso an input
//   i2c    scl and sda are open drain, split into _i, _o and _oe
//   uart   tx is an output and rx an input; tx goes to the click board's receiver
//   gpio   rst and pwm are outputs; an and irq are inputs (irq is the INT pin;
//          its polarity is the click board's)
// The an pin is an analog input on a microcontroller. Here it is a digital input.

interface mikrobus_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic an;
  logic rst;
  logic cs;
  logic sck;
  logic miso;
  logic mosi;
  logic pwm;
  logic irq;
  logic rx;
  logic tx;
  logic scl_i;
  logic scl_o;
  logic scl_oe;
  logic sda_i;
  logic sda_o;
  logic sda_oe;

  modport spi  (output sck, mosi, cs, input  miso);
  modport i2c  (output scl_o, scl_oe, sda_o, sda_oe, input  scl_i, sda_i);
  modport uart (output tx, input  rx);
  modport gpio (output rst, pwm, input  an, irq);
  modport pads (input  sck, mosi, cs, scl_o, scl_oe, sda_o, sda_oe, tx, rst, pwm,
                output miso, scl_i, sda_i, rx, an, irq);

endinterface

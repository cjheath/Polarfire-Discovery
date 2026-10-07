// rpi_header_if.sv
//
// This interface carries the 28 GPIO pins of a Raspberry Pi 40-pin header, indexed by BCM GPIO number, each
// split into input, output and output-enable. A board may connect only some of the
// pins to the fabric: the modules that use this interface take an Owned mask of the
// pins that exist, and an unowned pin reads as 0.

interface rpi_header_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic [27:0] gpio_i;
  logic [27:0] gpio_o;
  logic [27:0] gpio_oe;

  modport fabric (output gpio_o, gpio_oe, input  gpio_i);
  modport pads   (input  gpio_o, gpio_oe, output gpio_i);

endinterface

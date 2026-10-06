// rpi_header_i2c.sv
//
// Maps an i2c_if onto an I2C bus of the Raspberry Pi header: Bus 1 is GPIO2 (SDA) and
// GPIO3 (SCL), and Bus 0 is the HAT identification bus on GPIO0 (SDA) and GPIO1 (SCL).
// The header pins are plain three-wire pins, so a line is pulled low with output
// enable high and output low, and released with output enable low. The module drives
// only its own bits of gpio_o and gpio_oe. Elaboration stops if the pins are not in
// Owned.

module rpi_header_i2c
  import rpi_header_pkg::*;
#(
  parameter logic [27:0] Owned = '1,
  parameter int unsigned Bus   = 1
) (
  input  logic [27:0] gpio_i,
  output logic [27:0] gpio_o,
  output logic [27:0] gpio_oe,
  i2c_if.bus          i2c
);

  if (Bus > 1) begin : g_bad_bus
    $error("rpi_header_i2c: Bus must be 0 or 1");
  end

  localparam int unsigned SdaPin = (Bus == 1) ? I2c1Sda : Id0Sda;
  localparam int unsigned SclPin = (Bus == 1) ? I2c1Scl : Id0Scl;
  localparam logic [27:0] Needed = (28'd1 << SdaPin) | (28'd1 << SclPin);

  if ((Owned & Needed) != Needed) begin : g_not_owned
    $error("rpi_header_i2c: I2C bus %0d needs pins that this board does not give the fabric", Bus);
  end

  always_comb begin
    gpio_o  = '0;
    gpio_oe = '0;
    gpio_oe[SdaPin] = i2c.sda_oe && !i2c.sda_o;
    gpio_oe[SclPin] = i2c.scl_oe && !i2c.scl_o;
  end

  assign i2c.sda_i = gpio_i[SdaPin];
  assign i2c.scl_i = gpio_i[SclPin];

  logic [27:0] unused_inputs;
  assign unused_inputs = gpio_i;

endmodule

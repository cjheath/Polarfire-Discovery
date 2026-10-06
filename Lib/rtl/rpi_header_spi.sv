// rpi_header_spi.sv
//
// Maps an spi_if onto the SPI pins of the Raspberry Pi header: Port 0 is the main SPI
// (GPIO11 clock, GPIO10 mosi, GPIO9 miso, GPIO8 and GPIO7 chip selects) and Port 1
// the auxiliary SPI (GPIO21, GPIO20, GPIO19, chip selects GPIO18, GPIO17 and GPIO16).
// Selects is the NumSelects of the spi_if. The module drives only its own bits of
// gpio_o and gpio_oe, so you combine the vectors of several modules with OR.
// Elaboration stops if the pins are not all in Owned.

module rpi_header_spi
  import rpi_header_pkg::*;
#(
  parameter logic [27:0] Owned   = '1,
  parameter int unsigned Port    = 0,
  parameter int unsigned Selects = 1
) (
  input  logic [27:0] gpio_i,
  output logic [27:0] gpio_o,
  output logic [27:0] gpio_oe,
  spi_if.bus          spi
);

  localparam int unsigned SclkPin = (Port == 0) ? Spi0Sclk : Spi1Sclk;
  localparam int unsigned MosiPin = (Port == 0) ? Spi0Mosi : Spi1Mosi;
  localparam int unsigned MisoPin = (Port == 0) ? Spi0Miso : Spi1Miso;
  localparam int unsigned Ce0Pin  = (Port == 0) ? Spi0Ce0  : Spi1Ce0;
  localparam int unsigned Ce1Pin  = (Port == 0) ? Spi0Ce1  : Spi1Ce1;
  localparam int unsigned Ce2Pin  = Spi1Ce2;
  localparam int unsigned MaxSelects = (Port == 0) ? 2 : 3;

  // The spi_if you connect must have Selects chip selects.
  // synthesis translate_off
  initial begin
    if ($bits(spi.cs_n) != Selects) begin
      $error("rpi_header_spi: Selects is %0d but the spi_if has %0d", Selects, $bits(spi.cs_n));
    end
  end
  // synthesis translate_on

  if (Port > 1) begin : g_bad_port
    $error("rpi_header_spi: Port must be 0 or 1");
  end
  if (Selects > MaxSelects) begin : g_too_many_selects
    $error("rpi_header_spi: SPI port %0d has %0d chip selects, the spi_if has %0d",
           Port, MaxSelects, Selects);
  end

  localparam logic [27:0] Needed =
      (28'd1 << SclkPin) | (28'd1 << MosiPin) | (28'd1 << MisoPin) |
      ((Selects > 0) ? (28'd1 << Ce0Pin) : 28'd0) |
      ((Selects > 1) ? (28'd1 << Ce1Pin) : 28'd0) |
      ((Selects > 2) ? (28'd1 << Ce2Pin) : 28'd0);

  if ((Owned & Needed) != Needed) begin : g_not_owned
    $error("rpi_header_spi: SPI port %0d needs pins that this board does not give the fabric", Port);
  end

  always_comb begin
    gpio_o  = '0;
    gpio_oe = '0;
    gpio_o[SclkPin]  = spi.sclk;
    gpio_oe[SclkPin] = 1'b1;
    gpio_o[MosiPin]  = spi.mosi;
    gpio_oe[MosiPin] = 1'b1;
    if (Selects > 0) begin
      gpio_o[Ce0Pin]  = spi.cs_n[0];
      gpio_oe[Ce0Pin] = 1'b1;
    end
    if (Selects > 1) begin
      gpio_o[Ce1Pin]  = spi.cs_n[Selects > 1 ? 1 : 0];
      gpio_oe[Ce1Pin] = 1'b1;
    end
    if (Selects > 2) begin
      gpio_o[Ce2Pin]  = spi.cs_n[Selects > 2 ? 2 : 0];
      gpio_oe[Ce2Pin] = 1'b1;
    end
  end

  assign spi.miso = gpio_i[MisoPin];

  logic [27:0] unused_inputs;
  assign unused_inputs = gpio_i;

endmodule

// spi_if.sv
//
// This interface is an SPI bus. The controller modport is the master: it drives sclk, mosi and the
// active-low chip selects cs_n, and reads miso. The bus modport is the view
// from whatever carries the signals.

interface spi_if #(
  parameter int unsigned NumSelects = 1
);
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic                  sclk;
  logic                  mosi;
  logic                  miso;
  logic [NumSelects-1:0] cs_n;

  modport controller (output sclk, mosi, cs_n, input  miso);
  modport bus        (input  sclk, mosi, cs_n, output miso);

endinterface

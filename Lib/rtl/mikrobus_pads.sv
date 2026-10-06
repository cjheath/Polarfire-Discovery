// mikrobus_pads.sv
//
// Joins a mikrobus_if to the pad signals of the FPGA. The SCL and SDA pads are
// open drain: they are pulled low when the output enable is high and the output low,
// and float otherwise, so the board's pull-ups bring them high.

module mikrobus_pads (
  mikrobus_if.pads socket,
  input  logic     an_pad_i,
  output logic     rst_pad_o,
  output logic     cs_pad_o,
  output logic     sck_pad_o,
  input  logic     miso_pad_i,
  output logic     mosi_pad_o,
  output logic     pwm_pad_o,
  input  logic     int_pad_i,
  input  logic     rx_pad_i,
  output logic     tx_pad_o,
  inout  wire      scl_pad_io,
  inout  wire      sda_pad_io
);

  assign rst_pad_o  = socket.rst;
  assign cs_pad_o   = socket.cs;
  assign sck_pad_o  = socket.sck;
  assign mosi_pad_o = socket.mosi;
  assign pwm_pad_o  = socket.pwm;
  assign tx_pad_o   = socket.tx;

  assign socket.an    = an_pad_i;
  assign socket.miso  = miso_pad_i;
  assign socket.irq = int_pad_i;
  assign socket.rx    = rx_pad_i;

  assign scl_pad_io = (socket.scl_oe && !socket.scl_o) ? 1'b0 : 1'bz;
  assign sda_pad_io = (socket.sda_oe && !socket.sda_o) ? 1'b0 : 1'bz;
  assign socket.scl_i = scl_pad_io;
  assign socket.sda_i = sda_pad_io;

endmodule

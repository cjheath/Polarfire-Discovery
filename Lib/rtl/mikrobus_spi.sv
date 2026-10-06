// mikrobus_spi.sv
//
// Connects an spi_if to the SPI pins of a mikroBUS socket. The socket has one chip
// select, so the spi_if has one.

module mikrobus_spi (
  spi_if.bus       spi,
  mikrobus_if.spi  socket
);

  assign socket.sck  = spi.sclk;
  assign socket.mosi = spi.mosi;
  assign socket.cs   = spi.cs_n[0];
  assign spi.miso    = socket.miso;

endmodule

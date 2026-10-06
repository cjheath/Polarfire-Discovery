// mikrobus_uart.sv
//
// Connects a uart_if to the RX and TX pins of a mikroBUS socket. The names are the
// host's: uart.txd goes out on the socket's TX pin and uart.rxd comes in on RX.

module mikrobus_uart (
  uart_if.bus       uart,
  mikrobus_if.uart  socket
);

  assign socket.tx = uart.txd;
  assign uart.rxd  = socket.rx;

endmodule

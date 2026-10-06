// rpi_header_uart.sv
//
// Maps a uart_if onto the Raspberry Pi header's UART0: GPIO14 is the transmit pin and
// GPIO15 the receive pin. The module drives only its own bits of gpio_o and gpio_oe.
// Elaboration stops if the pins are not in Owned.

module rpi_header_uart
  import rpi_header_pkg::*;
#(
  parameter logic [27:0] Owned = '1
) (
  input  logic [27:0] gpio_i,
  output logic [27:0] gpio_o,
  output logic [27:0] gpio_oe,
  uart_if.bus         uart
);

  localparam logic [27:0] Needed = (28'd1 << Uart0Txd) | (28'd1 << Uart0Rxd);

  if ((Owned & Needed) != Needed) begin : g_not_owned
    $error("rpi_header_uart: UART0 needs pins that this board does not give the fabric");
  end

  always_comb begin
    gpio_o  = '0;
    gpio_oe = '0;
    gpio_o[Uart0Txd]  = uart.txd;
    gpio_oe[Uart0Txd] = 1'b1;
  end

  assign uart.rxd = gpio_i[Uart0Rxd];

  logic [27:0] unused_inputs;
  assign unused_inputs = gpio_i;

endmodule

// UART_BYTE_RECEIVER.sv
//
// Reads one byte at a time from COREUART's parallel interface and presents it
// with a valid/accept handshake. UART_IF uses it for every byte the host
// sends (AN5165/DemoHardware.md section 3, "The wire protocol").
//
// COREUART interface contract:
//   - uart_rx_ready_i goes high when a received byte is waiting on
//     uart_rx_data_i.
//   - Pulsing uart_read_strobe_no low tells COREUART the byte has been read,
//     and uart_rx_ready_i then falls one or more clocks later.
//
// The module holds the strobe low until uart_rx_ready_i has fallen, so it
// never reads the same byte twice and does not depend on how many clocks the
// UART takes to clear the ready flag.

module UART_BYTE_RECEIVER (
  input  logic       clk_i,
  input  logic       rst_ni,

  // COREUART parallel interface.
  input  logic [7:0] uart_rx_data_i,
  input  logic       uart_rx_ready_i,
  output logic       uart_read_strobe_no,

  // Byte handshake with the consumer. rx_valid_o stays high until the
  // consumer pulses rx_accept_i; only then does the module look for the next
  // byte.
  output logic       rx_valid_o,
  output logic [7:0] rx_data_o,
  input  logic       rx_accept_i
);

  typedef enum logic [1:0] {
    StWaitForByte,      // idle: look for uart_rx_ready_i
    StClearUartFlag,    // strobe low until uart_rx_ready_i falls
    StHoldForConsumer   // rx_valid_o high until rx_accept_i
  } state_e;

  state_e     state_q, state_d;
  logic [7:0] data_q, data_d;

  always_comb begin
    state_d = state_q;
    data_d  = data_q;

    unique case (state_q)
      StWaitForByte: begin
        if (uart_rx_ready_i) begin
          data_d  = uart_rx_data_i;
          state_d = StClearUartFlag;
        end
      end

      StClearUartFlag: begin
        if (!uart_rx_ready_i) begin
          state_d = StHoldForConsumer;
        end
      end

      StHoldForConsumer: begin
        if (rx_accept_i) begin
          state_d = StWaitForByte;
        end
      end

      default: state_d = StWaitForByte;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= StWaitForByte;
      data_q  <= '0;
    end else begin
      state_q <= state_d;
      data_q  <= data_d;
    end
  end

  assign uart_read_strobe_no = (state_q != StClearUartFlag);
  assign rx_valid_o          = (state_q == StHoldForConsumer);
  assign rx_data_o           = data_q;

endmodule

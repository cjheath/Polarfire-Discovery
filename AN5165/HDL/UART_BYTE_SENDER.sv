// UART_BYTE_SENDER.sv
//
// Writes one byte at a time to COREUART's parallel interface. UART_IF uses it
// for every byte it sends to the host (AN5165/DemoHardware.md section 3).
//
// COREUART interface contract:
//   - uart_tx_ready_i is high while COREUART can accept a byte.
//   - Holding uart_write_strobe_no low with a byte on uart_tx_data_o writes
//     that byte; uart_tx_ready_i then falls to show the byte was taken.
//
// The module drives the strobe and data together once the UART is ready, keeps
// them steady until uart_tx_ready_i falls, then releases the strobe and
// reports send_done_o for one clock. The data bus stays valid while the
// strobe is low.

module UART_BYTE_SENDER (
  input  logic       clk_i,
  input  logic       rst_ni,

  // COREUART parallel interface.
  input  logic       uart_tx_ready_i,
  output logic [7:0] uart_tx_data_o,
  output logic       uart_write_strobe_no,

  // Request/done handshake with the producer. Hold send_request_i and
  // send_data_i steady until send_done_o pulses.
  input  logic       send_request_i,
  input  logic [7:0] send_data_i,
  output logic       send_done_o
);

  typedef enum logic [1:0] {
    StIdle,           // wait for a request
    StWaitUartReady,  // wait for COREUART to be able to take a byte
    StWriteByte,      // strobe low until COREUART takes the byte
    StDone            // one clock of send_done_o
  } state_e;

  state_e     state_q, state_d;
  logic [7:0] data_q, data_d;

  always_comb begin
    state_d = state_q;
    data_d  = data_q;

    unique case (state_q)
      StIdle: begin
        if (send_request_i) begin
          data_d  = send_data_i;
          state_d = StWaitUartReady;
        end
      end

      StWaitUartReady: begin
        if (uart_tx_ready_i) begin
          state_d = StWriteByte;
        end
      end

      StWriteByte: begin
        if (!uart_tx_ready_i) begin
          state_d = StDone;
        end
      end

      StDone: state_d = StIdle;

      default: state_d = StIdle;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= StIdle;
      data_q  <= '0;
    end else begin
      state_q <= state_d;
      data_q  <= data_d;
    end
  end

  assign uart_tx_data_o       = data_q;
  assign uart_write_strobe_no = (state_q != StWriteByte);
  assign send_done_o          = (state_q == StDone);

endmodule

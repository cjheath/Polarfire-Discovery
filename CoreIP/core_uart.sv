// core_uart.sv
//
// This UART has COREUART's parallel (non-FIFO) interface in the configuration
// the AN5165 design uses: 8 data bits, no parity, one stop bit, least
// significant bit first. AN5165.hdl/DemoHardware.md section 3,
// AN5165.hdl/UART_BYTE_RECEIVER.sv and AN5165.hdl/UART_BYTE_SENDER.sv describe
// how the design uses the interface.
//
// Bit time
//   bit_clocks_i sets the clocks per serial bit, so you can set the baud rate
//   at run time. For COREUART's divider values it is
//   16 * (BAUD_VAL + 1) + 2 * BAUD_VAL_FRACTION. The board's 115,207 baud from
//   a 200 MHz clock needs 1736.
//
// Receive
//   The serial input is synchronised with two flops. A start bit is checked at
//   the middle of its bit time and each data bit and the stop bit is sampled
//   at its middle. At the stop bit rx_ready_o rises with the byte on
//   rx_data_o. If rx_ready_o is high from an unread byte, the new byte
//   is dropped and rx_overflow_o is set. A stop bit that reads low sets
//   rx_framing_error_o. A low read_strobe_ni with rx_ready_o high reads the
//   byte; rx_ready_o then falls RxClearClocks clock edges after the first edge
//   that sees the strobe (1 means at that edge).
//
// Transmit
//   tx_ready_o is high when the transmit holding register is empty. A low
//   write_strobe_ni with tx_ready_o high writes tx_data_i: COREUART takes the
//   data on the TxAcceptClocks-th edge that sees the strobe (the data must stay
//   steady until then) and tx_ready_o falls. When the shifter is free the
//   byte moves into it and tx_ready_o rises again. With HoldingRegister 0,
//   tx_ready_o instead stays low until the whole byte has been sent.
//
// The defaults respond after 3 clocks, because the original AN5165 RTL needs
// at least 2 (AN5165.hdl/README.md, "Problems in the original RTL").

module core_uart #(
  parameter bit          HoldingRegister = 1'b1,
  parameter int unsigned RxClearClocks   = 3,
  parameter int unsigned TxAcceptClocks  = 3
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  input  logic [17:0] bit_clocks_i,

  // Serial lines.
  input  logic        serial_rx_i,
  output logic        serial_tx_o,

  // Parallel interface, receive side.
  output logic [7:0]  rx_data_o,
  output logic        rx_ready_o,
  input  logic        read_strobe_ni,
  output logic        rx_overflow_o,
  output logic        rx_framing_error_o,

  // Parallel interface, transmit side.
  input  logic [7:0]  tx_data_i,
  output logic        tx_ready_o,
  input  logic        write_strobe_ni
);

  // --------------------------------------------------------------------------
  // Receiver.
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    StRxIdle,       // wait for a start bit
    StRxStartBit,   // wait to the middle of the start bit
    StRxDataBits,   // sample 8 data bits
    StRxStopBit     // sample the stop bit and deliver the byte
  } rx_state_e;

  rx_state_e   rx_state_q, rx_state_d;
  logic [1:0]  rx_sync_q;               // [1] is the synchronised line
  logic [17:0] rx_clock_count_q, rx_clock_count_d;
  logic [2:0]  rx_bit_count_q, rx_bit_count_d;
  logic [7:0]  rx_shift_q, rx_shift_d;
  logic [7:0]  rx_data_q, rx_data_d;
  logic        rx_ready_q, rx_ready_d;
  logic        rx_overflow_q, rx_overflow_d;
  logic        rx_framing_error_q, rx_framing_error_d;
  logic [7:0]  rx_clear_count_q, rx_clear_count_d;   // edges left before rx_ready falls

  logic        read_strobe;
  logic        rx_line;
  logic [17:0] half_bit_clocks;

  assign read_strobe     = !read_strobe_ni;
  assign rx_line         = rx_sync_q[1];
  assign half_bit_clocks = bit_clocks_i >> 1;

  always_comb begin
    rx_state_d         = rx_state_q;
    rx_clock_count_d   = rx_clock_count_q;
    rx_bit_count_d     = rx_bit_count_q;
    rx_shift_d         = rx_shift_q;
    rx_data_d          = rx_data_q;
    rx_ready_d         = rx_ready_q;
    rx_overflow_d      = rx_overflow_q;
    rx_framing_error_d = rx_framing_error_q;
    rx_clear_count_d   = rx_clear_count_q;

    // Reading the byte clears rx_ready_o after RxClearClocks edges.
    if (rx_clear_count_q != 0) begin
      rx_clear_count_d = rx_clear_count_q - 1'b1;
      if (rx_clear_count_q == 1) begin
        rx_ready_d = 1'b0;
      end
    end else if (read_strobe && rx_ready_q) begin
      if (RxClearClocks <= 1) begin
        rx_ready_d = 1'b0;
      end else begin
        rx_clear_count_d = 8'(RxClearClocks - 1);
      end
    end

    unique case (rx_state_q)
      StRxIdle: begin
        if (!rx_line) begin
          rx_clock_count_d = 18'd1;
          rx_state_d       = StRxStartBit;
        end
      end

      // A start bit that has gone high again by its middle was a glitch.
      StRxStartBit: begin
        if (rx_clock_count_q == half_bit_clocks) begin
          rx_clock_count_d = 18'd1;
          rx_bit_count_d   = '0;
          rx_state_d       = rx_line ? StRxIdle : StRxDataBits;
        end else begin
          rx_clock_count_d = rx_clock_count_q + 1'b1;
        end
      end

      StRxDataBits: begin
        if (rx_clock_count_q == bit_clocks_i) begin
          rx_clock_count_d = 18'd1;
          rx_shift_d       = {rx_line, rx_shift_q[7:1]};
          if (rx_bit_count_q == 3'd7) begin
            rx_state_d = StRxStopBit;
          end else begin
            rx_bit_count_d = rx_bit_count_q + 1'b1;
          end
        end else begin
          rx_clock_count_d = rx_clock_count_q + 1'b1;
        end
      end

      StRxStopBit: begin
        if (rx_clock_count_q == bit_clocks_i) begin
          rx_framing_error_d = !rx_line;
          if (rx_ready_q) begin
            rx_overflow_d = 1'b1;
          end else begin
            rx_data_d  = rx_shift_q;
            rx_ready_d = 1'b1;
          end
          rx_state_d = StRxIdle;
        end else begin
          rx_clock_count_d = rx_clock_count_q + 1'b1;
        end
      end

      default: rx_state_d = StRxIdle;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rx_state_q         <= StRxIdle;
      rx_sync_q          <= 2'b11;
      rx_clock_count_q   <= '0;
      rx_bit_count_q     <= '0;
      rx_shift_q         <= '0;
      rx_data_q          <= '0;
      rx_ready_q         <= 1'b0;
      rx_overflow_q      <= 1'b0;
      rx_framing_error_q <= 1'b0;
      rx_clear_count_q   <= '0;
    end else begin
      rx_sync_q          <= {rx_sync_q[0], serial_rx_i};
      rx_state_q         <= rx_state_d;
      rx_clock_count_q   <= rx_clock_count_d;
      rx_bit_count_q     <= rx_bit_count_d;
      rx_shift_q         <= rx_shift_d;
      rx_data_q          <= rx_data_d;
      rx_ready_q         <= rx_ready_d;
      rx_overflow_q      <= rx_overflow_d;
      rx_framing_error_q <= rx_framing_error_d;
      rx_clear_count_q   <= rx_clear_count_d;
    end
  end

  assign rx_data_o          = rx_data_q;
  assign rx_ready_o         = rx_ready_q;
  assign rx_overflow_o      = rx_overflow_q;
  assign rx_framing_error_o = rx_framing_error_q;

  // --------------------------------------------------------------------------
  // Transmitter.
  // --------------------------------------------------------------------------
  logic        holding_full_q, holding_full_d;
  logic [7:0]  holding_q, holding_d;
  logic        shifting_q, shifting_d;
  logic [9:0]  frame_q, frame_d;               // start, 8 data bits, stop; bit 0 goes first
  logic [17:0] tx_clock_count_q, tx_clock_count_d;
  logic [3:0]  tx_bit_count_q, tx_bit_count_d;
  logic [7:0]  tx_accept_count_q, tx_accept_count_d;
  logic        write_strobe;

  assign write_strobe = !write_strobe_ni && tx_ready_o;

  // The holding register is empty, and, without one, the shifter is idle too.
  assign tx_ready_o = HoldingRegister ? !holding_full_q : (!holding_full_q && !shifting_q);

  always_comb begin
    holding_full_d    = holding_full_q;
    holding_d         = holding_q;
    shifting_d        = shifting_q;
    frame_d           = frame_q;
    tx_clock_count_d  = tx_clock_count_q;
    tx_bit_count_d    = tx_bit_count_q;
    tx_accept_count_d = tx_accept_count_q;

    // A write is taken on the TxAcceptClocks-th edge that sees the strobe.
    if (write_strobe) begin
      if (32'(tx_accept_count_q) + 32'd1 >= TxAcceptClocks) begin
        holding_d         = tx_data_i;
        holding_full_d    = 1'b1;
        tx_accept_count_d = '0;
      end else begin
        tx_accept_count_d = tx_accept_count_q + 1'b1;
      end
    end else begin
      tx_accept_count_d = '0;
    end

    if (!shifting_q) begin
      // Move a waiting byte into the shifter.
      if (holding_full_q) begin
        frame_d          = {1'b1, holding_q, 1'b0};
        shifting_d       = 1'b1;
        holding_full_d   = 1'b0;
        tx_clock_count_d = 18'd1;
        tx_bit_count_d   = '0;
      end
    end else if (tx_clock_count_q == bit_clocks_i) begin
      tx_clock_count_d = 18'd1;
      if (tx_bit_count_q == 4'd9) begin
        shifting_d = 1'b0;
      end else begin
        tx_bit_count_d = tx_bit_count_q + 1'b1;
      end
    end else begin
      tx_clock_count_d = tx_clock_count_q + 1'b1;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      holding_full_q    <= 1'b0;
      holding_q         <= '0;
      shifting_q        <= 1'b0;
      frame_q           <= '1;
      tx_clock_count_q  <= '0;
      tx_bit_count_q    <= '0;
      tx_accept_count_q <= '0;
    end else begin
      holding_full_q    <= holding_full_d;
      holding_q         <= holding_d;
      shifting_q        <= shifting_d;
      frame_q           <= frame_d;
      tx_clock_count_q  <= tx_clock_count_d;
      tx_bit_count_q    <= tx_bit_count_d;
      tx_accept_count_q <= tx_accept_count_d;
    end
  end

  assign serial_tx_o = shifting_q ? frame_q[tx_bit_count_q] : 1'b1;

endmodule

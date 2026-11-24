// COREUART_C0.sv  (simulation model)
//
// This is a behavioural model of the COREUART core in the configuration AN5165
// uses: 8 data bits, no parity, one stop bit, parallel (non-FIFO) interface.
//
// On the receive side, serial data arrives on RX. When a byte is complete RXRDY
// rises with the byte on DATA_OUT. A low OEN pulse reads the byte, and RXRDY
// then falls on the next clock.
//
// On the transmit side, TXRDY is high when the transmit holding register is
// empty. A low WEN with TXRDY high writes DATA_IN into it, and TXRDY falls. When the
// transmit shifter is free the byte moves into it, TXRDY rises again and the
// byte goes out on TX. Setting HoldingRegister to 0 makes TXRDY stay low for
// the whole byte time instead, which is the most conservative behaviour.
//
// The response latencies of the real core are not documented, and the original
// RTL works only if they are at least a few clocks (AN5165.hdl/README.md).
// Two parameters set them:
//   RxClearClocks   clock edges from the first one that sees OEN low to the
//                   edge where RXRDY falls (1 means RXRDY falls at that edge).
//   TxAcceptClocks  clock edges from the first one that sees WEN low to the
//                   edge where COREUART takes DATA_IN and TXRDY falls. DATA_IN
//                   is read at the last of those edges.
//
// The bit time is 16 * (BAUD_VAL + 1) + 2 * BAUD_VAL_FRACTION clocks: BAUD_VAL
// 107 and fraction 4 give 1736 clocks, 115,207 baud from a 200 MHz clock.
// AN5165.hdl/DemoHardware.md section 2 explains the numbers. The simulation uses a small
// BAUD_VAL so a run finishes in a reasonable time.

module COREUART_C0 #(
  parameter bit          HoldingRegister = 1'b1,
  parameter int unsigned RxClearClocks   = 3,
  parameter int unsigned TxAcceptClocks  = 3
) (
  input  logic        CLK,
  input  logic        RESET_N,
  input  logic        BIT8,             // unused: always 8 data bits
  input  logic        CSN,              // chip select, active low
  input  logic        ODD_N_EVEN,       // unused: no parity
  input  logic        PARITY_EN,        // unused: no parity
  input  logic [12:0] BAUD_VAL,
  input  logic [2:0]  BAUD_VAL_FRACTION,
  input  logic [7:0]  DATA_IN,          // byte to transmit
  output logic [7:0]  DATA_OUT,         // received byte
  input  logic        OEN,              // read strobe, active low
  input  logic        WEN,              // write strobe, active low
  input  logic        RX,
  output logic        TX,
  output logic        RXRDY,
  output logic        TXRDY,
  output logic        OVERFLOW,
  output logic        PARITY_ERR,
  output logic        FRAMING_ERR
);

  // Clocks per serial bit.
  int unsigned bit_clocks;
  always_comb begin
    bit_clocks = 16 * (int'(BAUD_VAL) + 1) + 2 * int'(BAUD_VAL_FRACTION);
  end

  assign PARITY_ERR = 1'b0;

  // --------------------------------------------------------------------------
  // Receiver.
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    RxIdle,
    RxStartBit,
    RxDataBits,
    RxStopBit
  } rx_state_e;

  rx_state_e   rx_state_q;
  logic [1:0]  rx_sync_q;          // [1] is the synchronised line
  int unsigned rx_clock_count_q;
  int unsigned rx_bit_count_q;
  logic [7:0]  rx_shift_q;
  logic        read_strobe;
  int unsigned rx_clear_count_q;   // edges left before RXRDY falls; 0 = idle

  assign read_strobe = !CSN && !OEN;

  always_ff @(posedge CLK or negedge RESET_N) begin
    if (!RESET_N) begin
      rx_state_q       <= RxIdle;
      rx_sync_q        <= 2'b11;
      rx_clock_count_q <= 0;
      rx_bit_count_q   <= 0;
      rx_shift_q       <= '0;
      rx_clear_count_q <= 0;
      DATA_OUT         <= '0;
      RXRDY            <= 1'b0;
      OVERFLOW         <= 1'b0;
      FRAMING_ERR      <= 1'b0;
    end else begin
      rx_sync_q <= {rx_sync_q[0], RX};

      if (rx_clear_count_q != 0) begin
        rx_clear_count_q <= rx_clear_count_q - 1;
        if (rx_clear_count_q == 1) begin
          RXRDY <= 1'b0;
        end
      end else if (read_strobe && RXRDY) begin
        if (RxClearClocks <= 1) begin
          RXRDY <= 1'b0;
        end else begin
          rx_clear_count_q <= RxClearClocks - 1;
        end
      end

      unique case (rx_state_q)
        RxIdle: begin
          if (!rx_sync_q[1]) begin
            rx_clock_count_q <= 1;
            rx_state_q       <= RxStartBit;
          end
        end

        // Wait half a bit to the middle of the start bit.
        RxStartBit: begin
          if (rx_clock_count_q == bit_clocks / 2) begin
            rx_clock_count_q <= 1;
            rx_bit_count_q   <= 0;
            rx_state_q       <= rx_sync_q[1] ? RxIdle : RxDataBits;
          end else begin
            rx_clock_count_q <= rx_clock_count_q + 1;
          end
        end

        RxDataBits: begin
          if (rx_clock_count_q == bit_clocks) begin
            rx_clock_count_q <= 1;
            rx_shift_q       <= {rx_sync_q[1], rx_shift_q[7:1]};   // LSB first
            if (rx_bit_count_q == 7) begin
              rx_state_q <= RxStopBit;
            end else begin
              rx_bit_count_q <= rx_bit_count_q + 1;
            end
          end else begin
            rx_clock_count_q <= rx_clock_count_q + 1;
          end
        end

        RxStopBit: begin
          if (rx_clock_count_q == bit_clocks) begin
            FRAMING_ERR <= !rx_sync_q[1];
            if (RXRDY) begin
              OVERFLOW <= 1'b1;          // previous byte was never read
            end else begin
              DATA_OUT <= rx_shift_q;
              RXRDY    <= 1'b1;
            end
            rx_state_q <= RxIdle;
          end else begin
            rx_clock_count_q <= rx_clock_count_q + 1;
          end
        end

        default: rx_state_q <= RxIdle;
      endcase
    end
  end

  // --------------------------------------------------------------------------
  // Transmitter.
  // --------------------------------------------------------------------------
  logic        holding_full_q;
  logic [7:0]  holding_q;
  logic        shifting_q;
  logic [9:0]  frame_q;            // start bit, 8 data bits, stop bit; bit 0 first
  int unsigned tx_clock_count_q;
  int unsigned tx_bit_count_q;
  logic        write_strobe;
  int unsigned tx_accept_count_q;  // edges since the write strobe was first seen

  assign write_strobe = !CSN && !WEN && TXRDY;

  // TXRDY follows the holding register, or the whole transmitter when
  // HoldingRegister is 0.
  assign TXRDY = HoldingRegister ? !holding_full_q : (!holding_full_q && !shifting_q);

  always_ff @(posedge CLK or negedge RESET_N) begin
    if (!RESET_N) begin
      holding_full_q   <= 1'b0;
      holding_q        <= '0;
      shifting_q       <= 1'b0;
      frame_q          <= '1;
      tx_clock_count_q <= 0;
      tx_bit_count_q   <= 0;
      tx_accept_count_q <= 0;
    end else begin
      if (write_strobe) begin
        if (tx_accept_count_q + 1 >= TxAcceptClocks) begin
          holding_q         <= DATA_IN;
          holding_full_q    <= 1'b1;
          tx_accept_count_q <= 0;
        end else begin
          tx_accept_count_q <= tx_accept_count_q + 1;
        end
      end else begin
        tx_accept_count_q <= 0;
      end

      if (!shifting_q) begin
        if (holding_full_q) begin
          frame_q          <= {1'b1, holding_q, 1'b0};
          shifting_q       <= 1'b1;
          holding_full_q   <= 1'b0;
          tx_clock_count_q <= 1;
          tx_bit_count_q   <= 0;
        end
      end else if (tx_clock_count_q == bit_clocks) begin
        tx_clock_count_q <= 1;
        if (tx_bit_count_q == 9) begin
          shifting_q <= 1'b0;
        end else begin
          tx_bit_count_q <= tx_bit_count_q + 1;
        end
      end else begin
        tx_clock_count_q <= tx_clock_count_q + 1;
      end
    end
  end

  assign TX = shifting_q ? frame_q[tx_bit_count_q] : 1'b1;

  wire unused_inputs = &{1'b0, BIT8, ODD_N_EVEN, PARITY_EN};

endmodule

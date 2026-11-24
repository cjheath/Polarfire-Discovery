// COREUART_C0.sv  (compatibility wrapper)
//
// This wrapper presents core_uart under the module and port names Libero
// generates for COREUART, so AN5165.hdl/ can use it in place of
// CoreIP/model/COREUART_C0.sv. The ports follow AN5165.hdl/DemoHardware.md
// section 3: DATA_IN is the byte to transmit, DATA_OUT is the received byte,
// OEN and WEN are active-low strobes, and CSN is the chip select. The
// wrapper accepts BIT8, ODD_N_EVEN and PARITY_EN and ignores them, because
// the core always has 8 data bits and no parity.

module COREUART_C0 #(
  parameter bit          HoldingRegister = 1'b1,
  parameter int unsigned RxClearClocks   = 3,
  parameter int unsigned TxAcceptClocks  = 3
) (
  input  logic        CLK,
  input  logic        RESET_N,
  input  logic        BIT8,
  input  logic        CSN,
  input  logic        ODD_N_EVEN,
  input  logic        PARITY_EN,
  input  logic [12:0] BAUD_VAL,
  input  logic [2:0]  BAUD_VAL_FRACTION,
  input  logic [7:0]  DATA_IN,
  output logic [7:0]  DATA_OUT,
  input  logic        OEN,
  input  logic        WEN,
  input  logic        RX,
  output logic        TX,
  output logic        RXRDY,
  output logic        TXRDY,
  output logic        OVERFLOW,
  output logic        PARITY_ERR,
  output logic        FRAMING_ERR
);

  // Clocks per bit: 16 * (BAUD_VAL + 1) + 2 * BAUD_VAL_FRACTION.
  logic [17:0] bit_clocks;
  assign bit_clocks = {BAUD_VAL + 14'd1, 4'd0} + {14'd0, BAUD_VAL_FRACTION, 1'b0};

  core_uart #(
    .HoldingRegister(HoldingRegister),
    .RxClearClocks  (RxClearClocks),
    .TxAcceptClocks (TxAcceptClocks)
  ) u_core (
    .clk_i             (CLK),
    .rst_ni            (RESET_N),
    .bit_clocks_i      (bit_clocks),
    .serial_rx_i       (RX),
    .serial_tx_o       (TX),
    .rx_data_o         (DATA_OUT),
    .rx_ready_o        (RXRDY),
    .read_strobe_ni    (OEN | CSN),
    .rx_overflow_o     (OVERFLOW),
    .rx_framing_error_o(FRAMING_ERR),
    .tx_data_i         (DATA_IN),
    .tx_ready_o        (TXRDY),
    .write_strobe_ni   (WEN | CSN)
  );

  assign PARITY_ERR = 1'b0;

  wire unused_inputs = &{1'b0, BIT8, ODD_N_EVEN, PARITY_EN};

endmodule

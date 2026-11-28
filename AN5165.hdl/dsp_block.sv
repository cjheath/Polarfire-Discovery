// dsp_block.sv
//
// This module is the DSP port as one block for the Libero SmartDesign of the base design (make ref-build DSP=yes in ../Board). It holds
// everything that PFSOC_DSP_SHARED_TOP needs around it: the clock generator for the cores (200 MHz and 25 MHz from the 50 MHz reference
// pad), a reset for the cores' clock, the demo's COREUART, and the multiplexer that gives the FTDI channel D pins (W21 and Y21) either to
// the demo's UART or to the MSS's MMUART_0, which the base design connects to the same pins.
//
// The APB side is the flat slave of CoreAPB3's slot (see hub_block.sv). After reset the demo owns the cores and the pins; when software
// takes the cores (dsp_access.sv, OWNER), the pins go to MMUART_0, and they come back with the cores. UartMux = 0 leaves the pins on
// MMUART_0 always: the demo's UART is then not connected to anything, and software owns the pins whatever OWNER says. StreamFft = 1 adds
// the streaming FFT (COREFFT_S0) to the shared top.
//
// DSP_CCC is a copy of the AN5165 design's PF_CCC_C0 (Board/dsp/hdl.tcl generates it under that name, so that it cannot clash with the
// base design's own PF_CCC_C0), and COREUART_C0 is the AN5165 design's. Nothing here simulates in Verilator: make -C ../Apps/dsp/vendor_sim
// runs it in ModelSim.

module dsp_block #(
  parameter bit UartMux   = 1'b1,
  parameter bit StreamFft = 1'b0
) (
  input  logic        PCLK,
  input  logic        PRESETN,
  input  logic [31:0] PADDR,
  input  logic        PSEL,
  input  logic        PENABLE,
  input  logic        PWRITE,
  input  logic [31:0] PWDATA,
  output logic [31:0] PRDATA,
  output logic        PREADY,
  output logic        PSLVERR,

  input  logic        REF_CLK_I,        // the 50 MHz reference pad
  input  logic        PAD_RX_I,         // FTDI channel D, towards the FPGA
  output logic        PAD_TX_O,         // FTDI channel D, away from the FPGA
  input  logic        MSS_TX_I,         // MMUART_0 transmit
  output logic        MSS_RX_O,         // MMUART_0 receive
  output logic        IRQ_O
);

  // --------------------------------------------------------------------------
  // Clocks and the cores' reset: asserted as soon as the bus is in reset or the PLL is not locked, released in step with the clock.
  // --------------------------------------------------------------------------
  logic clk, slow_clk, pll_lock, ref_clk_global;

  CLKINT u_reference_buffer (.A(REF_CLK_I), .Y(ref_clk_global));

  DSP_CCC u_clocks (
    .REF_CLK_0         (ref_clk_global),
    .PLL_POWERDOWN_N_0 (1'b1),
    .OUT0_FABCLK_0     (clk),
    .OUT1_FABCLK_0     (slow_clk),
    .PLL_LOCK_0        (pll_lock));

  logic reset_meta_q, reset_nq, reset_request_n;
  assign reset_request_n = PRESETN && pll_lock;
  always_ff @(posedge clk or negedge reset_request_n) begin
    if (!reset_request_n) begin
      reset_meta_q <= 1'b0;
      reset_nq     <= 1'b0;
    end else begin
      reset_meta_q <= 1'b1;
      reset_nq     <= reset_meta_q;
    end
  end

  // --------------------------------------------------------------------------
  // The demo's UART: COREUART at 115200 baud from the 200 MHz clock, as in the AN5165 design.
  // --------------------------------------------------------------------------
  logic [7:0] uart_rx_data, uart_tx_data;
  logic       uart_rx_ready, uart_tx_ready, uart_read_strobe_n, uart_write_strobe_n;
  logic       uart_tx_line, demo_rx_line;
  logic       linux_owns;

  logic unused_uart_flags;
  logic uart_overflow, uart_parity_error, uart_framing_error;
  assign unused_uart_flags = &{1'b0, uart_overflow, uart_parity_error, uart_framing_error};

  COREUART_C0 u_uart (
    .CLK               (clk),
    .RESET_N           (reset_nq),
    .BIT8              (1'b1),
    .CSN               (1'b0),
    .ODD_N_EVEN        (1'b0),
    .PARITY_EN         (1'b0),
    .BAUD_VAL          (13'b0000001101011),
    .BAUD_VAL_FRACTION (3'b100),
    .OEN               (uart_read_strobe_n),
    .WEN               (uart_write_strobe_n),
    .DATA_IN           (uart_tx_data),
    .DATA_OUT          (uart_rx_data),
    .RX                (demo_rx_line),
    .TX                (uart_tx_line),
    .RXRDY             (uart_rx_ready),
    .TXRDY             (uart_tx_ready),
    .OVERFLOW          (uart_overflow),
    .PARITY_ERR        (uart_parity_error),
    .FRAMING_ERR       (uart_framing_error));

  // --------------------------------------------------------------------------
  // The pin multiplexer: software's side has the MSS, the demo's side has the COREUART. The line to the MSS idles high.
  // --------------------------------------------------------------------------
  logic use_mss;
  assign use_mss      = (UartMux == 1'b0) || linux_owns;
  assign PAD_TX_O     = use_mss ? MSS_TX_I : uart_tx_line;
  assign MSS_RX_O     = use_mss ? PAD_RX_I : 1'b1;
  assign demo_rx_line = use_mss ? 1'b1 : PAD_RX_I;

  // --------------------------------------------------------------------------
  // The cores, the demo's logic and the register window.
  // --------------------------------------------------------------------------
  logic unused_address_bits;
  assign unused_address_bits = ^PADDR[31:8];

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10), .StreamFft(StreamFft)) u_dsp (
    .clk_i                (clk),
    .slow_clk_i           (slow_clk),
    .rst_ni               (reset_nq),
    .uart_rx_data_i       (uart_rx_data),
    .uart_rx_ready_i      (uart_rx_ready),
    .uart_read_strobe_no  (uart_read_strobe_n),
    .uart_tx_ready_i      (uart_tx_ready),
    .uart_tx_data_o       (uart_tx_data),
    .uart_write_strobe_no (uart_write_strobe_n),
    .pclk_i               (PCLK),
    .presetn_i            (PRESETN),
    .paddr_i              (PADDR[7:0]),
    .psel_i               (PSEL),
    .penable_i            (PENABLE),
    .pwrite_i             (PWRITE),
    .pwdata_i             (PWDATA),
    .prdata_o             (PRDATA),
    .pready_o             (PREADY),
    .pslverr_o            (PSLVERR),
    .irq_o                (IRQ_O),
    .linux_owns_o         (linux_owns));

endmodule

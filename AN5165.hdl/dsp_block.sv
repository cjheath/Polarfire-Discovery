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
  parameter bit StreamFft = 1'b0,
  parameter bit DmaPort   = 1'b0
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
  output logic        IRQ_O,

  // The AXI4 slave window for the DMA controller (the interconnect's slave 2, at 0x6002_0000), on the FIC0 clock. Its signals not named in
  // dsp_dma_port are unused. With DmaPort = 0 they do nothing.
  input  logic        AXI_ACLK,
  input  logic        AXI_ARESETN,
  input  logic [8:0]   AXI_AWID,
  input  logic [37:0]  AXI_AWADDR,
  input  logic [7:0]   AXI_AWLEN,
  input  logic [2:0]   AXI_AWSIZE,
  input  logic [1:0]   AXI_AWBURST,
  input  logic [1:0]   AXI_AWLOCK,
  input  logic [3:0]   AXI_AWCACHE,
  input  logic [2:0]   AXI_AWPROT,
  input  logic [3:0]   AXI_AWQOS,
  input  logic [3:0]   AXI_AWREGION,
  input  logic [0:0]   AXI_AWUSER,
  input  logic         AXI_AWVALID,
  output logic         AXI_AWREADY,
  input  logic [31:0]  AXI_WDATA,
  input  logic [3:0]   AXI_WSTRB,
  input  logic         AXI_WLAST,
  input  logic [0:0]   AXI_WUSER,
  input  logic         AXI_WVALID,
  output logic         AXI_WREADY,
  output logic [8:0]   AXI_BID,
  output logic [1:0]   AXI_BRESP,
  output logic [0:0]   AXI_BUSER,
  output logic         AXI_BVALID,
  input  logic         AXI_BREADY,
  input  logic [8:0]   AXI_ARID,
  input  logic [37:0]  AXI_ARADDR,
  input  logic [7:0]   AXI_ARLEN,
  input  logic [2:0]   AXI_ARSIZE,
  input  logic [1:0]   AXI_ARBURST,
  input  logic [1:0]   AXI_ARLOCK,
  input  logic [3:0]   AXI_ARCACHE,
  input  logic [2:0]   AXI_ARPROT,
  input  logic [3:0]   AXI_ARQOS,
  input  logic [3:0]   AXI_ARREGION,
  input  logic [0:0]   AXI_ARUSER,
  input  logic         AXI_ARVALID,
  output logic         AXI_ARREADY,
  output logic [8:0]   AXI_RID,
  output logic [31:0]  AXI_RDATA,
  output logic [1:0]   AXI_RRESP,
  output logic         AXI_RLAST,
  output logic [0:0]   AXI_RUSER,
  output logic         AXI_RVALID,
  input  logic         AXI_RREADY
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

  // The window decodes address bits 13 to 0 only; the other AXI signals carry nothing that it uses.
  assign AXI_BUSER = '0;
  assign AXI_RUSER = '0;
  logic unused_axi;
  assign unused_axi = &{1'b0, AXI_AWADDR[37:14], AXI_ARADDR[37:14], AXI_AWLOCK, AXI_AWCACHE, AXI_AWPROT, AXI_AWQOS, AXI_AWREGION, AXI_AWUSER, AXI_WUSER,
                        AXI_ARLOCK, AXI_ARCACHE, AXI_ARPROT, AXI_ARQOS, AXI_ARREGION, AXI_ARUSER};

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10), .StreamFft(StreamFft), .DmaPort(DmaPort), .IdBits(9)) u_dsp (
    .clk_i                (clk),
    .slow_clk_i           (slow_clk),
    .rst_ni               (reset_nq),
    .uart_rx_data_i       (uart_rx_data),
    .uart_rx_ready_i      (uart_rx_ready),
    .uart_read_strobe_no  (uart_read_strobe_n),
    .uart_tx_ready_i      (uart_tx_ready),
    .uart_tx_data_o       (uart_tx_data),
    .uart_write_strobe_no (uart_write_strobe_n),
    .aclk_i               (AXI_ACLK),
    .aresetn_i            (AXI_ARESETN),
    .awid_i(AXI_AWID), .awaddr_i(AXI_AWADDR[13:0]), .awlen_i(AXI_AWLEN), .awsize_i(AXI_AWSIZE), .awburst_i(AXI_AWBURST),
    .awvalid_i(AXI_AWVALID), .awready_o(AXI_AWREADY),
    .wdata_i(AXI_WDATA), .wstrb_i(AXI_WSTRB), .wlast_i(AXI_WLAST), .wvalid_i(AXI_WVALID), .wready_o(AXI_WREADY),
    .bid_o(AXI_BID), .bresp_o(AXI_BRESP), .bvalid_o(AXI_BVALID), .bready_i(AXI_BREADY),
    .arid_i(AXI_ARID), .araddr_i(AXI_ARADDR[13:0]), .arlen_i(AXI_ARLEN), .arsize_i(AXI_ARSIZE), .arburst_i(AXI_ARBURST),
    .arvalid_i(AXI_ARVALID), .arready_o(AXI_ARREADY),
    .rid_o(AXI_RID), .rdata_o(AXI_RDATA), .rresp_o(AXI_RRESP), .rlast_o(AXI_RLAST), .rvalid_o(AXI_RVALID), .rready_i(AXI_RREADY),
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

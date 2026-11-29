// dma_link_sim_top.sv
//
// This module is PFSOC_DSP_SHARED_TOP with the streaming FFT and the DMA window, the clone cores of ../../../../CoreIP, and a streaming FFT core that records what it is
// given (COREFFT_S0_capture.sv), for the C++ harness (dma_link_harness.cpp). The harness reads the recorded samples through peek_index_i and peek_data_o.

module dma_link_sim_top (
  input  logic        clk_i,
  input  logic        slow_clk_i,
  input  logic        rst_ni,

  input  logic        pclk_i,
  input  logic        presetn_i,
  input  logic [7:0]  paddr_i,
  input  logic        psel_i,
  input  logic        penable_i,
  input  logic        pwrite_i,
  input  logic [31:0] pwdata_i,
  output logic [31:0] prdata_o,
  output logic        pready_o,
  output logic        pslverr_o,
  output logic        irq_o,
  output logic        linux_owns_o,

  input  logic        aclk_i,
  input  logic        aresetn_i,
  input  logic [3:0]  awid_i,
  input  logic [13:0] awaddr_i,
  input  logic [7:0]  awlen_i,
  input  logic [2:0]  awsize_i,
  input  logic [1:0]  awburst_i,
  input  logic        awvalid_i,
  output logic        awready_o,
  input  logic [31:0] wdata_i,
  input  logic [3:0]  wstrb_i,
  input  logic        wlast_i,
  input  logic        wvalid_i,
  output logic        wready_o,
  output logic [3:0]  bid_o,
  output logic [1:0]  bresp_o,
  output logic        bvalid_o,
  input  logic        bready_i,
  input  logic [3:0]  arid_i,
  input  logic [13:0] araddr_i,
  input  logic [7:0]  arlen_i,
  input  logic [2:0]  arsize_i,
  input  logic [1:0]  arburst_i,
  input  logic        arvalid_i,
  output logic        arready_o,
  output logic [3:0]  rid_o,
  output logic [31:0] rdata_o,
  output logic [1:0]  rresp_o,
  output logic        rlast_o,
  output logic        rvalid_o,
  input  logic        rready_i,

  input  logic [11:0] peek_index_i,
  output logic [31:0] peek_data_o,
  output logic [12:0] captured_o,
  output logic [31:0] collisions_o
);

  logic        uart_read_strobe_no, uart_write_strobe_no;
  logic [7:0]  uart_tx_data_o;

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10), .StreamFft(1'b1), .DmaPort(1'b1)) u_top (
    .clk_i, .slow_clk_i, .rst_ni,
    .uart_rx_data_i(8'd0), .uart_rx_ready_i(1'b0), .uart_read_strobe_no, .uart_tx_ready_i(1'b1), .uart_tx_data_o, .uart_write_strobe_no,
    .pclk_i, .presetn_i, .paddr_i, .psel_i, .penable_i, .pwrite_i, .pwdata_i, .prdata_o, .pready_o, .pslverr_o, .irq_o, .linux_owns_o,
    .aclk_i, .aresetn_i,
    .awid_i, .awaddr_i, .awlen_i, .awsize_i, .awburst_i, .awvalid_i, .awready_o,
    .wdata_i, .wstrb_i, .wlast_i, .wvalid_i, .wready_o,
    .bid_o, .bresp_o, .bvalid_o, .bready_i,
    .arid_i, .araddr_i, .arlen_i, .arsize_i, .arburst_i, .arvalid_i, .arready_o,
    .rid_o, .rdata_o, .rresp_o, .rlast_o, .rvalid_o, .rready_i);

  assign peek_data_o = u_top.g_stream.u_stream_fft.log_q[peek_index_i];
  assign captured_o  = u_top.g_stream.u_stream_fft.count_q;

  // How often a bus access met a window access in the same clock (the bus's waited a clock).
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) collisions_o <= '0;
    else if (u_top.u_access.access_i && u_top.u_access.stream_use) collisions_o <= collisions_o + 32'd1;
  end

  logic unused;
  assign unused = &{1'b0, uart_read_strobe_no, uart_write_strobe_no, uart_tx_data_o};

endmodule

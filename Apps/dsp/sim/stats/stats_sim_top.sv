// stats_sim_top.sv
//
// This module is PFSOC_DSP_SHARED_TOP with the streaming FFT, the clone cores of ../../../../CoreIP, and a streaming FFT core that raises its overflow flag on demand
// (COREFFT_S0_overflow.sv), for the C++ harness (stats_harness.cpp). The window's AXI ports stay at 0: the harness uses the bus only.

module stats_sim_top (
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
  output logic        linux_owns_o
);

  logic        uart_read_strobe_no, uart_write_strobe_no;
  logic [7:0]  uart_tx_data_o;
  logic        awready, wready, bvalid, arready, rvalid, rlast;
  logic [3:0]  bid, rid;
  logic [1:0]  bresp, rresp;
  logic [31:0] rdata;

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10), .StreamFft(1'b1), .DmaPort(1'b0)) u_top (
    .clk_i, .slow_clk_i, .rst_ni,
    .uart_rx_data_i(8'd0), .uart_rx_ready_i(1'b0), .uart_read_strobe_no, .uart_tx_ready_i(1'b1), .uart_tx_data_o, .uart_write_strobe_no,
    .pclk_i, .presetn_i, .paddr_i, .psel_i, .penable_i, .pwrite_i, .pwdata_i, .prdata_o, .pready_o, .pslverr_o, .irq_o, .linux_owns_o,
    .aclk_i(1'b0), .aresetn_i(1'b0),
    .awid_i(4'd0), .awaddr_i(14'd0), .awlen_i(8'd0), .awsize_i(3'd0), .awburst_i(2'd0), .awvalid_i(1'b0), .awready_o(awready),
    .wdata_i(32'd0), .wstrb_i(4'd0), .wlast_i(1'b0), .wvalid_i(1'b0), .wready_o(wready),
    .bid_o(bid), .bresp_o(bresp), .bvalid_o(bvalid), .bready_i(1'b0),
    .arid_i(4'd0), .araddr_i(14'd0), .arlen_i(8'd0), .arsize_i(3'd0), .arburst_i(2'd0), .arvalid_i(1'b0), .arready_o(arready),
    .rid_o(rid), .rdata_o(rdata), .rresp_o(rresp), .rlast_o(rlast), .rvalid_o(rvalid), .rready_i(1'b0));

  logic unused;
  assign unused = &{1'b0, uart_read_strobe_no, uart_write_strobe_no, uart_tx_data_o, awready, wready, bvalid, arready, rvalid, rlast, bid, rid, bresp, rresp, rdata};

endmodule

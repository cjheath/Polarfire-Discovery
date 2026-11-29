// dma_port_sim_top.sv
//
// This module puts dsp_dma_port in front of two models of a stream port, for the C++ harness (dma_port_harness.cpp). A model keeps the
// register behaviour of dsp_fir_port and dsp_sfft_port that the bridge uses: a write to its sample word queues a sample, a read of its result word takes
// the oldest one (0 when there is none, 16 bits sign-extended for the FIR), each as a result at the clock after the access. A model counts the samples that it
// drops and the reads of an empty queue. The ports of this module are plain signals, which Verilator gives to C++.

/* verilator lint_off UNUSEDSIGNAL */
module stream_port_model #(
  parameter int unsigned Width      = 16,
  parameter logic [3:0]  SampleWord = 4'd6,
  parameter logic [3:0]  ResultWord = 4'd7
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        sel_i,
  input  logic        write_i,
  input  logic [3:0]  word_i,
  input  logic [31:0] wdata_i,   // bits above Width are ignored
  output logic [31:0] rdata_o,
  output logic        err_o,
  output logic [15:0] queued_o,
  output logic [31:0] dropped_o,
  output logic [31:0] underflows_o
);

  logic [Width-1:0] pop_data;
  logic [6:0]       level;
  logic             empty, full, push_dropped, pop_empty;
  logic             read_empty_q;
  logic             bad_q;

  wire push = sel_i && write_i && (word_i == SampleWord);
  wire pop  = sel_i && !write_i && (word_i == ResultWord);

  sync_fifo #(.Width(Width), .DepthLog2(6)) u_fifo (
    .clk_i, .rst_ni, .flush_i(1'b0),
    .push_i(push), .push_data_i(wdata_i[Width-1:0]), .pop_i(pop), .pop_data_o(pop_data),
    .level_o(level), .empty_o(empty), .full_o(full), .push_dropped_o(push_dropped), .pop_empty_o(pop_empty));

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      read_empty_q <= 1'b0;
      bad_q        <= 1'b0;
      dropped_o    <= '0;
      underflows_o <= '0;
    end else begin
      read_empty_q <= pop && empty;
      bad_q        <= sel_i && ((word_i != SampleWord && word_i != ResultWord) || (write_i && word_i == ResultWord) || (!write_i && word_i == SampleWord));
      if (push_dropped) dropped_o    <= dropped_o + 32'd1;
      if (pop_empty)    underflows_o <= underflows_o + 32'd1;
    end
  end

  assign queued_o = 16'(level);
  assign err_o    = bad_q;
  logic [31:0] value;
  if (Width == 16) begin : g_narrow
    assign value = {{16{pop_data[15]}}, pop_data};
  end else begin : g_wide
    assign value = 32'(pop_data);
  end
  assign rdata_o = read_empty_q ? 32'd0 : value;

endmodule
/* verilator lint_on UNUSEDSIGNAL */

module dma_port_sim_top (
  input  logic        aclk_i,
  input  logic        clk_i,
  input  logic        rst_ni,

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

  output logic [15:0] fir_queued_o,
  output logic [31:0] fir_dropped_o,
  output logic [31:0] fir_underflows_o,
  output logic [15:0] sfft_queued_o,
  output logic [31:0] sfft_dropped_o,
  output logic [31:0] sfft_underflows_o,
  output logic        error_o,
  input  logic        clear_error_i
);

  logic        sel, target, write;
  logic [3:0]  word;
  logic [31:0] wdata, rdata, fir_rdata, sfft_rdata;
  logic        err, fir_err, sfft_err;
  logic        target_d_q;

  dsp_dma_port #(.IdBits(4), .FifoDepthLog2(4)) u_dut (
    .aclk_i, .aresetn_i(rst_ni),
    .awid_i, .awaddr_i, .awlen_i, .awsize_i, .awburst_i, .awvalid_i, .awready_o,
    .wdata_i, .wstrb_i, .wlast_i, .wvalid_i, .wready_o,
    .bid_o, .bresp_o, .bvalid_o, .bready_i,
    .arid_i, .araddr_i, .arlen_i, .arsize_i, .arburst_i, .arvalid_i, .arready_o,
    .rid_o, .rdata_o, .rresp_o, .rlast_o, .rvalid_o, .rready_i,
    .clk_i, .rst_ni, .sel_o(sel), .target_o(target), .write_o(write), .word_o(word), .wdata_o(wdata),
    .rdata_i(rdata), .err_i(err), .pause_i(1'b0), .error_o, .clear_error_i);

  stream_port_model #(.Width(16), .SampleWord(4'd6), .ResultWord(4'd7)) u_fir (
    .clk_i, .rst_ni, .sel_i(sel && !target), .write_i(write), .word_i(word), .wdata_i(wdata), .rdata_o(fir_rdata), .err_o(fir_err),
    .queued_o(fir_queued_o), .dropped_o(fir_dropped_o), .underflows_o(fir_underflows_o));
  stream_port_model #(.Width(32), .SampleWord(4'd5), .ResultWord(4'd6)) u_sfft (
    .clk_i, .rst_ni, .sel_i(sel && target), .write_i(write), .word_i(word), .wdata_i(wdata), .rdata_o(sfft_rdata), .err_o(sfft_err),
    .queued_o(sfft_queued_o), .dropped_o(sfft_dropped_o), .underflows_o(sfft_underflows_o));

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) target_d_q <= 1'b0;
    else         target_d_q <= target;
  end
  assign rdata = target_d_q ? sfft_rdata : fir_rdata;
  assign err   = target_d_q ? sfft_err : fir_err;

endmodule

// dsp_dma_port.sv
//
// This module lets the DMA controller stream samples into the FIR and the streaming FFT, and results out of them, through an AXI4 slave
// window. A write beat to a window queues one sample, and a read beat takes one result, in the same way as a write to the SAMPLE register and a read of
// the RESULT register of the port (dsp_fir_port, dsp_sfft_port). The AXI side runs on aclk_i, the core side on clk_i, and the two clocks can have
// any relation.
//
// Windows, by address bits 13 to 12 (the address inside the window is ignored, so FIXED and INCR bursts do the same):
//
//    0   the FIR: a write queues the low 16 bits of the data as a sample, a read returns the oldest result (sign-extended to 32 bits)
//    1   the streaming FFT: a write queues a complex sample (imaginary part in bits 31 to 16), a read returns the oldest bin in the same form
//    2,3 no window: DECERR
//
// The window accepts 32-bit INCR and FIXED bursts of any length and one burst at a time in each direction. A burst of another size or type, or a
// write beat with a byte strobe other than 4'hF and 4'h0, gets SLVERR (a write beat like that is dropped), and nothing reaches the ports. A write beat with
// a byte strobe of 4'h0 writes nothing: the window accepts it and drops it.
//
// A write beat waits (WREADY low) only while the queue between the clocks is full, which clears at the rate of clk_i. A write into a port whose sample
// FIFO is full, and a read from a port whose result FIFO is empty, behave as the same access through the registers do: the port drops the
// sample, or returns 0, and sets SAMPLE_OVERRUN or RESULT_UNDERFLOW in its IRQ_STATUS. A burst never stalls on the port.
//
// The core side is a register access for each beat: sel_o, write_o and so on, for one clock, and the result at the next clock on rdata_i. Where
// this module shares the port with the APB path, the sharing logic must give this module the clock when sel_o is high. error_o is set when the
// port flags an access with err_i, and stays set until clear_error_i.
//
// pause_i holds back the next access for one clock: dsp_access raises it while a register access from the bus is arriving, so that the bus's access
// finds the port free at the next clock.
//
// Reset aclk_i's and clk_i's resets together, so that the pointers of the queues start equal.

/* verilator lint_off UNUSEDSIGNAL */
module dsp_dma_port #(
  parameter int unsigned IdBits        = 4,
  parameter int unsigned FifoDepthLog2 = 4    // beats queued in each direction between the clocks, as a power of 2; at least 2
) (
  input  logic              aclk_i,
  input  logic              aresetn_i,

  input  logic [IdBits-1:0] awid_i,
  input  logic [13:0]       awaddr_i,
  input  logic [7:0]        awlen_i,       // not used: WLAST ends a burst
  input  logic [2:0]        awsize_i,
  input  logic [1:0]        awburst_i,
  input  logic              awvalid_i,
  output logic              awready_o,

  input  logic [31:0]       wdata_i,
  input  logic [3:0]        wstrb_i,
  input  logic              wlast_i,
  input  logic              wvalid_i,
  output logic              wready_o,

  output logic [IdBits-1:0] bid_o,
  output logic [1:0]        bresp_o,
  output logic              bvalid_o,
  input  logic              bready_i,

  input  logic [IdBits-1:0] arid_i,
  input  logic [13:0]       araddr_i,
  input  logic [7:0]        arlen_i,
  input  logic [2:0]        arsize_i,
  input  logic [1:0]        arburst_i,
  input  logic              arvalid_i,
  output logic              arready_o,

  output logic [IdBits-1:0] rid_o,
  output logic [31:0]       rdata_o,
  output logic [1:0]        rresp_o,
  output logic              rlast_o,
  output logic              rvalid_o,
  input  logic              rready_i,

  input  logic              clk_i,
  input  logic              rst_ni,
  output logic              sel_o,
  output logic              target_o,       // 0 the FIR, 1 the streaming FFT
  output logic              write_o,
  output logic [3:0]        word_o,
  output logic [31:0]       wdata_o,
  input  logic [31:0]       rdata_i,
  input  logic              err_i,

  input  logic              pause_i,        // no access starts at the next clock (the bus's access takes it)
  output logic              error_o,
  input  logic              clear_error_i
);

  localparam int unsigned Depth = 1 << FifoDepthLog2;
  localparam logic [3:0]  WordFirSample  = 4'd6;
  localparam logic [3:0]  WordFirResult  = 4'd7;
  localparam logic [3:0]  WordSfftSample = 4'd5;
  localparam logic [3:0]  WordSfftResult = 4'd6;
  localparam logic [1:0]  Okay   = 2'b00;
  localparam logic [1:0]  SlvErr = 2'b10;
  localparam logic [1:0]  DecErr = 2'b11;
  // A burst's kind: 0 the FIR, 1 the streaming FFT, 2 an unsupported burst (SLVERR), 3 no window (DECERR)
  localparam logic [1:0]  KindSlvErr = 2'd2;
  localparam logic [1:0]  KindDecErr = 2'd3;

  function automatic logic [1:0] burst_kind(input logic [13:0] address, input logic [2:0] size, input logic [1:0] burst);
    if (address[13]) return KindDecErr;
    if (size != 3'd2 || burst == 2'b10 || burst == 2'b11) return KindSlvErr;
    return {1'b0, address[12]};
  endfunction

  // --- the queues between the clocks ---
  logic        wq_full, wq_empty, wq_push, wq_pop;
  logic [32:0] wq_in, wq_out;                 // {target, data}
  logic        rq_full, rq_empty, rq_push, rq_pop;
  logic [1:0]  rq_in, rq_out;                 // a read's kind
  logic        pq_full, pq_empty, pq_push, pq_pop;
  logic [33:0] pq_in, pq_out;                 // {resp, data}

  async_fifo #(.Width(33), .DepthLog2(FifoDepthLog2)) u_write_queue (
    .wclk_i(aclk_i), .wrst_ni(aresetn_i), .push_i(wq_push), .push_data_i(wq_in), .full_o(wq_full),
    .rclk_i(clk_i),  .rrst_ni(rst_ni),    .pop_i(wq_pop),   .pop_data_o(wq_out), .empty_o(wq_empty));
  async_fifo #(.Width(2), .DepthLog2(FifoDepthLog2)) u_read_request_queue (
    .wclk_i(aclk_i), .wrst_ni(aresetn_i), .push_i(rq_push), .push_data_i(rq_in), .full_o(rq_full),
    .rclk_i(clk_i),  .rrst_ni(rst_ni),    .pop_i(rq_pop),   .pop_data_o(rq_out), .empty_o(rq_empty));
  async_fifo #(.Width(34), .DepthLog2(FifoDepthLog2)) u_read_data_queue (
    .wclk_i(clk_i),  .wrst_ni(rst_ni),    .push_i(pq_push), .push_data_i(pq_in), .full_o(pq_full),
    .rclk_i(aclk_i), .rrst_ni(aresetn_i), .pop_i(pq_pop),   .pop_data_o(pq_out), .empty_o(pq_empty));

  // --- the write channel ---
  logic              aw_active_q;
  logic [1:0]        aw_kind_q;
  logic              w_bad_q;
  logic [IdBits-1:0] bid_q;
  logic              bvalid_q;
  logic [1:0]        bresp_q;

  assign awready_o = !aw_active_q && !bvalid_q;
  assign wready_o  = aw_active_q && !bvalid_q && (aw_kind_q[1] || !wq_full);
  assign wq_push   = wvalid_i && wready_o && !aw_kind_q[1] && (wstrb_i == 4'hF);
  assign wq_in     = {aw_kind_q[0], wdata_i};
  assign bid_o     = bid_q;
  assign bvalid_o  = bvalid_q;
  assign bresp_o   = bresp_q;

  always_ff @(posedge aclk_i or negedge aresetn_i) begin
    if (!aresetn_i) begin
      aw_active_q <= 1'b0;
      aw_kind_q   <= '0;
      w_bad_q     <= 1'b0;
      bid_q       <= '0;
      bvalid_q    <= 1'b0;
      bresp_q     <= Okay;
    end else begin
      if (bvalid_q && bready_i) bvalid_q <= 1'b0;
      if (awvalid_i && awready_o) begin
        aw_active_q <= 1'b1;
        aw_kind_q   <= burst_kind(awaddr_i, awsize_i, awburst_i);
        w_bad_q     <= 1'b0;
        bid_q       <= awid_i;
      end
      if (wvalid_i && wready_o) begin
        if (!aw_kind_q[1] && wstrb_i != 4'hF && wstrb_i != 4'h0) w_bad_q <= 1'b1;
        if (wlast_i) begin
          aw_active_q <= 1'b0;
          bvalid_q    <= 1'b1;
          bresp_q     <= (aw_kind_q == KindDecErr) ? DecErr : ((aw_kind_q == KindSlvErr || w_bad_q || (wstrb_i != 4'hF && wstrb_i != 4'h0)) ? SlvErr : Okay);
        end
      end
    end
  end

  // --- the read channel ---
  // The burst's reads go to the core side as requests, no more than the data queue can hold, and the results come back in order.
  logic              ar_active_q;
  logic [1:0]        ar_kind_q;
  logic [IdBits-1:0] ar_id_q;
  logic [7:0]        ar_len_q;
  logic [8:0]        ar_issue_left_q;     // requests still to send
  logic [7:0]        ar_beat_q;           // beats returned so far
  logic [FifoDepthLog2:0] outstanding_q;  // requests sent whose beat has not left on R

  assign arready_o = !ar_active_q;
  assign rq_in     = ar_kind_q;
  assign rq_push   = ar_active_q && (ar_issue_left_q != '0) && !rq_full && (outstanding_q < (FifoDepthLog2 + 1)'(Depth));
  assign rvalid_o  = ar_active_q && !pq_empty;
  assign rdata_o   = pq_out[31:0];
  assign rresp_o   = pq_out[33:32];
  assign rid_o     = ar_id_q;
  assign rlast_o   = (ar_beat_q == ar_len_q);
  assign pq_pop    = rvalid_o && rready_i;

  always_ff @(posedge aclk_i or negedge aresetn_i) begin
    if (!aresetn_i) begin
      ar_active_q     <= 1'b0;
      ar_kind_q       <= '0;
      ar_id_q         <= '0;
      ar_len_q        <= '0;
      ar_issue_left_q <= '0;
      ar_beat_q       <= '0;
      outstanding_q   <= '0;
    end else begin
      if (arvalid_i && arready_o) begin
        ar_active_q     <= 1'b1;
        ar_kind_q       <= burst_kind(araddr_i, arsize_i, arburst_i);
        ar_id_q         <= arid_i;
        ar_len_q        <= arlen_i;
        ar_issue_left_q <= {1'b0, arlen_i} + 9'd1;
        ar_beat_q       <= '0;
      end
      if (rq_push) ar_issue_left_q <= ar_issue_left_q - 9'd1;
      outstanding_q <= outstanding_q + (FifoDepthLog2 + 1)'(rq_push) - (FifoDepthLog2 + 1)'(pq_pop);
      if (pq_pop) begin
        ar_beat_q <= ar_beat_q + 8'd1;
        if (rlast_o) ar_active_q <= 1'b0;
      end
    end
  end

  // --- the core side: one register access for each beat, one beat a clock, writes and reads in turn ---
  logic        sel_q;
  logic        write_q;
  logic        target_q;
  logic [3:0]  word_q;
  logic [31:0] wdata_q;
  logic        write_inflight_q;     // a write went out last clock: err_i is for it
  logic        read_pending_q;       // a read request left the queue last clock, and is on sel_o now (or is an error beat with no access)
  logic [1:0]  read_kind_q;
  logic        read_result_q;        // the access of that read went out last clock: its result is on rdata_i now
  logic [1:0]  result_kind_q;
  logic        last_was_read_q;
  logic        error_q;

  wire pick_write = !pause_i && !wq_empty && (rq_empty || last_was_read_q);
  wire pick_read  = !pause_i && !rq_empty && !pick_write;
  assign wq_pop = pick_write;
  assign rq_pop = pick_read;

  assign pq_push = read_result_q;
  assign pq_in   = {result_kind_q[1] ? (result_kind_q[0] ? DecErr : SlvErr) : (err_i ? SlvErr : Okay),
                    result_kind_q[1] ? 32'd0 : rdata_i};

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      sel_q            <= 1'b0;
      write_q          <= 1'b0;
      target_q         <= 1'b0;
      word_q           <= '0;
      wdata_q          <= '0;
      write_inflight_q <= 1'b0;
      read_pending_q   <= 1'b0;
      read_kind_q      <= '0;
      read_result_q    <= 1'b0;
      result_kind_q    <= '0;
      last_was_read_q  <= 1'b0;
      error_q          <= 1'b0;
    end else begin
      sel_q            <= 1'b0;
      write_inflight_q <= sel_q && write_q;
      read_pending_q   <= 1'b0;
      read_result_q    <= read_pending_q;
      result_kind_q    <= read_kind_q;
      if (clear_error_i) error_q <= 1'b0;
      if ((write_inflight_q || (read_result_q && !result_kind_q[1])) && err_i) error_q <= 1'b1;
      if (pick_write) begin
        sel_q           <= 1'b1;
        write_q         <= 1'b1;
        target_q        <= wq_out[32];
        word_q          <= wq_out[32] ? WordSfftSample : WordFirSample;
        wdata_q         <= wq_out[31:0];
        last_was_read_q <= 1'b0;
      end else if (pick_read) begin
        read_pending_q  <= 1'b1;
        read_kind_q     <= rq_out;
        last_was_read_q <= 1'b1;
        if (!rq_out[1]) begin
          sel_q    <= 1'b1;
          write_q  <= 1'b0;
          target_q <= rq_out[0];
          word_q   <= rq_out[0] ? WordSfftResult : WordFirResult;
          wdata_q  <= '0;
        end
      end
    end
  end

  assign sel_o    = sel_q;
  assign target_o = target_q;
  assign write_o  = write_q;
  assign word_o   = word_q;
  assign wdata_o  = wdata_q;
  assign error_o  = error_q;

endmodule
/* verilator lint_on UNUSEDSIGNAL */

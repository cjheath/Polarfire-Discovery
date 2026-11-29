// core_fft_stream.sv
//
// This module is a 256-point FFT with the behaviour of the streaming CoreFFT (COREFFT_S0) of the DSP port: 16-bit data, 18-bit twiddles, a fixed scale of 1/512,
// frames that follow one another every 256 clocks, and the bins in natural order. It matches the core's outputs and its handshake pins clock for clock
// (CoreIP/stream_capture holds the capture of the core that the test compares it with, and CoreIP/model/corefft_stream.py describes the arithmetic).
//
// How it works
//   - start_i with ready_for_frame_o high starts a frame. The 256 samples are on the pins in the 256 clocks after start_i, one a clock, and the module stores them.
//   - It then runs four passes over the frame, one for each radix-2^2 section of the core, 64 clocks each: a clock takes the four samples of a group, adds and
//     subtracts them, rotates one by -j (+j for an inverse transform), multiplies the four results by their twiddles and cuts them to 16 bits, as the model does.
//     The passes move the frame between two work buffers, and the last one writes the frame's output buffer.
//   - 548 clocks after start_i, output_ready_o is high for one clock, and the next 256 clocks have bin_valid_o high with bins 0 to 255 on the outputs.
//   Frames can start every 256 clocks: two input buffers and two output buffers let a frame arrive while the one before it computes and the one before that leaves.
//
// Handshake (clock numbers are counted from the clock that samples start_i)
//   ready_for_frame_o (RFS) falls at 1 and rises at 255; a start is accepted from 256 clocks after the last one. After a reset it stays low while the twiddle tables load,
//   which takes InitSlowEdges clocks of slow_clk_i. reset_i (RST) ends a frame in progress and every frame in the module, and raises ready_for_frame_o at once.
//   clk_en_i low stops everything. overflow_o is the overflow flag of the frame whose bins are leaving; it never rises for 16-bit inputs.
//
// The module does not model REFRESH, which has no visible effect in the core.

module core_fft_stream #(
  // The twiddle tables load after a reset: the clock count of the kick, the number of rising edges of slow_clk_i that the load takes, and the clocks from the last one to RFS.
  parameter int unsigned InitKickClocks = 4,
  parameter int unsigned InitSlowEdges  = 345,
  parameter int unsigned InitTailClocks = 2
) (
  input  logic               clk_i,
  input  logic               rst_ni,            // asynchronous, active low (NGRST)
  input  logic               clk_en_i,          // CLKEN
  input  logic               reset_i,           // RST: synchronous
  input  logic               slow_clk_i,        // SLOWCLK, a clock of 1/8 the speed that the twiddle tables load at
  input  logic               start_i,           // START
  input  logic               inverse_i,         // INVERSE_STRM, taken at start_i
  input  logic signed [15:0] sample_re_i,
  input  logic signed [15:0] sample_im_i,
  output logic signed [15:0] bin_re_o,
  output logic signed [15:0] bin_im_o,
  output logic               bin_valid_o,       // DATAO_VALID
  output logic               output_ready_o,    // OUTP_READY
  output logic               overflow_o,        // OVFLOW_FLAG
  output logic               ready_for_frame_o  // RFS
);

  localparam int unsigned OutputLatency = 548;   // clocks from a start to output_ready_o

  // --- handshake ---
  logic        init_done_q;
  logic [2:0]  init_state_q;
  logic [3:0]  kick_count_q;
  logic [8:0]  slow_edges_q;
  logic [3:0]  tail_count_q;
  logic        slow_prev_q;
  logic        rfs_q;
  logic        can_start_q;
  logic [7:0]  count_n_q;

  localparam logic [2:0] InitKick = 3'd0, InitWaitSlow = 3'd1, InitLoad = 3'd2, InitTail = 3'd3, InitDone = 3'd4;

  wire slow_rise = slow_clk_i && !slow_prev_q;
  wire starti    = can_start_q && start_i;
  wire init_done_event = (init_state_q == InitTail) && (tail_count_q == 4'(InitTailClocks - 1));

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      init_state_q <= InitKick;
      kick_count_q <= '0;
      slow_edges_q <= '0;
      tail_count_q <= '0;
      slow_prev_q  <= 1'b0;
      init_done_q  <= 1'b0;
      rfs_q        <= 1'b0;
      can_start_q  <= 1'b0;
      count_n_q    <= '0;
    end else if (clk_en_i) begin
      slow_prev_q <= slow_clk_i;
      count_n_q   <= (starti || reset_i) ? 8'd0 : count_n_q + 8'd1;
      unique case (init_state_q)
        InitKick: begin
          kick_count_q <= kick_count_q + 4'd1;
          if (kick_count_q == 4'(InitKickClocks - 1)) init_state_q <= InitWaitSlow;
        end
        InitWaitSlow: begin
          if (slow_rise) begin
            slow_edges_q <= 9'd1;
            init_state_q <= InitLoad;
          end
        end
        InitLoad: begin
          if (slow_rise) begin
            slow_edges_q <= slow_edges_q + 9'd1;
            if (slow_edges_q == 9'(InitSlowEdges - 1)) begin
              init_state_q <= InitTail;
              tail_count_q <= '0;
            end
          end
        end
        InitTail: begin
          tail_count_q <= tail_count_q + 4'd1;
          if (tail_count_q == 4'(InitTailClocks - 1)) init_state_q <= InitDone;
        end
        default: ;
      endcase
      if (init_done_event) begin
        init_done_q <= 1'b1;
        rfs_q       <= 1'b1;
        can_start_q <= 1'b0;
      end
      if (init_done_q) begin
        if (reset_i) begin
          rfs_q       <= 1'b1;
          can_start_q <= 1'b0;
        end else if (starti) begin
          can_start_q <= 1'b0;
          rfs_q       <= 1'b0;
        end else begin
          if (rfs_q) can_start_q <= 1'b1;
          if (count_n_q == 8'd253) rfs_q <= 1'b1;
        end
      end
    end
  end

  assign ready_for_frame_o = rfs_q;

  // --- frame buffers ---
  logic [31:0] in_buf  [2][256];   // {imaginary, real} of the samples of a frame, in arrival order
  logic [31:0] mid_a   [256];
  logic [31:0] mid_b   [256];
  logic [31:0] out_buf [2][256];   // the results of the last section, in the section's own order

  // --- capture of a frame's samples ---
  logic        capturing_q;
  logic [7:0]  in_count_q;
  logic        cap_sel_q;          // the input buffer of the frame being captured, or captured last
  logic        cap_inverse_q;
  logic        comp_start_q;       // the capture of a frame ended at the last clock
  logic        pend_sel_q;
  logic        pend_inverse_q;

  // --- the passes ---
  logic        busy_q;
  logic [1:0]  sec_q;
  logic [5:0]  group_q;
  logic        comp_sel_q;
  logic        comp_inverse_q;
  logic        ov_acc_q;
  logic [1:0]  ov_frame_q;         // the overflow flag of the frame in each output buffer

  // The four samples of the group, their sums, and the results.
  logic [7:0]  quarter;
  logic [7:0]  group_n;
  logic [7:0]  group_base;
  logic [31:0] src_word [4];
  logic signed [15:0] xr [4];
  logic signed [15:0] xi [4];
  logic signed [19:0] twr [4];
  logic signed [19:0] twi [4];
  logic signed [15:0] cut_re [4];
  logic signed [15:0] cut_im [4];
  logic        cut_ov [4];
  logic [7:0]  out_index [4];

  // A section works on groups of four quarters of `quarter` samples (64, 16, 4 and 1): group_q counts the 64 groups of the pass, group_n is the place inside a quarter and
  // group_base the first sample of the group's 4 * quarter samples.
  logic [2:0] quarter_log2;
  always_comb begin
    quarter_log2 = 3'd6 - {sec_q, 1'b0};
    quarter      = 8'd1 << quarter_log2;
    group_n      = {2'b00, group_q} & (quarter - 8'd1);
    group_base   = 8'(({2'b00, group_q} >> quarter_log2) << (quarter_log2 + 3'd2));
  end

  always_comb begin
    for (int i = 0; i < 4; i++) begin
      logic [7:0] index;
      index = group_base + group_n + 8'(i) * quarter;
      unique case (sec_q)
        2'd0:    src_word[i] = in_buf[comp_sel_q][index];
        2'd1:    src_word[i] = mid_a[index];
        2'd2:    src_word[i] = mid_b[index];
        default: src_word[i] = mid_a[index];
      endcase
      xr[i] = signed'(src_word[i][15:0]);
      xi[i] = signed'(src_word[i][31:16]);
    end
  end

  for (genvar j = 0; j < 4; j++) begin : g_twiddle
    core_fft_stream_twiddle_rom u_rom (
      .section_i(sec_q), .position_i(8'(j) * quarter + group_n), .real_o(twr[j]), .imaginary_o(twi[j]));
  end

  // The results of the two butterflies, in the order that the section outputs them: o0, o2, o1, o3.
  logic signed [17:0] o_re [4];
  logic signed [17:0] o_im [4];
  always_comb begin
    logic signed [16:0] u0r, u0i, u1r, u1i, u2r, u2i, u3r, u3i, rr, ri;
    u0r = 17'(xr[0]) + 17'(xr[2]);   u0i = 17'(xi[0]) + 17'(xi[2]);
    u1r = 17'(xr[1]) + 17'(xr[3]);   u1i = 17'(xi[1]) + 17'(xi[3]);
    u2r = 17'(xr[0]) - 17'(xr[2]);   u2i = 17'(xi[0]) - 17'(xi[2]);
    u3r = 17'(xr[1]) - 17'(xr[3]);   u3i = 17'(xi[1]) - 17'(xi[3]);
    if (comp_inverse_q) begin rr = -u3i; ri = u3r; end    // times +j
    else                begin rr = u3i;  ri = -u3r; end   // times -j
    o_re[0] = 18'(u0r) + 18'(u1r);   o_im[0] = 18'(u0i) + 18'(u1i);
    o_re[1] = 18'(u0r) - 18'(u1r);   o_im[1] = 18'(u0i) - 18'(u1i);
    o_re[2] = 18'(u2r) + 18'(rr);    o_im[2] = 18'(u2i) + 18'(ri);
    o_re[3] = 18'(u2r) - 18'(rr);    o_im[3] = 18'(u2i) - 18'(ri);
  end

  // The cut of a product to 16 bits, by the section's scale field (3, 2, 2, 2): the product is shifted right by 16 bits and then by the field, the add of the
  // rounding wraps in 17 bits, and the bits above are dropped; overflow says that a dropped bit was significant.
  function automatic logic signed [15:0] cut_value(input logic signed [47:0] product, input logic [1:0] field);
    logic signed [31:0] h;
    logic        [16:0] sel;
    begin
      h         = 32'(product >>> 16);
      sel       = 17'(h >>> field);
      cut_value = signed'(16'((sel + 17'd1) >> 1));
    end
  endfunction

  function automatic logic cut_overflow(input logic signed [47:0] product, input logic [1:0] field);
    logic signed [31:0] above;
    begin
      above = 32'(product >>> (32 + 32'(field)));
      cut_overflow = (field != 2'd3) && (above != 32'sd0) && (above != -32'sd1);
    end
  endfunction

  always_comb begin
    for (int j = 0; j < 4; j++) begin
      logic signed [47:0] pr, pi_;
      logic signed [19:0] tr, ti;
      logic [1:0] field;
      tr = twr[j];
      ti = comp_inverse_q ? -twi[j] : twi[j];
      field = (sec_q == 2'd0) ? 2'd3 : 2'd2;
      pr = 48'(o_re[j]) * 48'(tr) - 48'(o_im[j]) * 48'(ti);
      pi_ = 48'(o_im[j]) * 48'(tr) + 48'(o_re[j]) * 48'(ti);
      cut_re[j] = cut_value(pr, field);
      cut_im[j] = cut_value(pi_, field);
      cut_ov[j] = cut_overflow(pr, field) || cut_overflow(pi_, field);
      out_index[j] = group_base + 8'(j) * quarter + group_n;
    end
  end

  wire last_group = (group_q == 6'd63);
  logic group_ov;
  always_comb group_ov = cut_ov[0] || cut_ov[1] || cut_ov[2] || cut_ov[3];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      capturing_q    <= 1'b0;
      in_count_q     <= '0;
      cap_sel_q      <= 1'b1;
      cap_inverse_q  <= 1'b0;
      comp_start_q   <= 1'b0;
      pend_sel_q     <= 1'b0;
      pend_inverse_q <= 1'b0;
      busy_q         <= 1'b0;
      sec_q          <= '0;
      group_q        <= '0;
      comp_sel_q     <= 1'b0;
      comp_inverse_q <= 1'b0;
      ov_acc_q       <= 1'b0;
      ov_frame_q     <= '0;
    end else if (clk_en_i) begin
      comp_start_q <= 1'b0;
      if (reset_i) begin
        capturing_q  <= 1'b0;
        busy_q       <= 1'b0;
        cap_sel_q    <= 1'b1;
        ov_frame_q   <= '0;
      end else begin
        // A start can come in the clock of the last sample of the frame before: that sample still belongs to the old frame.
        if (capturing_q) begin
          in_buf[cap_sel_q][in_count_q] <= {sample_im_i, sample_re_i};
          in_count_q <= in_count_q + 8'd1;
          if (in_count_q == 8'd255) begin
            capturing_q    <= 1'b0;
            comp_start_q   <= 1'b1;
            pend_sel_q     <= cap_sel_q;
            pend_inverse_q <= cap_inverse_q;
          end
        end
        if (starti) begin
          capturing_q   <= 1'b1;
          in_count_q    <= '0;
          cap_sel_q     <= !cap_sel_q;
          cap_inverse_q <= inverse_i;
        end
        if (busy_q) begin
          for (int j = 0; j < 4; j++) begin
            if (sec_q == 2'd3) out_buf[comp_sel_q][out_index[j]] <= {cut_im[j], cut_re[j]};
            else if (sec_q == 2'd1) mid_b[out_index[j]] <= {cut_im[j], cut_re[j]};
            else mid_a[out_index[j]] <= {cut_im[j], cut_re[j]};
          end
          ov_acc_q <= ov_acc_q || group_ov;
          if (last_group) begin
            group_q <= '0;
            if (sec_q == 2'd3) begin
              busy_q <= 1'b0;
              ov_frame_q[comp_sel_q] <= ov_acc_q || group_ov;
            end else begin
              sec_q <= sec_q + 2'd1;
            end
          end else begin
            group_q <= group_q + 6'd1;
          end
        end
        if (comp_start_q) begin
          busy_q         <= 1'b1;
          sec_q          <= '0;
          group_q        <= '0;
          comp_sel_q     <= pend_sel_q;
          comp_inverse_q <= pend_inverse_q;
          ov_acc_q       <= 1'b0;
        end
      end
    end
  end

  // --- output: 548 clocks after a start, one clock of output_ready_o, then 256 clocks of bins ---
  logic [OutputLatency-1:0] start_pipe_q;
  logic        dv_q;
  logic [7:0]  out_count_q;
  logic        out_sel_q;
  logic        overflow_q;
  logic signed [15:0] bin_re_q, bin_im_q;

  wire ordy = start_pipe_q[OutputLatency-1];

  // The position in the last section's output of bin b: the base-4 digits k0..k3 of b (low digit first) sit at digits j0..j3 of the position (high digit first),
  // with j = 0, 2, 1, 3 for k = 0, 1, 2, 3.
  function automatic logic [7:0] position_of_bin(input logic [7:0] b);
    logic [1:0] k [4];
    logic [1:0] j [4];
    begin
      for (int s = 0; s < 4; s++) begin
        k[s] = 2'((b >> (2 * s)) & 8'd3);
        j[s] = (k[s] == 2'd1) ? 2'd2 : (k[s] == 2'd2) ? 2'd1 : k[s];
      end
      position_of_bin = {j[0], j[1], j[2], j[3]};
    end
  endfunction

  logic       sel_now;
  logic [7:0] bin_now;
  always_comb begin
    sel_now = ordy ? !out_sel_q : out_sel_q;
    bin_now = ordy ? 8'd0 : out_count_q + 8'd1;
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      start_pipe_q <= '0;
      dv_q         <= 1'b0;
      out_count_q  <= '0;
      out_sel_q    <= 1'b1;
      overflow_q   <= 1'b0;
      bin_re_q     <= '0;
      bin_im_q     <= '0;
    end else if (clk_en_i) begin
      if (reset_i) begin
        start_pipe_q <= '0;
        dv_q         <= 1'b0;
        out_sel_q    <= 1'b1;
        overflow_q   <= 1'b0;
      end else begin
        start_pipe_q <= {start_pipe_q[OutputLatency-2:0], starti};
        if (ordy) begin
          dv_q        <= 1'b1;
          out_count_q <= '0;
          out_sel_q   <= !out_sel_q;
          overflow_q  <= ov_frame_q[sel_now];
        end else if (dv_q) begin
          if (out_count_q == 8'd255) dv_q <= 1'b0;
          out_count_q <= out_count_q + 8'd1;
        end
        if (ordy || dv_q) begin
          bin_re_q <= signed'(out_buf[sel_now][position_of_bin(bin_now)][15:0]);
          bin_im_q <= signed'(out_buf[sel_now][position_of_bin(bin_now)][31:16]);
        end
      end
    end
  end

  assign bin_re_o       = bin_re_q;
  assign bin_im_o       = bin_im_q;
  assign bin_valid_o    = dv_q;
  assign output_ready_o = ordy;
  assign overflow_o     = overflow_q;

endmodule

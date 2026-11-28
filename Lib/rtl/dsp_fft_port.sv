// dsp_fft_port.sv
//
// This is the register side of a 256-point FFT core (CoreFFT) for software that owns the core. A FIFO of complex samples feeds the core and
// a FIFO of complex bins takes its output. All of it runs on the clock of the core.
//
// Registers, by word number:
//
//    0 CONTROL      write: bit 0 RUN, bit 1 FLUSH (empties the FIFOs, restarts the frame count and clears the flags). read: bit 0 RUN
//    1 STATUS       read: bit 0 IN_EMPTY, 1 IN_FULL, 2 OUT_EMPTY, 3 OUT_FULL, 4 CAPTURING (a frame of bins is arriving), 5 RUNNING
//    2 IN_LEVEL     read: samples waiting
//    3 OUT_LEVEL    read: bins waiting
//    4 FRAMES       read: frames of 256 bins taken from the core since the last flush (16 bits)
//    5 SAMPLE       write: queue a complex sample, imaginary part in bits 31 to 16 and real part in bits 15 to 0
//    6 RESULT       read: take the oldest bin, in the same form, or 0 when there is none
//    7 IRQ_STATUS   read: bit 0 OUT_WATERMARK, 1 IN_LOW (both follow their cause), 2 SAMPLE_OVERRUN, 3 RESULT_UNDERFLOW, 4 RESULT_OVERFLOW
//                   (a bin was lost because the FIFO was full), 5 FRAME_DONE (these four stay set until written with a 1)
//    8 IRQ_ENABLE   bits 5 to 0: which of the IRQ_STATUS bits raise irq_o
//    9 OUT_WATERMARK  OUT_WATERMARK is set while OUT_LEVEL is at least this and this is not 0 (256 after reset: one frame)
//   10 IN_WATERMARK   IN_LOW is set while IN_LEVEL is at most this (0 after reset)
//
// The core takes 256 samples a frame. After the 256th sample, the port waits a few clocks, so that it sees the core stop accepting, and then
// sends the next frame only while the core says it accepts samples. The port takes the first 256 bins of each burst of output, bin 0 first.
// FLUSH in the middle of a frame leaves the core holding part of it, and the next frame then starts out of step: flush between frames, or
// change the owner, which resets the core. A register access at one clock gives its result at the next.

module dsp_fft_port #(
  parameter int unsigned FifoDepthLog2 = 10
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        owned_i,
  input  logic        restart_i,

  input  logic        sel_i,
  input  logic        write_i,
  input  logic [3:0]  word_i,
  input  logic [31:0] wdata_i,
  output logic [31:0] rdata_o,
  output logic        err_o,

  output logic        sample_valid_o,
  output logic [15:0] sample_re_o,
  output logic [15:0] sample_im_o,
  input  logic        accepting_i,    // the core takes samples
  output logic        read_outp_o,    // the core may put out bins
  input  logic        out_valid_i,
  input  logic        out_ready_i,
  input  logic [15:0] bin_re_i,
  input  logic [15:0] bin_im_i,

  output logic        irq_o
);

  localparam int unsigned Depth         = 1 << FifoDepthLog2;
  localparam int unsigned NumPoints     = 256;
  localparam int unsigned GuardClocks   = 4;
  localparam logic [3:0]  WordControl   = 4'd0;
  localparam logic [3:0]  WordStatus    = 4'd1;
  localparam logic [3:0]  WordInLevel   = 4'd2;
  localparam logic [3:0]  WordOutLevel  = 4'd3;
  localparam logic [3:0]  WordFrames    = 4'd4;
  localparam logic [3:0]  WordSample    = 4'd5;
  localparam logic [3:0]  WordResult    = 4'd6;
  localparam logic [3:0]  WordIrqStat   = 4'd7;
  localparam logic [3:0]  WordIrqEn     = 4'd8;
  localparam logic [3:0]  WordOutWm     = 4'd9;
  localparam logic [3:0]  WordInWm      = 4'd10;

  logic        run_q;
  logic [5:0]  irq_enable_q;
  logic [15:0] out_watermark_q;
  logic [15:0] in_watermark_q;
  logic [3:0]  sticky_q;      // SAMPLE_OVERRUN, RESULT_UNDERFLOW, RESULT_OVERFLOW, FRAME_DONE
  logic [15:0] frames_q;

  wire writing = sel_i && write_i;
  wire reading = sel_i && !write_i;
  wire flush_request = writing && (word_i == WordControl) && wdata_i[1];
  wire flush         = restart_i || flush_request;

  logic [31:0] in_data, out_data;
  logic [FifoDepthLog2:0] in_level, out_level;
  logic in_empty, in_full, out_empty, out_full;
  logic in_drop, out_drop;
  logic unused_a, unused_b;
  logic sample_pop;
  logic sample_valid_q;
  logic out_push;
  logic result_pop;

  sync_fifo #(.Width(32), .DepthLog2(FifoDepthLog2)) u_in (
    .clk_i, .rst_ni, .flush_i(flush),
    .push_i(writing && (word_i == WordSample)), .push_data_i(wdata_i),
    .pop_i(sample_pop), .pop_data_o(in_data),
    .level_o(in_level), .empty_o(in_empty), .full_o(in_full), .push_dropped_o(in_drop), .pop_empty_o(unused_a));

  sync_fifo #(.Width(32), .DepthLog2(FifoDepthLog2)) u_out (
    .clk_i, .rst_ni, .flush_i(flush),
    .push_i(out_push), .push_data_i({bin_im_i, bin_re_i}),
    .pop_i(result_pop), .pop_data_o(out_data),
    .level_o(out_level), .empty_o(out_empty), .full_o(out_full), .push_dropped_o(out_drop), .pop_empty_o(unused_b));

  // --- samples in: 256 a frame, then a guard, then only while the core accepts ---
  logic [8:0] sent_q;       // samples sent in this frame
  logic [2:0] guard_q;
  wire frame_open = (sent_q < 9'(NumPoints));
  wire active     = owned_i && run_q;
  assign sample_pop     = active && !in_empty && accepting_i && frame_open && (guard_q == '0);
  assign sample_valid_o = sample_valid_q;
  assign sample_re_o    = in_data[15:0];
  assign sample_im_o    = in_data[31:16];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      sample_valid_q <= 1'b0;
      sent_q         <= '0;
      guard_q        <= '0;
    end else if (flush) begin
      sample_valid_q <= 1'b0;
      sent_q         <= '0;
      guard_q        <= '0;
    end else begin
      sample_valid_q <= sample_pop;
      if (sample_pop) begin
        sent_q <= sent_q + 1'b1;
        if (sent_q == 9'(NumPoints - 1)) guard_q <= 3'(GuardClocks);
      end else if (guard_q != '0) begin
        guard_q <= guard_q - 1'b1;
        if (guard_q == 3'd1) sent_q <= '0;
      end
    end
  end

  // --- bins out: the first 256 of each burst ---
  logic [8:0] taken_q;
  logic       capturing_q;
  wire        take = owned_i && out_valid_i && out_ready_i && (taken_q < 9'(NumPoints));
  assign out_push    = take;
  assign read_outp_o = (out_level < (FifoDepthLog2 + 1)'(Depth - 1));

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      taken_q     <= '0;
      capturing_q <= 1'b0;
      frames_q    <= '0;
    end else if (flush) begin
      taken_q     <= '0;
      capturing_q <= 1'b0;
      frames_q    <= '0;
    end else begin
      if (!out_ready_i) begin
        taken_q     <= '0;
        capturing_q <= 1'b0;
      end else if (take) begin
        taken_q     <= taken_q + 1'b1;
        capturing_q <= (taken_q != 9'(NumPoints - 1));
        if (taken_q == 9'(NumPoints - 1)) frames_q <= frames_q + 1'b1;
      end
    end
  end

  wire frame_done_event = take && (taken_q == 9'(NumPoints - 1));

  // --- registers ---
  logic [3:0] read_word_q;
  logic       read_empty_q;
  logic       read_err_q;

  assign result_pop = reading && (word_i == WordResult);

  wire out_wm_live = (out_watermark_q != 16'd0) && (16'(out_level) >= out_watermark_q);
  wire in_low_live = (16'(in_level) <= in_watermark_q);
  wire [5:0] irq_status = {sticky_q, in_low_live, out_wm_live};

  wire [3:0] sticky_events = {frame_done_event, out_drop, (reading && (word_i == WordResult) && out_empty), in_drop};
  wire       sticky_clear  = writing && (word_i == WordIrqStat);

  assign irq_o = |(irq_status & irq_enable_q);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      run_q           <= 1'b0;
      irq_enable_q    <= '0;
      out_watermark_q <= 16'(NumPoints);
      in_watermark_q  <= '0;
      sticky_q        <= '0;
      read_word_q     <= '0;
      read_empty_q    <= 1'b0;
      read_err_q      <= 1'b0;
    end else begin
      read_word_q  <= word_i;
      read_empty_q <= out_empty;
      read_err_q   <= sel_i && ((word_i > WordInWm)
                              || (write_i && (word_i inside {WordStatus, WordInLevel, WordOutLevel, WordFrames, WordResult}))
                              || (!write_i && (word_i == WordSample)));
      if (restart_i) begin
        run_q    <= 1'b0;
        sticky_q <= '0;
      end else begin
        if (writing && (word_i == WordControl)) run_q <= wdata_i[0];
        if (flush_request) sticky_q <= '0;
        else sticky_q <= (sticky_clear ? (sticky_q & ~wdata_i[5:2]) : sticky_q) | sticky_events;
      end
      if (writing && (word_i == WordIrqEn)) irq_enable_q    <= wdata_i[5:0];
      if (writing && (word_i == WordOutWm)) out_watermark_q <= wdata_i[15:0];
      if (writing && (word_i == WordInWm))  in_watermark_q  <= wdata_i[15:0];
    end
  end

  always_comb begin
    rdata_o = '0;
    case (read_word_q)
      WordControl:  rdata_o = {31'd0, run_q};
      WordStatus:   rdata_o = {26'd0, (owned_i && run_q), capturing_q, out_full, out_empty, in_full, in_empty};
      WordInLevel:  rdata_o = 32'(in_level);
      WordOutLevel: rdata_o = 32'(out_level);
      WordFrames:   rdata_o = {16'd0, frames_q};
      WordResult:   rdata_o = read_empty_q ? 32'd0 : out_data;
      WordIrqStat:  rdata_o = {26'd0, irq_status};
      WordIrqEn:    rdata_o = {26'd0, irq_enable_q};
      WordOutWm:    rdata_o = {16'd0, out_watermark_q};
      WordInWm:     rdata_o = {16'd0, in_watermark_q};
      default:      rdata_o = '0;
    endcase
  end

  assign err_o = read_err_q;

  wire unused_signals = &{1'b0, unused_a, unused_b};

endmodule

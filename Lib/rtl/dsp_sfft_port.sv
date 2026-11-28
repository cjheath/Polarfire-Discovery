// dsp_sfft_port.sv
//
// This is the register side of a streaming 256-point FFT core (CoreFFT, streaming architecture) for software that owns it. A FIFO of
// complex samples feeds the core, and a FIFO of complex bins takes its output. All of it runs on the clock of the core. The streaming
// core takes one sample a clock and puts out one bin a clock, with a latency of a few frames, and it cannot wait for either side: the
// port starts a frame only when the whole frame is in the input FIFO and the output FIFO has room for every frame in the core.
//
// Registers, by word number:
//
//    0 CONTROL      write: bit 0 RUN, bit 1 FLUSH, bit 2 INVERSE (the next frames are inverse transforms). read: bits 2 to 0 as written
//    1 STATUS       read: bit 0 IN_EMPTY, 1 IN_FULL, 2 OUT_EMPTY, 3 OUT_FULL, 4 SENDING (a frame is going into the core), 5 RUNNING,
//                   6 CORE_READY (the core asks for a frame)
//    2 IN_LEVEL     read: samples waiting
//    3 OUT_LEVEL    read: bins waiting
//    4 FRAMES       read: frames of 256 bins taken from the core since the last flush (16 bits)
//    5 SAMPLE       write: queue a complex sample, imaginary part in bits 31 to 16 and real part in bits 15 to 0
//    6 RESULT       read: take the oldest bin, in the same form, or 0 when there is none
//    7 IRQ_STATUS   read: bit 0 OUT_WATERMARK, 1 IN_LOW (both follow their cause), 2 SAMPLE_OVERRUN, 3 RESULT_UNDERFLOW, 4 CORE_OVERFLOW
//                   (the core's arithmetic overflow flag), 5 FRAME_DONE, 6 RESULT_LOST (a bin found the FIFO full: the port should
//                   prevent it) (bits 2 to 6 stay set until written with a 1)
//    8 IRQ_ENABLE   bits 6 to 0: which of the IRQ_STATUS bits raise irq_o
//    9 OUT_WATERMARK  OUT_WATERMARK is set while OUT_LEVEL is at least this and this is not 0 (256 after reset: one frame)
//   10 IN_WATERMARK   IN_LOW is set while IN_LEVEL is at most this (0 after reset)
//   11 IN_FLIGHT      read: frames that the core has started and not yet put out
//
// Queue samples in whole frames of 256. FLUSH empties both FIFOs: a frame that is half in the core gets zeros to finish, and the port
// drops the bins of every frame that was in the core. A register access at one clock gives its result at the next.

module dsp_sfft_port #(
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

  output logic        start_o,
  output logic        inverse_o,
  output logic [15:0] sample_re_o,
  output logic [15:0] sample_im_o,
  input  logic        core_ready_i,   // RFS
  input  logic        out_ready_i,    // OUTP_READY: a frame of bins starts at the next clock
  input  logic        out_valid_i,
  input  logic [15:0] bin_re_i,
  input  logic [15:0] bin_im_i,
  input  logic        core_overflow_i,

  output logic        irq_o
);

  localparam int unsigned Depth         = 1 << FifoDepthLog2;
  localparam int unsigned NumPoints     = 256;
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
  localparam logic [3:0]  WordInFlight  = 4'd11;

  logic        run_q;
  logic        inverse_q;
  logic [6:0]  irq_enable_q;
  logic [15:0] out_watermark_q;
  logic [15:0] in_watermark_q;
  logic [4:0]  sticky_q;      // SAMPLE_OVERRUN, RESULT_UNDERFLOW, CORE_OVERFLOW, FRAME_DONE, RESULT_LOST
  logic [15:0] frames_q;

  wire writing = sel_i && write_i;
  wire reading = sel_i && !write_i;
  wire flush_request = writing && (word_i == WordControl) && wdata_i[1];
  wire flush_fifos   = restart_i || flush_request;

  logic [31:0] in_data, out_data;
  logic [FifoDepthLog2:0] in_level, out_level;
  logic in_empty, in_full, out_empty, out_full;
  logic in_drop, out_drop;
  logic unused_a, unused_b;
  logic sample_pop;
  logic out_push;
  logic result_pop;

  sync_fifo #(.Width(32), .DepthLog2(FifoDepthLog2)) u_in (
    .clk_i, .rst_ni, .flush_i(flush_fifos),
    .push_i(writing && (word_i == WordSample)), .push_data_i(wdata_i),
    .pop_i(sample_pop), .pop_data_o(in_data),
    .level_o(in_level), .empty_o(in_empty), .full_o(in_full), .push_dropped_o(in_drop), .pop_empty_o(unused_a));

  sync_fifo #(.Width(32), .DepthLog2(FifoDepthLog2)) u_out (
    .clk_i, .rst_ni, .flush_i(flush_fifos),
    .push_i(out_push), .push_data_i({bin_im_i, bin_re_i}),
    .pop_i(result_pop), .pop_data_o(out_data),
    .level_o(out_level), .empty_o(out_empty), .full_o(out_full), .push_dropped_o(out_drop), .pop_empty_o(unused_b));

  // --- frames in: start when a whole frame waits and the output has room for it and for every frame already in the core ---
  logic [8:0] fed_q;            // samples fed to the core in this frame
  logic       sending_q;
  logic       aborting_q;       // a flush hit this frame: it finishes with zeros
  logic [2:0] in_flight_q;      // frames started and not yet put out
  logic [2:0] discard_q;        // frames whose bins to drop
  logic       sample_zero_q, start_q;

  wire active  = owned_i && run_q;
  wire room    = ((32'(out_level) + 32'(NumPoints) * (32'(in_flight_q) + 32'd1)) <= 32'(Depth));
  wire can_start = active && !sending_q && !restart_i && core_ready_i && (in_level >= (FifoDepthLog2 + 1)'(NumPoints)) && room
                   && (in_flight_q != 3'd7) && !flush_request;
  wire feed = can_start || sending_q;
  assign sample_pop = feed && !aborting_q && !flush_request;

  wire frame_done_event;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      fed_q          <= '0;
      sending_q      <= 1'b0;
      aborting_q     <= 1'b0;
      in_flight_q    <= '0;
      discard_q      <= '0;
      sample_zero_q  <= 1'b0;
      start_q        <= 1'b0;
      inverse_o      <= 1'b0;
    end else if (restart_i) begin
      fed_q          <= '0;
      sending_q      <= 1'b0;
      aborting_q     <= 1'b0;
      in_flight_q    <= '0;
      discard_q      <= '0;
      sample_zero_q  <= 1'b0;
      start_q        <= 1'b0;
    end else begin
      sample_zero_q  <= feed && (aborting_q || flush_request);
      start_q        <= can_start;
      if (can_start) inverse_o <= inverse_q;
      if (flush_request && (sending_q || can_start)) aborting_q <= 1'b1;
      if (feed) begin
        fed_q <= fed_q + 1'b1;
        if (fed_q == 9'(NumPoints - 1)) begin
          fed_q      <= '0;
          sending_q  <= 1'b0;
          aborting_q <= 1'b0;
        end else begin
          sending_q <= 1'b1;
        end
      end
      // The frames now in the core, and the number of them to drop when it puts them out.
      case ({can_start, frame_done_event})
        2'b10:   in_flight_q <= in_flight_q + 1'b1;
        2'b01:   in_flight_q <= in_flight_q - 1'b1;
        default: ;
      endcase
      if (flush_request) discard_q <= in_flight_q - (frame_done_event ? 3'd1 : 3'd0);
      else if (frame_done_event && discard_q != '0) discard_q <= discard_q - 1'b1;
    end
  end

  // The core wants START one clock before the first sample, so the samples have a register of their own after the FIFO's.
  logic [31:0] sample_q;
  always_ff @(posedge clk_i) sample_q <= sample_zero_q ? 32'd0 : in_data;

  assign start_o     = start_q;
  assign sample_re_o = sample_q[15:0];
  assign sample_im_o = sample_q[31:16];

  // --- bins out: every valid output is a bin, and a frame is 256 of them from the clock after OUTP_READY ---
  logic [7:0] taken_q;
  wire        dropping = (discard_q != '0);
  assign out_push         = owned_i && out_valid_i && !dropping;
  assign frame_done_event = owned_i && out_valid_i && (taken_q == 8'(NumPoints - 1));

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      taken_q  <= '0;
      frames_q <= '0;
    end else if (restart_i) begin
      taken_q  <= '0;
      frames_q <= '0;
    end else begin
      if (out_ready_i) taken_q <= '0;
      else if (out_valid_i) taken_q <= taken_q + 1'b1;
      if (flush_request) frames_q <= '0;
      else if (frame_done_event && !dropping) frames_q <= frames_q + 1'b1;
    end
  end

  // --- registers ---
  logic [3:0] read_word_q;
  logic       read_empty_q;
  logic       read_err_q;

  assign result_pop = reading && (word_i == WordResult);

  wire out_wm_live = (out_watermark_q != 16'd0) && (16'(out_level) >= out_watermark_q);
  wire in_low_live = (16'(in_level) <= in_watermark_q);
  wire [6:0] irq_status = {sticky_q[4], sticky_q[3:0], in_low_live, out_wm_live};

  wire [4:0] sticky_events = {out_drop, (frame_done_event && !dropping), core_overflow_i, (reading && (word_i == WordResult) && out_empty), in_drop};
  wire       sticky_clear  = writing && (word_i == WordIrqStat);

  assign irq_o = |(irq_status & irq_enable_q);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      run_q           <= 1'b0;
      inverse_q       <= 1'b0;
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
      read_err_q   <= sel_i && ((word_i > WordInFlight)
                              || (write_i && (word_i inside {WordStatus, WordInLevel, WordOutLevel, WordFrames, WordResult, WordInFlight}))
                              || (!write_i && (word_i == WordSample)));
      if (restart_i) begin
        run_q     <= 1'b0;
        inverse_q <= 1'b0;
        sticky_q  <= '0;
      end else begin
        if (writing && (word_i == WordControl)) begin
          run_q     <= wdata_i[0];
          inverse_q <= wdata_i[2];
        end
        if (flush_request) sticky_q <= '0;
        else sticky_q <= (sticky_clear ? (sticky_q & ~wdata_i[6:2]) : sticky_q) | sticky_events;
      end
      if (writing && (word_i == WordIrqEn)) irq_enable_q    <= wdata_i[6:0];
      if (writing && (word_i == WordOutWm)) out_watermark_q <= wdata_i[15:0];
      if (writing && (word_i == WordInWm))  in_watermark_q  <= wdata_i[15:0];
    end
  end

  always_comb begin
    rdata_o = '0;
    case (read_word_q)
      WordControl:  rdata_o = {29'd0, inverse_q, 1'b0, run_q};
      WordStatus:   rdata_o = {25'd0, core_ready_i, (owned_i && run_q), sending_q, out_full, out_empty, in_full, in_empty};
      WordInLevel:  rdata_o = 32'(in_level);
      WordOutLevel: rdata_o = 32'(out_level);
      WordFrames:   rdata_o = {16'd0, frames_q};
      WordResult:   rdata_o = read_empty_q ? 32'd0 : out_data;
      WordIrqStat:  rdata_o = {25'd0, irq_status};
      WordIrqEn:    rdata_o = {25'd0, irq_enable_q};
      WordOutWm:    rdata_o = {16'd0, out_watermark_q};
      WordInWm:     rdata_o = {16'd0, in_watermark_q};
      WordInFlight: rdata_o = {29'd0, in_flight_q};
      default:      rdata_o = '0;
    endcase
  end

  assign err_o = read_err_q;

  wire unused_signals = &{1'b0, unused_a, unused_b};

endmodule

// dsp_fir_port.sv
//
// This is the register side of a FIR filter core (CoreFIR_PF) for software that owns the core. It puts three FIFOs between the registers and
// the core: coefficients in, samples in and results out. All of it runs on the clock of the core.
//
// Registers, by word number (a register access is one word):
//
//    0 CONTROL      write: bit 0 RUN, bit 1 FLUSH (empties the FIFOs and clears the flags), bit 2 APPLY (loads the 64 queued coefficients
//                   into the core and makes them active). read: bit 0 RUN
//    1 STATUS       read: bit 0 IN_EMPTY, 1 IN_FULL, 2 OUT_EMPTY, 3 OUT_FULL, 4 COEF_BUSY, 5 RUNNING (RUN and owned)
//    2 IN_LEVEL     read: samples waiting
//    3 OUT_LEVEL    read: results waiting
//    4 COEF_LEVEL   read: coefficients queued
//    5 COEF         write: queue a coefficient, centre tap first (the word queued i-th, from 0, is c[63 - i])
//    6 SAMPLE       write: queue a 16-bit sample
//    7 RESULT       read: take the oldest result (a 16-bit value, bits 29 to 14 of the core's sum), or 0 when there is none
//    8 IRQ_STATUS   read: bit 0 OUT_WATERMARK, 1 IN_LOW (both follow their cause), 2 SAMPLE_OVERRUN, 3 RESULT_UNDERFLOW, 4 COEF_ERROR,
//                   5 COEF_DONE, 6 INPUT_CLIPPING, 7 RESULT_WRAP (these six stay set until written with a 1)
//    9 IRQ_ENABLE   bits 7 to 0: which of the IRQ_STATUS bits raise irq_o
//   10 OUT_WATERMARK  OUT_WATERMARK is set while OUT_LEVEL is at least this and this is not 0 (1 after reset)
//   11 IN_WATERMARK   IN_LOW is set while IN_LEVEL is at most this (0 after reset)
//   12 STAT_CTRL, 13 STAT_INDEX, 14 STAT_DATA   the input and result counters (dsp_stats.sv documents them). COUNT0 counts samples taken by the core, COUNT1 samples whose
//                  amplitude is at least THRESHOLD, COUNT2 results, COUNT3 results that wrapped (the sum does not fit the 16 bits that the core's output takes), PEAK the largest amplitude
//                  of a sample (0 to 32768). While WINDOW_LOG2 is not 0, IRQ_STATUS bit 6 INPUT_CLIPPING is set at the end of a window of samples in which COUNT1 is above LIMIT1, and bit 7
//                  RESULT_WRAP when COUNT3 is above LIMIT3.
//
// A register access at one clock gives its result at the next: rdata_o and err_o are valid the clock after sel_i. The core gives a result for every sample
// after the first 39 (its FIRO_VALID marks each one), and the port queues a result when the core marks it, so the results do not depend on
// when the samples arrive: result j is the filter's output j, the convolution of the samples with the 127 taps, and n samples give n - 39
// results. The port ignores results for 8 clocks after a flush.
// The core takes samples only while RUN is set, the port is owned, and no coefficient load is running, and only while the result FIFO has room.
//
// While link_i is high, the results leave on link_valid_o and link_data_o (for the streaming FFT's sample FIFO) and not into the result FIFO, which
// stays empty; the port then takes samples only while link_space_i is high, which says that the FIFO that takes the results has room for those on their way.

module dsp_fir_port #(
  parameter int unsigned FifoDepthLog2 = 10
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        owned_i,        // software owns the core
  input  logic        restart_i,      // clears RUN, flushes everything

  input  logic        sel_i,          // a register access, for one clock
  input  logic        write_i,
  input  logic [3:0]  word_i,
  input  logic [31:0] wdata_i,
  output logic [31:0] rdata_o,
  output logic        err_o,

  output logic        coef_valid_o,
  output logic [15:0] coef_o,
  output logic        coef_on_o,
  output logic        sample_valid_o,
  output logic [15:0] sample_o,
  input  logic [15:0] result_i,
  input  logic        result_valid_i,
  input  logic [18:0] result_high_i,   // bits 47 to 29 of the core's sum: the result wraps unless they are all equal

  input  logic        link_i,
  input  logic        link_space_i,
  output logic        link_valid_o,
  output logic [15:0] link_data_o,

  output logic        irq_o
);

  localparam int unsigned Depth        = 1 << FifoDepthLog2;
  localparam int unsigned CoefLog2     = 7;
  localparam int unsigned NumCoef      = 64;
  localparam logic [3:0]  WordControl  = 4'd0;
  localparam logic [3:0]  WordStatus   = 4'd1;
  localparam logic [3:0]  WordInLevel  = 4'd2;
  localparam logic [3:0]  WordOutLevel = 4'd3;
  localparam logic [3:0]  WordCoefLvl  = 4'd4;
  localparam logic [3:0]  WordCoef     = 4'd5;
  localparam logic [3:0]  WordSample   = 4'd6;
  localparam logic [3:0]  WordResult   = 4'd7;
  localparam logic [3:0]  WordIrqStat  = 4'd8;
  localparam logic [3:0]  WordIrqEn    = 4'd9;
  localparam logic [3:0]  WordOutWm    = 4'd10;
  localparam logic [3:0]  WordInWm     = 4'd11;
  localparam logic [3:0]  WordStatCtrl  = 4'd12;
  localparam logic [3:0]  WordStatIndex = 4'd13;
  localparam logic [3:0]  WordStatData  = 4'd14;

  logic        run_q;
  logic [7:0]  irq_enable_q;
  logic [15:0] out_watermark_q;
  logic [15:0] in_watermark_q;
  logic [5:0]  sticky_q;      // SAMPLE_OVERRUN, RESULT_UNDERFLOW, COEF_ERROR, COEF_DONE, INPUT_CLIPPING, RESULT_WRAP

  // --- register access decode ---
  wire writing = sel_i && write_i;
  wire reading = sel_i && !write_i;
  wire flush_request = writing && (word_i == WordControl) && wdata_i[1];
  wire apply_request = writing && (word_i == WordControl) && wdata_i[2];
  wire flush         = restart_i || flush_request;

  // --- FIFOs ---
  logic [15:0] in_data, out_data, coef_data;
  logic [FifoDepthLog2:0] in_level, out_level;
  logic [CoefLog2:0]      coef_level;
  logic in_empty, in_full, out_empty, out_full, coef_empty, coef_full;
  logic in_drop, out_pop_empty, coef_drop;
  logic unused_a, unused_b, unused_c;

  logic sample_pop;
  logic sample_valid_q;
  logic result_pop;
  logic coef_pop;
  logic [3:0] ignore_q;       // clocks left in which results are ignored after a flush
  wire  result_ok   = owned_i && result_valid_i && (ignore_q == 4'd0);
  wire  result_push = result_ok && !link_i;
  assign link_valid_o = result_ok && link_i;
  assign link_data_o  = result_i;

  sync_fifo #(.Width(16), .DepthLog2(FifoDepthLog2)) u_in (
    .clk_i, .rst_ni, .flush_i(flush),
    .push_i(writing && (word_i == WordSample)), .push_data_i(wdata_i[15:0]),
    .pop_i(sample_pop), .pop_data_o(in_data),
    .level_o(in_level), .empty_o(in_empty), .full_o(in_full), .push_dropped_o(in_drop), .pop_empty_o(unused_a));

  sync_fifo #(.Width(16), .DepthLog2(FifoDepthLog2)) u_out (
    .clk_i, .rst_ni, .flush_i(flush),
    .push_i(result_push), .push_data_i(result_i),
    .pop_i(result_pop), .pop_data_o(out_data),
    .level_o(out_level), .empty_o(out_empty), .full_o(out_full), .push_dropped_o(unused_b), .pop_empty_o(out_pop_empty));

  sync_fifo #(.Width(16), .DepthLog2(CoefLog2)) u_coef (
    .clk_i, .rst_ni, .flush_i(flush),
    .push_i(writing && (word_i == WordCoef)), .push_data_i(wdata_i[15:0]),
    .pop_i(coef_pop), .pop_data_o(coef_data),
    .level_o(coef_level), .empty_o(coef_empty), .full_o(coef_full), .push_dropped_o(coef_drop), .pop_empty_o(unused_c));

  // --- coefficient load: pop 64 words, one a clock, then pulse coef_on ---
  typedef enum logic [1:0] {StCoefIdle, StCoefLoad, StCoefApply} coef_state_t;
  coef_state_t coef_state_q;
  logic [6:0]  coef_count_q;
  logic        coef_valid_q;
  logic        coef_on_q;
  logic        coef_error_event;
  logic        coef_done_event;

  assign coef_pop         = (coef_state_q == StCoefLoad);
  assign coef_valid_o     = coef_valid_q;
  assign coef_o           = coef_data;
  assign coef_on_o        = coef_on_q;
  wire   coef_busy        = (coef_state_q != StCoefIdle) || coef_valid_q || coef_on_q;
  assign coef_error_event = coef_drop || (apply_request && (coef_state_q == StCoefIdle) && (coef_level != (CoefLog2 + 1)'(NumCoef)))
                          || (apply_request && (coef_state_q != StCoefIdle));
  assign coef_done_event  = coef_on_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      coef_state_q <= StCoefIdle;
      coef_count_q <= '0;
      coef_valid_q <= 1'b0;
      coef_on_q    <= 1'b0;
    end else if (flush) begin
      coef_state_q <= StCoefIdle;
      coef_count_q <= '0;
      coef_valid_q <= 1'b0;
      coef_on_q    <= 1'b0;
    end else begin
      coef_valid_q <= coef_pop;
      coef_on_q    <= 1'b0;
      case (coef_state_q)
        StCoefIdle: begin
          if (apply_request && coef_level == (CoefLog2 + 1)'(NumCoef)) begin
            coef_state_q <= StCoefLoad;
            coef_count_q <= '0;
          end
        end
        StCoefLoad: begin
          coef_count_q <= coef_count_q + 1'b1;
          if (coef_count_q == 7'(NumCoef - 1)) coef_state_q <= StCoefApply;
        end
        StCoefApply: begin
          // The last coefficient reaches the core at this clock; coef_on follows it.
          coef_on_q    <= 1'b1;
          coef_state_q <= StCoefIdle;
        end
        default: coef_state_q <= StCoefIdle;
      endcase
    end
  end

  // --- sample stream: pop a sample, and the clock after, give it to the core ---
  // A sample's result comes about 8 clocks after the pop, so the port keeps 16 places free for the results on their way.
  wire active    = owned_i && run_q && !coef_busy;
  wire out_space = link_i ? link_space_i : (out_level < (FifoDepthLog2 + 1)'(Depth - 16));
  assign sample_pop     = active && !in_empty && out_space;
  assign sample_valid_o = sample_valid_q;
  assign sample_o       = in_data;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      sample_valid_q <= 1'b0;
    end else if (flush) begin
      sample_valid_q <= 1'b0;
    end else begin
      sample_valid_q <= sample_pop;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)                 ignore_q <= '0;
    else if (flush)              ignore_q <= 4'd8;
    else if (ignore_q != 4'd0)   ignore_q <= ignore_q - 4'd1;
  end

  // --- the counters ---
  logic [31:0] stat_ctrl_rdata, stat_index_rdata, stat_data_rdata;
  logic        stat_data_read_ok, stat_data_write_ok, stat_clip_high, stat_fault_high;
  wire  [15:0] sample_mag = sample_o[15] ? (~sample_o + 16'd1) : sample_o;   // amplitude of the sample that the core takes, 0 to 32768
  wire         result_wrapped = !((&result_high_i) || !(|result_high_i));
  dsp_stats u_stats (
    .clk_i, .rst_ni, .restart_i,
    .ctrl_write_i(writing && (word_i == WordStatCtrl)), .index_write_i(writing && (word_i == WordStatIndex)), .data_write_i(writing && (word_i == WordStatData)), .wdata_i,
    .ctrl_rdata_o(stat_ctrl_rdata), .index_rdata_o(stat_index_rdata), .data_rdata_o(stat_data_rdata),
    .data_read_ok_o(stat_data_read_ok), .data_write_ok_o(stat_data_write_ok),
    .count_i({result_ok && result_wrapped, result_ok, 1'b0, sample_valid_q}),
    .peak_valid_i(sample_valid_q), .peak_i(sample_mag),
    .clip_high_o(stat_clip_high), .fault_high_o(stat_fault_high));

  // --- registers ---
  logic [3:0] read_word_q;
  logic       read_valid_q;
  logic       read_empty_q;
  logic       read_err_q;

  assign result_pop = reading && (word_i == WordResult);

  wire out_wm_live = (out_watermark_q != 16'd0) && (16'(out_level) >= out_watermark_q);
  wire in_low_live = (16'(in_level) <= in_watermark_q);
  wire [7:0] irq_status = {sticky_q, in_low_live, out_wm_live};

  wire [5:0] sticky_events = {stat_fault_high, stat_clip_high, coef_done_event, coef_error_event, (reading && (word_i == WordResult) && out_empty), in_drop};
  wire       sticky_clear  = writing && (word_i == WordIrqStat);

  assign irq_o = |(irq_status & irq_enable_q);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      run_q           <= 1'b0;
      irq_enable_q    <= '0;
      out_watermark_q <= 16'd1;
      in_watermark_q  <= '0;
      sticky_q        <= '0;
      read_word_q     <= '0;
      read_valid_q    <= 1'b0;
      read_empty_q    <= 1'b0;
      read_err_q      <= 1'b0;
    end else begin
      read_valid_q <= sel_i;
      read_word_q  <= word_i;
      read_empty_q <= out_empty;
      read_err_q   <= sel_i && (((word_i > WordInWm) && (word_i < WordStatCtrl)) || (word_i > WordStatData)
                              || (writing && (word_i == WordStatData) && !stat_data_write_ok) || (reading && (word_i == WordStatData) && !stat_data_read_ok)
                              || (write_i && (word_i inside {WordStatus, WordInLevel, WordOutLevel, WordCoefLvl, WordResult}))
                              || (!write_i && (word_i inside {WordCoef, WordSample})));
      if (restart_i) begin
        run_q    <= 1'b0;
        sticky_q <= '0;
      end else begin
        if (writing && (word_i == WordControl)) run_q <= wdata_i[0];
        if (flush_request) sticky_q <= '0;
        else sticky_q <= (sticky_clear ? (sticky_q & ~wdata_i[7:2]) : sticky_q) | sticky_events;
      end
      if (writing && (word_i == WordIrqEn))  irq_enable_q    <= wdata_i[7:0];
      if (writing && (word_i == WordOutWm))  out_watermark_q <= wdata_i[15:0];
      if (writing && (word_i == WordInWm))   in_watermark_q  <= wdata_i[15:0];
    end
  end

  always_comb begin
    rdata_o = '0;
    case (read_word_q)
      WordControl:  rdata_o = {31'd0, run_q};
      WordStatus:   rdata_o = {26'd0, (owned_i && run_q), coef_busy, out_full, out_empty, in_full, in_empty};
      WordInLevel:  rdata_o = 32'(in_level);
      WordOutLevel: rdata_o = 32'(out_level);
      WordCoefLvl:  rdata_o = 32'(coef_level);
      WordResult:   rdata_o = read_empty_q ? 32'd0 : {{16{out_data[15]}}, out_data};
      WordIrqStat:  rdata_o = {24'd0, irq_status};
      WordIrqEn:    rdata_o = {24'd0, irq_enable_q};
      WordOutWm:    rdata_o = {16'd0, out_watermark_q};
      WordInWm:     rdata_o = {16'd0, in_watermark_q};
      WordStatCtrl:  rdata_o = stat_ctrl_rdata;
      WordStatIndex: rdata_o = stat_index_rdata;
      WordStatData:  rdata_o = stat_data_rdata;
      default:      rdata_o = '0;
    endcase
  end

  assign err_o = read_err_q;

  wire unused_signals = &{1'b0, wdata_i[31:16], stat_data_read_ok, stat_data_write_ok, read_valid_q, coef_empty, coef_full, out_pop_empty, unused_a, unused_b, unused_c};

endmodule

// core_fft.sv
//
// 256-point forward FFT with 16-bit data and conditional block scaling,
// bit-exact with the AN5165 CoreFFT block. The arithmetic is the algorithm of
// AN5165/DemoHardware.md section 7.1; that section is the specification of this file.
//
// How it works
//   - It takes the first 256 samples that arrive with sample_valid_i high and
//     stores them in bit-reversed order. It ignores samples while it computes
//     and streams its output.
//   - It then runs 8 radix-2 decimation-in-time stages in place, one butterfly
//     per clock, 128 butterflies per stage. Before each stage it decides
//     whether to scale by 1/2: if any real or imaginary component of the
//     stage's input is outside [-L, L-1] (L = 2^14 for stage 1, 2^13 later).
//   - The result stays in place in natural order. The module then raises
//     output_ready_o and streams the bins X[0], X[1], ..., X[255], X[0], ...
//     one per clock for OutputClocks clocks.
//
// The 256 complex words sit in two RAM banks chosen by the parity of the word
// address. The two words of a butterfly differ in exactly one address bit, so
// they are always in different banks and each bank sees one read and one
// write per clock.
//
// Timing (clock edges, counting from the edge that takes the 256th sample)
//   A run takes 1066 clocks to reach output_ready_o. The AN5165 sequencer relies
//   on output starting no sooner than 641 clocks after the last input: it
//   streams 640 more FIR words first and must already be waiting when
//   output_ready_o rises (AN5165/DemoHardware.md section 5; AN5165/HDL/FILTER_CONTROL_FSM.sv).
//   Bin X[0] is on the outputs in the first clock output_ready_o is high.
//
// Butterfly pipeline (one stage per clock; "cycle n" is n clocks after issue)
//   0 issue    butterfly addresses and twiddle index go to the RAM banks and ROM
//   1 multiply the four 16x16 products of c * W
//   2 round    sum the products, round half up and shift by 15 (16 if scaling)
//   3 add      a +/- t
//   4 write    the two results go back into the banks, and are range-checked
//              for the next stage's scale decision
// The next stage starts DrainClocks clocks after the last issue, once its
// inputs have been written.

module core_fft #(
  // Clocks output_ready_o stays high. At least 257 are needed to read all bins
  // plus the wrap back to X[0] that AN5165's capture logic relies on.
  parameter int unsigned OutputClocks = 512
) (
  input  logic               clk_i,
  input  logic               rst_ni,

  // Samples in.
  input  logic signed [15:0] sample_re_i,
  input  logic signed [15:0] sample_im_i,
  input  logic               sample_valid_i,
  output logic               accepting_samples_o,   // high while samples are taken

  // Bins out.
  output logic signed [15:0] bin_re_o,
  output logic signed [15:0] bin_im_o,
  output logic               output_ready_o
);

  localparam int unsigned NumPoints           = 256;
  localparam int unsigned NumStages           = 8;
  localparam int unsigned ButterfliesPerStage = NumPoints / 2;
  localparam int unsigned DrainClocks         = 5;     // last issue to next-stage issue, less one
  localparam int signed   Stage1Limit         = 1 << 14;
  localparam int signed   LaterStageLimit     = 1 << 13;
  localparam int unsigned CountWidth          = $clog2(OutputClocks + 1);

  // --------------------------------------------------------------------------
  // Helper functions.
  // --------------------------------------------------------------------------
  function automatic logic [7:0] bit_reverse(input logic [7:0] value);
    logic [7:0] reversed;
    for (int i = 0; i < 8; i++) begin
      reversed[i] = value[7 - i];
    end
    return reversed;
  endfunction

  // A component is out of range when it does not fit two's complement [-limit, limit-1].
  function automatic logic out_of_range(input logic signed [15:0] value, input int signed limit);
    return (int'(value) >= limit) || (int'(value) < -limit);
  endfunction

  // --------------------------------------------------------------------------
  // Control state.
  // --------------------------------------------------------------------------
  typedef enum logic [2:0] {
    StCollect,    // taking input samples
    StIssue,      // issuing the 128 butterflies of one stage
    StDrain,      // letting the last butterflies reach the RAM
    StPrefetch,   // reading bin 0
    StOutput      // streaming bins
  } state_e;

  state_e                state_q;
  logic [3:0]            stage_q;          // 1 to 8
  logic [6:0]            issue_count_q;    // butterfly number within the stage
  logic [2:0]            drain_count_q;
  logic [7:0]            load_count_q;     // samples taken so far
  logic                  stage_scale_q;    // the running stage scales by 1/2
  logic                  range_flag_q;     // some value of the next stage's input is out of range
  logic [7:0]            output_index_q;   // bin being read from the RAM
  logic                  output_bank_q;    // bank holding the bin read in the previous clock
  logic [CountWidth-1:0] output_count_q;
  logic                  output_ready_q;
  logic signed [15:0]    bin_re_q, bin_im_q;

  // --------------------------------------------------------------------------
  // Butterfly addresses for the butterfly being issued.
  // --------------------------------------------------------------------------
  logic [7:0] half_bit, half_mask, a_address;
  logic [6:0] c_offset;     // bank address of the "c" word (a_address[7:1] is the "a" word's)
  logic [6:0] twiddle_index;
  logic       a_bank;           // bank of the "a" word; the "c" word is in the other bank

  always_comb begin
    half_bit      = 8'd1 << (stage_q - 4'd1);
    half_mask     = half_bit - 8'd1;
    a_address     = ((8'(issue_count_q) >> (stage_q - 4'd1)) << stage_q)
                  | (8'(issue_count_q) & half_mask);
    c_offset      = a_address[7:1] | half_bit[7:1];
    twiddle_index = 7'((8'(issue_count_q) & half_mask) << (4'd8 - stage_q));
    a_bank        = ^a_address;
  end

  // --------------------------------------------------------------------------
  // The two RAM banks. A word is {real, imaginary}. A bank holds the words
  // whose address parity equals its number; the bank address is address[7:1].
  // --------------------------------------------------------------------------
  logic        bank_write_enable  [2];
  logic [6:0]  bank_write_address [2];
  logic [31:0] bank_write_data    [2];
  logic [6:0]  bank_read_address  [2];
  logic [31:0] bank_read_data     [2];

  for (genvar bank = 0; bank < 2; bank++) begin : g_bank
    core_ram_sdp #(.DataWidth(32), .AddressWidth(7)) u_ram (
      .clk_i          (clk_i),
      .write_enable_i (bank_write_enable[bank]),
      .write_address_i(bank_write_address[bank]),
      .write_data_i   (bank_write_data[bank]),
      .read_enable_i  (1'b1),
      .read_address_i (bank_read_address[bank]),
      .read_data_o    (bank_read_data[bank])
    );
  end

  // Read side: butterfly operands while computing, one bin while streaming.
  always_comb begin
    if (state_q == StPrefetch || state_q == StOutput) begin
      bank_read_address[0] = output_index_q[7:1];
      bank_read_address[1] = output_index_q[7:1];
    end else begin
      bank_read_address[0] = a_bank ? c_offset : a_address[7:1];
      bank_read_address[1] = a_bank ? a_address[7:1] : c_offset;
    end
  end

  // --------------------------------------------------------------------------
  // Twiddle ROM, read in step with the RAM banks.
  // --------------------------------------------------------------------------
  logic signed [15:0] twiddle_re, twiddle_im;

  core_fft_twiddle_rom u_twiddle_rom (
    .clk_i       (clk_i),
    .address_i   (twiddle_index),
    .real_o      (twiddle_re),
    .imaginary_o (twiddle_im)
  );

  // --------------------------------------------------------------------------
  // Butterfly pipeline.
  // --------------------------------------------------------------------------
  logic issuing;
  assign issuing = (state_q == StIssue);

  // Cycle 1: operands have arrived from the RAM; multiply.
  logic               s1_valid_q, s1_swap_q;
  logic [6:0]         s1_a_offset_q, s1_c_offset_q;

  logic [31:0]        a_word, c_word;
  logic signed [15:0] a_re, a_im, c_re, c_im;

  assign a_word = s1_swap_q ? bank_read_data[1] : bank_read_data[0];
  assign c_word = s1_swap_q ? bank_read_data[0] : bank_read_data[1];
  assign a_re   = a_word[31:16];
  assign a_im   = a_word[15:0];
  assign c_re   = c_word[31:16];
  assign c_im   = c_word[15:0];

  logic               s2_valid_q, s2_swap_q;
  logic [6:0]         s2_a_offset_q, s2_c_offset_q;
  logic signed [15:0] s2_a_re_q, s2_a_im_q;
  logic signed [31:0] s2_product_rr_q, s2_product_ii_q, s2_product_ri_q, s2_product_ir_q;

  // Cycle 2: sum the products, round, shift.
  logic signed [32:0] sum_re, sum_im;
  logic signed [17:0] term_re, term_im;
  logic signed [15:0] scaled_a_re, scaled_a_im;

  always_comb begin
    sum_re = 33'(s2_product_rr_q) - 33'(s2_product_ii_q);
    sum_im = 33'(s2_product_ri_q) + 33'(s2_product_ir_q);
    // Round half up, then shift by 15 or, when the stage scales, by 16. The
    // result is under 2^16 in magnitude, so 18 bits hold it.
    term_re = 18'(stage_scale_q ? (sum_re + 33'sd32768) >>> 16 : (sum_re + 33'sd16384) >>> 15);
    term_im = 18'(stage_scale_q ? (sum_im + 33'sd32768) >>> 16 : (sum_im + 33'sd16384) >>> 15);
    scaled_a_re = stage_scale_q ? (s2_a_re_q >>> 1) : s2_a_re_q;
    scaled_a_im = stage_scale_q ? (s2_a_im_q >>> 1) : s2_a_im_q;
  end

  logic               s3_valid_q, s3_swap_q;
  logic [6:0]         s3_a_offset_q, s3_c_offset_q;
  logic signed [15:0] s3_a_re_q, s3_a_im_q;
  logic signed [17:0] s3_term_re_q, s3_term_im_q;

  // Cycle 3: a + t and a - t.
  logic signed [18:0] top_re, top_im, bottom_re, bottom_im;

  always_comb begin
    top_re    = 19'(s3_a_re_q) + 19'(s3_term_re_q);
    top_im    = 19'(s3_a_im_q) + 19'(s3_term_im_q);
    bottom_re = 19'(s3_a_re_q) - 19'(s3_term_re_q);
    bottom_im = 19'(s3_a_im_q) - 19'(s3_term_im_q);
  end

  logic               s4_valid_q, s4_swap_q;
  logic [6:0]         s4_a_offset_q, s4_c_offset_q;
  logic signed [15:0] s4_top_re_q, s4_top_im_q, s4_bottom_re_q, s4_bottom_im_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      s1_valid_q      <= 1'b0;
      s1_swap_q       <= 1'b0;
      s1_a_offset_q  <= '0;
      s1_c_offset_q  <= '0;
      s2_valid_q      <= 1'b0;
      s2_swap_q       <= 1'b0;
      s2_a_offset_q  <= '0;
      s2_c_offset_q  <= '0;
      s2_a_re_q       <= '0;
      s2_a_im_q       <= '0;
      s2_product_rr_q <= '0;
      s2_product_ii_q <= '0;
      s2_product_ri_q <= '0;
      s2_product_ir_q <= '0;
      s3_valid_q      <= 1'b0;
      s3_swap_q       <= 1'b0;
      s3_a_offset_q  <= '0;
      s3_c_offset_q  <= '0;
      s3_a_re_q       <= '0;
      s3_a_im_q       <= '0;
      s3_term_re_q    <= '0;
      s3_term_im_q    <= '0;
      s4_valid_q      <= 1'b0;
      s4_swap_q       <= 1'b0;
      s4_a_offset_q  <= '0;
      s4_c_offset_q  <= '0;
      s4_top_re_q     <= '0;
      s4_top_im_q     <= '0;
      s4_bottom_re_q  <= '0;
      s4_bottom_im_q  <= '0;
    end else begin
      // Cycle 0 -> 1.
      s1_valid_q     <= issuing;
      s1_swap_q      <= a_bank;
      s1_a_offset_q <= a_address[7:1];
      s1_c_offset_q <= c_offset;

      // Cycle 1 -> 2.
      s2_valid_q      <= s1_valid_q;
      s2_swap_q       <= s1_swap_q;
      s2_a_offset_q  <= s1_a_offset_q;
      s2_c_offset_q  <= s1_c_offset_q;
      s2_a_re_q       <= a_re;
      s2_a_im_q       <= a_im;
      s2_product_rr_q <= c_re * twiddle_re;
      s2_product_ii_q <= c_im * twiddle_im;
      s2_product_ri_q <= c_re * twiddle_im;
      s2_product_ir_q <= c_im * twiddle_re;

      // Cycle 2 -> 3.
      s3_valid_q     <= s2_valid_q;
      s3_swap_q      <= s2_swap_q;
      s3_a_offset_q <= s2_a_offset_q;
      s3_c_offset_q <= s2_c_offset_q;
      s3_a_re_q      <= scaled_a_re;
      s3_a_im_q      <= scaled_a_im;
      s3_term_re_q   <= term_re;
      s3_term_im_q   <= term_im;

      // Cycle 3 -> 4. Results are stored as 16 bits; the specification
      // guarantees they fit.
      s4_valid_q     <= s3_valid_q;
      s4_swap_q      <= s3_swap_q;
      s4_a_offset_q <= s3_a_offset_q;
      s4_c_offset_q <= s3_c_offset_q;
      s4_top_re_q    <= top_re[15:0];
      s4_top_im_q    <= top_im[15:0];
      s4_bottom_re_q <= bottom_re[15:0];
      s4_bottom_im_q <= bottom_im[15:0];
    end
  end

  // --------------------------------------------------------------------------
  // RAM write side: input samples while collecting, butterfly results after.
  // --------------------------------------------------------------------------
  logic [7:0] load_address;
  assign load_address = bit_reverse(load_count_q);

  always_comb begin
    for (int bank = 0; bank < 2; bank++) begin
      bank_write_enable[bank]  = 1'b0;
      bank_write_address[bank] = '0;
      bank_write_data[bank]    = '0;
    end

    if (state_q == StCollect) begin
      if (sample_valid_i) begin
        bank_write_enable[int'(^load_address)]  = 1'b1;
        bank_write_address[int'(^load_address)] = load_address[7:1];
        bank_write_data[int'(^load_address)]    = {sample_re_i, sample_im_i};
      end
    end else if (s4_valid_q) begin
      // The "a" result goes to bank s4_swap_q, the "c" result to the other.
      bank_write_enable[0]  = 1'b1;
      bank_write_enable[1]  = 1'b1;
      bank_write_address[0] = s4_swap_q ? s4_c_offset_q : s4_a_offset_q;
      bank_write_address[1] = s4_swap_q ? s4_a_offset_q : s4_c_offset_q;
      bank_write_data[0]    = s4_swap_q ? {s4_bottom_re_q, s4_bottom_im_q}
                                        : {s4_top_re_q, s4_top_im_q};
      bank_write_data[1]    = s4_swap_q ? {s4_top_re_q, s4_top_im_q}
                                        : {s4_bottom_re_q, s4_bottom_im_q};
    end
  end

  // Does anything just stored (or just collected) leave the next stage's range?
  logic next_range_flag;

  always_comb begin
    next_range_flag = range_flag_q;
    if (state_q == StCollect && sample_valid_i) begin
      next_range_flag = next_range_flag
                      | out_of_range(sample_re_i, Stage1Limit)
                      | out_of_range(sample_im_i, Stage1Limit);
    end
    if (s4_valid_q) begin
      next_range_flag = next_range_flag
                      | out_of_range(s4_top_re_q, LaterStageLimit)
                      | out_of_range(s4_top_im_q, LaterStageLimit)
                      | out_of_range(s4_bottom_re_q, LaterStageLimit)
                      | out_of_range(s4_bottom_im_q, LaterStageLimit);
    end
  end

  // --------------------------------------------------------------------------
  // Control.
  // --------------------------------------------------------------------------
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q        <= StCollect;
      stage_q        <= 4'd1;
      issue_count_q  <= '0;
      drain_count_q  <= '0;
      load_count_q   <= '0;
      stage_scale_q  <= 1'b0;
      range_flag_q   <= 1'b0;
      output_index_q <= '0;
      output_bank_q  <= 1'b0;
      output_count_q <= '0;
      output_ready_q <= 1'b0;
      bin_re_q       <= '0;
      bin_im_q       <= '0;
    end else begin
      range_flag_q <= next_range_flag;

      unique case (state_q)
        // Take samples; after the 256th, decide stage 1's scaling and start.
        StCollect: begin
          if (sample_valid_i) begin
            load_count_q <= load_count_q + 1'b1;
            if (load_count_q == 8'(NumPoints - 1)) begin
              load_count_q  <= '0;
              stage_scale_q <= next_range_flag;
              range_flag_q  <= 1'b0;
              stage_q       <= 4'd1;
              issue_count_q <= '0;
              state_q       <= StIssue;
            end
          end
        end

        StIssue: begin
          issue_count_q <= issue_count_q + 1'b1;
          if (issue_count_q == 7'(ButterfliesPerStage - 1)) begin
            drain_count_q <= '0;
            state_q       <= StDrain;
          end
        end

        // On the last drain clock every result of the stage is in the RAM and
        // the range flag covers the next stage's whole input.
        StDrain: begin
          drain_count_q <= drain_count_q + 1'b1;
          if (drain_count_q == 3'(DrainClocks - 1)) begin
            stage_scale_q <= next_range_flag;
            range_flag_q  <= 1'b0;
            if (stage_q == 4'(NumStages)) begin
              output_index_q <= '0;
              state_q        <= StPrefetch;
            end else begin
              stage_q       <= stage_q + 1'b1;
              issue_count_q <= '0;
              state_q       <= StIssue;
            end
          end
        end

        // The RAM is reading bin 0 this clock; bin 1 is next.
        StPrefetch: begin
          output_bank_q  <= ^output_index_q;
          output_index_q <= output_index_q + 1'b1;
          output_count_q <= '0;
          state_q        <= StOutput;
        end

        // The bin read in the previous clock is on the RAM outputs.
        StOutput: begin
          output_bank_q  <= ^output_index_q;
          output_index_q <= output_index_q + 1'b1;
          output_count_q <= output_count_q + 1'b1;
          if (output_count_q == CountWidth'(OutputClocks)) begin
            output_ready_q <= 1'b0;
            state_q        <= StCollect;
          end else begin
            output_ready_q <= 1'b1;
            bin_re_q       <= bank_read_data[output_bank_q][31:16];
            bin_im_q       <= bank_read_data[output_bank_q][15:0];
          end
        end

        default: state_q <= StCollect;
      endcase
    end
  end

  assign accepting_samples_o = (state_q == StCollect);
  assign bin_re_o            = bin_re_q;
  assign bin_im_o            = bin_im_q;
  assign output_ready_o      = output_ready_q;

`ifndef SYNTHESIS
  // The specification says every result fits in 16 bits. Flag a violation in
  // simulation rather than wrapping silently.
  always_ff @(posedge clk_i) begin
    if (s3_valid_q) begin
      assert (top_re    == 19'(signed'(top_re[15:0]))
           && top_im    == 19'(signed'(top_im[15:0]))
           && bottom_re == 19'(signed'(bottom_re[15:0]))
           && bottom_im == 19'(signed'(bottom_im[15:0])))
        else $error("core_fft: a butterfly result does not fit in 16 bits");
    end
  end
`endif

endmodule

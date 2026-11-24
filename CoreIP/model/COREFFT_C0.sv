// COREFFT_C0.sv  (simulation model)
//
// This is a behavioural model of the CoreFFT core as configured in AN5165: a
// 256-point forward FFT with 16-bit data and conditional block scaling. Its
// arithmetic is the algorithm of AN5165.hdl/DemoHardware.md section 7.1, which was
// written from measurements of the real core because its source is encrypted.
//
// The timing models how the core behaves at its ports, chosen so that the
// sequencer stores the data the board returns (AN5165.hdl/DemoHardware.md
// section 5 phases 3 and 4):
//   - The model collects the first 256 samples that arrive with DATAI_VALID
//     high, then ignores further input until its output phase is over.
//   - After ComputeClocks it raises OUTP_READY and streams the spectrum bins
//     in order from bin 0, one per clock, wrapping from bin 255 to bin 0,
//     for OutputClocks clocks.
//   - The imaginary input is accepted but the design ties it to zero.

// The model computes with blocking assignments and loop variables.
// verilator lint_off BLKSEQ
// verilator lint_off UNUSEDSIGNAL
module COREFFT_C0 #(
  parameter int unsigned ComputeClocks = 1200,   // clocks from last input to OUTP_READY
  parameter int unsigned OutputClocks  = 600     // clocks OUTP_READY stays high
) (
  input  logic               CLK,
  input  logic               SLOWCLK,       // unused by the model
  input  logic               NGRST,         // active-low reset
  input  logic signed [15:0] DATAI_RE,
  input  logic signed [15:0] DATAI_IM,
  input  logic               DATAI_VALID,
  input  logic               READ_OUTP,     // tied high in the design
  output logic signed [15:0] DATAO_RE,
  output logic signed [15:0] DATAO_IM,
  output logic               DATAO_VALID,
  output logic               OUTP_READY,
  output logic               BUF_READY,
  output logic               PONG
);

  localparam int unsigned NumPoints = 256;
  localparam int unsigned NumStages = 8;
  localparam int unsigned Stage1Limit = 1 << 14;   // AN5165.hdl/DemoHardware.md section 7.3
  localparam int unsigned StageLimit  = 1 << 13;
  localparam real         Pi          = 3.14159265358979323846;

  // Twiddles W[k] = (round(32767 cos(2 pi k / 256)), round(32767 sin(-2 pi k / 256))).
  int twiddle_re [NumPoints / 2];
  int twiddle_im [NumPoints / 2];

  initial begin
    for (int k = 0; k < NumPoints / 2; k++) begin
      twiddle_re[k] = int'($floor($cos( 2.0 * Pi * real'(k) / real'(NumPoints)) * 32767.0 + 0.5));
      twiddle_im[k] = int'($floor($sin(-2.0 * Pi * real'(k) / real'(NumPoints)) * 32767.0 + 0.5));
    end
  end

  // Samples in natural order and the spectrum result.
  int input_re [NumPoints];
  int input_im [NumPoints];
  int bins_re  [NumPoints];
  int bins_im  [NumPoints];

  function automatic int bit_reverse(input int index);
    int reversed;
    reversed = 0;
    for (int bit_number = 0; bit_number < NumStages; bit_number++) begin
      reversed |= ((index >> bit_number) & 1) << (NumStages - 1 - bit_number);
    end
    return reversed;
  endfunction

  // Decimation-in-time FFT in place (AN5165.hdl/DemoHardware.md section 7.1).
  task automatic transform;
    int       x_re [NumPoints];
    int       x_im [NumPoints];
    int       limit;
    int       half;
    int       twiddle_index;
    int       first;
    int       second;
    int       shift;
    bit       scale;
    longint   product_re;
    longint   product_im;
    longint   term_re;
    longint   term_im;
    longint   first_re;
    longint   first_im;

    for (int i = 0; i < NumPoints; i++) begin
      x_re[i] = input_re[bit_reverse(i)];
      x_im[i] = input_im[bit_reverse(i)];
    end

    for (int stage = 1; stage <= NumStages; stage++) begin
      limit = (stage == 1) ? Stage1Limit : StageLimit;
      scale = 1'b0;
      for (int i = 0; i < NumPoints; i++) begin
        if (x_re[i] >= limit || x_re[i] < -limit || x_im[i] >= limit || x_im[i] < -limit) begin
          scale = 1'b1;
        end
      end
      shift = 15 + int'(scale);
      half  = 1 << (stage - 1);

      for (int block = 0; block < NumPoints; block += 2 * half) begin
        for (int i = 0; i < half; i++) begin
          first         = block + i;
          second        = first + half;
          twiddle_index = i * (NumPoints / (2 * half));
          product_re = longint'(x_re[second]) * twiddle_re[twiddle_index]
                     - longint'(x_im[second]) * twiddle_im[twiddle_index];
          product_im = longint'(x_re[second]) * twiddle_im[twiddle_index]
                     + longint'(x_im[second]) * twiddle_re[twiddle_index];
          term_re  = (product_re + (longint'(1) << (shift - 1))) >>> shift;
          term_im  = (product_im + (longint'(1) << (shift - 1))) >>> shift;
          first_re = longint'(x_re[first]) >>> int'(scale);
          first_im = longint'(x_im[first]) >>> int'(scale);
          x_re[first]  = int'(first_re + term_re);
          x_im[first]  = int'(first_im + term_im);
          x_re[second] = int'(first_re - term_re);
          x_im[second] = int'(first_im - term_im);
        end
      end
    end

    for (int i = 0; i < NumPoints; i++) begin
      bins_re[i] = x_re[i];
      bins_im[i] = x_im[i];
    end
  endtask

  // --------------------------------------------------------------------------
  // Port-level behaviour.
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    StCollecting,
    StComputing,
    StOutputting
  } state_e;

  state_e      state_q;
  int unsigned collected_count_q;
  int unsigned clock_count_q;
  int unsigned bin_index_q;

  always_ff @(posedge CLK or negedge NGRST) begin
    if (!NGRST) begin
      state_q           <= StCollecting;
      collected_count_q <= 0;
      clock_count_q     <= 0;
      bin_index_q       <= 0;
      OUTP_READY        <= 1'b0;
      DATAO_RE          <= '0;
      DATAO_IM          <= '0;
    end else begin
      unique case (state_q)
        StCollecting: begin
          if (DATAI_VALID) begin
            input_re[collected_count_q] = int'(DATAI_RE);
            input_im[collected_count_q] = int'(DATAI_IM);
            if (collected_count_q == NumPoints - 1) begin
              transform();
              collected_count_q <= 0;
              clock_count_q     <= 0;
              state_q           <= StComputing;
            end else begin
              collected_count_q <= collected_count_q + 1;
            end
          end
        end

        StComputing: begin
          if (clock_count_q == ComputeClocks - 1) begin
            OUTP_READY    <= 1'b1;
            bin_index_q   <= 0;
            DATAO_RE      <= 16'(bins_re[0]);
            DATAO_IM      <= 16'(bins_im[0]);
            clock_count_q <= 0;
            state_q       <= StOutputting;
          end else begin
            clock_count_q <= clock_count_q + 1;
          end
        end

        StOutputting: begin
          if (clock_count_q == OutputClocks - 1) begin
            OUTP_READY <= 1'b0;
            state_q    <= StCollecting;
          end else begin
            clock_count_q <= clock_count_q + 1;
            bin_index_q   <= (bin_index_q + 1) % NumPoints;
            DATAO_RE      <= 16'(bins_re[(bin_index_q + 1) % NumPoints]);
            DATAO_IM      <= 16'(bins_im[(bin_index_q + 1) % NumPoints]);
          end
        end

        default: state_q <= StCollecting;
      endcase
    end
  end

  assign DATAO_VALID = OUTP_READY & READ_OUTP;
  assign BUF_READY   = (state_q == StCollecting);
  assign PONG        = 1'b0;

  wire unused_slow_clock = SLOWCLK;

endmodule

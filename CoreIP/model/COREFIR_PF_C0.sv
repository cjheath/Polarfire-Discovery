// COREFIR_PF_C0.sv  (simulation model)
//
// This is a behavioural model of the CoreFIR_PF core as configured in AN5165:
// 127 taps, symmetric, 16-bit signed data and coefficients, 48-bit output. Its
// arithmetic and timing follow AN5165.hdl/DemoHardware.md section 6, which was
// written from measurements of the real core because its source is encrypted.
//
// The sequencer sends 64 coefficient words, the centre tap first
// (AN5165.hdl/DemoHardware.md section 5 phase 1). The word received i-th (counting
// from 0) is c[63 - i], and the 127 taps are h[t] = c[t] for t <= 63, mirrored
// about t = 63.
//
// The model keeps every accepted sample in a delay line that moves only when
// DATAI_VALID is high, so the line holds its contents between runs. FIRO
// follows the delay line combinationally:
//
//     FIRO = sum over t of h[t] * x[count - 46 - t]
//
// where x[count - 1] is the newest accepted sample. With the sequencer's
// timing (AN5165.hdl/DemoHardware.md section 5 phase 2) output word n then equals
// sum h[t] * x[n - 47 - t], the formula of AN5165.hdl/DemoHardware.md section 6.
//
// The model does not reproduce the real core's start-up behaviour for the
// first 47 output words of a run (AN5165.hdl/DemoHardware.md section 6, "The first
// 47 outputs").

module COREFIR_PF_C0 (
  input  logic               CLK,
  input  logic               NGRST,         // active-low reset
  input  logic               RSTN,          // active-low reset (tied high in the design)
  input  logic               COEF_ON,       // pulse: the coefficient set is complete
  input  logic        [15:0] COEFI,         // coefficient word
  input  logic               COEFI_VALID,
  input  logic        [15:0] DATAI,         // sample word
  input  logic               DATAI_VALID,
  output logic signed [47:0] FIRO,          // full-precision sum
  output logic               FIRO_VALID     // unused by the design
);

  localparam int unsigned NumUniqueCoefficients = 64;
  localparam int unsigned NumTaps               = 2 * NumUniqueCoefficients - 1;
  localparam int unsigned OutputDelay           = 46;   // samples between input and output
  localparam int unsigned HistoryDepth          = OutputDelay + NumTaps - 1;

  logic signed [15:0] incoming_q [NumUniqueCoefficients];  // c[], as received
  int unsigned        incoming_count_q;
  logic signed [15:0] active_q [NumUniqueCoefficients];    // c[], in force
  logic signed [15:0] history_q [HistoryDepth];             // [0] = newest sample

  wire reset_n = NGRST & RSTN;

  always_ff @(posedge CLK or negedge reset_n) begin
    if (!reset_n) begin
      incoming_count_q <= 0;
      for (int unsigned i = 0; i < NumUniqueCoefficients; i++) begin
        incoming_q[i] <= '0;
        active_q[i]   <= '0;
      end
      for (int unsigned i = 0; i < HistoryDepth; i++) begin
        history_q[i] <= '0;
      end
    end else begin
      if (COEFI_VALID) begin
        incoming_q[NumUniqueCoefficients - 1 - incoming_count_q] <= COEFI;
        incoming_count_q <= incoming_count_q + 1;
      end
      if (COEF_ON) begin
        for (int unsigned i = 0; i < NumUniqueCoefficients; i++) begin
          active_q[i] <= incoming_q[i];
        end
        incoming_count_q <= 0;
      end
      if (DATAI_VALID) begin
        history_q[0] <= DATAI;
        for (int unsigned i = 1; i < HistoryDepth; i++) begin
          history_q[i] <= history_q[i - 1];
        end
      end
    end
  end

  always_comb begin
    logic signed [47:0] sum;
    sum = '0;
    for (int unsigned t = 0; t < NumTaps; t++) begin
      // h[t] is the unique coefficient t, or its mirror image past the centre.
      sum += 48'(active_q[(t < NumUniqueCoefficients) ? t : (NumTaps - 1 - t)])
           * 48'(history_q[OutputDelay - 1 + t]);
    end
    FIRO = sum;
  end

  assign FIRO_VALID = 1'b1;

endmodule

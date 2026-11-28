// core_fir.sv
//
// This module is a 127-tap symmetric FIR filter with 16-bit data and
// coefficients and a 48-bit output, bit-exact with the AN5165 CoreFIR_PF
// block. AN5165.hdl/DemoHardware.md section 6 specifies it.
//
// Interface
//   - Coefficients arrive one per clock with coefficient_valid_i high, centre
//     tap first: the word received i-th (counting from 0) is c[63 - i]. A pulse
//     on apply_coefficients_i then makes the set active. The 127 taps are
//     h[t] = c[t] for t <= 63, mirrored about t = 63.
//   - Samples arrive with sample_valid_i high. The filter advances one
//     sample per valid clock and holds its state while sample_valid_i is low,
//     so the delay line and pipeline keep their contents between runs.
//   - result_o is the full-precision sum, sign-extended to 48 bits:
//
//         result_o = sum over t of h[t] * x[count - OutputDelay - t]   (OutputDelay is 46 unless a parameter says otherwise)
//
//     where count is the number of samples accepted so far and x[count - 1]
//     is the newest. Samples before the first are zero.
//
// How the sum is computed in one pipeline
//   The symmetric taps pair up (t and 126 - t share a coefficient), so the
//   filter uses 64 multipliers: 63 of them multiply a sum of two samples by
//   one coefficient and the last multiplies the centre sample. The pipeline
//   has PipelineDepth = 8 register stages, all advancing together on
//   sample_valid_i:
//
//     1  pre-add the sample pairs
//     2  multiply by the coefficients
//     3-8  a six-level adder tree
//
//   The pipeline delays the result by 8 samples, so the taps read the delay
//   line 8 positions newer than the formula's, which cancels the delay. That
//   needs OutputDelay >= PipelineDepth + 1.
//
// For the first PipelineDepth samples after new coefficients take effect the
// result mixes old and new coefficients, because samples already in the
// pipeline were multiplied earlier. The AN5165 design never looks at those.

module core_fir #(
  parameter int unsigned OutputDelay = 46   // samples between input and output; at least PipelineDepth + 1
) (
  input  logic               clk_i,
  input  logic               rst_ni,

  input  logic               coefficient_valid_i,
  input  logic signed [15:0] coefficient_i,
  input  logic               apply_coefficients_i,

  input  logic               sample_valid_i,
  input  logic signed [15:0] sample_i,

  output logic signed [47:0] result_o
);

  localparam int unsigned NumUniqueCoefficients = 64;
  localparam int unsigned NumTaps               = 2 * NumUniqueCoefficients - 1;   // 127
  localparam int unsigned PipelineDepth         = 8;
  // Delay-line position of tap t's sample when the pipeline starts: the
  // newest sample is position 0, and the pipeline's delay is cancelled.
  localparam int unsigned TapBase               = OutputDelay - 1 - PipelineDepth;
  localparam int unsigned HistoryDepth          = TapBase + NumTaps;
  localparam int unsigned SumWidth              = 40;   // 33-bit products, 64 terms

  // --------------------------------------------------------------------------
  // Coefficients: collected, then made active by apply_coefficients_i.
  // --------------------------------------------------------------------------
  logic signed [15:0] incoming_q [NumUniqueCoefficients];
  logic signed [15:0] active_q   [NumUniqueCoefficients];
  logic [6:0]         incoming_count_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      incoming_count_q <= '0;
      for (int i = 0; i < NumUniqueCoefficients; i++) begin
        incoming_q[i] <= '0;
        active_q[i]   <= '0;
      end
    end else begin
      if (coefficient_valid_i) begin
        incoming_q[NumUniqueCoefficients - 1 - int'(incoming_count_q)] <= coefficient_i;
        incoming_count_q <= incoming_count_q + 1'b1;
      end
      if (apply_coefficients_i) begin
        for (int i = 0; i < NumUniqueCoefficients; i++) begin
          active_q[i] <= incoming_q[i];
        end
        incoming_count_q <= '0;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Sample delay line: position 0 is the newest accepted sample.
  // --------------------------------------------------------------------------
  logic signed [15:0] history_q [HistoryDepth];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      for (int i = 0; i < HistoryDepth; i++) begin
        history_q[i] <= '0;
      end
    end else if (sample_valid_i) begin
      history_q[0] <= sample_i;
      for (int i = 1; i < HistoryDepth; i++) begin
        history_q[i] <= history_q[i - 1];
      end
    end
  end

  // --------------------------------------------------------------------------
  // Pipeline stage 1: add the two samples that share a coefficient.
  // Unique coefficient u pairs taps u and 126 - u; coefficient 63 has one tap.
  // --------------------------------------------------------------------------
  logic signed [16:0] pair_sum_q [NumUniqueCoefficients];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      for (int u = 0; u < NumUniqueCoefficients; u++) begin
        pair_sum_q[u] <= '0;
      end
    end else if (sample_valid_i) begin
      for (int u = 0; u < NumUniqueCoefficients - 1; u++) begin
        pair_sum_q[u] <= 17'(history_q[TapBase + u]) + 17'(history_q[TapBase + NumTaps - 1 - u]);
      end
      pair_sum_q[NumUniqueCoefficients - 1] <= 17'(history_q[TapBase + NumUniqueCoefficients - 1]);
    end
  end

  // --------------------------------------------------------------------------
  // Pipeline stage 2: multiply.
  // --------------------------------------------------------------------------
  logic signed [SumWidth-1:0] level_q [7][NumUniqueCoefficients];   // [0] = products
  logic signed [32:0]         product [NumUniqueCoefficients];       // 17 x 16 bits

  always_comb begin
    for (int u = 0; u < NumUniqueCoefficients; u++) begin
      product[u] = pair_sum_q[u] * active_q[u];
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      for (int u = 0; u < NumUniqueCoefficients; u++) begin
        level_q[0][u] <= '0;
      end
    end else if (sample_valid_i) begin
      for (int u = 0; u < NumUniqueCoefficients; u++) begin
        level_q[0][u] <= SumWidth'(product[u]);
      end
    end
  end

  // --------------------------------------------------------------------------
  // Pipeline stages 3 to 8: adder tree, 64 terms down to one.
  // --------------------------------------------------------------------------
  for (genvar level = 1; level <= 6; level++) begin : g_tree
    for (genvar n = 0; n < (NumUniqueCoefficients >> level); n++) begin : g_node
      always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
          level_q[level][n] <= '0;
        end else if (sample_valid_i) begin
          level_q[level][n] <= level_q[level - 1][2 * n] + level_q[level - 1][2 * n + 1];
        end
      end
    end
  end

  assign result_o = 48'(level_q[6][0]);

endmodule

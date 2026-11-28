// COREFIR_PF_C0.sv  (compatibility wrapper)
//
// This wrapper presents core_fir under the module and port names Libero
// generates for CoreFIR_PF, so AN5165.hdl/ can use it in place of
// CoreIP/model/COREFIR_PF_C0.sv, and it gives the core's timing as Microchip's own
// RTL shows it in simulation (Apps/dsp/vendor_sim):
//
//   - After COEF_ON, the core gives no result for the first 39 samples. Each
//     sample after those gives one result, and FIRO_VALID is high for one clock
//     when FIRO holds it. The result for sample m is the filter's output m - 39.
//   - The result comes 7 clocks after the clock in which DATAI_VALID is high for
//     sample m, whatever the gaps between the samples.
//   - FIRO holds its value between results.
//
// With a sample on every clock, FIRO then shows what core_fir with its delay of
// 46 shows, which is what the AN5165 demo reads.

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
  output logic               FIRO_VALID     // high for the clock in which FIRO holds a new result
);

  localparam int unsigned FillSamples = 39;   // samples that enter before the first result
  localparam int unsigned TailClocks  = 7;    // clocks from a sample to its result

  wire reset_n = NGRST & RSTN;
  logic signed [47:0] core_result;

  // With a delay of 40, core_fir's result right after sample m is accepted is the filter's output m - 39.
  core_fir #(.OutputDelay(FillSamples + 1)) u_core (
    .clk_i               (CLK),
    .rst_ni              (reset_n),
    .coefficient_valid_i (COEFI_VALID),
    .coefficient_i       (COEFI),
    .apply_coefficients_i(COEF_ON),
    .sample_valid_i      (DATAI_VALID),
    .sample_i            (DATAI),
    .result_o            (core_result)
  );

  int unsigned             fill_q;                      // samples accepted since COEF_ON, up to FillSamples
  logic [TailClocks-1:0]   valid_q;                     // valid_q[k] is high k + 1 clocks after the sample's clock
  logic signed [47:0]      data_q [1:TailClocks-1];     // data_q[k] goes with valid_q[k]

  always_ff @(posedge CLK or negedge reset_n) begin
    if (!reset_n) begin
      fill_q  <= 0;
      valid_q <= '0;
      for (int unsigned k = 1; k < TailClocks; k++) data_q[k] <= '0;
    end else begin
      if (COEF_ON) fill_q <= 0;
      else if (DATAI_VALID && fill_q < FillSamples) fill_q <= fill_q + 1;
      valid_q <= {valid_q[TailClocks-2:0], DATAI_VALID && !COEF_ON && (fill_q >= FillSamples)};
      // The core's result is ready one clock after the sample's clock.
      if (valid_q[0]) data_q[1] <= core_result;
      for (int unsigned k = 2; k < TailClocks; k++) begin
        if (valid_q[k - 1]) data_q[k] <= data_q[k - 1];
      end
    end
  end

  assign FIRO       = data_q[TailClocks - 1];
  assign FIRO_VALID = valid_q[TailClocks - 1];

endmodule

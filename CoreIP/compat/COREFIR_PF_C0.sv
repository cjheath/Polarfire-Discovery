// COREFIR_PF_C0.sv  (compatibility wrapper)
//
// This wrapper presents core_fir under the module and port names Libero
// generates for CoreFIR_PF, so AN5165/HDL/ can use it in place of
// CoreIP/model/COREFIR_PF_C0.sv.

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
  output logic               FIRO_VALID     // unused by the design: always high
);

  core_fir u_core (
    .clk_i               (CLK),
    .rst_ni              (NGRST & RSTN),
    .coefficient_valid_i (COEFI_VALID),
    .coefficient_i       (COEFI),
    .apply_coefficients_i(COEF_ON),
    .sample_valid_i      (DATAI_VALID),
    .sample_i            (DATAI),
    .result_o            (FIRO)
  );

  assign FIRO_VALID = 1'b1;

endmodule

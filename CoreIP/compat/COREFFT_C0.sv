// COREFFT_C0.sv  (compatibility wrapper)
//
// This wrapper presents core_fft under the module and port names Libero
// generates for CoreFFT, so AN5165/HDL/ can use it in place of
// CoreIP/model/COREFFT_C0.sv.
//
// The design ties READ_OUTP high, and core_fft always streams its output, so
// READ_OUTP only gates DATAO_VALID here. SLOWCLK is unused.

module COREFFT_C0 #(
  parameter int unsigned OutputClocks = 512
) (
  input  logic               CLK,
  input  logic               SLOWCLK,
  input  logic               NGRST,         // active-low reset
  input  logic signed [15:0] DATAI_RE,
  input  logic signed [15:0] DATAI_IM,
  input  logic               DATAI_VALID,
  input  logic               READ_OUTP,
  output logic signed [15:0] DATAO_RE,
  output logic signed [15:0] DATAO_IM,
  output logic               DATAO_VALID,
  output logic               OUTP_READY,
  output logic               BUF_READY,
  output logic               PONG
);

  core_fft #(.OutputClocks(OutputClocks)) u_core (
    .clk_i              (CLK),
    .rst_ni             (NGRST),
    .sample_re_i        (DATAI_RE),
    .sample_im_i        (DATAI_IM),
    .sample_valid_i     (DATAI_VALID),
    .accepting_samples_o(BUF_READY),
    .bin_re_o           (DATAO_RE),
    .bin_im_o           (DATAO_IM),
    .output_ready_o     (OUTP_READY)
  );

  assign DATAO_VALID = OUTP_READY & READ_OUTP;
  assign PONG        = 1'b0;

  wire unused_slow_clock = SLOWCLK;

endmodule

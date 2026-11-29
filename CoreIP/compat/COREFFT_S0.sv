// COREFFT_S0.sv  (compatibility wrapper)
//
// This wrapper presents core_fft_stream under the module and port names that Libero generates for the streaming CoreFFT of the DSP port (COREFFT_S0, AN5165.hdl/libero/COREFFT_S0.tcl),
// so PFSOC_DSP_SHARED_TOP can use it in place of the vendor core.
//
// REFRESH has no effect, as in the core (the twiddle tables it would load again hold the same values).

module COREFFT_S0 (
  input  logic               CLK,
  input  logic               CLKEN,
  input  logic signed [15:0] DATAI_IM,
  input  logic signed [15:0] DATAI_RE,
  input  logic               INVERSE_STRM,
  input  logic               NGRST,          // active-low reset
  input  logic               REFRESH,
  input  logic               RST,
  input  logic               SLOWCLK,
  input  logic               START,
  output logic signed [15:0] DATAO_IM,
  output logic signed [15:0] DATAO_RE,
  output logic               DATAO_VALID,
  output logic               OUTP_READY,
  output logic               OVFLOW_FLAG,
  output logic               RFS
);

  core_fft_stream u_core (
    .clk_i             (CLK),
    .rst_ni            (NGRST),
    .clk_en_i          (CLKEN),
    .reset_i           (RST),
    .slow_clk_i        (SLOWCLK),
    .start_i           (START),
    .inverse_i         (INVERSE_STRM),
    .sample_re_i       (DATAI_RE),
    .sample_im_i       (DATAI_IM),
    .bin_re_o          (DATAO_RE),
    .bin_im_o          (DATAO_IM),
    .bin_valid_o       (DATAO_VALID),
    .output_ready_o    (OUTP_READY),
    .overflow_o        (OVFLOW_FLAG),
    .ready_for_frame_o (RFS)
  );

  wire unused_refresh = REFRESH;

endmodule

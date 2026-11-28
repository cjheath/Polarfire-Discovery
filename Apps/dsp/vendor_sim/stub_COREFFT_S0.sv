// stub_COREFFT_S0.sv: a stand-in for the streaming CoreFFT in the simulation of the in-place core (make run), which cannot hold both
// cores in one Libero project. It has the ports of COREFFT_S0 and does nothing.

module COREFFT_S0 (
  input  logic        CLK,
  input  logic        CLKEN,
  input  logic [15:0] DATAI_IM,
  input  logic [15:0] DATAI_RE,
  input  logic        INVERSE_STRM,
  input  logic        NGRST,
  input  logic        REFRESH,
  input  logic        RST,
  input  logic        SLOWCLK,
  input  logic        START,
  output logic [15:0] DATAO_IM,
  output logic [15:0] DATAO_RE,
  output logic        DATAO_VALID,
  output logic        OUTP_READY,
  output logic        OVFLOW_FLAG,
  output logic        RFS
);
  logic unused_inputs;
  assign unused_inputs = &{1'b0, CLK, CLKEN, DATAI_IM, DATAI_RE, INVERSE_STRM, NGRST, REFRESH, RST, SLOWCLK, START};
  assign DATAO_IM = '0;
  assign DATAO_RE = '0;
  assign DATAO_VALID = 1'b0;
  assign OUTP_READY = 1'b0;
  assign OVFLOW_FLAG = 1'b0;
  assign RFS = 1'b0;
endmodule

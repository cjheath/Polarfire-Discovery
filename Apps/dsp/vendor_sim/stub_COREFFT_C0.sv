// stub_COREFFT_C0.sv: a stand-in for the in-place CoreFFT in the simulation of the streaming core (make run-stream), which cannot hold both
// cores in one Libero project. It has the ports of COREFFT_C0 and does nothing.

module COREFFT_C0 (
  input  logic        CLK,
  input  logic        SLOWCLK,
  input  logic        NGRST,
  input  logic [15:0] DATAI_RE,
  input  logic [15:0] DATAI_IM,
  input  logic        DATAI_VALID,
  input  logic        READ_OUTP,
  output logic [15:0] DATAO_RE,
  output logic [15:0] DATAO_IM,
  output logic        DATAO_VALID,
  output logic        OUTP_READY,
  output logic        BUF_READY,
  output logic        PONG
);
  logic unused_inputs;
  assign unused_inputs = &{1'b0, CLK, SLOWCLK, NGRST, DATAI_RE, DATAI_IM, DATAI_VALID, READ_OUTP};
  assign DATAO_RE = '0;
  assign DATAO_IM = '0;
  assign DATAO_VALID = 1'b0;
  assign OUTP_READY = 1'b0;
  assign BUF_READY = 1'b0;
  assign PONG = 1'b0;
endmodule

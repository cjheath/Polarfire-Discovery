// COREFFT_S0_capture.sv
//
// This module has the ports of the streaming CoreFFT (COREFFT_S0), and records the samples that it is given instead of transforming them: after a
// START it takes 256 samples, one a clock from the clock after START, into log_q. It asks for a frame (RFS) whenever it is not taking one. It
// gives no bins. dma_link_sim_top reads count_q and log_q to check what reached the core.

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

  logic [31:0] log_q [4096];
  logic [12:0] count_q;
  logic [8:0]  left_q;
  logic        taking_q;

  always_ff @(posedge CLK or negedge NGRST) begin
    if (!NGRST) begin
      count_q  <= '0;
      left_q   <= '0;
      taking_q <= 1'b0;
    end else if (START) begin
      taking_q <= 1'b1;
      left_q   <= 9'd256;
    end else if (taking_q) begin
      log_q[count_q[11:0]] <= {DATAI_IM, DATAI_RE};
      count_q <= count_q + 13'd1;
      left_q  <= left_q - 9'd1;
      if (left_q == 9'd1) taking_q <= 1'b0;
    end
  end

  assign RFS         = !taking_q && !START;
  assign DATAO_IM    = '0;
  assign DATAO_RE    = '0;
  assign DATAO_VALID = 1'b0;
  assign OUTP_READY  = 1'b0;
  assign OVFLOW_FLAG = 1'b0;

  logic unused;
  assign unused = &{1'b0, CLKEN, INVERSE_STRM, REFRESH, RST, SLOWCLK};

endmodule

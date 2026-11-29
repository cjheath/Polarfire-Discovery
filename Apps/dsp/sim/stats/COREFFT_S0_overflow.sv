// COREFFT_S0_overflow.sv
//
// This module has the ports of the streaming CoreFFT (COREFFT_S0). It takes the 256 samples of each frame that START announces and puts out 256 bins of 0 for it, with OVFLOW_FLAG as the
// real core gives it: a level that is set at OUTP_READY and held until the next one. The flag is set for a frame in which a sample had a real part of 0x7FFF, so that a test can make the
// frames that overflow. It asks for a frame (RFS) whenever it is not taking one.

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

  logic [8:0] left_q;
  logic       taking_q;
  logic       seen_q;          // a sample of the frame in the core had a real part of 0x7FFF
  logic       level_q;         // the flag of the frame that is going out
  logic [2:0] wait_q;
  logic       waiting_q;
  logic       ready_q;
  logic       ready_d_q;
  logic [8:0] out_left_q;

  always_ff @(posedge CLK or negedge NGRST) begin
    if (!NGRST) begin
      left_q     <= '0;
      taking_q   <= 1'b0;
      seen_q     <= 1'b0;
      level_q    <= 1'b0;
      wait_q     <= '0;
      waiting_q  <= 1'b0;
      ready_q    <= 1'b0;
      ready_d_q  <= 1'b0;
      out_left_q <= '0;
    end else begin
      ready_q   <= 1'b0;
      ready_d_q <= ready_q;
      if (START) begin
        taking_q <= 1'b1;
        left_q   <= 9'd256;
        seen_q   <= 1'b0;
      end else if (taking_q) begin
        if (DATAI_RE == 16'h7FFF) seen_q <= 1'b1;
        left_q <= left_q - 9'd1;
        if (left_q == 9'd1) begin
          taking_q  <= 1'b0;
          waiting_q <= 1'b1;
          wait_q    <= 3'd4;
        end
      end
      if (waiting_q) begin
        wait_q <= wait_q - 3'd1;
        if (wait_q == 3'd1) begin
          waiting_q <= 1'b0;
          ready_q   <= 1'b1;
          level_q   <= seen_q;
        end
      end
      if (ready_d_q) out_left_q <= 9'd256;
      else if (out_left_q != '0) out_left_q <= out_left_q - 9'd1;
    end
  end

  assign RFS         = !taking_q && !START;
  assign OUTP_READY  = ready_q;
  assign DATAO_VALID = (out_left_q != '0);
  assign OVFLOW_FLAG = level_q;
  assign DATAO_IM    = '0;
  assign DATAO_RE    = '0;

  logic unused;
  assign unused = &{1'b0, CLKEN, DATAI_IM, INVERSE_STRM, REFRESH, RST, SLOWCLK};

endmodule

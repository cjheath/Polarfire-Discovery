// stream_capture_tb.sv
//
// A testbench for Microchip's streaming CoreFFT (COREFFT_S0) in Libero's ModelSim. It plays a script of pin values from stim.txt, one clock for each
// "C" line, and logs every input and output pin at every rising edge of CLK to capture_out.txt. The script has one command to a line, numbers in hexadecimal
// except the counts:
//
//   C start clken inverse ngrst refresh rst re im   one clock with these pin values (the core samples them at the next rising edge)
//   I n                                             n clocks with every input 0 except CLKEN, INVERSE 0 and NGRST 1
//   W                                               idle clocks until RFS is high and NGRST is 1 (at most 100000)
//   END                                             finish
//
// capture_out.txt has one line for each rising edge, with the values just before the edge:
//   cycle start clken inverse ngrst refresh rst re im   rfs outp_ready datao_valid ovflow datao_re datao_im
// The core's clock is 200 MHz and SLOWCLK is 25 MHz from the same phase, as in the design.

`timescale 1ns/1ps

module stream_capture_tb;

  logic        CLK = 1'b0;
  logic        SLOWCLK = 1'b0;
  always #2.5 CLK = ~CLK;
  always #20 SLOWCLK = ~SLOWCLK;

  logic        NGRST = 1'b0, CLKEN = 1'b1, START = 1'b0, INVERSE = 1'b0, REFRESH = 1'b0, RST = 1'b0;
  logic [15:0] RE = 16'd0, IM = 16'd0;
  wire  [15:0] ORE, OIM;
  wire         DV, ORDY, OV, RFS;

  COREFFT_S0 dut (
    .CLK(CLK), .CLKEN(CLKEN), .DATAI_IM(IM), .DATAI_RE(RE), .INVERSE_STRM(INVERSE), .NGRST(NGRST), .REFRESH(REFRESH), .RST(RST),
    .SLOWCLK(SLOWCLK), .START(START), .DATAO_IM(OIM), .DATAO_RE(ORE), .DATAO_VALID(DV), .OUTP_READY(ORDY), .OVFLOW_FLAG(OV), .RFS(RFS));

  integer fd_cmd, fd_out, cycle, status, count, i, waited;
  reg [8*8-1:0] word;
  reg [3:0] a_start, a_clken, a_inv, a_ngrst, a_refresh, a_rst;
  reg [15:0] a_re, a_im;

  initial cycle = 0;
  always @(posedge CLK) begin
    $fdisplay(fd_out, "%0d %0x %0x %0x %0x %0x %0x %04x %04x %0x %0x %0x %0x %04x %04x", cycle, START, CLKEN, INVERSE, NGRST, REFRESH, RST, RE, IM,
              RFS, ORDY, DV, OV, ORE, OIM);
    cycle = cycle + 1;
  end

  task automatic one_clock(input s, input ce, input inv, input ng, input rf, input rs, input [15:0] re, input [15:0] im);
    begin
      START = s; CLKEN = ce; INVERSE = inv; NGRST = ng; REFRESH = rf; RST = rs; RE = re; IM = im;
      @(negedge CLK);
    end
  endtask

  initial begin
    fd_cmd = $fopen("stim.txt", "r");
    fd_out = $fopen("capture_out.txt", "w");
    if (fd_cmd == 0 || fd_out == 0) $finish;
    @(negedge CLK);
    while (!$feof(fd_cmd)) begin
      status = $fscanf(fd_cmd, "%s", word);
      if (status == 1) begin
        if (word == "C") begin
          status = $fscanf(fd_cmd, "%h %h %h %h %h %h %h %h", a_start, a_clken, a_inv, a_ngrst, a_refresh, a_rst, a_re, a_im);
          one_clock(a_start[0], a_clken[0], a_inv[0], a_ngrst[0], a_refresh[0], a_rst[0], a_re, a_im);
        end else if (word == "I") begin
          status = $fscanf(fd_cmd, "%d", count);
          for (i = 0; i < count; i = i + 1) one_clock(1'b0, 1'b1, 1'b0, 1'b1, 1'b0, 1'b0, 16'd0, 16'd0);
        end else if (word == "W") begin
          waited = 0;
          while (!(RFS === 1'b1 && NGRST === 1'b1) && waited < 100000) begin
            one_clock(1'b0, 1'b1, 1'b0, 1'b1, 1'b0, 1'b0, 16'd0, 16'd0);
            waited = waited + 1;
          end
        end else if (word == "END") begin
          $fclose(fd_out);
          $finish;
        end
      end
    end
    $fclose(fd_out);
    $finish;
  end

endmodule

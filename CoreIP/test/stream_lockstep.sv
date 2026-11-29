// stream_lockstep.sv  (test)
//
// This testbench replays a capture of Microchip's streaming CoreFFT (CoreIP/stream_capture, capture_out.txt) on COREFFT_S0 (CoreIP/compat/COREFFT_S0.sv, the clone) and compares the
// handshake outputs (RFS, OUTP_READY, DATAO_VALID, OVFLOW_FLAG) at every clock, and the bins in every clock where the capture has DATAO_VALID high. The data
// outputs between frames are not compared: the core leaves them as whatever its pipeline holds. After a clock with CLKEN low the core's bins are garbage until the next reset (the
// capture shows frames that come out wrong after a stall in a frame, and the clone does not copy that), so only the handshake pins are compared then.
//
// The plusarg is +capture=<file>: one line for each clock, with the values just before the rising edge:
//   cycle start clken inverse ngrst refresh rst re im   rfs outp_ready datao_valid ovflow datao_re datao_im
// The clocks are those of the capture's testbench: CLK 200 MHz, SLOWCLK 25 MHz from the same phase.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
// verilator lint_off UNUSEDSIGNAL
module stream_lockstep;

  logic        clk = 1'b0;
  logic        slow = 1'b0;
  always #2.5 clk = ~clk;
  always #20 slow = ~slow;

  logic        start = 1'b0, clken = 1'b1, inverse = 1'b0, ngrst = 1'b0, refresh = 1'b0, rst = 1'b0;
  logic [15:0] re = 16'd0, im = 16'd0;
  wire  [15:0] ore, oim;
  wire         rfs, ordy, dv, ov;

  COREFFT_S0 dut (
    .CLK(clk), .CLKEN(clken), .DATAI_IM(im), .DATAI_RE(re), .INVERSE_STRM(inverse), .NGRST(ngrst), .REFRESH(refresh), .RST(rst), .SLOWCLK(slow),
    .START(start), .DATAO_IM(oim), .DATAO_RE(ore), .DATAO_VALID(dv), .OUTP_READY(ordy), .OVFLOW_FLAG(ov), .RFS(rfs));

  integer fd, status, cycle, mismatches, handshake_bad, data_bad, compared_data, lines, skipped_data;
  logic stalled;
  reg [8*256-1:0] path;
  reg [3:0] e_rfs, e_ordy, e_dv, e_ov, f_start, f_clken, f_inv, f_ngrst, f_refresh, f_rst;
  reg [15:0] f_re, f_im, e_ore, e_oim;
  reg [31:0] f_cycle;

  initial begin
    mismatches = 0; handshake_bad = 0; data_bad = 0; compared_data = 0; lines = 0; skipped_data = 0; stalled = 1'b0;
    if (!$value$plusargs("capture=%s", path)) begin
      $display("stream_lockstep: no +capture=<file>");
      $finish;
    end
    fd = $fopen(path, "r");
    if (fd == 0) begin
      $display("stream_lockstep: cannot open the capture");
      $finish;
    end
    // The capture's first line is the clock at time 0, before the first rising edge (at 2.5 ns): apply it now, and each later line at the falling edge before its rising edge.
    while (!$feof(fd)) begin
      status = $fscanf(fd, "%d %h %h %h %h %h %h %h %h %h %h %h %h %h %h", f_cycle, f_start, f_clken, f_inv, f_ngrst, f_refresh, f_rst, f_re, f_im,
                       e_rfs, e_ordy, e_dv, e_ov, e_ore, e_oim);
      if (status == 15) begin
        start = f_start[0]; clken = f_clken[0]; inverse = f_inv[0]; ngrst = f_ngrst[0]; refresh = f_refresh[0]; rst = f_rst[0]; re = f_re; im = f_im;
        // The capture's values are those just before the rising edge, so compare then.
        #2.4;
        lines = lines + 1;
        if (f_clken[0] === 1'b0) stalled = 1'b1;
        if (f_ngrst[0] === 1'b0) stalled = 1'b0;
        if (!$isunknown(e_rfs) && rfs !== e_rfs[0]) begin handshake_bad = handshake_bad + 1; report("RFS", e_rfs[0], rfs); end
        if (!$isunknown(e_ordy) && ordy !== e_ordy[0]) begin handshake_bad = handshake_bad + 1; report("OUTP_READY", e_ordy[0], ordy); end
        if (!$isunknown(e_dv) && dv !== e_dv[0]) begin handshake_bad = handshake_bad + 1; report("DATAO_VALID", e_dv[0], dv); end
        if (!$isunknown(e_ov) && ov !== e_ov[0]) begin handshake_bad = handshake_bad + 1; report("OVFLOW_FLAG", e_ov[0], ov); end
        if (e_dv === 4'd1 && stalled) skipped_data = skipped_data + 1;
        if (e_dv === 4'd1 && !stalled) begin
          compared_data = compared_data + 1;
          if (ore !== e_ore || oim !== e_oim) begin
            data_bad = data_bad + 1;
            if (data_bad <= 10) $display("MISMATCH clock %0d: bins %04x %04x, capture %04x %04x", f_cycle, ore, oim, e_ore, e_oim);
          end
        end
        @(negedge clk);
      end else if (!$feof(fd)) begin
        status = $fgetc(fd);
      end
    end
    $display("stream_lockstep: %0d clocks, %0d handshake mismatches, %0d of %0d data clocks differ (%0d data clocks after a CLKEN stall not compared)", lines, handshake_bad, data_bad, compared_data, skipped_data);
    if (handshake_bad == 0 && data_bad == 0) $display("stream_lockstep: PASS");
    else $display("stream_lockstep: FAIL");
    $finish;
  end

  task report(input [8*12-1:0] name, input expected, input got);
    begin
      mismatches = mismatches + 1;
      if (mismatches <= 20) $display("MISMATCH clock %0d: %0s is %0d, capture %0d", f_cycle, name, got, expected);
    end
  endtask

endmodule

// dsp_stats.sv
//
// This module counts what goes through a DSP port, so that software can tell how hard the input is driven: four 32-bit counters and the largest amplitude seen. It reads
// the counters through a snapshot, and it can judge them on its own at the end of a window of samples. The FIR port and the streaming FFT port each have one. It runs on the
// clock of the cores, in stages of one register each, so that it meets timing there: a count takes 3 clocks to reach the counters, and a window ends on the registered counts.
//
// Registers (the port decodes them as words 12 to 14 of its block, and gives each its own meaning to the four counters):
//
//   12 STAT_CTRL   write: bit 0 SNAPSHOT (copies the counters and the peak into the snapshot and clears them, in one clock; counts that arrive in that clock go to the next snapshot).
//                  read: bit 0 SATURATED (a counter reached 0xFFFF_FFFF and stayed there, since the last snapshot)
//   13 STAT_INDEX  read and write: which register STAT_DATA reaches (0 to 11)
//   14 STAT_DATA   the register that STAT_INDEX names:
//                    0 to 3  COUNT0 to COUNT3 of the last snapshot (read only)
//                    4       PEAK, the largest amplitude of the last snapshot (read only)
//                    5       SEQUENCE, how many snapshots there have been (read only; read it before and after the counters, and read again if it changed)
//                    6, 7    0 (reserved)
//                    8       THRESHOLD, the amplitude from which a sample counts as clipped (default 29491, 90% of full scale)
//                    9       WINDOW_LOG2, the window is 2**WINDOW_LOG2 samples of COUNT0; 0 turns windows off (default 0), and a value above 30 is held at 30
//                    10      LIMIT1, the most COUNT1 may reach in a window (default 0xFFFF_FFFF)
//                    11      LIMIT3, the most COUNT3 may reach in a window (default 0xFFFF_FFFF)
//
// The port gives the unit one bit for each of COUNT0, COUNT2 and COUNT3 at a clock where the event happens, and the amplitude of each sample in peak_i, with peak_valid_i high. The unit counts
// COUNT1 itself: the samples whose amplitude is THRESHOLD or more (bit 1 of count_i is not used).
// When COUNT0 reaches the window, the unit takes a snapshot by itself, and it raises clip_high_o for one clock if COUNT1 is above LIMIT1, and fault_high_o if COUNT3 is above LIMIT3.
// A counter holds 0xFFFF_FFFF when it is full: it does not wrap. restart_i clears everything and puts the defaults back.

module dsp_stats (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        restart_i,

  input  logic        ctrl_write_i,       // a write to STAT_CTRL, for one clock
  input  logic        index_write_i,
  input  logic        data_write_i,
  input  logic [31:0] wdata_i,
  output logic [31:0] ctrl_rdata_o,
  output logic [31:0] index_rdata_o,
  output logic [31:0] data_rdata_o,
  output logic        data_read_ok_o,     // the index names a register that you can read
  output logic        data_write_ok_o,    // the index names a register that you can write

  input  logic [3:0]  count_i,            // add 1 to COUNT0, COUNT2 and COUNT3 if their bits are set, at this clock; bit 1 is not used
  input  logic        peak_valid_i,       // peak_i carries the amplitude of a sample at this clock
  input  logic [15:0] peak_i,

  output logic        clip_high_o,
  output logic        fault_high_o
);

  localparam logic [31:0] Full = 32'hFFFF_FFFF;

  // --- stage 1: the port's counts, registered ---
  logic [2:0]  inc1_q;                    // COUNT3, COUNT2 and COUNT0
  logic        valid1_q;
  logic [15:0] mag1_q;

  // --- stage 2: which samples are clipped ---
  logic [3:0]  inc2_q;
  logic        valid2_q;
  logic [15:0] mag2_q;

  // --- stage 3: the counters, which the window and the snapshot judge from their registers ---
  logic [31:0] live_q [4];
  logic [15:0] live_peak_q;
  logic [31:0] snap_q [4];
  logic [15:0] snap_peak_q;
  logic [31:0] sequence_q;
  logic        saturated_q;
  logic [3:0]  index_q;
  logic [15:0] threshold_q;
  logic [4:0]  window_log2_q;
  logic [31:0] window_size_q;
  logic [31:0] limit1_q;
  logic [31:0] limit3_q;

  logic [32:0] sum [4];
  always_comb begin
    for (int k = 0; k < 4; k++) sum[k] = {1'b0, live_q[k]} + 33'(inc2_q[k]);
  end
  wire [15:0] peak_in = valid2_q ? mag2_q : 16'd0;

  wire window_on   = (window_log2_q != '0);
  wire window_done = window_on && (live_q[0] >= window_size_q);
  wire snapshot    = (ctrl_write_i && wdata_i[0]) || window_done;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      inc1_q        <= '0;
      valid1_q      <= 1'b0;
      mag1_q        <= '0;
      inc2_q        <= '0;
      valid2_q      <= 1'b0;
      mag2_q        <= '0;
      for (int k = 0; k < 4; k++) begin
        live_q[k] <= '0;
        snap_q[k] <= '0;
      end
      live_peak_q   <= '0;
      snap_peak_q   <= '0;
      sequence_q    <= '0;
      saturated_q   <= 1'b0;
      index_q       <= '0;
      threshold_q   <= 16'd29491;
      window_log2_q <= '0;
      window_size_q <= '0;
      limit1_q      <= Full;
      limit3_q      <= Full;
      clip_high_o   <= 1'b0;
      fault_high_o  <= 1'b0;
    end else if (restart_i) begin
      inc1_q        <= '0;
      valid1_q      <= 1'b0;
      mag1_q        <= '0;
      inc2_q        <= '0;
      valid2_q      <= 1'b0;
      mag2_q        <= '0;
      for (int k = 0; k < 4; k++) begin
        live_q[k] <= '0;
        snap_q[k] <= '0;
      end
      live_peak_q   <= '0;
      snap_peak_q   <= '0;
      sequence_q    <= '0;
      saturated_q   <= 1'b0;
      index_q       <= '0;
      threshold_q   <= 16'd29491;
      window_log2_q <= '0;
      window_size_q <= '0;
      limit1_q      <= Full;
      limit3_q      <= Full;
      clip_high_o   <= 1'b0;
      fault_high_o  <= 1'b0;
    end else begin
      // stages 1 and 2
      inc1_q   <= {count_i[3], count_i[2], count_i[0]};
      valid1_q <= peak_valid_i;
      mag1_q   <= peak_i;
      inc2_q   <= {inc1_q[2], inc1_q[1], valid1_q && (mag1_q >= threshold_q), inc1_q[0]};
      valid2_q <= valid1_q;
      mag2_q   <= mag1_q;

      // stage 3
      clip_high_o  <= window_done && (live_q[1] > limit1_q);
      fault_high_o <= window_done && (live_q[3] > limit3_q);
      if (snapshot) begin
        for (int k = 0; k < 4; k++) begin
          snap_q[k] <= live_q[k];
          live_q[k] <= 32'(inc2_q[k]);
        end
        snap_peak_q <= live_peak_q;
        live_peak_q <= peak_in;
        sequence_q  <= (sequence_q == Full) ? Full : sequence_q + 32'd1;
        saturated_q <= 1'b0;
      end else begin
        for (int k = 0; k < 4; k++) live_q[k] <= sum[k][32] ? Full : sum[k][31:0];
        if (peak_in > live_peak_q) live_peak_q <= peak_in;
        if (sum[0][32] || sum[1][32] || sum[2][32] || sum[3][32] || (live_q[0] == Full) || (live_q[1] == Full) || (live_q[2] == Full) || (live_q[3] == Full))
          saturated_q <= 1'b1;
      end
      if (index_write_i) index_q <= wdata_i[3:0];
      if (data_write_i && data_write_ok_o) begin
        case (index_q)
          4'd8:  threshold_q   <= wdata_i[15:0];
          4'd9:  begin
            window_log2_q <= (wdata_i > 32'd30) ? 5'd30 : wdata_i[4:0];
            window_size_q <= (wdata_i > 32'd30) ? (32'd1 << 30) : (32'd1 << wdata_i[4:0]);
          end
          4'd10: limit1_q      <= wdata_i;
          4'd11: limit3_q      <= wdata_i;
          default: ;
        endcase
      end
    end
  end

  assign data_read_ok_o  = (index_q <= 4'd11);
  assign data_write_ok_o = (index_q >= 4'd8) && (index_q <= 4'd11);
  assign ctrl_rdata_o    = {31'd0, saturated_q};
  assign index_rdata_o   = {28'd0, index_q};

  always_comb begin
    data_rdata_o = '0;
    case (index_q)
      4'd0:  data_rdata_o = snap_q[0];
      4'd1:  data_rdata_o = snap_q[1];
      4'd2:  data_rdata_o = snap_q[2];
      4'd3:  data_rdata_o = snap_q[3];
      4'd4:  data_rdata_o = {16'd0, snap_peak_q};
      4'd5:  data_rdata_o = sequence_q;
      4'd8:  data_rdata_o = {16'd0, threshold_q};
      4'd9:  data_rdata_o = {27'd0, window_log2_q};
      4'd10: data_rdata_o = limit1_q;
      4'd11: data_rdata_o = limit3_q;
      default: data_rdata_o = '0;
    endcase
  end

  wire unused = &{1'b0, count_i[1]};

endmodule

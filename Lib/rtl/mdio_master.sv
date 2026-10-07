// mdio_master.sv
//
// This module is an IEEE 802.3 clause 22 station manager. Each register access sends a 32-bit
// preamble and the 32-bit frame (start, operation, PHY address, register address,
// turn-around, data). A bit lasts 2 * HalfPeriodClocks clocks: mdc is low for the
// first half, with the data line changing at its start, and high for the second.
// A read samples the data line at the last clock of the high half. mdc idles low and
// the data line is released between frames. If the PHY does not pull the second
// turn-around bit low, the access returns no_response with rdata all ones.
// With the default HalfPeriodClocks and a 50 MHz clock, mdc runs at 1 MHz.

module mdio_master #(
  parameter int unsigned HalfPeriodClocks = 25
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  mdio_reg_if.completer access,
  mdio_if.manager       mdio
);

  localparam int unsigned PreambleBits   = 32;
  localparam int unsigned FrameBits      = 64;
  localparam int unsigned TurnaroundCell = PreambleBits + 14;  // first turn-around bit
  localparam int unsigned DataCell       = TurnaroundCell + 2;

  typedef enum logic [1:0] {
    StIdle,
    StClockLow,
    StClockHigh,
    StFinish
  } state_e;

  state_e                                  state_q;
  logic [FrameBits-1:0]                    frame_q;
  logic [$clog2(FrameBits)-1:0]            cell_q;
  logic [$clog2(HalfPeriodClocks + 1)-1:0] phase_clocks_q;
  logic                                    is_write_q;
  logic [15:0]                             rdata_q;
  logic                                    turnaround_ok_q;

  logic phase_ends;
  logic drives_data;

  assign phase_ends  = (phase_clocks_q == ($bits(phase_clocks_q))'(HalfPeriodClocks - 1));
  assign drives_data = is_write_q || (cell_q < ($bits(cell_q))'(TurnaroundCell));

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      state_q         <= StIdle;
      frame_q         <= '1;
      cell_q          <= '0;
      phase_clocks_q  <= '0;
      is_write_q      <= 1'b0;
      rdata_q         <= '0;
      turnaround_ok_q <= 1'b0;
    end else begin
      unique case (state_q)
        StIdle: begin
          if (access.start) begin
            frame_q         <= {{PreambleBits{1'b1}}, 2'b01, access.write ? 2'b01 : 2'b10,
                                access.phy_addr, access.reg_addr,
                                access.write ? 2'b10 : 2'b11, access.wdata};
            is_write_q      <= access.write;
            cell_q          <= '0;
            phase_clocks_q  <= '0;
            rdata_q         <= '0;
            turnaround_ok_q <= 1'b1;
            state_q         <= StClockLow;
          end
        end

        StClockLow: begin
          if (phase_ends) begin
            phase_clocks_q <= '0;
            state_q        <= StClockHigh;
          end else begin
            phase_clocks_q <= phase_clocks_q + 1'b1;
          end
        end

        StClockHigh: begin
          if (phase_ends) begin
            phase_clocks_q <= '0;
            if (!is_write_q && cell_q == ($bits(cell_q))'(TurnaroundCell + 1)) begin
              turnaround_ok_q <= !mdio.mdio_i;
            end
            if (!is_write_q && cell_q >= ($bits(cell_q))'(DataCell)) begin
              rdata_q <= {rdata_q[14:0], mdio.mdio_i};
            end
            if (cell_q == ($bits(cell_q))'(FrameBits - 1)) begin
              state_q <= StFinish;
            end else begin
              cell_q  <= cell_q + 1'b1;
              frame_q <= {frame_q[FrameBits-2:0], 1'b1};
              state_q <= StClockLow;
            end
          end else begin
            phase_clocks_q <= phase_clocks_q + 1'b1;
          end
        end

        StFinish: begin
          state_q <= StIdle;
        end

        default: state_q <= StIdle;
      endcase
    end
  end

  assign mdio.mdc     = (state_q == StClockHigh);
  assign mdio.mdio_o  = frame_q[FrameBits-1];
  assign mdio.mdio_oe = ((state_q == StClockLow) || (state_q == StClockHigh)) && drives_data;

  assign access.busy        = (state_q != StIdle);
  assign access.done        = (state_q == StFinish);
  assign access.rdata       = is_write_q ? 16'h0000 : (turnaround_ok_q ? rdata_q : 16'hffff);
  assign access.no_response = !is_write_q && !turnaround_ok_q;

endmodule

// Debounce.sv
//
// This module turns a noisy push-button level into a short, clean pulse.
// The pulse is inverted and drives the fabric reset input of the DSP design
// (AN5165.hdl/DemoHardware.md section 2, "Clocks, reset and pins").
//
// The module works in four steps:
//   1. A two-flop synchroniser samples the switch.
//   2. A counter measures how long the synchronised switch has held one
//      value, and any change restarts the count.
//   3. After StableCycles clocks without a change the switch counts as
//      settled, and the module follows the inverse of its level, so a settled
//      LOW switch reads as "pressed".
//   4. press_pulse_o is high for two clocks each time "pressed" begins.
//
// The module synchronises its own reset, so you can assert rst_ni
// asynchronously and release it at any time.

module Debounce #(
  // Clocks the switch must stay unchanged to count as settled.
  // Must be a power of two (it is detected as one counter bit).
  parameter int unsigned StableCycles = 4096
) (
  input  logic clk_i,
  input  logic rst_ni,
  input  logic switch_i,
  output logic press_pulse_o
);

  // The counter reaches StableCycles when its top bit becomes set.
  localparam int unsigned CounterWidth = $clog2(StableCycles) + 1;

  // --------------------------------------------------------------------------
  // Reset synchroniser: assert asynchronously, release synchronously.
  // --------------------------------------------------------------------------
  logic [1:0] reset_release_q;
  logic       synchronised_rst_n;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      reset_release_q <= 2'b00;
    end else begin
      reset_release_q <= {reset_release_q[0], 1'b1};
    end
  end

  assign synchronised_rst_n = reset_release_q[1];

  // --------------------------------------------------------------------------
  // Switch synchroniser and stability counter.
  // --------------------------------------------------------------------------
  logic [1:0]              switch_sync_q;     // [0] first flop, [1] second flop
  logic [CounterWidth-1:0] stable_count_q;
  logic                    switch_changed;
  logic                    switch_settled;

  assign switch_changed = switch_sync_q[0] ^ switch_sync_q[1];
  assign switch_settled = stable_count_q[CounterWidth-1];

  always_ff @(posedge clk_i or negedge synchronised_rst_n) begin
    if (!synchronised_rst_n) begin
      switch_sync_q  <= 2'b00;
      stable_count_q <= '0;
    end else begin
      switch_sync_q <= {switch_sync_q[0], switch_i};
      if (switch_changed) begin
        stable_count_q <= '0;
      end else if (!switch_settled) begin
        stable_count_q <= stable_count_q + 1'b1;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Pressed level and pulse generation.
  // --------------------------------------------------------------------------
  logic       pressed_q;          // settled, inverted switch level
  logic [1:0] pressed_delayed_q;  // pressed_q delayed by one and two clocks

  always_ff @(posedge clk_i or negedge synchronised_rst_n) begin
    if (!synchronised_rst_n) begin
      pressed_q         <= 1'b0;
      pressed_delayed_q <= 2'b00;
    end else begin
      pressed_delayed_q <= {pressed_delayed_q[0], pressed_q};
      if (switch_settled) begin
        pressed_q <= ~switch_sync_q[1];
      end
    end
  end

  // The pulse is high from the clock "pressed" rises until two clocks later.
  assign press_pulse_o = pressed_q & ~pressed_delayed_q[1];

endmodule

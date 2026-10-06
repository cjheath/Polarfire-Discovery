// Debounce.sv
//
// Turns a noisy push-button level into a short, clean pulse. AN5165/DemoHardware.md
// section 2 ("Clocks, reset and pins") describes where the pulse goes: it is
// inverted and drives the fabric reset input of the DSP design.
//
// Behaviour:
//   1. The switch is passed through a two-flop synchroniser.
//   2. A counter measures how long the synchronised switch has held one
//      value. Any change restarts the count.
//   3. After StableCycles clocks without a change the input counts as settled
//      and the module follows the inverse of the switch level, so a settled
//      LOW switch (pressed) reads as "pressed".
//   4. press_pulse_o is high for two clocks each time "pressed" begins.
//
// The module generates its own internally synchronised reset, so rst_ni may
// be asserted asynchronously and released at any time.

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

  // High from the clock "pressed" rises until it has been seen two clocks
  // later: a two-clock pulse.
  assign press_pulse_o = pressed_q & ~pressed_delayed_q[1];

endmodule

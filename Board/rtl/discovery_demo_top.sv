// discovery_demo_top.sv
//
// A small design for the PolarFire SoC Discovery Kit that uses the three board
// interfaces: LED1 to LED7 show DIP switches 1 to 7, and holding push button 2
// lights all seven LEDs. Push button 1 resets the design. LED8 and DIP switch 8
// are not used: LED8 is on an MSS I/O ball, which the MSS owns.

module discovery_demo_top #(
  parameter int unsigned ClockHz        = 50_000_000,
  parameter int unsigned DebounceClocks = ClockHz / 100
) (
  input  logic       clk_i,
  input  logic [1:0] button_pad_i,
  input  logic [7:0] dip_pad_i,
  output logic [6:0] led_pad_o
);

  led_if         #(.Count(7)) leds ();
  dip_switch_if  #(.Count(8)) switches ();
  push_button_if #(.Count(2)) buttons ();

  // Push button 1 is the reset: its pad goes through two flip-flops and no debouncer.
  logic [1:0] reset_sync_q;
  logic       rst_n;

  always_ff @(posedge clk_i) begin
    reset_sync_q <= {reset_sync_q[0], button_pad_i[0]};
  end

  assign rst_n = reset_sync_q[1];

  dip_switch_reader #(.Count(8), .ActiveLow(1'b1)) u_dip_switches (
    .clk_i,
    .rst_ni   (rst_n),
    .pad_i    (dip_pad_i),
    .switches (switches)
  );

  push_button_debouncer #(
    .Count          (2),
    .DebounceClocks (DebounceClocks),
    .ActiveLow      (1'b1)
  ) u_buttons (
    .clk_i,
    .rst_ni  (rst_n),
    .pad_i   (button_pad_i),
    .buttons (buttons)
  );

  assign leds.lit = buttons.pressed[1] ? 7'h7f : switches.on[6:0];

  led_driver #(.Count(7), .ActiveHigh(1'b1)) u_leds (
    .clk_i,
    .rst_ni (rst_n),
    .leds   (leds),
    .pad_o  (led_pad_o)
  );

  logic unused;
  assign unused = &{1'b0, switches.on[7], buttons.pressed[0], buttons.press};

endmodule

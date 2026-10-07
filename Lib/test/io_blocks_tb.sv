// io_blocks_tb.sv  (test)
//
// This test checks led_driver, dip_switch_reader and push_button_debouncer for
// exact latencies, both polarities, reset, and glitches shorter and longer than the
// debounce time. It stops with $fatal on the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module io_blocks_tb;

  localparam int unsigned Debounce = 8;

  logic clk = 1'b0;
  logic rst_n;
  always #5 clk = ~clk;

  int unsigned checks = 0;

  task automatic expect_equal(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) begin
      $fatal(1, "FAIL: %s: got %h, want %h at %0t", what, got, want, $time);
    end
  endtask

  // Waits for count clock edges, then a little longer so registered outputs have settled.
  task automatic after_edges(input int unsigned count);
    repeat (count) @(posedge clk);
    #1;
  endtask

  // ---- LED drivers -------------------------------------------------------
  led_if #(.Count(8)) leds_high ();
  led_if #(.Count(8)) leds_low ();
  logic [7:0] led_high_pad;
  logic [7:0] led_low_pad;

  led_driver #(.Count(8), .ActiveHigh(1'b1)) u_led_high (
    .clk_i(clk), .rst_ni(rst_n), .leds(leds_high), .pad_o(led_high_pad));
  led_driver #(.Count(8), .ActiveHigh(1'b0)) u_led_low (
    .clk_i(clk), .rst_ni(rst_n), .leds(leds_low), .pad_o(led_low_pad));

  // ---- DIP switch readers -----------------------------------------------
  dip_switch_if #(.Count(8)) dip_low ();
  dip_switch_if #(.Count(8)) dip_high ();
  logic [7:0] dip_low_pad;
  logic [7:0] dip_high_pad;

  dip_switch_reader #(.Count(8), .ActiveLow(1'b1)) u_dip_low (
    .clk_i(clk), .rst_ni(rst_n), .pad_i(dip_low_pad), .switches(dip_low));
  dip_switch_reader #(.Count(8), .ActiveLow(1'b0)) u_dip_high (
    .clk_i(clk), .rst_ni(rst_n), .pad_i(dip_high_pad), .switches(dip_high));

  // ---- Push button debouncers -------------------------------------------
  push_button_if #(.Count(2)) buttons ();
  push_button_if #(.Count(1)) button_fast ();
  logic [1:0] button_pad;
  logic [0:0] button_fast_pad;

  push_button_debouncer #(.Count(2), .DebounceClocks(Debounce), .ActiveLow(1'b1)) u_buttons (
    .clk_i(clk), .rst_ni(rst_n), .pad_i(button_pad), .buttons(buttons));
  push_button_debouncer #(.Count(1), .DebounceClocks(1), .ActiveLow(1'b0)) u_button_fast (
    .clk_i(clk), .rst_ni(rst_n), .pad_i(button_fast_pad), .buttons(button_fast));

  // The press output is one clock long, exactly when pressed rises.
  logic [1:0] pressed_previous;
  always @(posedge clk) pressed_previous <= buttons.pressed;
  always @(negedge clk) begin
    if (rst_n) begin
      expect_equal("press is the rising edge of pressed", buttons.press,
                   32'(buttons.pressed & ~pressed_previous));
    end
  end

  // ---- Tests -------------------------------------------------------------
  task automatic test_leds();
    for (int unsigned pattern = 0; pattern < 256; pattern++) begin
      leds_high.lit = 8'(pattern);
      leds_low.lit  = 8'(pattern);
      after_edges(1);
      expect_equal("high-active LED pad", led_high_pad, pattern);
      expect_equal("low-active LED pad", led_low_pad, ~pattern & 32'hff);
    end
    leds_high.lit = 8'hff;
    leds_low.lit  = 8'hff;
    after_edges(1);
    rst_n = 1'b0;
    after_edges(1);
    expect_equal("LEDs go unlit in reset (high-active)", led_high_pad, 0);
    expect_equal("LEDs go unlit in reset (low-active)", led_low_pad, 32'hff);
    rst_n = 1'b1;
    after_edges(1);
    expect_equal("LEDs relight after reset", led_high_pad, 32'hff);
  endtask

  task automatic test_dip_switches();
    for (int unsigned pattern = 0; pattern < 256; pattern++) begin
      dip_low_pad  = ~8'(pattern);
      dip_high_pad = 8'(pattern);
      after_edges(2);
      expect_equal("active-low DIP switches", dip_low.on, pattern);
      expect_equal("active-high DIP switches", dip_high.on, pattern);
    end
    // Exact latency: a change shows after two clocks and not after one.
    dip_low_pad = 8'hff;
    after_edges(3);
    dip_low_pad = 8'hfe;
    after_edges(1);
    expect_equal("DIP change is not visible after one clock", dip_low.on, 0);
    after_edges(1);
    expect_equal("DIP change is visible after two clocks", dip_low.on, 1);
    rst_n = 1'b0;
    after_edges(1);
    expect_equal("DIP switches read off in reset", dip_low.on, 0);
    rst_n = 1'b1;
    after_edges(3);
    expect_equal("DIP switch is read again after reset", dip_low.on, 1);
  endtask

  // Presses button 0 for the given number of pad clocks, then releases.
  task automatic pulse_pad(input int unsigned clocks);
    button_pad[0] = 1'b0;
    repeat (clocks) @(posedge clk);
    #1;
    button_pad[0] = 1'b1;
  endtask

  task automatic test_buttons();
    button_pad      = 2'b11;
    button_fast_pad = 1'b0;
    after_edges(Debounce + 6);
    expect_equal("buttons start released", buttons.pressed, 0);

    // A press that lasts shows up Debounce + 2 clocks after the pad changes, and not before.
    button_pad[0] = 1'b0;
    after_edges(Debounce + 1);
    expect_equal("press is not early", buttons.pressed, 0);
    after_edges(1);
    expect_equal("press shows after Debounce + 2 clocks", buttons.pressed, 1);
    expect_equal("press pulse is on at that clock", buttons.press, 1);
    after_edges(1);
    expect_equal("press pulse lasts one clock", buttons.press, 0);
    expect_equal("button stays pressed", buttons.pressed, 1);
    expect_equal("the other button is unaffected", buttons.pressed >> 1, 0);

    // A release is debounced the same way.
    button_pad[0] = 1'b1;
    after_edges(Debounce + 1);
    expect_equal("release is not early", buttons.pressed, 1);
    after_edges(1);
    expect_equal("release shows after Debounce + 2 clocks", buttons.pressed, 0);

    // A glitch of Debounce - 1 clocks is ignored; one of Debounce clocks is a press.
    pulse_pad(Debounce - 1);
    after_edges(Debounce + 6);
    expect_equal("short glitch is ignored", buttons.pressed, 0);
    pulse_pad(Debounce);
    after_edges(3);
    expect_equal("a press of Debounce clocks is accepted", buttons.pressed, 1);
    after_edges(Debounce + 6);
    expect_equal("and released after the pad returns", buttons.pressed, 0);

    // Bouncing: many short changes then a steady press.
    for (int unsigned i = 0; i < 5; i++) begin
      pulse_pad(2);
      after_edges(2);
    end
    expect_equal("bounce is ignored", buttons.pressed, 0);
    button_pad[0] = 1'b0;
    after_edges(Debounce + 3);
    expect_equal("steady press after bounce", buttons.pressed, 1);
    button_pad[0] = 1'b1;
    after_edges(Debounce + 3);

    // The buttons are independent.
    button_pad = 2'b01;
    after_edges(Debounce + 3);
    expect_equal("button 1 alone", buttons.pressed, 2);
    button_pad = 2'b00;
    after_edges(Debounce + 3);
    expect_equal("both buttons", buttons.pressed, 3);
    button_pad = 2'b11;
    after_edges(Debounce + 3);

    // DebounceClocks = 1 on an active-high pad: three clocks after the change.
    button_fast_pad = 1'b0;
    after_edges(5);
    button_fast_pad = 1'b1;
    after_edges(2);
    expect_equal("fast button is not early", button_fast.pressed, 0);
    after_edges(1);
    expect_equal("fast button shows after 3 clocks", button_fast.pressed, 1);

    // Reset clears a held button; it is read again afterwards.
    button_pad[1] = 1'b0;
    after_edges(Debounce + 3);
    expect_equal("button held", buttons.pressed, 2);
    rst_n = 1'b0;
    after_edges(1);
    expect_equal("reset releases buttons", buttons.pressed, 0);
    rst_n = 1'b1;
    after_edges(Debounce + 4);
    expect_equal("held button is read again", buttons.pressed, 2);
    button_pad = 2'b11;
    after_edges(Debounce + 4);
  endtask

  task automatic test_random_dip_and_led();
    logic [7:0] pad_delay_one;
    logic [7:0] pad_delay_two;
    logic [7:0] lit_delay_one;
    after_edges(3);
    pad_delay_one = dip_low_pad;
    pad_delay_two = dip_low_pad;
    lit_delay_one = leds_high.lit;
    for (int unsigned cycle = 0; cycle < 5000; cycle++) begin
      if ($urandom_range(0, 2) == 0) dip_low_pad = 8'($urandom());
      if ($urandom_range(0, 2) == 0) leds_high.lit = 8'($urandom());
      @(posedge clk);
      pad_delay_two = pad_delay_one;
      pad_delay_one = dip_low_pad;
      lit_delay_one = leds_high.lit;
      #1;
      expect_equal("random DIP", dip_low.on, ~pad_delay_two & 32'hff);
      expect_equal("random LEDs", led_high_pad, lit_delay_one);
    end
  endtask

  initial begin
    rst_n           = 1'b0;
    leds_high.lit   = '0;
    leds_low.lit    = '0;
    dip_low_pad     = '1;
    dip_high_pad    = '0;
    button_pad      = 2'b11;
    button_fast_pad = 1'b0;
    repeat (4) @(posedge clk);
    #1 rst_n = 1'b1;
    after_edges(4);

    test_leds();
    test_dip_switches();
    test_buttons();
    test_random_dip_and_led();

    $display("%0d checks", checks);
    $display("PASS");
    $finish;
  end

endmodule

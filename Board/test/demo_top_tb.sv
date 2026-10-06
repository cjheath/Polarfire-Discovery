// demo_top_tb.sv  (test)
//
// Checks discovery_demo_top on its pads: the LEDs follow the DIP switches, push button 2
// lights every LED and push button 1 resets the design. It stops with $fatal on the first
// difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module demo_top_tb;

  logic clk = 1'b0;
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

  logic [1:0] demo_button_pad;
  logic [7:0] demo_dip_pad;
  logic [6:0] demo_led_pad;

  discovery_demo_top #(.ClockHz(400), .DebounceClocks(4)) u_demo (
    .clk_i(clk), .button_pad_i(demo_button_pad), .dip_pad_i(demo_dip_pad), .led_pad_o(demo_led_pad));

  task automatic test_demo();
    demo_button_pad = 2'b11;
    demo_dip_pad    = 8'hff;
    after_edges(20);
    expect_equal("demo LEDs off", demo_led_pad, 0);
    demo_dip_pad = ~8'h55;
    after_edges(6);
    expect_equal("demo LEDs follow the switches", demo_led_pad, 32'h55);
    demo_button_pad[1] = 1'b0;
    after_edges(4 + 4);
    expect_equal("button 2 lights every LED", demo_led_pad, 32'h7f);
    demo_button_pad[1] = 1'b1;
    after_edges(4 + 4);
    expect_equal("and releasing it restores the pattern", demo_led_pad, 32'h55);
    demo_button_pad[0] = 1'b0;
    after_edges(3);
    expect_equal("button 1 resets the design", demo_led_pad, 0);
    demo_button_pad[0] = 1'b1;
    after_edges(10);
    expect_equal("the design restarts", demo_led_pad, 32'h55);
  endtask

  initial begin
    demo_button_pad = 2'b11;
    demo_dip_pad    = 8'hff;
    repeat (4) @(posedge clk);
    test_demo();
    $display("%0d checks", checks);
    $display("PASS");
    $finish;
  end

endmodule

// hub_regs_tb.sv  (test)
//
// This test drives hub_regs through its APB registers with a small bus model: identity, scratch registers, the counter and its
// one-shot compare, the DIP switches, the push buttons, the interrupt, error responses and reset. It stops with $fatal on
// the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module hub_regs_tb;

  localparam logic [7:0] IdOffset       = 8'h00;
  localparam logic [7:0] VersionOffset  = 8'h04;
  localparam logic [7:0] ClockHzOffset  = 8'h08;
  localparam logic [7:0] ScratchOffset  = 8'h0c;
  localparam logic [7:0] CounterOffset  = 8'h1c;
  localparam logic [7:0] CompareOffset  = 8'h20;
  localparam logic [7:0] DipOffset      = 8'h24;
  localparam logic [7:0] ButtonsOffset  = 8'h28;
  localparam logic [7:0] StatusOffset   = 8'h2c;
  localparam logic [7:0] EnableOffset   = 8'h30;

  localparam int unsigned ClockHz = 100_000_000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  apb_if         apb ();
  dip_switch_if  dip ();
  push_button_if buttons ();
  logic          irq;

  // The counter has 8 bits here, so that it wraps every 256 clocks and the test can watch a disarmed compare stay quiet.
  hub_regs #(.ClockHz(ClockHz), .CounterBits(8)) u_dut (
    .clk_i(clk), .rst_ni(rst_n), .apb(apb), .dip(dip), .buttons(buttons), .irq_o(irq));

  int unsigned checks = 0;

  task automatic expect_equal(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: %s: got %h, want %h at %0t", what, got, want, $time);
  endtask

  // An APB access takes a setup clock and an access clock. The values seen at the clock edge that ends the access clock
  // are the ones of the access phase, because the registers update after it.
  task automatic apb_write(input logic [7:0] offset, input logic [31:0] data, output logic error);
    @(posedge clk);
    apb.paddr <= {8'h00, offset}; apb.pwdata <= data; apb.pwrite <= 1'b1; apb.psel <= 1'b1; apb.penable <= 1'b0;
    @(posedge clk);
    apb.penable <= 1'b1;
    @(posedge clk);
    error = apb.pslverr;
    apb.psel <= 1'b0; apb.penable <= 1'b0; apb.pwrite <= 1'b0;
  endtask

  task automatic apb_read(input logic [7:0] offset, output logic [31:0] data, output logic error);
    @(posedge clk);
    apb.paddr <= {8'h00, offset}; apb.pwrite <= 1'b0; apb.psel <= 1'b1; apb.penable <= 1'b0;
    @(posedge clk);
    apb.penable <= 1'b1;
    @(posedge clk);
    data  = apb.prdata;
    error = apb.pslverr;
    apb.psel <= 1'b0; apb.penable <= 1'b0;
  endtask

  task automatic write_ok(input string what, input logic [7:0] offset, input logic [31:0] data);
    logic error;
    apb_write(offset, data, error);
    expect_equal({what, " (no error)"}, 32'(error), 32'd0);
  endtask

  task automatic read_is(input string what, input logic [7:0] offset, input logic [31:0] want);
    logic [31:0] data;
    logic error;
    apb_read(offset, data, error);
    expect_equal({what, " (no error)"}, 32'(error), 32'd0);
    expect_equal(what, data, want);
  endtask

  task automatic read_value(input logic [7:0] offset, output logic [31:0] data);
    logic error;
    apb_read(offset, data, error);
  endtask

  task automatic idle(input int unsigned clocks);
    repeat (clocks) @(posedge clk);
  endtask

  initial begin
    apb.paddr = '0; apb.pwdata = '0; apb.pwrite = 1'b0; apb.psel = 1'b0; apb.penable = 1'b0;
    dip.on = 8'h00;
    buttons.pressed = 2'b00;
    buttons.press = 2'b00;
    idle(4);
    rst_n = 1'b1;
    idle(2);

    // Identity and constants.
    read_is("ID", IdOffset, 32'h4855_4231);
    read_is("VERSION", VersionOffset, 32'h0001_0000);
    read_is("CLOCK_HZ", ClockHzOffset, 32'(ClockHz));

    // Each scratch register holds what is written, and a write to one does not change another.
    for (int unsigned i = 0; i < 4; i++) read_is($sformatf("SCRATCH%0d after reset", i), 8'(ScratchOffset + 4 * i), 32'd0);
    for (int unsigned bit_i = 0; bit_i < 32; bit_i++) begin
      write_ok("SCRATCH0 walking one", ScratchOffset, 32'd1 << bit_i);
      read_is("SCRATCH0 walking one", ScratchOffset, 32'd1 << bit_i);
    end
    for (int unsigned i = 0; i < 4; i++) write_ok("SCRATCH fill", 8'(ScratchOffset + 4 * i), 32'h1111_1111 * (i + 1));
    for (int unsigned i = 0; i < 4; i++) read_is("SCRATCH keeps", 8'(ScratchOffset + 4 * i), 32'h1111_1111 * (i + 1));

    // The counter advances.
    begin
      logic [31:0] first;
      logic [31:0] second;
      read_value(CounterOffset, first);
      read_value(CounterOffset, second);
      checks++;
      if (!(second > first)) $fatal(1, "FAIL: COUNTER did not advance: %0d then %0d", first, second);
    end

    // The one-shot compare sets TIMER once, and irq_o follows the enable.
    begin
      logic [31:0] now_count;
      read_value(CounterOffset, now_count);
      write_ok("COMPARE", CompareOffset, now_count + 32'd40);
      expect_equal("irq low before the match", 32'(irq), 32'd0);
      idle(60);
      read_is("TIMER set", StatusOffset, 32'h1);
      expect_equal("irq stays low while disabled", 32'(irq), 32'd0);
      write_ok("IRQ_ENABLE", EnableOffset, 32'h1);
      idle(1);
      expect_equal("irq high when enabled", 32'(irq), 32'd1);
      write_ok("clear TIMER", StatusOffset, 32'h1);
      idle(1);
      expect_equal("irq low after the clear", 32'(irq), 32'd0);
      read_is("TIMER cleared", StatusOffset, 32'h0);
      idle(700);
      read_is("TIMER does not repeat after the counter wraps", StatusOffset, 32'h0);
      write_ok("disable", EnableOffset, 32'h0);
    end

    // DIP switches: the register follows the pads, and a change sets DIP_CHANGED.
    read_is("DIP at reset", DipOffset, 32'h00);
    read_is("no DIP change at reset", StatusOffset, 32'h0);
    dip.on = 8'hA5;
    idle(3);
    read_is("DIP", DipOffset, 32'hA5);
    read_is("DIP_CHANGED", StatusOffset, 32'h2);
    write_ok("clear DIP_CHANGED", StatusOffset, 32'h2);
    idle(3);
    read_is("DIP_CHANGED stays cleared", StatusOffset, 32'h0);

    // Push buttons: the level shows in BUTTONS and a press pulse sets its bit.
    buttons.pressed = 2'b01;
    idle(2);
    read_is("BUTTONS", ButtonsOffset, 32'h1);
    buttons.press = 2'b10;
    idle(1);
    buttons.press = 2'b00;
    idle(2);
    read_is("BUTTON1_PRESSED", StatusOffset, 32'h8);
    write_ok("enable buttons", EnableOffset, 32'hC);
    idle(1);
    expect_equal("irq for a button", 32'(irq), 32'd1);
    write_ok("clear buttons", StatusOffset, 32'h8);
    idle(1);
    expect_equal("irq low after the clear", 32'(irq), 32'd0);
    write_ok("disable", EnableOffset, 32'h0);

    // Errors: an unknown offset, an unaligned offset, and a write to a read-only register.
    begin
      logic [31:0] data;
      logic error;
      apb_read(8'h34, data, error);
      expect_equal("unknown offset reads with an error", 32'(error), 32'd1);
      apb_write(8'h34, 32'hFFFF_FFFF, error);
      expect_equal("unknown offset writes with an error", 32'(error), 32'd1);
      apb_read(8'h0d, data, error);
      expect_equal("unaligned offset reads with an error", 32'(error), 32'd1);
      apb_write(IdOffset, 32'h0, error);
      expect_equal("write to ID is an error", 32'(error), 32'd1);
      read_is("ID is unchanged", IdOffset, 32'h4855_4231);
      apb_write(CounterOffset, 32'h0, error);
      expect_equal("write to COUNTER is an error", 32'(error), 32'd1);
    end

    // Reset returns the writable registers to zero and restarts the counter.
    rst_n = 1'b0;
    idle(2);
    rst_n = 1'b1;
    idle(2);
    read_is("SCRATCH0 after a second reset", ScratchOffset, 32'd0);
    read_is("IRQ_ENABLE after reset", EnableOffset, 32'd0);
    begin
      logic [31:0] after_reset;
      read_value(CounterOffset, after_reset);
      checks++;
      if (after_reset > 32'd20) $fatal(1, "FAIL: COUNTER did not restart at reset: %0d", after_reset);
    end

    $display("hub_regs_tb: PASS (%0d checks)", checks);
    $finish;
  end

endmodule

// hub_block_tb.sv  (test)
//
// This test drives hub_block through its flat APB ports and its input pins: the DIP switches and buttons reach the registers
// through their synchroniser and debouncer, the second button is active low, and an enabled event drives IRQ_O. It stops with
// $fatal on the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module hub_block_tb;

  localparam logic [15:0] DipOffset     = 16'h24;
  localparam logic [15:0] ButtonsOffset = 16'h28;
  localparam logic [15:0] StatusOffset  = 16'h2c;
  localparam logic [15:0] EnableOffset  = 16'h30;
  localparam int unsigned DebounceClocks = 8;

  logic        clk = 1'b0;
  logic        rst_n = 1'b0;
  logic [31:0] paddr = '0;
  logic        psel = 1'b0;
  logic        penable = 1'b0;
  logic        pwrite = 1'b0;
  logic [31:0] pwdata = '0;
  logic [31:0] prdata;
  logic        pready;
  logic        pslverr;
  logic [7:0]  dip = 8'h00;
  logic        sw1 = 1'b0;
  logic        sw2_n = 1'b1;
  logic        irq;

  always #5 clk = ~clk;

  hub_block #(.ClockHz(50_000_000), .DebounceClocks(DebounceClocks)) u_dut (
    .PCLK(clk), .PRESETN(rst_n), .PADDR(paddr), .PSEL(psel), .PENABLE(penable), .PWRITE(pwrite), .PWDATA(pwdata),
    .PRDATA(prdata), .PREADY(pready), .PSLVERR(pslverr),
    .DIP1_I(dip[0]), .DIP2_I(dip[1]), .DIP3_I(dip[2]), .DIP4_I(dip[3]),
    .DIP5_I(dip[4]), .DIP6_I(dip[5]), .DIP7_I(dip[6]), .DIP8_I(dip[7]),
    .SW1_I(sw1), .SW2_N_I(sw2_n), .IRQ_O(irq));

  int unsigned checks = 0;

  task automatic expect_equal(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: %s: got %h, want %h at %0t", what, got, want, $time);
  endtask

  task automatic apb_read(input logic [15:0] offset, output logic [31:0] data);
    @(posedge clk);
    paddr <= {16'h0000, offset}; pwrite <= 1'b0; psel <= 1'b1; penable <= 1'b0;
    @(posedge clk);
    penable <= 1'b1;
    @(posedge clk);
    data = prdata;
    psel <= 1'b0; penable <= 1'b0;
  endtask

  task automatic apb_write(input logic [15:0] offset, input logic [31:0] data);
    @(posedge clk);
    paddr <= {16'h0000, offset}; pwdata <= data; pwrite <= 1'b1; psel <= 1'b1; penable <= 1'b0;
    @(posedge clk);
    penable <= 1'b1;
    @(posedge clk);
    psel <= 1'b0; penable <= 1'b0; pwrite <= 1'b0;
  endtask

  task automatic read_is(input string what, input logic [15:0] offset, input logic [31:0] want);
    logic [31:0] data;
    apb_read(offset, data);
    expect_equal(what, data, want);
  endtask

  task automatic idle(input int unsigned clocks);
    repeat (clocks) @(posedge clk);
  endtask

  initial begin
    idle(4);
    rst_n = 1'b1;
    idle(2);

    // The DIP switches reach the register through the synchroniser, and a change is an event.
    dip = 8'hA5;
    idle(4);
    read_is("DIP", DipOffset, 32'hA5);
    read_is("DIP_CHANGED", StatusOffset, 32'h2);
    apb_write(StatusOffset, 32'h2);
    idle(2);
    read_is("DIP_CHANGED clears", StatusOffset, 32'h0);

    // SW1 is active high, and a short pulse is rejected by the debouncer.
    sw1 = 1'b1;
    idle(DebounceClocks / 2);
    sw1 = 1'b0;
    idle(DebounceClocks * 3);
    read_is("a short pulse on SW1 is ignored", ButtonsOffset, 32'h0);
    read_is("no press event for it", StatusOffset, 32'h0);

    // A level that lasts is accepted, sets BUTTON0_PRESSED and drives the interrupt when it is enabled.
    apb_write(EnableOffset, 32'h4);
    sw1 = 1'b1;
    idle(DebounceClocks * 3);
    read_is("SW1 pressed", ButtonsOffset, 32'h1);
    read_is("BUTTON0_PRESSED", StatusOffset, 32'h4);
    expect_equal("IRQ_O for the button", 32'(irq), 32'd1);
    apb_write(StatusOffset, 32'h4);
    idle(2);
    expect_equal("IRQ_O low after the clear", 32'(irq), 32'd0);
    sw1 = 1'b0;
    idle(DebounceClocks * 3);
    read_is("SW1 released", ButtonsOffset, 32'h0);

    // SW2 is active low: a low level is a press.
    sw2_n = 1'b0;
    idle(DebounceClocks * 3);
    read_is("SW2 pressed (low)", ButtonsOffset, 32'h2);
    sw2_n = 1'b1;
    idle(DebounceClocks * 3);
    read_is("SW2 released (high)", ButtonsOffset, 32'h0);

    $display("hub_block_tb: PASS (%0d checks)", checks);
    $finish;
  end

endmodule

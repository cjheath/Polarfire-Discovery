// hub_block.sv
//
// This module is the hub as one block for a Libero SmartDesign: hub_regs with its inputs conditioned, behind the flat APB slave
// ports that CoreAPB3 drives (PADDR, PSEL, PENABLE, PWRITE, PWDATA, PRDATA, PREADY, PSLVERR). A SmartDesign cannot connect
// SystemVerilog interfaces, so the interfaces stay inside this module.
//
// The DIP switch inputs and SW1_I are active high, as they are after the reference design's inverters. SW2_N_I is the raw
// level of the second button, which is also the design's reset button, so it is active low. The DIP switches go through two
// flip-flops, and the buttons through the debouncer, which holds a level for DebounceClocks clocks (10 ms at 50 MHz) before it
// accepts it.

module hub_block #(
  parameter int unsigned ClockHz        = 50_000_000,
  parameter int unsigned DebounceClocks = 500_000
) (
  input  logic        PCLK,
  input  logic        PRESETN,
  input  logic [31:0] PADDR,
  input  logic        PSEL,
  input  logic        PENABLE,
  input  logic        PWRITE,
  input  logic [31:0] PWDATA,
  output logic [31:0] PRDATA,
  output logic        PREADY,
  output logic        PSLVERR,
  input  logic        DIP1_I,
  input  logic        DIP2_I,
  input  logic        DIP3_I,
  input  logic        DIP4_I,
  input  logic        DIP5_I,
  input  logic        DIP6_I,
  input  logic        DIP7_I,
  input  logic        DIP8_I,
  input  logic        SW1_I,
  input  logic        SW2_N_I,
  output logic        IRQ_O
);

  apb_if         apb ();
  dip_switch_if  dip ();
  push_button_if buttons ();

  // The slot decoder in front of this block selects the slot, and hub_regs looks at the low address byte only.
  // verilator lint_off UNUSEDSIGNAL
  logic unused_address_bits;
  assign unused_address_bits = ^PADDR[31:16];
  // verilator lint_on UNUSEDSIGNAL

  assign apb.paddr   = PADDR[15:0];
  assign apb.psel    = PSEL;
  assign apb.penable = PENABLE;
  assign apb.pwrite  = PWRITE;
  assign apb.pwdata  = PWDATA;
  assign PRDATA      = apb.prdata;
  assign PREADY      = apb.pready;
  assign PSLVERR     = apb.pslverr;

  dip_switch_reader #(.Count(8), .ActiveLow(1'b0)) u_dip (
    .clk_i(PCLK), .rst_ni(PRESETN),
    .pad_i({DIP8_I, DIP7_I, DIP6_I, DIP5_I, DIP4_I, DIP3_I, DIP2_I, DIP1_I}),
    .switches(dip));

  push_button_debouncer #(.Count(2), .DebounceClocks(DebounceClocks), .ActiveLow(1'b0)) u_buttons (
    .clk_i(PCLK), .rst_ni(PRESETN), .pad_i({~SW2_N_I, SW1_I}), .buttons(buttons));

  hub_regs #(.ClockHz(ClockHz)) u_hub (
    .clk_i(PCLK), .rst_ni(PRESETN), .apb(apb), .dip(dip), .buttons(buttons), .irq_o(IRQ_O));

endmodule

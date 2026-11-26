// hub_sim_top.sv
//
// This module is hub_regs with flat ports, so that the C++ harness (hub_harness.cpp) can drive it: Verilator gives C++ access to the
// ports of the top module, and not to the signals inside an interface.

module hub_sim_top #(
  parameter int unsigned ClockHz = 10_000_000
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic [15:0] paddr_i,
  input  logic        psel_i,
  input  logic        penable_i,
  input  logic        pwrite_i,
  input  logic [31:0] pwdata_i,
  output logic [31:0] prdata_o,
  output logic        pready_o,
  output logic        pslverr_o,
  input  logic [7:0]  dip_on_i,
  input  logic [1:0]  buttons_pressed_i,
  input  logic [1:0]  buttons_press_i,
  output logic        irq_o
);

  apb_if         apb ();
  dip_switch_if  dip ();
  push_button_if buttons ();

  assign apb.paddr   = paddr_i;
  assign apb.psel    = psel_i;
  assign apb.penable = penable_i;
  assign apb.pwrite  = pwrite_i;
  assign apb.pwdata  = pwdata_i;
  assign prdata_o    = apb.prdata;
  assign pready_o    = apb.pready;
  assign pslverr_o   = apb.pslverr;

  assign dip.on              = dip_on_i;
  assign buttons.pressed     = buttons_pressed_i;
  assign buttons.press       = buttons_press_i;

  hub_regs #(.ClockHz(ClockHz)) u_hub (
    .clk_i(clk_i), .rst_ni(rst_ni), .apb(apb), .dip(dip), .buttons(buttons), .irq_o(irq_o));

endmodule

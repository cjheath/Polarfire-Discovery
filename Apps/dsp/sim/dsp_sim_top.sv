// dsp_sim_top.sv
//
// This module is PFSOC_DSP_SHARED_TOP with the clone cores of ../../../CoreIP, for the C++ harness (dsp_harness.cpp). Verilator gives C++
// access to the ports of the top module, so the ports here are plain signals.

module dsp_sim_top (
  input  logic        clk_i,
  input  logic        slow_clk_i,
  input  logic        rst_ni,

  input  logic [7:0]  uart_rx_data_i,
  input  logic        uart_rx_ready_i,
  output logic        uart_read_strobe_no,
  input  logic        uart_tx_ready_i,
  output logic [7:0]  uart_tx_data_o,
  output logic        uart_write_strobe_no,

  input  logic        pclk_i,
  input  logic        presetn_i,
  input  logic [7:0]  paddr_i,
  input  logic        psel_i,
  input  logic        penable_i,
  input  logic        pwrite_i,
  input  logic [31:0] pwdata_i,
  output logic [31:0] prdata_o,
  output logic        pready_o,
  output logic        pslverr_o,
  output logic        irq_o,
  output logic        linux_owns_o
);

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10)) u_top (.*);

endmodule

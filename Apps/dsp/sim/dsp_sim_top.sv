// dsp_sim_top.sv
//
// This module is PFSOC_DSP_SHARED_TOP with the clone cores of ../../../CoreIP, for the C++ harness (dsp_harness.cpp). Verilator gives C++
// access to the ports of the top module, so the ports here are plain signals.

module dsp_sim_top #(
  parameter bit StreamFft = 1'b0   // 1 adds the streaming FFT, with the clone of its core (CoreIP/core_fft_stream.sv)
) (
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
  output logic        linux_owns_o,
  // The DMA window is not used by this model (DmaPort is 0 here): its ports are tied off by the shared top.
  input  logic        aclk_i,
  input  logic        aresetn_i,
  input  logic [3:0]  awid_i,
  input  logic [13:0] awaddr_i,
  input  logic [7:0]  awlen_i,
  input  logic [2:0]  awsize_i,
  input  logic [1:0]  awburst_i,
  input  logic        awvalid_i,
  output logic        awready_o,
  input  logic [31:0] wdata_i,
  input  logic [3:0]  wstrb_i,
  input  logic        wlast_i,
  input  logic        wvalid_i,
  output logic        wready_o,
  output logic [3:0]  bid_o,
  output logic [1:0]  bresp_o,
  output logic        bvalid_o,
  input  logic        bready_i,
  input  logic [3:0]  arid_i,
  input  logic [13:0] araddr_i,
  input  logic [7:0]  arlen_i,
  input  logic [2:0]  arsize_i,
  input  logic [1:0]  arburst_i,
  input  logic        arvalid_i,
  output logic        arready_o,
  output logic [3:0]  rid_o,
  output logic [31:0] rdata_o,
  output logic [1:0]  rresp_o,
  output logic        rlast_o,
  output logic        rvalid_o,
  input  logic        rready_i
);

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10), .StreamFft(StreamFft)) u_top (.*);

endmodule

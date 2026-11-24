// PF_BUFFERS.sv  (simulation model)
//
// This file models the five RAM buffers of the design (AN5165.hdl/DemoHardware.md
// section 4) under the module and port names Libero generates for them, so
// PFSOC_DSP_FLOW_TOP instantiates the same names in simulation and in a
// Libero build.

// This one file holds all five generated buffer modules.
// verilator lint_off DECLFILENAME
module PF_COEF_BUF (        // 128 words, only the first 64 are used
  input  logic        CLK,
  input  logic        W_EN,
  input  logic [6:0]  W_ADDR,
  input  logic [15:0] W_DATA,
  input  logic        R_EN,
  input  logic [6:0]  R_ADDR,
  output logic [15:0] R_DATA
);
  SIMPLE_DUAL_PORT_RAM #(.AddressWidth(7)) u_ram (
    .clk_i(CLK), .write_enable_i(W_EN), .write_address_i(W_ADDR),
    .write_data_i(W_DATA), .read_enable_i(R_EN), .read_address_i(R_ADDR),
    .read_data_o(R_DATA));
endmodule

module PF_FIR_IN_BUF (      // 1024 samples from the host
  input  logic        CLK,
  input  logic        W_EN,
  input  logic [9:0]  W_ADDR,
  input  logic [15:0] W_DATA,
  input  logic        R_EN,
  input  logic [9:0]  R_ADDR,
  output logic [15:0] R_DATA
);
  SIMPLE_DUAL_PORT_RAM #(.AddressWidth(10)) u_ram (
    .clk_i(CLK), .write_enable_i(W_EN), .write_address_i(W_ADDR),
    .write_data_i(W_DATA), .read_enable_i(R_EN), .read_address_i(R_ADDR),
    .read_data_o(R_DATA));
endmodule

module PF_FIR_OUT_BUF (     // 1024 FIR output words
  input  logic        CLK,
  input  logic        W_EN,
  input  logic [9:0]  W_ADDR,
  input  logic [15:0] W_DATA,
  input  logic        R_EN,
  input  logic [9:0]  R_ADDR,
  output logic [15:0] R_DATA
);
  SIMPLE_DUAL_PORT_RAM #(.AddressWidth(10)) u_ram (
    .clk_i(CLK), .write_enable_i(W_EN), .write_address_i(W_ADDR),
    .write_data_i(W_DATA), .read_enable_i(R_EN), .read_address_i(R_ADDR),
    .read_data_o(R_DATA));
endmodule

module PF_FFT_RE_BUF (      // 256 FFT output words, real part
  input  logic        CLK,
  input  logic        W_EN,
  input  logic [7:0]  W_ADDR,
  input  logic [15:0] W_DATA,
  input  logic        R_EN,
  input  logic [7:0]  R_ADDR,
  output logic [15:0] R_DATA
);
  SIMPLE_DUAL_PORT_RAM #(.AddressWidth(8)) u_ram (
    .clk_i(CLK), .write_enable_i(W_EN), .write_address_i(W_ADDR),
    .write_data_i(W_DATA), .read_enable_i(R_EN), .read_address_i(R_ADDR),
    .read_data_o(R_DATA));
endmodule

module PF_FFT_IM_BUF (      // 256 FFT output words, imaginary part
  input  logic        CLK,
  input  logic        W_EN,
  input  logic [7:0]  W_ADDR,
  input  logic [15:0] W_DATA,
  input  logic        R_EN,
  input  logic [7:0]  R_ADDR,
  output logic [15:0] R_DATA
);
  SIMPLE_DUAL_PORT_RAM #(.AddressWidth(8)) u_ram (
    .clk_i(CLK), .write_enable_i(W_EN), .write_address_i(W_ADDR),
    .write_data_i(W_DATA), .read_enable_i(R_EN), .read_address_i(R_ADDR),
    .read_data_o(R_DATA));
endmodule

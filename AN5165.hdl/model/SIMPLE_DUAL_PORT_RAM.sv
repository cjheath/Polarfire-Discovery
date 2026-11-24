// SIMPLE_DUAL_PORT_RAM.sv  (simulation model)
//
// This module is a behavioural stand-in for the PolarFire PF_TPSRAM core as
// configured in AN5165 (AN5165.hdl/DemoHardware.md section 4). It has one clock,
// one write port, one read port and 16-bit words.
//   - A write happens on the clock edge when write_enable_i is high.
//   - A read happens on the clock edge when read_enable_i is high, and the
//     data appears on read_data_o after that edge and holds until the next
//     read.
// Libero supplies the real RAM, so the design itself does not include this
// module.

module SIMPLE_DUAL_PORT_RAM #(
  parameter int unsigned AddressWidth = 10
) (
  input  logic                    clk_i,
  input  logic                    write_enable_i,
  input  logic [AddressWidth-1:0] write_address_i,
  input  logic [15:0]             write_data_i,
  input  logic                    read_enable_i,
  input  logic [AddressWidth-1:0] read_address_i,
  output logic [15:0]             read_data_o
);

  logic [15:0] memory_q [2**AddressWidth];

  initial begin
    for (int unsigned i = 0; i < 2**AddressWidth; i++) begin
      memory_q[i] = '0;
    end
    read_data_o = '0;
  end

  always_ff @(posedge clk_i) begin
    if (write_enable_i) begin
      memory_q[write_address_i] <= write_data_i;
    end
    if (read_enable_i) begin
      read_data_o <= memory_q[read_address_i];
    end
  end

endmodule

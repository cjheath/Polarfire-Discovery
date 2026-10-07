// core_ram_sdp.sv
//
// This simple dual-port RAM has one write port and one read port on one
// clock. The read is synchronous: when read_enable_i is high, the word at
// read_address_i on a clock edge appears on read_data_o after that edge, and
// read_data_o holds its value while read_enable_i is low. A read of the
// address being written on the same edge returns the old word. Synthesis
// infers it as block RAM with an output enable.

module core_ram_sdp #(
  parameter int unsigned DataWidth    = 16,
  parameter int unsigned AddressWidth = 7
) (
  input  logic                    clk_i,
  input  logic                    write_enable_i,
  input  logic [AddressWidth-1:0] write_address_i,
  input  logic [DataWidth-1:0]    write_data_i,
  input  logic                    read_enable_i,
  input  logic [AddressWidth-1:0] read_address_i,
  output logic [DataWidth-1:0]    read_data_o
);

  logic [DataWidth-1:0] memory_q [2**AddressWidth];

  always_ff @(posedge clk_i) begin
    if (write_enable_i) begin
      memory_q[write_address_i] <= write_data_i;
    end
    if (read_enable_i) begin
      read_data_o <= memory_q[read_address_i];
    end
  end

endmodule

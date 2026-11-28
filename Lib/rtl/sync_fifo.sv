// sync_fifo.sv
//
// This is a first-in first-out buffer with one clock and a registered read: the word you pop appears on pop_data_o one clock after pop_i.
// A push into a full buffer and a pop from an empty one do nothing, and they raise push_dropped_o and pop_empty_o for one clock.
// flush_i empties the buffer.

module sync_fifo #(
  parameter int unsigned Width     = 16,
  parameter int unsigned DepthLog2 = 10
) (
  input  logic                 clk_i,
  input  logic                 rst_ni,
  input  logic                 flush_i,

  input  logic                 push_i,
  input  logic [Width-1:0]     push_data_i,
  input  logic                 pop_i,
  output logic [Width-1:0]     pop_data_o,

  output logic [DepthLog2:0]   level_o,
  output logic                 empty_o,
  output logic                 full_o,
  output logic                 push_dropped_o,
  output logic                 pop_empty_o
);

  localparam int unsigned Depth = 1 << DepthLog2;

  logic [Width-1:0]     memory_q [Depth];
  logic [DepthLog2-1:0] write_q;
  logic [DepthLog2-1:0] read_q;
  logic [DepthLog2:0]   level_q;
  logic [Width-1:0]     pop_data_q;

  wire do_push = push_i && !full_o;
  wire do_pop  = pop_i && !empty_o;

  assign empty_o        = (level_q == '0);
  assign full_o         = (level_q == (DepthLog2 + 1)'(Depth));
  assign level_o        = level_q;
  assign pop_data_o     = pop_data_q;
  assign push_dropped_o = push_i && full_o;
  assign pop_empty_o    = pop_i && empty_o;

  always_ff @(posedge clk_i) begin
    if (do_push) begin
      memory_q[write_q] <= push_data_i;
    end
    if (do_pop) begin
      pop_data_q <= memory_q[read_q];
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      write_q <= '0;
      read_q  <= '0;
      level_q <= '0;
    end else if (flush_i) begin
      write_q <= '0;
      read_q  <= '0;
      level_q <= '0;
    end else begin
      if (do_push) write_q <= write_q + 1'b1;
      if (do_pop)  read_q  <= read_q + 1'b1;
      level_q <= level_q + (DepthLog2 + 1)'(do_push) - (DepthLog2 + 1)'(do_pop);
    end
  end

endmodule

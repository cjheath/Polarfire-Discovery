// async_fifo.sv
//
// This is a first-in first-out buffer between two clocks that have any relation. Push on wclk_i and pop on rclk_i. The word at the head is on
// pop_data_o whenever empty_o is low, and pop_i removes it. A push into a full buffer and a pop from an empty one do nothing. Each
// reset input resets its own side: reset both sides together, so that the two pointers start equal.
//
// DepthLog2 is at least 2. The buffer holds 2**DepthLog2 words. full_o and empty_o follow their own clock and can lag the other side by a
// few clocks, so a side never sees room or data that is not there.

module async_fifo #(
  parameter int unsigned Width     = 32,
  parameter int unsigned DepthLog2 = 4
) (
  input  logic             wclk_i,
  input  logic             wrst_ni,
  input  logic             push_i,
  input  logic [Width-1:0] push_data_i,
  output logic             full_o,

  input  logic             rclk_i,
  input  logic             rrst_ni,
  input  logic             pop_i,
  output logic [Width-1:0] pop_data_o,
  output logic             empty_o
);

  localparam int unsigned PtrBits = DepthLog2 + 1;

  logic [Width-1:0]   memory_q [1 << DepthLog2];
  logic [PtrBits-1:0] write_bin_q;
  logic [PtrBits-1:0] write_gray_q;
  logic [PtrBits-1:0] read_bin_q;
  logic [PtrBits-1:0] read_gray_q;
  logic [PtrBits-1:0] read_gray_sync1_q;    // the read pointer, in the write clock domain
  logic [PtrBits-1:0] read_gray_sync2_q;
  logic [PtrBits-1:0] write_gray_sync1_q;   // the write pointer, in the read clock domain
  logic [PtrBits-1:0] write_gray_sync2_q;
  logic               full_q;
  logic               empty_q;

  wire do_push = push_i && !full_q;
  wire do_pop  = pop_i && !empty_q;

  wire [PtrBits-1:0] write_bin_next  = write_bin_q + PtrBits'(do_push);
  wire [PtrBits-1:0] write_gray_next = (write_bin_next >> 1) ^ write_bin_next;
  wire [PtrBits-1:0] read_bin_next   = read_bin_q + PtrBits'(do_pop);
  wire [PtrBits-1:0] read_gray_next  = (read_bin_next >> 1) ^ read_bin_next;

  // Full: the write pointer has gone once round more than the read pointer, which is its Gray code with the top two bits inverted.
  wire full_next  = (write_gray_next == {~read_gray_sync2_q[PtrBits-1:PtrBits-2], read_gray_sync2_q[PtrBits-3:0]});
  wire empty_next = (read_gray_next == write_gray_sync2_q);

  always_ff @(posedge wclk_i or negedge wrst_ni) begin
    if (!wrst_ni) begin
      write_bin_q       <= '0;
      write_gray_q      <= '0;
      read_gray_sync1_q <= '0;
      read_gray_sync2_q <= '0;
      full_q            <= 1'b0;
    end else begin
      write_bin_q       <= write_bin_next;
      write_gray_q      <= write_gray_next;
      read_gray_sync1_q <= read_gray_q;
      read_gray_sync2_q <= read_gray_sync1_q;
      full_q            <= full_next;
    end
  end

  always_ff @(posedge wclk_i) begin
    if (do_push) memory_q[write_bin_q[DepthLog2-1:0]] <= push_data_i;
  end

  always_ff @(posedge rclk_i or negedge rrst_ni) begin
    if (!rrst_ni) begin
      read_bin_q         <= '0;
      read_gray_q        <= '0;
      write_gray_sync1_q <= '0;
      write_gray_sync2_q <= '0;
      empty_q            <= 1'b1;
    end else begin
      read_bin_q         <= read_bin_next;
      read_gray_q        <= read_gray_next;
      write_gray_sync1_q <= write_gray_q;
      write_gray_sync2_q <= write_gray_sync1_q;
      empty_q            <= empty_next;
    end
  end

  assign full_o     = full_q;
  assign empty_o    = empty_q;
  assign pop_data_o = memory_q[read_bin_q[DepthLog2-1:0]];

endmodule

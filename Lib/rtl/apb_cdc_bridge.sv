// apb_cdc_bridge.sv
//
// This module carries an APB access from the bus clock (pclk_i) to a register block that runs on a different clock (clk_i), and the
// result back. The two clocks can have any relation. The bus side holds PREADY low until the register block answers, which takes a few
// clocks of each domain.
//
// If the register block does not answer within TimeoutClocks clocks of pclk_i (its clock is not running, or it is in reset), the access ends
// with PSLVERR and zero read data, so that a bus master does not wait for ever. The bridge then ends every access with PSLVERR at once, until
// the register block answers the request that timed out: it does, as soon as its clock runs and its reset ends, and the bridge takes accesses
// again then. That late request still runs in the register block.
//
// Reset both domains together: the toggles that cross between them must start equal.
//
// The register block sees access_o for one clk_i clock, with write_o, addr_o and wdata_o. It answers with done_i for one clock, at any
// time within a few clocks, together with rdata_i and err_i. Only one access is in flight at a time.

module apb_cdc_bridge #(
  parameter int unsigned AddrBits      = 8,
  parameter int unsigned TimeoutClocks = 255
) (
  input  logic                pclk_i,
  input  logic                presetn_i,
  input  logic [AddrBits-1:0] paddr_i,
  input  logic                psel_i,
  input  logic                penable_i,
  input  logic                pwrite_i,
  input  logic [31:0]         pwdata_i,
  output logic [31:0]         prdata_o,
  output logic                pready_o,
  output logic                pslverr_o,

  input  logic                clk_i,
  input  logic                rst_ni,
  output logic                access_o,
  output logic                write_o,
  output logic [AddrBits-1:0] addr_o,
  output logic [31:0]         wdata_o,
  input  logic                done_i,
  input  logic [31:0]         rdata_i,
  input  logic                err_i
);

  localparam int unsigned CountBits = $clog2(TimeoutClocks + 1);

  logic                request_toggle_q;
  logic                ack_toggle_q;
  logic [31:0]         response_data_q;
  logic                response_err_q;

  // --- bus clock domain: capture the request and raise a toggle ---
  logic                waiting_q;
  logic                abandoned_q;
  logic [CountBits-1:0] wait_count_q;
  logic                write_q;
  logic [AddrBits-1:0] addr_q;
  logic [31:0]         wdata_q;
  logic                ack_meta_q;
  logic                ack_sync_q;

  wire answered    = (ack_sync_q == request_toggle_q);          // the register block has answered the last request
  wire setup_phase = psel_i && !penable_i;
  wire access_phase = psel_i && penable_i;
  wire finished    = waiting_q && answered;
  wire timed_out   = waiting_q && !answered && (wait_count_q == CountBits'(TimeoutClocks));
  wire refused     = !waiting_q && abandoned_q && !answered;    // the register block is still away: nothing can start
  wire can_request = !waiting_q && (!abandoned_q || answered);
  wire failed_now  = timed_out || refused;

  always_ff @(posedge pclk_i or negedge presetn_i) begin
    if (!presetn_i) begin
      request_toggle_q <= 1'b0;
      waiting_q        <= 1'b0;
      abandoned_q      <= 1'b0;
      wait_count_q     <= '0;
      write_q          <= 1'b0;
      addr_q           <= '0;
      wdata_q          <= '0;
      ack_meta_q       <= 1'b0;
      ack_sync_q       <= 1'b0;
    end else begin
      ack_meta_q <= ack_toggle_q;
      ack_sync_q <= ack_meta_q;
      if (setup_phase && can_request) begin
        write_q          <= pwrite_i;
        addr_q           <= paddr_i;
        wdata_q          <= pwdata_i;
        request_toggle_q <= ~request_toggle_q;
        waiting_q        <= 1'b1;
        abandoned_q      <= 1'b0;
        wait_count_q     <= '0;
      end else if (waiting_q) begin
        if (access_phase && finished) begin
          waiting_q <= 1'b0;
        end else if (access_phase && timed_out) begin
          waiting_q   <= 1'b0;
          abandoned_q <= 1'b1;
        end else if (wait_count_q != CountBits'(TimeoutClocks)) begin
          wait_count_q <= wait_count_q + 1'b1;
        end
      end
    end
  end

  assign pready_o  = (finished || failed_now) && access_phase;
  assign prdata_o  = failed_now ? 32'd0 : response_data_q;
  assign pslverr_o = pready_o && (failed_now || response_err_q);

  // --- register clock domain: see the toggle, run the access, answer with a toggle ---
  logic                request_meta_q;
  logic                request_sync_q;
  logic                request_seen_q;
  logic                running_q;

  wire request_edge = (request_sync_q != request_seen_q) && !running_q;

  assign access_o = request_edge;
  assign write_o  = write_q;
  assign addr_o   = addr_q;
  assign wdata_o  = wdata_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      request_meta_q  <= 1'b0;
      request_sync_q  <= 1'b0;
      request_seen_q  <= 1'b0;
      running_q       <= 1'b0;
      ack_toggle_q    <= 1'b0;
      response_data_q <= '0;
      response_err_q  <= 1'b0;
    end else begin
      request_meta_q <= request_toggle_q;
      request_sync_q <= request_meta_q;
      if (request_edge) begin
        request_seen_q <= request_sync_q;
        running_q      <= 1'b1;
      end
      if (running_q && done_i) begin
        response_data_q <= rdata_i;
        response_err_q  <= err_i;
        ack_toggle_q    <= ~ack_toggle_q;
        running_q       <= 1'b0;
      end
    end
  end

endmodule

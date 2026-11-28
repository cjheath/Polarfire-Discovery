// dsp_cdc_tb.sv  (test)
//
// This test checks the two blocks that the DSP port is built from. sync_fifo runs against a queue model with random pushes, pops and
// flushes, and apb_cdc_bridge carries random APB reads and writes between two clocks of unrelated periods, to a register model that
// answers after a random delay. It stops with $fatal on the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module sync_fifo_case;

  localparam int unsigned DepthLog2 = 3;
  localparam int unsigned Depth     = 1 << DepthLog2;

  logic        clk = 1'b0;
  logic        rst_n = 1'b0;
  logic        flush = 1'b0;
  logic        push = 1'b0;
  logic [15:0] push_data = '0;
  logic        pop = 1'b0;
  logic [15:0] pop_data;
  logic [DepthLog2:0] level;
  logic        empty, full, dropped, pop_empty;
  always #3 clk = ~clk;

  sync_fifo #(.Width(16), .DepthLog2(DepthLog2)) u_dut (
    .clk_i(clk), .rst_ni(rst_n), .flush_i(flush), .push_i(push), .push_data_i(push_data), .pop_i(pop), .pop_data_o(pop_data),
    .level_o(level), .empty_o(empty), .full_o(full), .push_dropped_o(dropped), .pop_empty_o(pop_empty));

  int unsigned checks = 0;
  logic [15:0] model [$];
  logic        pending_valid = 1'b0;
  logic [15:0] pending_data;
  bit          was_empty, was_full;
  int unsigned pushes = 0, pops = 0, drops = 0, empties = 0, flushes = 0;
  bit          done = 1'b0;

  task automatic expect_equal(input string what, input int unsigned got, input int unsigned want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: sync_fifo %s: got %0d, want %0d at %0t", what, got, want, $time);
  endtask

  // The testbench drives at the falling edge, with blocking assignments, so nothing it does can race with the clock. The model takes the
  // stimulus that the DUT samples at each rising edge, and the checks run at the next falling edge, when both have settled.
  initial begin
    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    repeat (40000) begin
      @(posedge clk);
      was_empty = (model.size() == 0);
      was_full  = (model.size() == Depth);
      pending_valid = 1'b0;
      if (flush) begin
        model.delete();
        flushes++;
      end else begin
        if (pop && !was_empty) begin
          pending_data = model.pop_front();
          pending_valid = 1'b1;
          pops++;
        end
        if (pop && was_empty) empties++;
        if (push && !was_full) begin
          model.push_back(push_data);
          pushes++;
        end
        if (push && was_full) drops++;
      end
      @(negedge clk);
      if (pending_valid) expect_equal("popped word", pop_data, pending_data);
      expect_equal("level", level, model.size());
      expect_equal("empty", empty, model.size() == 0);
      expect_equal("full", full, model.size() == Depth);
      expect_equal("push_dropped", dropped, push && model.size() == Depth);
      expect_equal("pop_empty", pop_empty, pop && model.size() == 0);
      // Choose what the next edge sees: bursts of pushes and then of pops, so that the buffer fills and empties.
      push = ($urandom_range(0, 99) < ((($time / 600) % 2 == 0) ? 80 : 20));
      pop  = ($urandom_range(0, 99) < ((($time / 600) % 2 == 0) ? 20 : 80));
      push_data = 16'($urandom());
      flush = ($urandom_range(0, 399) == 0);
    end
    expect_equal("buffer filled at least once", drops > 20, 1);
    expect_equal("buffer emptied at least once", empties > 20, 1);
    expect_equal("buffer was used", pushes > 1000 && pops > 1000 && flushes > 20, 1);
    done = 1'b1;
  end

endmodule

module bridge_case #(
  parameter realtime PclkHalf = 10.0,
  parameter realtime ClkHalf  = 2.5,
  parameter int unsigned Seed = 1
) (
  output logic done_o
);

  logic pclk = 1'b0;
  logic clk  = 1'b0;
  logic rst_n = 1'b0;
  logic clk_rst_n = 1'b0;   // the register clock's reset: it follows rst_n, except in the test of the timeout
  always #(PclkHalf) pclk = ~pclk;
  always #(ClkHalf)  clk  = ~clk;

  logic [7:0]  paddr = '0;
  logic        psel = 1'b0, penable = 1'b0, pwrite = 1'b0;
  logic [31:0] pwdata = '0, prdata;
  logic        pready, pslverr;

  logic        access, write;
  logic [7:0]  addr;
  logic [31:0] wdata;
  logic        done;
  logic [31:0] rdata;
  logic        err;

  apb_cdc_bridge #(.AddrBits(8)) u_dut (
    .pclk_i(pclk), .presetn_i(rst_n), .paddr_i(paddr), .psel_i(psel), .penable_i(penable), .pwrite_i(pwrite), .pwdata_i(pwdata),
    .prdata_o(prdata), .pready_o(pready), .pslverr_o(pslverr),
    .clk_i(clk), .rst_ni(clk_rst_n), .access_o(access), .write_o(write), .addr_o(addr), .wdata_o(wdata),
    .done_i(done), .rdata_i(rdata), .err_i(err));

  // The register block: 16 words, answering a random number of clocks after the access.
  logic [31:0] regs [16];
  int unsigned countdown = 0;
  logic        pending = 1'b0;
  logic        pending_write;
  logic [7:0]  pending_addr;
  int unsigned accesses_seen = 0;

  always_ff @(posedge clk or negedge clk_rst_n) begin
    if (!clk_rst_n) begin
      done <= 1'b0;
      rdata <= '0;
      err <= 1'b0;
      pending <= 1'b0;
    end else begin
      done <= 1'b0;
      if (access) begin
        pending       <= 1'b1;
        pending_write <= write;
        pending_addr  <= addr;
        countdown     <= $urandom_range(0, 3);
        accesses_seen <= accesses_seen + 1;
        if (write && addr < 8'd16) regs[addr[3:0]] <= wdata;
      end else if (pending) begin
        if (countdown == 0) begin
          done    <= 1'b1;
          pending <= 1'b0;
          err     <= (pending_addr >= 8'd16);
          rdata   <= (pending_addr < 8'd16) ? regs[pending_addr[3:0]] : 32'hdead_beef;
        end else begin
          countdown <= countdown - 1;
        end
      end
    end
  end

  logic [31:0] model [16];
  int unsigned checks = 0;
  int unsigned transfers = 0;

  task automatic expect_equal(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: apb_cdc_bridge %s: got %h, want %h at %0t", what, got, want, $time);
  endtask

  // An APB transfer: a setup clock, then access clocks until PREADY. The master drives at a falling edge, with blocking assignments,
  // and samples PREADY a quarter of a period later, when it has settled, before the rising edge that ends the access clock.
  task automatic transfer(input logic is_write, input logic [7:0] a, input logic [31:0] d, output logic [31:0] result, output logic failed,
                          input int unsigned max_wait = 200);
    int unsigned waited;
    @(negedge pclk);
    paddr = a; pwrite = is_write; pwdata = d; psel = 1'b1; penable = 1'b0;
    @(negedge pclk);
    penable = 1'b1;
    waited = 0;
    forever begin
      #(PclkHalf / 2.0);
      waited++;
      if (waited > max_wait) $fatal(1, "FAIL: apb_cdc_bridge: no PREADY after %0d clocks at %0t", waited, $time);
      if (pready) begin
        result = prdata;
        failed = pslverr;
        break;
      end
      @(negedge pclk);
    end
    @(negedge pclk);
    psel = 1'b0; penable = 1'b0;
    transfers++;
  endtask

  initial begin
    done_o = 1'b0;
    for (int i = 0; i < 16; i++) model[i] = '0;
    for (int i = 0; i < 16; i++) regs[i] = '0;
    repeat (4) @(posedge pclk);
    rst_n = 1'b1;
    clk_rst_n = 1'b1;
    repeat (4) @(posedge pclk);
    repeat (1500) begin
      logic [31:0] got;
      logic        failed;
      logic [7:0]  a;
      logic        is_write;
      logic [31:0] d;
      is_write = ($urandom_range(0, 1) == 1);
      a = ($urandom_range(0, 19) < 18) ? 8'($urandom_range(0, 15)) : 8'($urandom_range(16, 200));
      d = $urandom();
      transfer(is_write, a, d, got, failed);
      if (a >= 8'd16) begin
        expect_equal("error response for an unknown address", 32'(failed), 32'd1);
      end else begin
        expect_equal("no error for a known address", 32'(failed), 32'd0);
        if (is_write) model[a[3:0]] = d;
        else expect_equal("read data", got, model[a[3:0]]);
      end
      if ($urandom_range(0, 3) == 0) repeat ($urandom_range(1, 6)) @(posedge pclk);
    end
    expect_equal("every transfer reached the register block", accesses_seen, transfers);

    // The register block's clock domain goes into reset: the access that waits ends with an error and zero data, accesses that follow
    // end with an error at once, and the bridge works again when the register block is back. The access that timed out runs then.
    begin
      logic [31:0] got;
      logic        failed;
      int unsigned seen_before;
      seen_before = accesses_seen;
      @(negedge pclk);
      clk_rst_n = 1'b0;
      transfer(1'b0, 8'd3, 32'd0, got, failed, 400);
      expect_equal("a timed-out access ends with an error", 32'(failed), 32'd1);
      expect_equal("a timed-out access reads zero", got, 32'd0);
      transfer(1'b1, 8'd5, 32'h1234_5678, got, failed, 20);
      expect_equal("an access while the register block is away ends with an error at once", 32'(failed), 32'd1);
      @(negedge clk);
      clk_rst_n = 1'b1;
      repeat (60) @(posedge pclk);
      transfer(1'b1, 8'd5, 32'h0bad_cafe, got, failed);
      expect_equal("a write after the recovery has no error", 32'(failed), 32'd0);
      model[5] = 32'h0bad_cafe;
      transfer(1'b0, 8'd5, 32'd0, got, failed);
      expect_equal("the bridge reads again after the recovery", got, model[5]);
      repeat (10) @(posedge pclk);
      expect_equal("the late request ran once and the two later accesses ran", accesses_seen - seen_before, 3);
    end
    done_o = 1'b1;
  end

endmodule

module dsp_cdc_tb;

  logic done_fifo;
  logic done_a, done_b, done_c;

  sync_fifo_case u_fifo ();
  // Bus clock 50 MHz and register clock 200 MHz; the other way round; and two unrelated periods.
  bridge_case #(.PclkHalf(10.0), .ClkHalf(2.5))  u_a (.done_o(done_a));
  bridge_case #(.PclkHalf(2.5),  .ClkHalf(10.0)) u_b (.done_o(done_b));
  bridge_case #(.PclkHalf(7.3),  .ClkHalf(3.1))  u_c (.done_o(done_c));

  initial begin
    wait (done_a && done_b && done_c && u_fifo.done);
    $display("dsp_cdc_tb: PASS (%0d fifo checks, %0d + %0d + %0d bridge checks)", u_fifo.checks, u_a.checks, u_b.checks, u_c.checks);
    $finish;
  end

  initial begin
    #50_000_000;
    $fatal(1, "FAIL: dsp_cdc_tb timed out");
  end

endmodule

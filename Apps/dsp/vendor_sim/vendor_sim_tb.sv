// vendor_sim_tb.sv
//
// A testbench for PFSOC_DSP_SHARED_TOP with Microchip's own COREFIR_PF and COREFFT cores, which Libero's ModelSim simulates. It reads a
// script of bus accesses from dsp_cmds.txt (written by vendor_sim.py) and plays them on the APB port, and it writes what the registers
// return to dsp_out.txt. The script has one command to a line, numbers in hexadecimal except the counts of WAIT:
//
//   W address data          write a register
//   R address               read a register and log its value
//   WAIT n                  wait for n cycles of the bus clock
//   DRAIN level result tag  read the FIFO level at `level`, then read that many words at `result`, and log all of them under `tag`
//   U byte                  queue a byte that the host sends to the demo's UART (the demo's COREUART parallel interface is modelled here)
//   UWAIT n limit           wait until the demo has sent n bytes, for at most limit cycles of the bus clock
//   UDRAIN tag              log the bytes that the demo has sent, under `tag`, and forget them
//   UCLEAR                  forget the bytes that the demo has sent
//   END                     finish
//
// dsp_out.txt lines: "R address value", "L tag level", "D tag value", "B tag byte", "T count" (UWAIT timed out), "X address" (the slave returned
// an error), and
// "E signal cycle value" for each change of a signal of the cores, counted in cycles of the 200 MHz clock since the start.

`timescale 1ns/1ps

module vendor_sim_tb;

  logic        clk_i = 1'b0;
  logic        slow_clk_i = 1'b0;
  logic        pclk_i = 1'b0;
  logic        rst_ni = 1'b0;
  logic        presetn_i = 1'b0;

  logic [7:0]  uart_rx_data_i = 8'h00;
  logic        uart_rx_ready_i;
  logic        uart_read_strobe_no;
  logic        uart_tx_ready_i;
  logic [7:0]  uart_tx_data_o;
  logic        uart_write_strobe_no;

  logic [7:0]  paddr_i = 8'h00;
  logic        psel_i = 1'b0;
  logic        penable_i = 1'b0;
  logic        pwrite_i = 1'b0;
  logic [31:0] pwdata_i = 32'h0;
  logic [31:0] prdata_o;
  logic        pready_o;
  logic        pslverr_o;
  logic        irq_o;
  logic        linux_owns_o;

  // The cores' clock is 200 MHz, the slow clock 25 MHz, and the bus clock 50 MHz, from an unrelated phase.
  always #2.5 clk_i = ~clk_i;
  always #20 slow_clk_i = ~slow_clk_i;
  initial begin
    #1.3;
    forever #10 pclk_i = ~pclk_i;
  end

  // The DMA window is off in this simulation (DmaPort is 0): its inputs are 0 and its outputs unused.
  logic        aclk_i = 1'b0, aresetn_i = 1'b0, awvalid_i = 1'b0, wlast_i = 1'b0, wvalid_i = 1'b0, bready_i = 1'b0, arvalid_i = 1'b0, rready_i = 1'b0;
  logic [3:0]  awid_i = '0, arid_i = '0, wstrb_i = '0, bid_o, rid_o;
  logic [13:0] awaddr_i = '0, araddr_i = '0;
  logic [7:0]  awlen_i = '0, arlen_i = '0;
  logic [2:0]  awsize_i = '0, arsize_i = '0;
  logic [1:0]  awburst_i = '0, arburst_i = '0, bresp_o, rresp_o;
  logic [31:0] wdata_i = '0, rdata_o;
  logic        awready_o, wready_o, bvalid_o, arready_o, rlast_o, rvalid_o;

  PFSOC_DSP_SHARED_TOP #(.ClockHz(200_000_000), .FifoDepthLog2(10), .StreamFft(1'b1)) u_dut (.*);

  // --------------------------------------------------------------------------
  // COREUART's parallel interface, from the host's side: the host's byte is ready until the demo strobes it, and a byte that the demo
  // writes is taken.
  // --------------------------------------------------------------------------
  byte unsigned rx_q[$];
  byte unsigned tx_log[$];
  logic         rx_ready_q = 1'b0;
  logic         tx_ready_q = 1'b1;
  integer       rx_gap = 0;
  integer       tx_gap = 0;

  assign uart_rx_ready_i = rx_ready_q;
  assign uart_tx_ready_i = tx_ready_q;

  always @(posedge clk_i) begin
    if (!uart_read_strobe_no && rx_ready_q) begin
      void'(rx_q.pop_front());
      rx_ready_q <= 1'b0;
      rx_gap = 2;
    end else if (!rx_ready_q) begin
      if (rx_gap > 0) rx_gap = rx_gap - 1;
      else if (rx_q.size() != 0) rx_ready_q <= 1'b1;
    end
    uart_rx_data_i <= (rx_q.size() != 0) ? rx_q[0] : 8'h00;

    if (!uart_write_strobe_no && tx_ready_q) begin
      tx_log.push_back(uart_tx_data_o);
      tx_ready_q <= 1'b0;
      tx_gap = 2;
    end else if (!tx_ready_q) begin
      tx_gap = tx_gap - 1;
      if (tx_gap <= 0) tx_ready_q <= 1'b1;
    end
  end

  // --------------------------------------------------------------------------
  // The bus master.
  // --------------------------------------------------------------------------
  integer fd_cmd, fd_out;
  integer r;

  task automatic apb_access(input logic write, input logic [7:0] address, input logic [31:0] data, output logic [31:0] value);
    logic fault;
    begin
      @(posedge pclk_i);
      #1;
      psel_i = 1'b1;
      penable_i = 1'b0;
      pwrite_i = write;
      paddr_i = address;
      pwdata_i = data;
      @(posedge pclk_i);
      #1;
      penable_i = 1'b1;
      value = 32'h0;
      fault = 1'b0;
      forever begin
        @(posedge pclk_i);
        if (pready_o) begin
          value = prdata_o;
          fault = pslverr_o;
          break;
        end
      end
      #1;
      psel_i = 1'b0;
      penable_i = 1'b0;
      if (fault) $fdisplay(fd_out, "X %02x", address);
    end
  endtask

  // --------------------------------------------------------------------------
  // The script.
  // --------------------------------------------------------------------------
  reg [8*16-1:0] cmd;
  reg [8*16-1:0] tag;
  logic [31:0]   a, b, v;
  integer        n, m, i;

  initial begin
    fd_cmd = $fopen("dsp_cmds.txt", "r");
    fd_out = $fopen("dsp_out.txt", "w");
    if (fd_cmd == 0) begin
      $display("vendor_sim_tb: no dsp_cmds.txt");
      $finish;
    end

    // Reset the two sides together, for a while.
    #200;
    rst_ni = 1'b1;
    presetn_i = 1'b1;
    #200;

    forever begin
      r = $fscanf(fd_cmd, "%s", cmd);
      if (r != 1) break;
      if (cmd == "W") begin
        r = $fscanf(fd_cmd, "%h %h", a, b);
        apb_access(1'b1, a[7:0], b, v);
      end else if (cmd == "R") begin
        r = $fscanf(fd_cmd, "%h", a);
        apb_access(1'b0, a[7:0], 32'h0, v);
        $fdisplay(fd_out, "R %02x %08x", a[7:0], v);
      end else if (cmd == "WAIT") begin
        r = $fscanf(fd_cmd, "%d", n);
        repeat (n) @(posedge pclk_i);
      end else if (cmd == "DRAIN") begin
        r = $fscanf(fd_cmd, "%h %h %s", a, b, tag);
        apb_access(1'b0, a[7:0], 32'h0, v);
        $fdisplay(fd_out, "L %0s %0d", tag, v);
        n = v;
        for (i = 0; i < n; i = i + 1) begin
          apb_access(1'b0, b[7:0], 32'h0, v);
          $fdisplay(fd_out, "D %0s %08x", tag, v);
        end
      end else if (cmd == "U") begin
        r = $fscanf(fd_cmd, "%h", a);
        rx_q.push_back(a[7:0]);
      end else if (cmd == "UWAIT") begin
        r = $fscanf(fd_cmd, "%d %d", n, m);
        i = 0;
        while (tx_log.size() < n && i < m) begin
          @(posedge pclk_i);
          i = i + 1;
        end
        if (tx_log.size() < n) $fdisplay(fd_out, "T %0d", tx_log.size());
      end else if (cmd == "UDRAIN") begin
        r = $fscanf(fd_cmd, "%s", tag);
        foreach (tx_log[j]) $fdisplay(fd_out, "B %0s %02x", tag, tx_log[j]);
        tx_log.delete();
      end else if (cmd == "UCLEAR") begin
        tx_log.delete();
      end else if (cmd == "END") begin
        break;
      end else begin
        $display("vendor_sim_tb: unknown command %0s", cmd);
        break;
      end
    end

    repeat (20) @(posedge pclk_i);
    $fclose(fd_out);
    $fclose(fd_cmd);
    $display("vendor_sim_tb: done");
    $finish;
  end

  // --------------------------------------------------------------------------
  // The cores' handshake signals, with the cycle of each change.
  // --------------------------------------------------------------------------
  longint cycle = 0;
  logic   p_bufr = 1'bx, p_outr = 1'bx, p_outv = 1'bx, p_sv = 1'bx, p_fv = 1'bx, p_fiv = 1'bx;
  logic   p_ss = 1'bx, p_sr = 1'bx, p_so = 1'bx, p_sf = 1'bx, p_sov = 1'bx;

  always @(posedge clk_i) begin
    cycle <= cycle + 1;
    if (u_dut.fft_buffer_ready !== p_bufr)       $fdisplay(fd_out, "E fft_buf_ready %0d %b", cycle, u_dut.fft_buffer_ready);
    if (u_dut.fft_output_ready !== p_outr)       $fdisplay(fd_out, "E fft_out_ready %0d %b", cycle, u_dut.fft_output_ready);
    if (u_dut.fft_output_valid !== p_outv)       $fdisplay(fd_out, "E fft_out_valid %0d %b", cycle, u_dut.fft_output_valid);
    if (u_dut.sw_fft_valid !== p_fv)             $fdisplay(fd_out, "E fft_in_valid %0d %b", cycle, u_dut.sw_fft_valid);
    if (u_dut.sw_sample_valid !== p_sv)          $fdisplay(fd_out, "E fir_in_valid %0d %b", cycle, u_dut.sw_sample_valid);
    if (u_dut.fir_output_valid !== p_fiv)        $fdisplay(fd_out, "E fir_out_valid %0d %b", cycle, u_dut.fir_output_valid);
    if (u_dut.sfft_start !== p_ss)               $fdisplay(fd_out, "E sfft_start %0d %b", cycle, u_dut.sfft_start);
    if (u_dut.sfft_core_ready !== p_sf)          $fdisplay(fd_out, "E sfft_rfs %0d %b", cycle, u_dut.sfft_core_ready);
    if (u_dut.sfft_out_ready !== p_sr)           $fdisplay(fd_out, "E sfft_out_ready %0d %b", cycle, u_dut.sfft_out_ready);
    if (u_dut.sfft_out_valid !== p_so)           $fdisplay(fd_out, "E sfft_out_valid %0d %b", cycle, u_dut.sfft_out_valid);
    if (u_dut.sfft_overflow !== p_sov)           $fdisplay(fd_out, "E sfft_overflow %0d %b", cycle, u_dut.sfft_overflow);
    p_ss  <= u_dut.sfft_start;
    p_sf  <= u_dut.sfft_core_ready;
    p_sr  <= u_dut.sfft_out_ready;
    p_so  <= u_dut.sfft_out_valid;
    p_sov <= u_dut.sfft_overflow;
    p_bufr <= u_dut.fft_buffer_ready;
    p_outr <= u_dut.fft_output_ready;
    p_outv <= u_dut.fft_output_valid;
    p_fv   <= u_dut.sw_fft_valid;
    p_sv   <= u_dut.sw_sample_valid;
    p_fiv  <= u_dut.fir_output_valid;
  end

endmodule

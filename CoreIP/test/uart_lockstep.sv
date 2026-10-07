// uart_lockstep.sv  (test)
//
// Drives COREUART_C0 (CoreIP/compat, built on core_uart) and the behavioural
// UART model (CoreIP/model/COREUART_C0.sv, renamed MODEL_COREUART_C0 by
// run_core_tests.py) with the same random serial frames, glitches, read and
// write strobes and data, and compares every output on every clock.
//
// The driver sets the parameters HoldingRegister and Latency (applied to
// RxClearClocks and TxAcceptClocks) with -G. The plusargs are +seed=<n> and
// +cycles=<n>.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
// verilator lint_off UNUSEDSIGNAL
module uart_lockstep #(
  parameter bit          HoldingRegister = 1'b1,
  parameter int unsigned Latency         = 3
);

  logic        clk;
  logic        rst_n;
  logic        chip_select_n;
  logic [12:0] baud_value;
  logic [2:0]  baud_fraction;
  logic [7:0]  data_in;
  logic        read_strobe_n;
  logic        write_strobe_n;
  logic        serial_rx;

  logic [7:0]  core_data_out, model_data_out;
  logic        core_tx, model_tx;
  logic        core_rxrdy, model_rxrdy;
  logic        core_txrdy, model_txrdy;
  logic        core_overflow, model_overflow;
  logic        core_parity, model_parity;
  logic        core_framing, model_framing;

  initial begin
    clk            = 1'b0;
    rst_n          = 1'b0;
    chip_select_n  = 1'b0;
    baud_value     = '0;
    baud_fraction  = '0;
    data_in        = '0;
    read_strobe_n  = 1'b1;
    write_strobe_n = 1'b1;
    serial_rx      = 1'b1;
  end
  always #2.5 clk = ~clk;

  COREUART_C0 #(
    .HoldingRegister(HoldingRegister), .RxClearClocks(Latency), .TxAcceptClocks(Latency)
  ) u_core (
    .CLK(clk), .RESET_N(rst_n), .BIT8(1'b1), .CSN(chip_select_n), .ODD_N_EVEN(1'b0),
    .PARITY_EN(1'b0), .BAUD_VAL(baud_value), .BAUD_VAL_FRACTION(baud_fraction),
    .DATA_IN(data_in), .DATA_OUT(core_data_out), .OEN(read_strobe_n), .WEN(write_strobe_n),
    .RX(serial_rx), .TX(core_tx), .RXRDY(core_rxrdy), .TXRDY(core_txrdy),
    .OVERFLOW(core_overflow), .PARITY_ERR(core_parity), .FRAMING_ERR(core_framing));

  MODEL_COREUART_C0 #(
    .HoldingRegister(HoldingRegister), .RxClearClocks(Latency), .TxAcceptClocks(Latency)
  ) u_model (
    .CLK(clk), .RESET_N(rst_n), .BIT8(1'b1), .CSN(chip_select_n), .ODD_N_EVEN(1'b0),
    .PARITY_EN(1'b0), .BAUD_VAL(baud_value), .BAUD_VAL_FRACTION(baud_fraction),
    .DATA_IN(data_in), .DATA_OUT(model_data_out), .OEN(read_strobe_n), .WEN(write_strobe_n),
    .RX(serial_rx), .TX(model_tx), .RXRDY(model_rxrdy), .TXRDY(model_txrdy),
    .OVERFLOW(model_overflow), .PARITY_ERR(model_parity), .FRAMING_ERR(model_framing));

  longint unsigned compared;
  longint unsigned errors;
  longint unsigned bytes_received;
  longint unsigned bytes_sent;
  longint unsigned overflows;
  longint unsigned framing_errors;
  logic            previous_rxrdy;
  logic            previous_tx;

  always @(negedge clk) begin
    compared++;
    if ({core_data_out, core_tx, core_rxrdy, core_txrdy, core_overflow, core_parity, core_framing}
        !== {model_data_out, model_tx, model_rxrdy, model_txrdy, model_overflow, model_parity,
             model_framing}) begin
      errors++;
      if (errors <= 10) begin
        $display("DIFFERENCE at %0t: core {%h tx=%b rx=%b txr=%b ov=%b fr=%b}",
                 $time, core_data_out, core_tx, core_rxrdy, core_txrdy, core_overflow,
                 core_framing);
        $display("                  model {%h tx=%b rx=%b txr=%b ov=%b fr=%b}",
                 model_data_out, model_tx, model_rxrdy, model_txrdy, model_overflow, model_framing);
      end
    end
    if (core_rxrdy && !previous_rxrdy) bytes_received++;
    if (!core_tx && previous_tx) bytes_sent++;
    previous_rxrdy = core_rxrdy;
    previous_tx    = core_tx;
    if (core_overflow) overflows++;
    if (core_framing) framing_errors++;
  end

  // --------------------------------------------------------------------------
  // Stimulus: serial frames from a host, and random strobes from the fabric.
  // --------------------------------------------------------------------------
  int unsigned seed;
  int unsigned total_cycles;
  int unsigned bit_clocks;

  // One serial frame, or a glitch, or silence, on serial_rx.
  task automatic host_traffic;
    int unsigned choice;
    logic [7:0]  value;
    choice = $urandom_range(0, 19);
    if (choice < 14) begin                       // a good frame
      value = 8'($urandom());
      serial_rx = 1'b0;
      repeat (bit_clocks) @(posedge clk);
      for (int b = 0; b < 8; b++) begin
        serial_rx = value[b];
        repeat (bit_clocks) @(posedge clk);
      end
      serial_rx = 1'b1;
      repeat (bit_clocks) @(posedge clk);
    end else if (choice < 16) begin              // a frame with a bad stop bit
      serial_rx = 1'b0;
      repeat (bit_clocks) @(posedge clk);
      for (int b = 0; b < 8; b++) begin
        serial_rx = $urandom_range(0, 1);
        repeat (bit_clocks) @(posedge clk);
      end
      serial_rx = 1'b0;
      repeat (bit_clocks) @(posedge clk);
      serial_rx = 1'b1;
    end else if (choice < 18) begin              // a glitch shorter than half a bit
      serial_rx = 1'b0;
      repeat ($urandom_range(1, bit_clocks / 2)) @(posedge clk);
      serial_rx = 1'b1;
    end
    repeat ($urandom_range(0, 3 * bit_clocks)) @(posedge clk);
  endtask

  initial begin : host
    wait (rst_n);
    forever host_traffic();
  end

  initial begin : fabric
    int unsigned read_left;
    int unsigned write_left;
    read_left  = 0;
    write_left = 0;
    forever begin
      @(posedge clk);
      #0.5;
      data_in = 8'($urandom());
      if (read_left != 0) begin
        read_left--;
        if (read_left == 0) read_strobe_n = 1'b1;
      end else if ($urandom_range(0, 40) == 0) begin
        read_strobe_n = 1'b0;
        read_left     = $urandom_range(1, 5);
      end
      if (write_left != 0) begin
        write_left--;
        if (write_left == 0) write_strobe_n = 1'b1;
      end else if ($urandom_range(0, 60) == 0) begin
        write_strobe_n = 1'b0;
        write_left     = $urandom_range(1, 8);
      end
      chip_select_n = ($urandom_range(0, 200) == 0);
    end
  end

  initial begin : main
    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if (!$value$plusargs("cycles=%d", total_cycles)) total_cycles = 1000000;
    void'($urandom(seed));
    compared = 0; errors = 0; bytes_received = 0; bytes_sent = 0; overflows = 0; framing_errors = 0;
    previous_rxrdy = 1'b0;
    previous_tx    = 1'b1;

    baud_value    = 13'($urandom_range(0, 2));
    baud_fraction = 3'($urandom_range(0, 7));
    bit_clocks    = 16 * (int'(baud_value) + 1) + 2 * int'(baud_fraction);

    repeat (6) @(posedge clk);
    rst_n = 1'b1;
    repeat (total_cycles) @(posedge clk);

    $display("bit time %0d clocks; compared %0d clocks: %0d bytes received, %0d sent,",
             bit_clocks, compared, bytes_received, bytes_sent);
    $display("overflow flag high for %0d clocks, framing flag for %0d, %0d differences",
             overflows, framing_errors, errors);
    if (errors != 0) $fatal(1, "FAIL: core_uart differs from the model");
    if (bytes_received < 50 || bytes_sent < 50) $fatal(1, "FAIL: too little was exercised");
    $display("PASS");
    $finish;
  end

endmodule

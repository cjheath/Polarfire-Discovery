// top.sv  (testbench)
//
// This self-checking testbench plays the host for the DSP design. It talks
// bit-serial to COREUART_C0 as a PC does (AN5165.hdl/DemoHardware.md section 3)
// and checks the replies.
//
// The test script runs these steps:
//   1. The board must ignore a stray byte before the connect request.
//   2. The script connects ('9' -> 'F').
//   3. For every run listed in the stimulus file, the board must ignore a
//      second '9' (connect works once per reset). The script then sends 'h'
//      and expects 'a', sends 64 coefficient words and expects 'r', sends
//      1024 sample words and expects 'i', and receives 1536 result words.
//   4. The script compares each result word with the expected-results file.
//
// Plusargs:
//   +stimulus=<file>  64 coefficients then 1024 samples per run, one decimal
//                     number per line.
//   +golden=<file>    1536 expected result words per run, one decimal number
//                     per line. A value outside the int16 range means "do not
//                     check this word".
//   +results=<file>   written with the 1536 words received per run.
//   +runs=<n>         number of runs in the stimulus file, 1 by default.
//
// The DSP_FLOW_TOP_MODULE macro names the design under test, which defaults to
// PFSOC_DSP_FLOW_TOP.

`timescale 1ns / 1ps

// A testbench: the module name does not follow the file name, and a few
// helper variables only carry part of their width.
// verilator lint_off DECLFILENAME
// verilator lint_off UNUSEDSIGNAL

`ifndef DSP_FLOW_TOP_MODULE
  `define DSP_FLOW_TOP_MODULE PFSOC_DSP_FLOW_TOP
`endif

module testbench;

  // The board uses BAUD_VAL 107 and fraction 4 (1736 clocks per bit), and the
  // simulation uses 16 clocks per bit, so a run takes under a million clocks.
  parameter logic [12:0] BaudValue    = 13'd0;
  parameter logic [2:0]  BaudFraction = 3'd0;
  parameter bit          UartHoldingRegister = 1'b1;
  parameter int unsigned UartRxClearClocks   = 3;
  parameter int unsigned UartTxAcceptClocks  = 3;

  localparam int unsigned BitClocks = 16 * (int'(BaudValue) + 1) + 2 * int'(BaudFraction);

  localparam int unsigned NumCoefficientWords = 64;
  localparam int unsigned NumSampleWords      = 1024;
  localparam int unsigned NumResultWords      = 1024 + 256 + 256;

  // --------------------------------------------------------------------------
  // Clocks and reset: 200 MHz fabric clock, 25 MHz slow clock.
  // --------------------------------------------------------------------------
  logic clk;
  logic slow_clk;
  logic reset_n;

  initial begin
    clk      = 1'b0;
    slow_clk = 1'b0;
    reset_n  = 1'b0;
  end

  always #2.5 clk      = ~clk;
  always #20  slow_clk = ~slow_clk;

  // --------------------------------------------------------------------------
  // Design under test and its UART.
  // --------------------------------------------------------------------------
  logic       serial_to_board;           // host TX -> board RX
  logic       serial_from_board;         // board TX -> host RX
  logic [7:0] uart_to_fabric_data;
  logic [7:0] fabric_to_uart_data;
  logic       uart_rx_ready;
  logic       uart_tx_ready;
  logic       uart_read_strobe_n;
  logic       uart_write_strobe_n;
  logic       unused_overflow;
  logic       unused_parity_error;
  logic       unused_framing_error;

  initial serial_to_board = 1'b1;

`ifdef DEMO_TOP
  // The complete design on its two serial pins, with ClockHz at 16 clocks per bit.
  dsp_demo_top #(.ClockHz(16 * 115200), .BaudRate(115200)) u_dut (
    .clk_i    (clk),
    .rst_ni   (reset_n),
    .uart_rx_i(serial_to_board),
    .uart_tx_o(serial_from_board)
  );
`else
  COREUART_C0 #(
    .HoldingRegister(UartHoldingRegister),
    .RxClearClocks  (UartRxClearClocks),
    .TxAcceptClocks (UartTxAcceptClocks)
  ) u_uart (
    .CLK              (clk),
    .RESET_N          (reset_n),
    .BIT8             (1'b1),
    .CSN              (1'b0),
    .ODD_N_EVEN       (1'b0),
    .PARITY_EN        (1'b0),
    .BAUD_VAL         (BaudValue),
    .BAUD_VAL_FRACTION(BaudFraction),
    .DATA_IN          (fabric_to_uart_data),
    .DATA_OUT         (uart_to_fabric_data),
    .OEN              (uart_read_strobe_n),
    .WEN              (uart_write_strobe_n),
    .RX               (serial_to_board),
    .TX               (serial_from_board),
    .RXRDY            (uart_rx_ready),
    .TXRDY            (uart_tx_ready),
    .OVERFLOW         (unused_overflow),
    .PARITY_ERR       (unused_parity_error),
    .FRAMING_ERR      (unused_framing_error)
  );

  `DSP_FLOW_TOP_MODULE u_dut (
    .clk_i               (clk),
    .slow_clk_i          (slow_clk),
    .rst_ni              (reset_n),
    .uart_rx_data_i      (uart_to_fabric_data),
    .uart_rx_ready_i     (uart_rx_ready),
    .uart_read_strobe_no (uart_read_strobe_n),
    .uart_tx_ready_i     (uart_tx_ready),
    .uart_tx_data_o      (fabric_to_uart_data),
    .uart_write_strobe_no(uart_write_strobe_n)
  );
`endif

  // --------------------------------------------------------------------------
  // Host-side serial tasks.
  // --------------------------------------------------------------------------
  task automatic wait_clocks(input int unsigned count);
    repeat (count) @(posedge clk);
  endtask

  // Sends one byte, least significant bit first, between a start and a stop bit.
  task automatic send_byte(input logic [7:0] value);
    serial_to_board = 1'b0;
    wait_clocks(BitClocks);
    for (int bit_number = 0; bit_number < 8; bit_number++) begin
      serial_to_board = value[bit_number];
      wait_clocks(BitClocks);
    end
    serial_to_board = 1'b1;
    wait_clocks(BitClocks);
  endtask

  // Sends a 16-bit word, high byte first.
  task automatic send_word(input logic [15:0] value);
    send_byte(value[15:8]);
    send_byte(value[7:0]);
  endtask

  // Receives one byte, and fails the test if no start bit appears in time.
  task automatic receive_byte(output logic [7:0] value, input int unsigned timeout_clocks);
    int unsigned waited;
    waited = 0;
    while (serial_from_board) begin
      @(posedge clk);
      waited++;
      if (waited > timeout_clocks) begin
        $fatal(1, "FAIL: no byte from the board within %0d clocks", timeout_clocks);
      end
    end
    wait_clocks(BitClocks / 2);          // middle of the start bit
    for (int bit_number = 0; bit_number < 8; bit_number++) begin
      wait_clocks(BitClocks);
      value[bit_number] = serial_from_board;
    end
    wait_clocks(BitClocks);              // stop bit
  endtask

  task automatic receive_word(output logic [15:0] value, input int unsigned timeout_clocks);
    logic [7:0] high_byte;
    logic [7:0] low_byte;
    receive_byte(high_byte, timeout_clocks);
    receive_byte(low_byte, timeout_clocks);
    value = {high_byte, low_byte};
  endtask

  task automatic expect_byte(input logic [7:0] expected, input string what);
    logic [7:0] actual;
    receive_byte(actual, 200 * BitClocks);
    if (actual !== expected) begin
      $fatal(1, "FAIL: %s: expected 0x%02x, got 0x%02x", what, expected, actual);
    end
  endtask

  // Fails the test if the board sends anything within the given clocks.
  task automatic expect_silence(input int unsigned clocks, input string what);
    repeat (clocks) begin
      @(posedge clk);
      if (!serial_from_board) begin
        $fatal(1, "FAIL: %s: the board answered but should have stayed silent", what);
      end
    end
  endtask

  // --------------------------------------------------------------------------
  // Test script.
  // --------------------------------------------------------------------------
  string       stimulus_name;
  string       golden_name;
  string       results_name;
  int          stimulus_file;
  int          golden_file;
  int          results_file;
  int          run_count;
  int          value;
  int unsigned mismatches;

  logic [15:0] coefficients [NumCoefficientWords];
  logic [15:0] samples      [NumSampleWords];

  initial begin : test_script
    logic [15:0] result_word;
    int          expected;

    if (!$value$plusargs("stimulus=%s", stimulus_name)) begin
      $fatal(1, "FAIL: +stimulus=<file> is required");
    end
    if (!$value$plusargs("runs=%d", run_count)) begin
      run_count = 1;
    end
    stimulus_file = $fopen(stimulus_name, "r");
    if (stimulus_file == 0) begin
      $fatal(1, "FAIL: cannot open stimulus file %s", stimulus_name);
    end
    golden_file = 0;
    if ($value$plusargs("golden=%s", golden_name)) begin
      golden_file = $fopen(golden_name, "r");
      if (golden_file == 0) begin
        $fatal(1, "FAIL: cannot open golden file %s", golden_name);
      end
    end
    results_file = 0;
    if ($value$plusargs("results=%s", results_name)) begin
      results_file = $fopen(results_name, "w");
    end
    mismatches = 0;

    // Reset.
    wait_clocks(10);
    reset_n = 1'b1;
    wait_clocks(10);

    // A byte that is not the connect request is ignored.
    send_byte("x");
    expect_silence(20 * BitClocks, "stray byte before connect");

    send_byte("9");
    expect_byte("F", "connect acknowledge");

    for (int run = 0; run < run_count; run++) begin
      for (int i = 0; i < NumCoefficientWords; i++) begin
        void'($fscanf(stimulus_file, "%d", value));
        coefficients[i] = 16'(value);
      end
      for (int i = 0; i < NumSampleWords; i++) begin
        void'($fscanf(stimulus_file, "%d", value));
        samples[i] = 16'(value);
      end

      // Connect works once per reset: a second '9' gets no answer.
      send_byte("9");
      expect_silence(20 * BitClocks, "second connect request");

      send_byte("h");
      expect_byte("a", "run acknowledge");
      for (int i = 0; i < NumCoefficientWords; i++) begin
        send_word(coefficients[i]);
      end
      expect_byte("r", "coefficients acknowledge");
      for (int i = 0; i < NumSampleWords; i++) begin
        send_word(samples[i]);
      end
      expect_byte("i", "samples acknowledge");

      for (int i = 0; i < NumResultWords; i++) begin
        receive_word(result_word, 20000 * BitClocks);
        if (results_file != 0) begin
          $fdisplay(results_file, "%0d", int'($signed(result_word)));
        end
        if (golden_file != 0) begin
          void'($fscanf(golden_file, "%d", expected));
          if (expected >= -32768 && expected <= 32767
              && int'($signed(result_word)) != expected) begin
            if (mismatches < 10) begin
              $display("MISMATCH run %0d word %0d: expected %0d, got %0d",
                       run, i, expected, int'($signed(result_word)));
            end
            mismatches++;
          end
        end
      end
      $display("run %0d: all %0d result words received", run, NumResultWords);
    end

    if (results_file != 0) $fclose(results_file);
    if (mismatches != 0) begin
      $fatal(1, "FAIL: %0d result words differ from the expected results", mismatches);
    end
    $display("PASS");
    $finish;
  end

  // Overall time limit.
  initial begin
    #(5.0e9);
    $fatal(1, "FAIL: simulation time limit reached");
  end

endmodule

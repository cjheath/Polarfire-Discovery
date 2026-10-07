// fft_tb.sv  (test)
//
// This testbench checks core_fft against vectors from the Python model (CoreIP/model/corefft.py).
// For each vector it
//   - feeds 256 samples, with random gaps on alternate vectors,
//   - then feeds junk samples with valid high, which the core must ignore,
//   - waits for output_ready_o and reads the bins from the first clock it is
//     high,
//   - checks all 256 bins, and that the stream wraps back to bin 0,
//   - checks the clocks between the last accepted sample and output_ready_o
//     are enough for the AN5165 sequencer (MinimumLatency).
//
// The plusargs are +vectors=<file> and +count=<n>. The file holds, for each
// vector, 256 real inputs, 256 imaginary inputs, 256 expected real bins and
// 256 expected imaginary bins, one decimal number per line.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
// verilator lint_off UNUSEDSIGNAL
module fft_tb;

  // The sequencer finishes streaming at stream address 1023, which is 640
  // clocks after the FFT's last input (address 383), and enters its wait on
  // the next clock (AN5165/HDL/FILTER_CONTROL_FSM.sv); output must not start before
  // that.
  localparam int unsigned MinimumLatency = 641;

  logic               clk;
  logic               rst_n;
  logic signed [15:0] sample_re;
  logic signed [15:0] sample_im;
  logic               sample_valid;
  logic               accepting;
  logic signed [15:0] bin_re;
  logic signed [15:0] bin_im;
  logic               output_ready;

  initial begin
    clk          = 1'b0;
    rst_n        = 1'b0;
    sample_re    = '0;
    sample_im    = '0;
    sample_valid = 1'b0;
  end
  always #2.5 clk = ~clk;

  core_fft dut (
    .clk_i              (clk),
    .rst_ni             (rst_n),
    .sample_re_i        (sample_re),
    .sample_im_i        (sample_im),
    .sample_valid_i     (sample_valid),
    .accepting_samples_o(accepting),
    .bin_re_o           (bin_re),
    .bin_im_o           (bin_im),
    .output_ready_o     (output_ready)
  );

  int          in_re  [256];
  int          in_im  [256];
  int          exp_re [256];
  int          exp_im [256];
  int unsigned cycle_count;
  int unsigned min_latency_seen;
  int unsigned max_latency_seen;
  int unsigned ready_clocks_min;

  always @(posedge clk) cycle_count <= cycle_count + 1;

  task automatic drive(input bit valid, input int re, input int im);
    @(posedge clk);
    #0.5;
    sample_valid = valid;
    sample_re    = 16'(re);
    sample_im    = 16'(im);
  endtask

  task automatic run_vector(input int index, input bit gappy);
    int          sent;
    int unsigned accepted_at;
    int unsigned ready_at;
    int unsigned ready_clocks;
    int          words_re [300];
    int          words_im [300];

    if (!accepting) $fatal(1, "FAIL: vector %0d: core not accepting samples", index);

    sent = 0;
    while (sent < 256) begin
      if (!gappy || $urandom_range(0, 1) == 1) begin
        drive(1'b1, in_re[sent], in_im[sent]);
        sent++;
      end else begin
        drive(1'b0, 32'h1234, 32'h4321);
      end
    end
    // The last sample is accepted on the next edge.
    drive(1'b1, $urandom_range(0, 65535) - 32768, $urandom_range(0, 65535) - 32768);
    accepted_at = cycle_count;
    // The core ignores junk samples with valid high.
    repeat (300) drive(1'b1, $urandom_range(0, 65535) - 32768, $urandom_range(0, 65535) - 32768);
    drive(1'b0, 0, 0);

    // Wait for output.
    ready_at = 0;
    for (int w = 0; w < 5000 && ready_at == 0; w++) begin
      @(posedge clk);
      if (output_ready) ready_at = cycle_count;
    end
    if (ready_at == 0) $fatal(1, "FAIL: vector %0d: output_ready_o never rose", index);

    // The clock just ended is the first with output_ready_o high.
    ready_clocks = 0;
    while (output_ready && ready_clocks < 300) begin
      words_re[ready_clocks] = int'(bin_re);
      words_im[ready_clocks] = int'(bin_im);
      ready_clocks++;
      @(posedge clk);
    end
    if (ready_clocks < 257) begin
      $fatal(1, "FAIL: vector %0d: output_ready_o high for only %0d clocks", index, ready_clocks);
    end
    for (int k = 0; k < 256; k++) begin
      if (words_re[k] != exp_re[k] || words_im[k] != exp_im[k]) begin
        $fatal(1, "FAIL: vector %0d bin %0d: got (%0d, %0d), expected (%0d, %0d)",
               index, k, words_re[k], words_im[k], exp_re[k], exp_im[k]);
      end
    end
    if (words_re[256] != exp_re[0] || words_im[256] != exp_im[0]) begin
      $fatal(1, "FAIL: vector %0d: the stream does not wrap back to bin 0", index);
    end

    if (ready_at - accepted_at < MinimumLatency) begin
      $fatal(1, "FAIL: vector %0d: output after %0d clocks, needs at least %0d",
             index, ready_at - accepted_at, MinimumLatency);
    end
    if (ready_at - accepted_at < min_latency_seen) min_latency_seen = ready_at - accepted_at;
    if (ready_at - accepted_at > max_latency_seen) max_latency_seen = ready_at - accepted_at;

    // Wait until the core takes samples again.
    for (int w = 0; w < 2000 && !accepting; w++) @(posedge clk);
  endtask

  string vectors_name;
  int    vectors_file;
  int    count;

  function automatic int read_number();
    int number;
    void'($fscanf(vectors_file, "%d", number));
    return number;
  endfunction

  initial begin : test_script
    if (!$value$plusargs("vectors=%s", vectors_name)) begin
      $fatal(1, "FAIL: +vectors=<file> is required");
    end
    if (!$value$plusargs("count=%d", count)) $fatal(1, "FAIL: +count=<n> is required");
    vectors_file = $fopen(vectors_name, "r");
    if (vectors_file == 0) $fatal(1, "FAIL: cannot open %s", vectors_name);

    cycle_count      = 0;
    min_latency_seen = 32'hFFFFFFFF;
    max_latency_seen = 0;

    repeat (5) @(posedge clk);
    rst_n = 1'b1;
    repeat (5) @(posedge clk);

    for (int v = 0; v < count; v++) begin
      for (int i = 0; i < 256; i++) in_re[i]  = read_number();
      for (int i = 0; i < 256; i++) in_im[i]  = read_number();
      for (int i = 0; i < 256; i++) exp_re[i] = read_number();
      for (int i = 0; i < 256; i++) exp_im[i] = read_number();
      run_vector(v, v % 2 == 1);
    end

    $display("%0d vectors match; clocks from last input to output: %0d to %0d",
             count, min_latency_seen, max_latency_seen);
    $display("PASS");
    $finish;
  end

  initial begin
    #(2.0e9);
    $fatal(1, "FAIL: time limit");
  end

endmodule

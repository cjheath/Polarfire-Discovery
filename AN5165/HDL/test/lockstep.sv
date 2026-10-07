// lockstep.sv  (test support)
//
// This testbench drives the rewritten FILTER_CONTROL_FSM and Debounce and the
// original Microchip modules (which run_simulation.py renames ORIGINAL_*) with
// the same random stimulus, and compares every output on every clock. The
// rewrite must be identical at the ports, because the FIR and FFT cores react
// to the exact clock on which each strobe arrives.
//
// Plusargs: +seed=<n> +cycles=<n>

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
// verilator lint_off UNUSEDSIGNAL
module lockstep;

  logic clk;
  logic rst_n;
  initial begin
    clk   = 1'b0;
    rst_n = 1'b0;
  end
  always #2.5 clk = ~clk;

  // --------------------------------------------------------------------------
  // Sequencer.
  // --------------------------------------------------------------------------
  logic start, fft_ready;

  logic        o_complete, n_complete;
  logic        o_coef_rd_en, n_coef_rd_en;
  logic [6:0]  o_coef_addr, n_coef_addr;
  logic        o_coef_valid, n_coef_valid;
  logic        o_apply, n_apply;
  logic        o_data_valid, n_data_valid;
  logic        o_stream_en, n_stream_en;
  logic [9:0]  o_stream_addr, n_stream_addr;
  logic        o_fft_valid, n_fft_valid;
  logic        o_fft_wr_en, n_fft_wr_en;
  logic [7:0]  o_fft_wr_addr, n_fft_wr_addr;

  ORIGINAL_FILTERCONTROL_FSM original_sequencer (
    .CLK(clk), .RESET_N(rst_n), .FILTER_COMPLETE(o_complete), .FFT_START(fft_ready),
    .FIR_WR_ENABLE(o_stream_en), .FIR_WR_ADDR(o_stream_addr), .FFT_WADDR(o_fft_wr_addr),
    .SEL(start), .COEF_RADDR(o_coef_addr), .COEF_RD_ENABLE(o_coef_rd_en),
    .COEF_I_VALID(o_coef_valid), .DATA_I_VALID(o_data_valid), .FFT_I_VALID(o_fft_valid),
    .COEF_ON(o_apply), .FFT_WR_ENABLE(o_fft_wr_en));

  FILTER_CONTROL_FSM new_sequencer (
    .clk_i(clk), .rst_ni(rst_n), .start_i(start), .complete_o(n_complete),
    .coefficient_read_enable_o(n_coef_rd_en), .coefficient_read_address_o(n_coef_addr),
    .fir_coefficient_valid_o(n_coef_valid), .fir_apply_coefficients_o(n_apply),
    .fir_sample_valid_o(n_data_valid), .stream_enable_o(n_stream_en),
    .stream_address_o(n_stream_addr), .fft_input_valid_o(n_fft_valid),
    .fft_output_ready_i(fft_ready), .fft_write_enable_o(n_fft_wr_en),
    .fft_write_address_o(n_fft_wr_addr));

  // --------------------------------------------------------------------------
  // Debouncer, with a short and the default stable time.
  // --------------------------------------------------------------------------
  logic switch;
  logic o_short_pulse, n_short_pulse;
  logic o_long_pulse, n_long_pulse;

  ORIGINAL_Debounce #(.N(6)) original_short (
    .clk_i(clk), .resetn_i(rst_n), .switch_i(switch), .interrupt_o(o_short_pulse));
  Debounce #(.StableCycles(16)) new_short (
    .clk_i(clk), .rst_ni(rst_n), .switch_i(switch), .press_pulse_o(n_short_pulse));
  ORIGINAL_Debounce original_long (
    .clk_i(clk), .resetn_i(rst_n), .switch_i(switch), .interrupt_o(o_long_pulse));
  Debounce new_long (
    .clk_i(clk), .rst_ni(rst_n), .switch_i(switch), .press_pulse_o(n_long_pulse));

  // --------------------------------------------------------------------------
  // Comparison.
  // --------------------------------------------------------------------------
  longint unsigned compared;
  longint unsigned errors;
  longint unsigned completions;
  longint unsigned pulses;

  task automatic check(input logic equal, input string what);
    if (!equal) begin
      errors++;
      if (errors <= 10) $display("DIFFERENCE at %0t: %s", $time, what);
    end
  endtask

  always @(negedge clk) begin
    compared++;
    check((o_complete === n_complete), "complete");
    check((o_coef_rd_en === n_coef_rd_en), "coefficient read enable");
    check((o_coef_addr === n_coef_addr), "coefficient read address");
    check((o_coef_valid === n_coef_valid), "coefficient valid");
    check((o_apply === n_apply), "apply coefficients");
    check((o_data_valid === n_data_valid), "sample valid");
    check((o_stream_en === n_stream_en), "stream enable");
    check((o_stream_addr === n_stream_addr), "stream address");
    check((o_fft_valid === n_fft_valid), "FFT input valid");
    check((o_fft_wr_en === n_fft_wr_en), "FFT write enable");
    check((o_fft_wr_addr === n_fft_wr_addr), "FFT write address");
    check((o_short_pulse === n_short_pulse), "short debounce pulse");
    check((o_long_pulse === n_long_pulse), "default debounce pulse");
    if (n_complete) completions++;
    if (n_short_pulse || n_long_pulse) pulses++;
  end

  // --------------------------------------------------------------------------
  // Random stimulus.
  // --------------------------------------------------------------------------
  int unsigned seed;
  int unsigned total_cycles;

  initial begin : stimulus
    int unsigned until_start;     // clocks until the next start request
    int unsigned start_length;
    int unsigned ready_left;
    bit          ready_level;
    int unsigned switch_left;
    bit          switch_level;
    int unsigned bounce;

    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if (!$value$plusargs("cycles=%d", total_cycles)) total_cycles = 2000000;
    void'($urandom(seed));

    compared = 0; errors = 0; completions = 0; pulses = 0;
    start = 0; fft_ready = 0; switch = 1;
    until_start = 5; start_length = 0; ready_left = 1; ready_level = 0;
    switch_left = 1; switch_level = 1;

    repeat (6) @(posedge clk);
    rst_n = 1'b1;

    for (int unsigned cycle = 0; cycle < total_cycles; cycle++) begin
      @(posedge clk);
      #0.5;

      // Start request, with random gaps that are mostly long enough for a run to finish.
      if (start_length != 0) begin
        start_length--;
        if (start_length == 0) start = 1'b0;
      end else if (until_start != 0) begin
        until_start--;
      end else begin
        start        = 1'b1;
        start_length = 1 + $urandom_range(0, 12);
        if ($urandom_range(0, 9) == 0) begin
          until_start = $urandom_range(0, 200);       // restart soon, even mid-run
        end else begin
          until_start = $urandom_range(1500, 4000);   // let the run finish
        end
      end

      // FFT output ready: long highs, short highs, and drop-outs.
      if (ready_left == 0) begin
        ready_level = ~ready_level;
        if (!ready_level) begin
          ready_left = $urandom_range(1, 1800);
        end else if ($urandom_range(0, 3) == 0) begin
          ready_left = $urandom_range(1, 40);         // short: the capture stalls
        end else begin
          ready_left = $urandom_range(260, 700);      // long: the capture completes
        end
      end
      ready_left--;
      fft_ready = ready_level;

      // Switch: settled stretches, bounces, and glitches.
      if (switch_left == 0) begin
        switch_level = ~switch_level;
        bounce       = $urandom_range(0, 4);
        switch_left  = (bounce == 0) ? $urandom_range(1, 6) : $urandom_range(5, 9000);
      end
      switch_left--;
      switch = switch_level;

      // An occasional asynchronous reset in the middle of whatever is running.
      if ($urandom_range(0, 400000) == 0) begin
        rst_n = 1'b0;
        #1.7;
        rst_n = 1'b1;
      end
    end

    $display("compared %0d clocks, %0d runs completed, %0d debounce pulses, %0d differences",
             compared, completions, pulses, errors);
    if (errors != 0) $fatal(1, "FAIL: the rewrite differs from the original");
    if (completions < 10 || pulses < 10) $fatal(1, "FAIL: the stimulus did not exercise enough");
    $display("PASS");
    $finish;
  end

endmodule

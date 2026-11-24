// fir_lockstep.sv  (test)
//
// Drives core_fir and the behavioural CoreFIR model (CoreIP/model/COREFIR_PF_C0.sv,
// renamed MODEL_COREFIR_PF_C0 by run_core_tests.py) with the same random
// coefficients and samples, and compares their outputs on every clock.
//
// The core's pipeline is 8 stages deep, so for PipelineSettle valid samples
// after a coefficient set takes effect the two may differ (AN5165.hdl/DemoHardware.md section
// 6: the AN5165 design never reads those). The comparison skips that window.
// Random stalls in the sample stream check that the pipeline holds its state.
//
// The plusargs are +seed=<n> and +cycles=<n>.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
// verilator lint_off UNUSEDSIGNAL
module fir_lockstep;

  localparam int unsigned PipelineSettle = 10;

  logic               clk;
  logic               rst_n;
  logic               coefficient_valid;
  logic               apply;
  logic               sample_valid;
  logic signed [15:0] coefficient;
  logic signed [15:0] sample;
  logic signed [47:0] core_result;
  logic signed [47:0] model_result;

  initial begin
    clk               = 1'b0;
    rst_n             = 1'b0;
    coefficient_valid = 1'b0;
    apply             = 1'b0;
    sample_valid      = 1'b0;
    coefficient       = '0;
    sample            = '0;
  end
  always #2.5 clk = ~clk;

  core_fir u_core (
    .clk_i               (clk),
    .rst_ni              (rst_n),
    .coefficient_valid_i (coefficient_valid),
    .coefficient_i       (coefficient),
    .apply_coefficients_i(apply),
    .sample_valid_i      (sample_valid),
    .sample_i            (sample),
    .result_o            (core_result)
  );

  logic unused_model_valid;

  MODEL_COREFIR_PF_C0 u_model (
    .CLK        (clk),
    .NGRST      (rst_n),
    .RSTN       (1'b1),
    .COEF_ON    (apply),
    .COEFI      (coefficient),
    .COEFI_VALID(coefficient_valid),
    .DATAI      (sample),
    .DATAI_VALID(sample_valid),
    .FIRO       (model_result),
    .FIRO_VALID (unused_model_valid)
  );

  // Comparison. "Ticks" are clocks with sample_valid high since the last apply.
  int unsigned ticks_since_apply;
  longint unsigned compared;
  longint unsigned nonzero;
  longint unsigned errors;

  always @(posedge clk) begin
    if (!rst_n) begin
      ticks_since_apply <= PipelineSettle;
    end else begin
      if (apply) begin
        ticks_since_apply <= 0;
      end else if (sample_valid && ticks_since_apply < PipelineSettle) begin
        ticks_since_apply <= ticks_since_apply + 1;
      end
    end
  end

  always @(negedge clk) begin
    if (rst_n && ticks_since_apply >= PipelineSettle) begin
      compared++;
      if (core_result != 0) nonzero++;
      if (core_result !== model_result) begin
        errors++;
        if (errors <= 10) begin
          $display("DIFFERENCE at %0t: core %0d, model %0d", $time, core_result, model_result);
        end
      end
    end
  end

  // Random stimulus.
  function automatic logic signed [15:0] random_word(input int style);
    unique case (style)
      0: return 16'($urandom());
      1: return 16'($urandom_range(0, 200)) - 16'sd100;
      2: return ($urandom_range(0, 1) == 1) ? 16'sd32767 : -16'sd32768;
      default: return 16'($urandom_range(0, 8191)) - 16'sd4096;
    endcase
  endfunction

  int unsigned seed;
  int unsigned total_cycles;

  initial begin : stimulus
    int unsigned coefficients_left;
    int unsigned apply_in;
    int unsigned burst_left;
    int unsigned idle_left;
    int          word_style;
    int          coefficient_style;

    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if (!$value$plusargs("cycles=%d", total_cycles)) total_cycles = 1000000;
    void'($urandom(seed));

    compared = 0; nonzero = 0; errors = 0;
    coefficients_left = 0; apply_in = 0; burst_left = 0; idle_left = 20;
    word_style = 0; coefficient_style = 0;

    repeat (6) @(posedge clk);
    rst_n = 1'b1;

    for (int unsigned cycle = 0; cycle < total_cycles; cycle++) begin
      @(posedge clk);
      #0.5;

      // Coefficient loads: 64 words with random gaps, then a pulse on apply.
      apply             = 1'b0;
      coefficient_valid = 1'b0;
      if (coefficients_left != 0) begin
        if ($urandom_range(0, 7) != 0) begin
          coefficient_valid = 1'b1;
          coefficient       = random_word(coefficient_style);
          coefficients_left--;
          if (coefficients_left == 0) apply_in = $urandom_range(0, 4) + 1;
        end
      end else if (apply_in != 0) begin
        apply_in--;
        if (apply_in == 0) apply = 1'b1;
      end else if ($urandom_range(0, 3000) == 0) begin
        coefficients_left = 64;
        coefficient_style = $urandom_range(0, 3);
      end

      // Sample bursts, sometimes with random stalls inside.
      sample_valid = 1'b0;
      if (burst_left != 0) begin
        burst_left--;
        if (word_style == 4 && $urandom_range(0, 2) == 0) begin
          // stall: valid stays low this clock
        end else begin
          sample_valid = 1'b1;
          sample       = random_word(word_style % 4);
        end
      end else if (idle_left != 0) begin
        idle_left--;
      end else begin
        burst_left = $urandom_range(1, 1500);
        idle_left  = $urandom_range(0, 600);
        word_style = $urandom_range(0, 4);
      end

      // An occasional reset.
      if ($urandom_range(0, 300000) == 0) begin
        rst_n = 1'b0;
        #1.7;
        rst_n = 1'b1;
      end
    end

    $display("compared %0d clocks (%0d with a nonzero result), %0d differences",
             compared, nonzero, errors);
    if (errors != 0) $fatal(1, "FAIL: core_fir differs from the model");
    if (compared < 100000 || nonzero < 20000) $fatal(1, "FAIL: too little was exercised");
    $display("PASS");
    $finish;
  end

endmodule

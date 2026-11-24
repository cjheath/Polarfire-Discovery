// FILTER_CONTROL_FSM.sv
//
// This module sequences one filter-and-FFT run, following the signal-by-signal
// description in AN5165.hdl/DemoHardware.md section 5 ("The sequencer").
//
// UART_IF raises start_i once it holds a coefficient set and 1024 samples.
// The sequencer then steps through four states:
//   StReadCoefficients  streams the 64 coefficients from their buffer into
//                       the FIR, last coefficient first.
//   StApplyCoefficients tells the FIR the coefficient load is complete.
//   StStreamSamples     feeds the 1024 samples to the FIR, one per clock, and
//                       stores each FIR output word in the output buffer. It
//                       raises fft_input_valid_o so the FFT sees the FIR
//                       output words from address FftFirstInputAddress on.
//   StCaptureSpectrum   waits for the FFT to produce output, then stores 256
//                       FFT output words and reports completion.
//
// Every output is a register. The timing at the ports to the FIR, the FFT
// and the RAM buffers is what the board expects, so you must re-check
// AN5165.hdl/DemoHardware.md before adding or removing a clock of delay.

module FILTER_CONTROL_FSM (
  input  logic       clk_i,
  input  logic       rst_ni,

  // Handshake with UART_IF.
  input  logic       start_i,              // run requested (level)
  output logic       complete_o,           // high for one clock when the run ends

  // Coefficient buffer read port (one clock of read latency).
  output logic       coefficient_read_enable_o,
  output logic [6:0] coefficient_read_address_o,

  // Coefficient and sample strobes for the FIR.
  output logic       fir_coefficient_valid_o,   // a coefficient is on the FIR input
  output logic       fir_apply_coefficients_o,  // one-clock pulse: load is complete
  output logic       fir_sample_valid_o,        // a sample is on the FIR input

  // Sample buffer read port and FIR output buffer write port. Both use the
  // same enable and address: sample n is read while output word n is written.
  output logic       stream_enable_o,
  output logic [9:0] stream_address_o,

  // FFT control and FFT output buffer write port.
  output logic       fft_input_valid_o,    // FIR output words go to the FFT
  input  logic       fft_output_ready_i,   // the FFT is producing output
  output logic       fft_write_enable_o,
  output logic [7:0] fft_write_address_o
);

  // --------------------------------------------------------------------------
  // Run geometry. AN5165.hdl/DemoHardware.md sections 3, 4 and 7.
  // --------------------------------------------------------------------------
  localparam int unsigned NumCoefficients = 64;
  localparam int unsigned NumSamples      = 1024;
  localparam int unsigned NumFftOutputs   = 256;

  localparam logic [6:0] FirstCoefficientAddress = 7'(NumCoefficients - 1);
  localparam logic [9:0] LastSampleAddress       = 10'(NumSamples - 1);
  localparam logic [7:0] LastFftOutputAddress    = 8'(NumFftOutputs - 1);

  // The FFT's first input word is the FIR output word at this stream address,
  // and fft_input_valid_o rises one clock after the address before it.
  localparam int unsigned FftFirstInputAddress = 128;
  localparam logic [9:0]  LastAddressBeforeFft = 10'(FftFirstInputAddress - 1);

  // --------------------------------------------------------------------------
  // State machine.
  // --------------------------------------------------------------------------
  typedef enum logic [2:0] {
    StIdle,
    StReadCoefficients,
    StApplyCoefficients,
    StStreamSamples,
    StCaptureSpectrum
  } state_e;

  state_e state_q, state_d;

  logic [6:0] coefficient_address_q, coefficient_address_d;
  logic       coefficient_read_enable_q, coefficient_read_enable_d;
  logic       coefficient_valid_q, coefficient_valid_d;
  logic       apply_coefficients_q, apply_coefficients_d;
  logic       stream_enable_q, stream_enable_d;
  logic [9:0] stream_address_q, stream_address_d;
  logic       sample_valid_q, sample_valid_d;
  logic       fft_input_valid_q, fft_input_valid_d;
  logic       fft_write_enable_q, fft_write_enable_d;
  logic [7:0] fft_write_address_q, fft_write_address_d;
  logic       complete_q, complete_d;

  always_comb begin
    state_d                   = state_q;
    coefficient_address_d     = coefficient_address_q;
    coefficient_read_enable_d = coefficient_read_enable_q;
    apply_coefficients_d      = apply_coefficients_q;
    stream_enable_d           = stream_enable_q;
    stream_address_d          = stream_address_q;
    fft_input_valid_d         = fft_input_valid_q;
    fft_write_enable_d        = fft_write_enable_q;
    fft_write_address_d       = fft_write_address_q;
    complete_d                = complete_q;

    // A buffer read returns data one clock after the enable, so each "valid"
    // strobe is its enable delayed by one clock.
    coefficient_valid_d = coefficient_read_enable_q;
    sample_valid_d      = stream_enable_q;

    unique case (state_q)
      // Wait for UART_IF. complete_o falls on the first idle clock.
      StIdle: begin
        if (start_i) begin
          coefficient_read_enable_d = 1'b1;
          coefficient_address_d     = FirstCoefficientAddress;
          apply_coefficients_d      = 1'b0;
          stream_enable_d           = 1'b0;
          stream_address_d          = '0;
          fft_write_enable_d        = 1'b0;
          fft_write_address_d       = '0;
          state_d                   = StReadCoefficients;
        end else begin
          stream_enable_d = 1'b0;
          complete_d      = 1'b0;
        end
      end

      // Read coefficient addresses 63 down to 0, one per clock. Address 63
      // holds the centre tap (AN5165.hdl/DemoHardware.md section 6).
      StReadCoefficients: begin
        coefficient_address_d = coefficient_address_q - 1'b1;
        if (coefficient_address_q == '0) begin
          coefficient_read_enable_d = 1'b0;
          state_d                   = StApplyCoefficients;
        end
      end

      // One clock with the read disabled and the FIR told to apply the set.
      StApplyCoefficients: begin
        coefficient_read_enable_d = 1'b0;
        apply_coefficients_d      = 1'b1;
        state_d                   = StStreamSamples;
      end

      // Stream addresses 0 to 1023. The first clock raises the enable and nothing else.
      StStreamSamples: begin
        apply_coefficients_d = 1'b0;

        if (!stream_enable_q) begin
          stream_enable_d  = 1'b1;
          stream_address_d = '0;
        end else begin
          stream_address_d = stream_address_q + 1'b1;
        end

        if (stream_address_q == LastAddressBeforeFft) begin
          fft_input_valid_d = 1'b1;
        end

        if (stream_address_q == LastSampleAddress) begin
          stream_enable_d = 1'b0;
          state_d         = StCaptureSpectrum;
        end
      end

      // Wait for the FFT, then store 256 output words starting at address 0.
      // The write enable rises one clock after the FFT reports output, so
      // the first FFT output word is not stored (AN5165.hdl/DemoHardware.md section 7.4).
      StCaptureSpectrum: begin
        fft_input_valid_d = 1'b0;

        if (fft_output_ready_i) begin
          if (!fft_write_enable_q) begin
            fft_write_enable_d  = 1'b1;
            fft_write_address_d = '0;
          end else begin
            fft_write_address_d = fft_write_address_q + 1'b1;
          end
        end

        if (fft_write_address_q == LastFftOutputAddress) begin
          fft_write_enable_d = 1'b0;
          complete_d         = 1'b1;
          state_d            = StIdle;
        end
      end

      default: state_d = StIdle;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q                   <= StIdle;
      coefficient_address_q     <= FirstCoefficientAddress;
      coefficient_read_enable_q <= 1'b0;
      coefficient_valid_q       <= 1'b0;
      apply_coefficients_q      <= 1'b0;
      stream_enable_q           <= 1'b0;
      stream_address_q          <= '0;
      sample_valid_q            <= 1'b0;
      fft_input_valid_q         <= 1'b0;
      fft_write_enable_q        <= 1'b0;
      fft_write_address_q       <= '0;
      complete_q                <= 1'b0;
    end else begin
      state_q                   <= state_d;
      coefficient_address_q     <= coefficient_address_d;
      coefficient_read_enable_q <= coefficient_read_enable_d;
      coefficient_valid_q       <= coefficient_valid_d;
      apply_coefficients_q      <= apply_coefficients_d;
      stream_enable_q           <= stream_enable_d;
      stream_address_q          <= stream_address_d;
      sample_valid_q            <= sample_valid_d;
      fft_input_valid_q         <= fft_input_valid_d;
      fft_write_enable_q        <= fft_write_enable_d;
      fft_write_address_q       <= fft_write_address_d;
      complete_q                <= complete_d;
    end
  end

  assign complete_o                = complete_q;
  assign coefficient_read_enable_o = coefficient_read_enable_q;
  assign coefficient_read_address_o = coefficient_address_q;
  assign fir_coefficient_valid_o   = coefficient_valid_q;
  assign fir_apply_coefficients_o  = apply_coefficients_q;
  assign fir_sample_valid_o        = sample_valid_q;
  assign stream_enable_o           = stream_enable_q;
  assign stream_address_o          = stream_address_q;
  assign fft_input_valid_o         = fft_input_valid_q;
  assign fft_write_enable_o        = fft_write_enable_q;
  assign fft_write_address_o       = fft_write_address_q;

endmodule

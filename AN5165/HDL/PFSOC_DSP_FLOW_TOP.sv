// PFSOC_DSP_FLOW_TOP.sv
//
// Structural top of the DSP design: connects the protocol engine, the
// sequencer, the five RAM buffers, the FIR and the FFT. In the original
// design this is a Libero SmartDesign (PFSOC_DSP_FLOW_TOP.tcl); this file
// reproduces its connections. AN5165/DemoHardware.md section 1 has the block diagram and
// section 4 lists the buffers.
//
// The FIR, the FFT and the buffers are vendor cores. In simulation the models
// under model/ stand in for them, using the same module and port names Libero
// generates. The UART itself sits outside this module (it is instantiated one
// level up, next to the clock and reset blocks).

module PFSOC_DSP_FLOW_TOP (
  input  logic       clk_i,
  input  logic       slow_clk_i,          // 25 MHz clock, FFT core only
  input  logic       rst_ni,

  // COREUART parallel interface.
  input  logic [7:0] uart_rx_data_i,
  input  logic       uart_rx_ready_i,
  output logic       uart_read_strobe_no,
  input  logic       uart_tx_ready_i,
  output logic [7:0] uart_tx_data_o,
  output logic       uart_write_strobe_no
);

  // --------------------------------------------------------------------------
  // Signals between blocks.
  // --------------------------------------------------------------------------
  // Protocol engine <-> sequencer.
  logic        filter_start;
  logic        filter_complete;

  // Protocol engine -> input buffers.
  logic [15:0] write_data;
  logic        coefficient_write_enable;
  logic [6:0]  coefficient_write_address;
  logic        sample_write_enable;
  logic [9:0]  sample_write_address;

  // Protocol engine <- result buffers.
  logic        fir_output_read_enable;
  logic [9:0]  fir_output_read_address;
  logic [15:0] fir_output_read_data;
  logic        fft_real_read_enable;
  logic        fft_imaginary_read_enable;
  logic [7:0]  fft_read_address;
  logic [15:0] fft_real_read_data;
  logic [15:0] fft_imaginary_read_data;

  // Sequencer <-> buffers, FIR and FFT.
  logic        coefficient_read_enable;
  logic [6:0]  coefficient_read_address;
  logic [15:0] coefficient_read_data;
  logic        fir_coefficient_valid;
  logic        fir_apply_coefficients;
  logic        fir_sample_valid;
  logic        stream_enable;
  logic [9:0]  stream_address;
  logic [15:0] sample_read_data;
  logic        fft_input_valid;
  logic        fft_output_ready;
  logic        fft_write_enable;
  logic [7:0]  fft_write_address;

  // FIR output: 48-bit sum, of which bits 29 down to 14 are the 16-bit result.
  logic [47:0] fir_sum;
  logic [15:0] fir_output_word;
  assign fir_output_word = fir_sum[29:14];
  logic        unused_fir_output_valid;
  logic        unused_fft_output_valid;
  logic        unused_fft_buffer_ready;
  logic        unused_fft_pong;
  logic        unused_fir_sum_bits;
  assign unused_fir_sum_bits = &{1'b0, fir_sum[47:30], fir_sum[13:0]};

  // FFT output.
  logic [15:0] fft_output_real;
  logic [15:0] fft_output_imaginary;

  // --------------------------------------------------------------------------
  // Control.
  // --------------------------------------------------------------------------
  UART_IF u_uart_if (
    .clk_i                      (clk_i),
    .rst_ni                     (rst_ni),
    .uart_rx_data_i             (uart_rx_data_i),
    .uart_rx_ready_i            (uart_rx_ready_i),
    .uart_read_strobe_no        (uart_read_strobe_no),
    .uart_tx_ready_i            (uart_tx_ready_i),
    .uart_tx_data_o             (uart_tx_data_o),
    .uart_write_strobe_no       (uart_write_strobe_no),
    .write_data_o               (write_data),
    .coefficient_write_enable_o (coefficient_write_enable),
    .coefficient_write_address_o(coefficient_write_address),
    .sample_write_enable_o      (sample_write_enable),
    .sample_write_address_o     (sample_write_address),
    .fir_output_read_enable_o   (fir_output_read_enable),
    .fir_output_read_address_o  (fir_output_read_address),
    .fir_output_read_data_i     (fir_output_read_data),
    .fft_real_read_enable_o     (fft_real_read_enable),
    .fft_imaginary_read_enable_o(fft_imaginary_read_enable),
    .fft_read_address_o         (fft_read_address),
    .fft_real_read_data_i       (fft_real_read_data),
    .fft_imaginary_read_data_i  (fft_imaginary_read_data),
    .filter_start_o             (filter_start),
    .filter_complete_i          (filter_complete)
  );

  FILTER_CONTROL_FSM u_sequencer (
    .clk_i                    (clk_i),
    .rst_ni                   (rst_ni),
    .start_i                  (filter_start),
    .complete_o               (filter_complete),
    .coefficient_read_enable_o(coefficient_read_enable),
    .coefficient_read_address_o(coefficient_read_address),
    .fir_coefficient_valid_o  (fir_coefficient_valid),
    .fir_apply_coefficients_o (fir_apply_coefficients),
    .fir_sample_valid_o       (fir_sample_valid),
    .stream_enable_o          (stream_enable),
    .stream_address_o         (stream_address),
    .fft_input_valid_o        (fft_input_valid),
    .fft_output_ready_i       (fft_output_ready),
    .fft_write_enable_o       (fft_write_enable),
    .fft_write_address_o      (fft_write_address)
  );

  // --------------------------------------------------------------------------
  // Buffers.
  // --------------------------------------------------------------------------
  PF_COEF_BUF u_coefficient_buffer (
    .CLK   (clk_i),
    .W_EN  (coefficient_write_enable),
    .W_ADDR(coefficient_write_address),
    .W_DATA(write_data),
    .R_EN  (coefficient_read_enable),
    .R_ADDR(coefficient_read_address),
    .R_DATA(coefficient_read_data)
  );

  PF_FIR_IN_BUF u_sample_buffer (
    .CLK   (clk_i),
    .W_EN  (sample_write_enable),
    .W_ADDR(sample_write_address),
    .W_DATA(write_data),
    .R_EN  (stream_enable),
    .R_ADDR(stream_address),
    .R_DATA(sample_read_data)
  );

  PF_FIR_OUT_BUF u_fir_output_buffer (
    .CLK   (clk_i),
    .W_EN  (stream_enable),
    .W_ADDR(stream_address),
    .W_DATA(fir_output_word),
    .R_EN  (fir_output_read_enable),
    .R_ADDR(fir_output_read_address),
    .R_DATA(fir_output_read_data)
  );

  PF_FFT_RE_BUF u_fft_real_buffer (
    .CLK   (clk_i),
    .W_EN  (fft_write_enable),
    .W_ADDR(fft_write_address),
    .W_DATA(fft_output_real),
    .R_EN  (fft_real_read_enable),
    .R_ADDR(fft_read_address),
    .R_DATA(fft_real_read_data)
  );

  PF_FFT_IM_BUF u_fft_imaginary_buffer (
    .CLK   (clk_i),
    .W_EN  (fft_write_enable),
    .W_ADDR(fft_write_address),
    .W_DATA(fft_output_imaginary),
    .R_EN  (fft_imaginary_read_enable),
    .R_ADDR(fft_read_address),
    .R_DATA(fft_imaginary_read_data)
  );

  // --------------------------------------------------------------------------
  // Signal processing cores.
  // --------------------------------------------------------------------------
  COREFIR_PF_C0 u_fir (
    .CLK        (clk_i),
    .NGRST      (rst_ni),
    .RSTN       (1'b1),
    .COEF_ON    (fir_apply_coefficients),
    .COEFI      (coefficient_read_data),
    .COEFI_VALID(fir_coefficient_valid),
    .DATAI      (sample_read_data),
    .DATAI_VALID(fir_sample_valid),
    .FIRO       (fir_sum),
    .FIRO_VALID (unused_fir_output_valid)
  );

  COREFFT_C0 u_fft (
    .CLK        (clk_i),
    .SLOWCLK    (slow_clk_i),
    .NGRST      (rst_ni),
    .DATAI_RE   (fir_output_word),
    .DATAI_IM   (16'h0000),
    .DATAI_VALID(fft_input_valid),
    .READ_OUTP  (1'b1),
    .DATAO_RE   (fft_output_real),
    .DATAO_IM   (fft_output_imaginary),
    .DATAO_VALID(unused_fft_output_valid),
    .OUTP_READY (fft_output_ready),
    .BUF_READY  (unused_fft_buffer_ready),
    .PONG       (unused_fft_pong)
  );

endmodule

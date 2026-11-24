// UART_IF.sv
//
// This is the host protocol engine. It implements the byte protocol of
// AN5165.hdl/DemoHardware.md section 3 ("The wire protocol") on top of two byte
// helpers, and moves the data between the UART and the RAM buffers of
// AN5165.hdl/DemoHardware.md section 4.
//
// A host session looks like this, with the states in brackets:
//
//   host '9'  -> board 'F'      once after reset        [StWaitConnectRequest,
//                                                         StSendConnectAck]
//   host 'h'  -> board 'a'      start of every run      [StWaitRunRequest,
//                                                         StSendRunAck]
//   host 64 coefficient words   (high byte first)       [StReceiveCoefficient*]
//        board 'r'                                      [StSendCoefficientsAck]
//   host 1024 sample words                              [StReceiveSample*]
//        board 'i'                                      [StSendSamplesAck]
//   board 1536 result words: 1024 FIR output, 256 FFT real, 256 FFT imaginary
//                                                       [StWaitFilterComplete,
//                                                        StSendResult*]
//   ...then back to waiting for 'h'; the engine ignores '9' from here on.
//
// The engine reads and ignores any byte that arrives where a handshake byte is
// expected but differs from it.

module UART_IF (
  input  logic        clk_i,
  input  logic        rst_ni,

  // COREUART parallel interface, byte-wide, handled by the two helper modules.
  input  logic [7:0]  uart_rx_data_i,
  input  logic        uart_rx_ready_i,
  output logic        uart_read_strobe_no,
  input  logic        uart_tx_ready_i,
  output logic [7:0]  uart_tx_data_o,
  output logic        uart_write_strobe_no,

  // Word written to a buffer, shared by the coefficient and sample buffers.
  output logic [15:0] write_data_o,

  // Coefficient buffer write port (one-clock write enable).
  output logic        coefficient_write_enable_o,
  output logic [6:0]  coefficient_write_address_o,

  // Sample buffer write port (one-clock write enable).
  output logic        sample_write_enable_o,
  output logic [9:0]  sample_write_address_o,

  // Result buffer read ports. A read returns data one clock after its enable.
  output logic        fir_output_read_enable_o,
  output logic [9:0]  fir_output_read_address_o,
  input  logic [15:0] fir_output_read_data_i,
  output logic        fft_real_read_enable_o,
  output logic        fft_imaginary_read_enable_o,
  output logic [7:0]  fft_read_address_o,
  input  logic [15:0] fft_real_read_data_i,
  input  logic [15:0] fft_imaginary_read_data_i,

  // Handshake with FILTER_CONTROL_FSM.
  output logic        filter_start_o,      // level: run requested
  input  logic        filter_complete_i    // one-clock pulse: run finished
);

  // --------------------------------------------------------------------------
  // Protocol constants. AN5165.hdl/DemoHardware.md section 3.
  // --------------------------------------------------------------------------
  localparam logic [7:0] ConnectRequestByte  = "9";
  localparam logic [7:0] ConnectAckByte      = "F";
  localparam logic [7:0] RunRequestByte      = "h";
  localparam logic [7:0] RunAckByte          = "a";
  localparam logic [7:0] CoefficientsAckByte = "r";
  localparam logic [7:0] SamplesAckByte      = "i";

  localparam int unsigned NumCoefficientWords = 64;
  localparam int unsigned NumSampleWords      = 1024;
  localparam int unsigned NumFirResultWords   = 1024;
  localparam int unsigned NumFftResultWords   = 256;
  localparam int unsigned NumResultWords      = NumFirResultWords + 2 * NumFftResultWords;

  // --------------------------------------------------------------------------
  // Byte helpers.
  // --------------------------------------------------------------------------
  logic       rx_valid;
  logic [7:0] rx_data;
  logic       rx_accept;

  UART_BYTE_RECEIVER u_receiver (
    .clk_i              (clk_i),
    .rst_ni             (rst_ni),
    .uart_rx_data_i     (uart_rx_data_i),
    .uart_rx_ready_i    (uart_rx_ready_i),
    .uart_read_strobe_no(uart_read_strobe_no),
    .rx_valid_o         (rx_valid),
    .rx_data_o          (rx_data),
    .rx_accept_i        (rx_accept)
  );

  logic       send_request;
  logic [7:0] send_data;
  logic       send_done;

  UART_BYTE_SENDER u_sender (
    .clk_i               (clk_i),
    .rst_ni              (rst_ni),
    .uart_tx_ready_i     (uart_tx_ready_i),
    .uart_tx_data_o      (uart_tx_data_o),
    .uart_write_strobe_no(uart_write_strobe_no),
    .send_request_i      (send_request),
    .send_data_i         (send_data),
    .send_done_o         (send_done)
  );

  // --------------------------------------------------------------------------
  // Protocol state machine.
  // --------------------------------------------------------------------------
  typedef enum logic [4:0] {
    StWaitConnectRequest,
    StSendConnectAck,
    StWaitRunRequest,
    StSendRunAck,
    StReceiveCoefficientHigh,
    StReceiveCoefficientLow,
    StSendCoefficientsAck,
    StReceiveSampleHigh,
    StReceiveSampleLow,
    StSendSamplesAck,
    StWaitFilterComplete,
    StReadResultWord,        // present the buffer address and read enable
    StCaptureResultWord,     // the buffer data is valid now
    StSendResultHigh,
    StSendResultLow
  } state_e;

  state_e state_q, state_d;

  logic [10:0] word_index_q, word_index_d;       // word within the current phase
  logic [7:0]  high_byte_q, high_byte_d;         // first byte of a received word
  logic [15:0] result_word_q, result_word_d;     // result word being sent
  logic        filter_start_q, filter_start_d;
  logic        filter_done_q, filter_done_d;     // sticky: run has finished

  // Buffer write strobes are one clock wide, so they are plain registers.
  logic        coefficient_write_enable_q, coefficient_write_enable_d;
  logic        sample_write_enable_q, sample_write_enable_d;
  logic [15:0] write_data_q, write_data_d;
  logic [10:0] write_address_q, write_address_d;

  // The result buffer that holds the word at word_index_q, and the word's address in it.
  typedef enum logic [1:0] {
    SectionFirOutput,
    SectionFftReal,
    SectionFftImaginary
  } section_e;

  section_e section;
  logic [9:0] section_address;

  always_comb begin
    if (word_index_q < 11'(NumFirResultWords)) begin
      section         = SectionFirOutput;
      section_address = word_index_q[9:0];
    end else if (word_index_q < 11'(NumFirResultWords + NumFftResultWords)) begin
      section         = SectionFftReal;
      section_address = 10'(word_index_q - 11'(NumFirResultWords));
    end else begin
      section         = SectionFftImaginary;
      section_address = 10'(word_index_q - 11'(NumFirResultWords + NumFftResultWords));
    end
  end

  logic last_word;  // the word just handled was the last of its phase

  always_comb begin
    state_d                    = state_q;
    word_index_d               = word_index_q;
    high_byte_d                = high_byte_q;
    result_word_d              = result_word_q;
    filter_start_d             = filter_start_q;
    filter_done_d              = filter_done_q | filter_complete_i;
    coefficient_write_enable_d = 1'b0;
    sample_write_enable_d      = 1'b0;
    write_data_d               = write_data_q;
    write_address_d            = write_address_q;

    rx_accept    = 1'b0;
    send_request = 1'b0;
    send_data    = 8'h00;
    last_word    = 1'b0;

    unique case (state_q)
      // ---- Connect handshake: used once after reset. -----------------------
      StWaitConnectRequest: begin
        if (rx_valid) begin
          rx_accept = 1'b1;
          if (rx_data == ConnectRequestByte) begin
            state_d = StSendConnectAck;
          end
        end
      end

      StSendConnectAck: begin
        send_request = 1'b1;
        send_data    = ConnectAckByte;
        if (send_done) begin
          state_d = StWaitRunRequest;
        end
      end

      // ---- Start of a run. -------------------------------------------------
      StWaitRunRequest: begin
        if (rx_valid) begin
          rx_accept = 1'b1;
          if (rx_data == RunRequestByte) begin
            word_index_d = '0;
            state_d      = StSendRunAck;
          end
        end
      end

      StSendRunAck: begin
        send_request = 1'b1;
        send_data    = RunAckByte;
        if (send_done) begin
          state_d = StReceiveCoefficientHigh;
        end
      end

      // ---- 64 coefficient words. -------------------------------------------
      StReceiveCoefficientHigh: begin
        if (rx_valid) begin
          rx_accept   = 1'b1;
          high_byte_d = rx_data;
          state_d     = StReceiveCoefficientLow;
        end
      end

      StReceiveCoefficientLow: begin
        if (rx_valid) begin
          rx_accept                  = 1'b1;
          write_data_d               = {high_byte_q, rx_data};
          write_address_d            = word_index_q;
          coefficient_write_enable_d = 1'b1;
          last_word                  = (word_index_q == 11'(NumCoefficientWords - 1));
          word_index_d               = last_word ? '0 : word_index_q + 1'b1;
          state_d = last_word ? StSendCoefficientsAck : StReceiveCoefficientHigh;
        end
      end

      StSendCoefficientsAck: begin
        send_request = 1'b1;
        send_data    = CoefficientsAckByte;
        if (send_done) begin
          state_d = StReceiveSampleHigh;
        end
      end

      // ---- 1024 sample words. The run starts after the last one. -----------
      StReceiveSampleHigh: begin
        if (rx_valid) begin
          rx_accept   = 1'b1;
          high_byte_d = rx_data;
          state_d     = StReceiveSampleLow;
        end
      end

      StReceiveSampleLow: begin
        if (rx_valid) begin
          rx_accept             = 1'b1;
          write_data_d          = {high_byte_q, rx_data};
          write_address_d       = word_index_q;
          sample_write_enable_d = 1'b1;
          last_word             = (word_index_q == 11'(NumSampleWords - 1));
          word_index_d          = last_word ? '0 : word_index_q + 1'b1;
          if (last_word) begin
            filter_start_d = 1'b1;
            filter_done_d  = 1'b0;
            state_d        = StSendSamplesAck;
          end else begin
            state_d = StReceiveSampleHigh;
          end
        end
      end

      // 'i' goes out while the filter runs, and the engine withdraws the start
      // request once the UART has taken the byte.
      StSendSamplesAck: begin
        send_request = 1'b1;
        send_data    = SamplesAckByte;
        if (send_done) begin
          filter_start_d = 1'b0;
          state_d        = StWaitFilterComplete;
        end
      end

      // ---- 1536 result words. ----------------------------------------------
      StWaitFilterComplete: begin
        if (filter_done_q) begin
          word_index_d = '0;
          state_d      = StReadResultWord;
        end
      end

      StReadResultWord: begin
        state_d = StCaptureResultWord;
      end

      StCaptureResultWord: begin
        unique case (section)
          SectionFirOutput:    result_word_d = fir_output_read_data_i;
          SectionFftReal:      result_word_d = fft_real_read_data_i;
          SectionFftImaginary: result_word_d = fft_imaginary_read_data_i;
          default:             result_word_d = fir_output_read_data_i;
        endcase
        state_d = StSendResultHigh;
      end

      StSendResultHigh: begin
        send_request = 1'b1;
        send_data    = result_word_q[15:8];
        if (send_done) begin
          state_d = StSendResultLow;
        end
      end

      StSendResultLow: begin
        send_request = 1'b1;
        send_data    = result_word_q[7:0];
        if (send_done) begin
          last_word    = (word_index_q == 11'(NumResultWords - 1));
          word_index_d = last_word ? '0 : word_index_q + 1'b1;
          state_d      = last_word ? StWaitRunRequest : StReadResultWord;
        end
      end

      default: state_d = StWaitConnectRequest;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q                    <= StWaitConnectRequest;
      word_index_q               <= '0;
      high_byte_q                <= '0;
      result_word_q              <= '0;
      filter_start_q             <= 1'b0;
      filter_done_q              <= 1'b0;
      coefficient_write_enable_q <= 1'b0;
      sample_write_enable_q      <= 1'b0;
      write_data_q               <= '0;
      write_address_q            <= '0;
    end else begin
      state_q                    <= state_d;
      word_index_q               <= word_index_d;
      high_byte_q                <= high_byte_d;
      result_word_q              <= result_word_d;
      filter_start_q             <= filter_start_d;
      filter_done_q              <= filter_done_d;
      coefficient_write_enable_q <= coefficient_write_enable_d;
      sample_write_enable_q      <= sample_write_enable_d;
      write_data_q               <= write_data_d;
      write_address_q            <= write_address_d;
    end
  end

  assign write_data_o               = write_data_q;
  assign coefficient_write_enable_o = coefficient_write_enable_q;
  assign coefficient_write_address_o = write_address_q[6:0];
  assign sample_write_enable_o      = sample_write_enable_q;
  assign sample_write_address_o     = write_address_q[9:0];
  assign filter_start_o             = filter_start_q;

  // Each read enable is high only in StReadResultWord, and only for the buffer
  // that holds the current word.
  logic reading_result;
  assign reading_result = (state_q == StReadResultWord);

  assign fir_output_read_enable_o    = reading_result && (section == SectionFirOutput);
  assign fft_real_read_enable_o      = reading_result && (section == SectionFftReal);
  assign fft_imaginary_read_enable_o = reading_result && (section == SectionFftImaginary);
  assign fir_output_read_address_o   = section_address;
  assign fft_read_address_o          = section_address[7:0];

endmodule

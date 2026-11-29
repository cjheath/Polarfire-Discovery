// PFSOC_DSP_SHARED_TOP.sv
//
// This is PFSOC_DSP_FLOW_TOP with a second owner for the FIR and the FFT. After reset the demo's logic (the protocol engine, the sequencer
// and the buffers) drives the two cores exactly as PFSOC_DSP_FLOW_TOP does. Software can take the cores through the registers of dsp_access
// (../Lib/rtl/dsp_access.sv), which reaches them through the APB port, and give them back. A multiplexer in front of each input of the
// cores picks the owner, and a change of owner resets the cores and holds the demo's logic in reset for as long as software owns them.
//
// The FFT's input follows the FIR's output while the demo owns the cores, and takes software's samples while software does.
// APB side: a 256-byte window, on pclk_i, which can be unrelated to clk_i. Reset pclk_i's side and clk_i's side together.
// AXI4 side, when DmaPort is 1: a 16 KB slave window on aclk_i (dsp_dma_port, ../Lib/rtl/dsp_dma_port.sv) through which the DMA controller streams samples into the FIR and
// the streaming FFT and takes their results. Reset aclk_i's side with the others. When DmaPort is 0 the AXI ports do nothing and their outputs are 0.

module PFSOC_DSP_SHARED_TOP #(
  parameter int unsigned ClockHz       = 200_000_000,
  parameter int unsigned FifoDepthLog2 = 10,
  parameter bit          StreamFft     = 1'b0,  // 1 adds the streaming FFT core (COREFFT_S0) at block 3 of the window
  parameter bit          DmaPort       = 1'b0,  // 1 adds the AXI4 window for the DMA controller
  parameter int unsigned IdBits        = 4      // width of the window's AXI identifiers
) (
  input  logic       clk_i,
  input  logic       slow_clk_i,          // 25 MHz clock, FFT core only
  input  logic       rst_ni,

  // COREUART parallel interface, for the demo's protocol engine.
  input  logic [7:0] uart_rx_data_i,
  input  logic       uart_rx_ready_i,
  output logic       uart_read_strobe_no,
  input  logic       uart_tx_ready_i,
  output logic [7:0] uart_tx_data_o,
  output logic       uart_write_strobe_no,

  // APB slave of the window of registers.
  input  logic        pclk_i,
  input  logic        presetn_i,
  input  logic [7:0]  paddr_i,
  input  logic        psel_i,
  input  logic        penable_i,
  input  logic        pwrite_i,
  input  logic [31:0] pwdata_i,
  output logic [31:0] prdata_o,
  output logic        pready_o,
  output logic        pslverr_o,
  output logic        irq_o,              // on pclk_i

  input  logic        aclk_i,
  input  logic        aresetn_i,
  input  logic [IdBits-1:0] awid_i,
  input  logic [13:0] awaddr_i,
  input  logic [7:0]  awlen_i,
  input  logic [2:0]  awsize_i,
  input  logic [1:0]  awburst_i,
  input  logic        awvalid_i,
  output logic        awready_o,
  input  logic [31:0] wdata_i,
  input  logic [3:0]  wstrb_i,
  input  logic        wlast_i,
  input  logic        wvalid_i,
  output logic        wready_o,
  output logic [IdBits-1:0] bid_o,
  output logic [1:0]  bresp_o,
  output logic        bvalid_o,
  input  logic        bready_i,
  input  logic [IdBits-1:0] arid_i,
  input  logic [13:0] araddr_i,
  input  logic [7:0]  arlen_i,
  input  logic [2:0]  arsize_i,
  input  logic [1:0]  arburst_i,
  input  logic        arvalid_i,
  output logic        arready_o,
  output logic [IdBits-1:0] rid_o,
  output logic [31:0] rdata_o,
  output logic [1:0]  rresp_o,
  output logic        rlast_o,
  output logic        rvalid_o,
  input  logic        rready_i,

  output logic        linux_owns_o        // 1 while software owns the cores (for the UART's pin multiplexer)
);

  // --------------------------------------------------------------------------
  // The register window and its ownership logic.
  // --------------------------------------------------------------------------
  logic        access, write, done, err;
  logic [7:0]  addr;
  logic [31:0] wdata, rdata;
  logic        restart;
  logic        dsp_irq;

  apb_cdc_bridge #(.AddrBits(8)) u_bridge (
    .pclk_i, .presetn_i, .paddr_i, .psel_i, .penable_i, .pwrite_i, .pwdata_i, .prdata_o, .pready_o, .pslverr_o,
    .clk_i, .rst_ni, .access_o(access), .write_o(write), .addr_o(addr), .wdata_o(wdata),
    .done_i(done), .rdata_i(rdata), .err_i(err));

  logic        sw_coef_valid, sw_coef_on, sw_sample_valid;
  logic [15:0] sw_coef, sw_sample;
  logic        sw_fft_valid, sw_read_outp;
  logic [15:0] sw_fft_re, sw_fft_im;

  // Outputs of the cores.
  logic [47:0] fir_sum;
  logic        fir_output_valid;
  logic [15:0] fir_output_word;
  assign fir_output_word = fir_sum[29:14];
  logic [15:0] fft_output_real, fft_output_imaginary;
  logic        fft_output_valid, fft_output_ready, fft_buffer_ready;

  logic        sfft_start, sfft_inverse, sfft_core_ready, sfft_out_ready, sfft_out_valid, sfft_overflow;
  logic [15:0] sfft_sample_re, sfft_sample_im, sfft_bin_re, sfft_bin_im;

  logic        st_sel, st_target, st_write, st_pause, st_err, st_error, st_error_clear;
  logic [3:0]  st_word;
  logic [31:0] st_wdata, st_rdata;

  dsp_access #(.ClockHz(ClockHz), .FifoDepthLog2(FifoDepthLog2), .StreamFft(StreamFft), .DmaPort(DmaPort)) u_access (
    .clk_i, .rst_ni,
    .access_i(access), .write_i(write), .addr_i(addr), .wdata_i(wdata), .done_o(done), .rdata_o(rdata), .err_o(err),
    .linux_owns_o, .restart_o(restart),
    .fir_coef_valid_o(sw_coef_valid), .fir_coef_o(sw_coef), .fir_coef_on_o(sw_coef_on),
    .fir_sample_valid_o(sw_sample_valid), .fir_sample_o(sw_sample), .fir_result_i(fir_output_word), .fir_result_valid_i(fir_output_valid), .fir_result_high_i(fir_sum[47:29]),
    .fft_sample_valid_o(sw_fft_valid), .fft_sample_re_o(sw_fft_re), .fft_sample_im_o(sw_fft_im),
    .fft_accepting_i(fft_buffer_ready), .fft_read_outp_o(sw_read_outp),
    .fft_out_valid_i(fft_output_valid), .fft_out_ready_i(fft_output_ready),
    .fft_bin_re_i(fft_output_real), .fft_bin_im_i(fft_output_imaginary),
    .sfft_start_o(sfft_start), .sfft_inverse_o(sfft_inverse), .sfft_sample_re_o(sfft_sample_re), .sfft_sample_im_o(sfft_sample_im),
    .sfft_core_ready_i(sfft_core_ready), .sfft_out_ready_i(sfft_out_ready), .sfft_out_valid_i(sfft_out_valid),
    .sfft_bin_re_i(sfft_bin_re), .sfft_bin_im_i(sfft_bin_im), .sfft_overflow_i(sfft_overflow),
    .stream_sel_i(st_sel), .stream_target_i(st_target), .stream_write_i(st_write), .stream_word_i(st_word), .stream_wdata_i(st_wdata),
    .stream_rdata_o(st_rdata), .stream_err_o(st_err), .stream_pause_o(st_pause), .stream_error_i(st_error), .stream_error_clear_o(st_error_clear),
    .irq_o(dsp_irq));

  if (DmaPort) begin : g_dma_port
    dsp_dma_port #(.IdBits(IdBits), .FifoDepthLog2(4)) u_dma_port (
      .aclk_i, .aresetn_i,
      .awid_i, .awaddr_i, .awlen_i, .awsize_i, .awburst_i, .awvalid_i, .awready_o,
      .wdata_i, .wstrb_i, .wlast_i, .wvalid_i, .wready_o,
      .bid_o, .bresp_o, .bvalid_o, .bready_i,
      .arid_i, .araddr_i, .arlen_i, .arsize_i, .arburst_i, .arvalid_i, .arready_o,
      .rid_o, .rdata_o, .rresp_o, .rlast_o, .rvalid_o, .rready_i,
      .clk_i, .rst_ni, .sel_o(st_sel), .target_o(st_target), .write_o(st_write), .word_o(st_word), .wdata_o(st_wdata),
      .rdata_i(st_rdata), .err_i(st_err), .pause_i(st_pause), .error_o(st_error), .clear_error_i(st_error_clear));
  end else begin : g_no_dma_port
    assign st_sel = 1'b0;
    assign st_target = 1'b0;
    assign st_write = 1'b0;
    assign st_word = '0;
    assign st_wdata = '0;
    assign st_error = 1'b0;
    assign awready_o = 1'b0;
    assign wready_o = 1'b0;
    assign bid_o = '0;
    assign bresp_o = '0;
    assign bvalid_o = 1'b0;
    assign arready_o = 1'b0;
    assign rid_o = '0;
    assign rdata_o = '0;
    assign rresp_o = '0;
    assign rlast_o = 1'b0;
    assign rvalid_o = 1'b0;
    logic unused_dma_inputs;
    assign unused_dma_inputs = &{1'b0, aclk_i, aresetn_i, awid_i, awaddr_i, awlen_i, awsize_i, awburst_i, awvalid_i, wdata_i, wstrb_i, wlast_i, wvalid_i, bready_i,
                                 arid_i, araddr_i, arlen_i, arsize_i, arburst_i, arvalid_i, rready_i, st_rdata, st_err, st_pause, st_error_clear};
  end

  // The interrupt is a level: a flip-flop on the cores' clock, then two on the bus clock.
  logic irq_core_q, irq_meta_q, irq_sync_q;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) irq_core_q <= 1'b0;
    else         irq_core_q <= dsp_irq;
  end

  always_ff @(posedge pclk_i or negedge presetn_i) begin
    if (!presetn_i) begin
      irq_meta_q <= 1'b0;
      irq_sync_q <= 1'b0;
    end else begin
      irq_meta_q <= irq_core_q;
      irq_sync_q <= irq_meta_q;
    end
  end
  assign irq_o = irq_sync_q;

  // Resets, registered so that they do not glitch: the cores restart at every change of owner, and the demo's logic also stays in
  // reset while software owns the cores.
  logic demo_reset_nq, cores_reset_nq;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      demo_reset_nq  <= 1'b0;
      cores_reset_nq <= 1'b0;
    end else begin
      demo_reset_nq  <= !linux_owns_o && !restart;
      cores_reset_nq <= !restart;
    end
  end

  // --------------------------------------------------------------------------
  // The demo's logic, as in PFSOC_DSP_FLOW_TOP.
  // --------------------------------------------------------------------------
  logic        filter_start;
  logic        filter_complete;
  logic [15:0] write_data;
  logic        coefficient_write_enable;
  logic [6:0]  coefficient_write_address;
  logic        sample_write_enable;
  logic [9:0]  sample_write_address;
  logic        fir_output_read_enable;
  logic [9:0]  fir_output_read_address;
  logic [15:0] fir_output_read_data;
  logic        fft_real_read_enable;
  logic        fft_imaginary_read_enable;
  logic [7:0]  fft_read_address;
  logic [15:0] fft_real_read_data;
  logic [15:0] fft_imaginary_read_data;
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
  logic        fft_write_enable;
  logic [7:0]  fft_write_address;
  logic        unused_fft_pong;
  logic        unused_fir_sum_bits;
  assign unused_fir_sum_bits = &{1'b0, fir_sum[47:30], fir_sum[13:0]};

  UART_IF u_uart_if (
    .clk_i                      (clk_i),
    .rst_ni                     (demo_reset_nq),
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
    .rst_ni                   (demo_reset_nq),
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
  // The cores, with the owner's multiplexer in front of every input.
  // --------------------------------------------------------------------------
  COREFIR_PF_C0 u_fir (
    .CLK        (clk_i),
    .NGRST      (cores_reset_nq),
    .RSTN       (1'b1),
    .COEF_ON    (linux_owns_o ? sw_coef_on      : fir_apply_coefficients),
    .COEFI      (linux_owns_o ? sw_coef         : coefficient_read_data),
    .COEFI_VALID(linux_owns_o ? sw_coef_valid   : fir_coefficient_valid),
    .DATAI      (linux_owns_o ? sw_sample       : sample_read_data),
    .DATAI_VALID(linux_owns_o ? sw_sample_valid : fir_sample_valid),
    .FIRO       (fir_sum),
    .FIRO_VALID (fir_output_valid)
  );

  COREFFT_C0 u_fft (
    .CLK        (clk_i),
    .SLOWCLK    (slow_clk_i),
    .NGRST      (cores_reset_nq),
    .DATAI_RE   (linux_owns_o ? sw_fft_re    : fir_output_word),
    .DATAI_IM   (linux_owns_o ? sw_fft_im    : 16'h0000),
    .DATAI_VALID(linux_owns_o ? sw_fft_valid : fft_input_valid),
    .READ_OUTP  (linux_owns_o ? sw_read_outp : 1'b1),
    .DATAO_RE   (fft_output_real),
    .DATAO_IM   (fft_output_imaginary),
    .DATAO_VALID(fft_output_valid),
    .OUTP_READY (fft_output_ready),
    .BUF_READY  (fft_buffer_ready),
    .PONG       (unused_fft_pong)
  );

  // --------------------------------------------------------------------------
  // The streaming FFT, which only software uses: it sits idle while the demo owns the cores.
  // --------------------------------------------------------------------------
  if (StreamFft) begin : g_stream
    COREFFT_S0 u_stream_fft (
      .CLK        (clk_i),
      .SLOWCLK    (slow_clk_i),
      .NGRST      (cores_reset_nq),
      .CLKEN      (1'b1),
      .RST        (1'b0),
      .START      (sfft_start),
      .INVERSE_STRM(sfft_inverse),
      .REFRESH    (1'b0),
      .DATAI_RE   (sfft_sample_re),
      .DATAI_IM   (sfft_sample_im),
      .DATAO_RE   (sfft_bin_re),
      .DATAO_IM   (sfft_bin_im),
      .DATAO_VALID(sfft_out_valid),
      .OUTP_READY (sfft_out_ready),
      .OVFLOW_FLAG(sfft_overflow),
      .RFS        (sfft_core_ready));
  end else begin : g_no_stream
    assign sfft_bin_re     = '0;
    assign sfft_bin_im     = '0;
    assign sfft_out_valid  = 1'b0;
    assign sfft_out_ready  = 1'b0;
    assign sfft_overflow   = 1'b0;
    assign sfft_core_ready = 1'b0;
    logic unused_stream_outputs;
    assign unused_stream_outputs = &{1'b0, sfft_start, sfft_inverse, sfft_sample_re, sfft_sample_im};
  end

endmodule

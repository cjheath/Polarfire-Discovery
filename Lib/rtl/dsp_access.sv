// dsp_access.sv
//
// This module lets software take the FIR and FFT cores of the DSP design away from the logic that drives them. It holds an ownership
// register, the register ports of the two cores (dsp_fir_port and dsp_fft_port), and one interrupt. It runs on the clock of the cores, and
// apb_cdc_bridge carries the register accesses to it from the bus clock.
//
// The 256 bytes of registers are four blocks of 64 bytes (word numbers are byte offsets divided by 4):
//
//    0x00 top      word 0 ID (0x44535031), 1 VERSION, 2 CLOCK_HZ, 3 OWNER, 4 IRQ_SUMMARY, 5 FIFO_DEPTH, 6 CAPS, 7 UPTIME,
//                  8 FFT_COMPUTE
//    0x40 FIR      dsp_fir_port
//    0x80 FFT      dsp_fft_port
//    0xc0 STREAM   dsp_sfft_port, the streaming FFT, when StreamFft is 1 (a register access in this block is an error otherwise)
//
// OWNER bit 0 is 0 while the logic of the demo owns the cores (the state after reset) and 1 while software does. A write that changes it
// holds restart_o high for 8 clocks, which the design uses to reset the cores and the demo's logic, so that each owner starts clean.
// IRQ_SUMMARY, read only: bit 0 FIR, bit 1 FFT (the interrupt of each port while it is raised). CAPS, read only: bits 15 to 0 the number
// of FIR taps, bits 31 to 16 the FFT size. UPTIME, read only: clock cycles of the cores' clock since reset, which wraps (read it twice
// and divide by the time between the reads to measure the clock). FFT_COMPUTE, read only: the clock cycles of the last FFT frame, from
// the core taking its last sample to its first bin being ready (0 before the first frame). FEATURES, read only: bit 0 the streaming FFT
// is present. IRQ_SUMMARY has a bit 2 for the streaming FFT.
//
// A register access has its result 1 clock after access_i: done_o is high then, with rdata_o and err_o.

module dsp_access #(
  parameter int unsigned ClockHz       = 200_000_000,
  parameter int unsigned FifoDepthLog2 = 10,
  parameter bit          StreamFft     = 1'b0
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  input  logic        access_i,
  input  logic        write_i,
  input  logic [7:0]  addr_i,
  input  logic [31:0] wdata_i,
  output logic        done_o,
  output logic [31:0] rdata_o,
  output logic        err_o,

  output logic        linux_owns_o,
  output logic        restart_o,

  output logic        fir_coef_valid_o,
  output logic [15:0] fir_coef_o,
  output logic        fir_coef_on_o,
  output logic        fir_sample_valid_o,
  output logic [15:0] fir_sample_o,
  input  logic [15:0] fir_result_i,
  input  logic        fir_result_valid_i,

  output logic        fft_sample_valid_o,
  output logic [15:0] fft_sample_re_o,
  output logic [15:0] fft_sample_im_o,
  input  logic        fft_accepting_i,
  output logic        fft_read_outp_o,
  input  logic        fft_out_valid_i,
  input  logic        fft_out_ready_i,
  input  logic [15:0] fft_bin_re_i,
  input  logic [15:0] fft_bin_im_i,

  output logic        sfft_start_o,
  output logic        sfft_inverse_o,
  output logic [15:0] sfft_sample_re_o,
  output logic [15:0] sfft_sample_im_o,
  input  logic        sfft_core_ready_i,
  input  logic        sfft_out_ready_i,
  input  logic        sfft_out_valid_i,
  input  logic [15:0] sfft_bin_re_i,
  input  logic [15:0] sfft_bin_im_i,
  input  logic        sfft_overflow_i,

  output logic        irq_o
);

  localparam logic [31:0] IdValue      = 32'h4453_5031;   // "DSP1"
  localparam logic [31:0] VersionValue = 32'h0001_0000;
  localparam int unsigned RestartClocks = 8;

  logic       owner_q;
  logic [3:0] restart_count_q;
  assign linux_owns_o = owner_q;
  assign restart_o    = (restart_count_q != '0);

  // --- decode ---
  wire       aligned   = (addr_i[1:0] == 2'b00);
  wire [1:0] block     = addr_i[7:6];
  wire [3:0] word      = addr_i[5:2];
  wire       to_top    = access_i && aligned && (block == 2'd0);
  wire       to_fir    = access_i && aligned && (block == 2'd1);
  wire       to_fft    = access_i && aligned && (block == 2'd2);
  wire       to_sfft   = access_i && aligned && (block == 2'd3) && StreamFft;

  logic [1:0]  block_q;
  logic [3:0]  word_q;
  logic        bad_q;
  logic        done_q;
  logic        top_write_q;

  logic [31:0] fir_rdata, fft_rdata;
  logic [31:0] uptime_q, compute_count_q, compute_clocks_q;
  logic        accepting_q, out_ready_q, computing_q;
  logic        fir_err, fft_err;
  logic        fir_irq, fft_irq, sfft_irq;
  logic [31:0] sfft_rdata;
  logic        sfft_err;

  dsp_fir_port #(.FifoDepthLog2(FifoDepthLog2)) u_fir (
    .clk_i, .rst_ni, .owned_i(owner_q), .restart_i(restart_o),
    .sel_i(to_fir), .write_i, .word_i(word), .wdata_i, .rdata_o(fir_rdata), .err_o(fir_err),
    .coef_valid_o(fir_coef_valid_o), .coef_o(fir_coef_o), .coef_on_o(fir_coef_on_o),
    .sample_valid_o(fir_sample_valid_o), .sample_o(fir_sample_o), .result_i(fir_result_i), .result_valid_i(fir_result_valid_i),
    .irq_o(fir_irq));

  dsp_fft_port #(.FifoDepthLog2(FifoDepthLog2)) u_fft (
    .clk_i, .rst_ni, .owned_i(owner_q), .restart_i(restart_o),
    .sel_i(to_fft), .write_i, .word_i(word), .wdata_i, .rdata_o(fft_rdata), .err_o(fft_err),
    .sample_valid_o(fft_sample_valid_o), .sample_re_o(fft_sample_re_o), .sample_im_o(fft_sample_im_o),
    .accepting_i(fft_accepting_i), .read_outp_o(fft_read_outp_o),
    .out_valid_i(fft_out_valid_i), .out_ready_i(fft_out_ready_i), .bin_re_i(fft_bin_re_i), .bin_im_i(fft_bin_im_i),
    .irq_o(fft_irq));

  if (StreamFft) begin : g_stream
    dsp_sfft_port #(.FifoDepthLog2(FifoDepthLog2)) u_sfft (
      .clk_i, .rst_ni, .owned_i(owner_q), .restart_i(restart_o),
      .sel_i(to_sfft), .write_i, .word_i(word), .wdata_i, .rdata_o(sfft_rdata), .err_o(sfft_err),
      .start_o(sfft_start_o), .inverse_o(sfft_inverse_o), .sample_re_o(sfft_sample_re_o), .sample_im_o(sfft_sample_im_o),
      .core_ready_i(sfft_core_ready_i), .out_ready_i(sfft_out_ready_i), .out_valid_i(sfft_out_valid_i),
      .bin_re_i(sfft_bin_re_i), .bin_im_i(sfft_bin_im_i), .core_overflow_i(sfft_overflow_i), .irq_o(sfft_irq));
  end else begin : g_no_stream
    assign sfft_start_o = 1'b0;
    assign sfft_inverse_o = 1'b0;
    assign sfft_sample_re_o = '0;
    assign sfft_sample_im_o = '0;
    assign sfft_irq = 1'b0;
    assign sfft_rdata = '0;
    assign sfft_err = 1'b0;
    logic unused_stream_inputs;
    assign unused_stream_inputs = &{1'b0, to_sfft, sfft_core_ready_i, sfft_out_ready_i, sfft_out_valid_i, sfft_bin_re_i, sfft_bin_im_i, sfft_overflow_i};
  end

  assign irq_o = fir_irq || fft_irq || sfft_irq;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      owner_q         <= 1'b0;
      restart_count_q <= '0;
      block_q         <= '0;
      word_q          <= '0;
      bad_q           <= 1'b0;
      done_q          <= 1'b0;
      top_write_q     <= 1'b0;
      uptime_q         <= '0;
      compute_count_q  <= '0;
      compute_clocks_q <= '0;
      accepting_q      <= 1'b0;
      out_ready_q      <= 1'b0;
      computing_q      <= 1'b0;
    end else begin
      uptime_q    <= uptime_q + 1'b1;
      accepting_q <= fft_accepting_i;
      out_ready_q <= fft_out_ready_i;
      if (accepting_q && !fft_accepting_i) begin
        computing_q     <= 1'b1;
        compute_count_q <= 32'd1;
      end else if (computing_q) begin
        compute_count_q <= compute_count_q + 1'b1;
        if (fft_out_ready_i && !out_ready_q) begin
          computing_q      <= 1'b0;
          compute_clocks_q <= compute_count_q;
        end
      end
      done_q      <= access_i;
      block_q     <= block;
      word_q      <= word;
      bad_q       <= access_i && (!aligned || (block == 2'd3 && !StreamFft));
      top_write_q <= to_top && write_i;
      if (restart_count_q != '0) restart_count_q <= restart_count_q - 1'b1;
      if (to_top && write_i && word == 4'd3 && wdata_i[0] != owner_q) begin
        owner_q         <= wdata_i[0];
        restart_count_q <= 4'(RestartClocks);
      end
    end
  end

  assign done_o = done_q;

  // Top block read data and errors: OWNER is the only register that you can write.
  logic [31:0] top_rdata;
  logic        top_err;

  always_comb begin
    top_rdata = '0;
    case (word_q)
      4'd0: top_rdata = IdValue;
      4'd1: top_rdata = VersionValue;
      4'd2: top_rdata = 32'(ClockHz);
      4'd3: top_rdata = {31'd0, owner_q};
      4'd4: top_rdata = {29'd0, sfft_irq, fft_irq, fir_irq};
      4'd5: top_rdata = 32'(1 << FifoDepthLog2);
      4'd6: top_rdata = {16'd256, 16'd127};
      4'd7: top_rdata = uptime_q;
      4'd8: top_rdata = compute_clocks_q;
      4'd9: top_rdata = {31'd0, StreamFft};
      default: top_rdata = '0;
    endcase
    top_err = (word_q > 4'd9) || (top_write_q && word_q != 4'd3);
  end

  always_comb begin
    case (block_q)
      2'd0:    begin rdata_o = top_rdata; err_o = top_err || bad_q; end
      2'd1:    begin rdata_o = fir_rdata; err_o = fir_err || bad_q; end
      2'd2:    begin rdata_o = fft_rdata; err_o = fft_err || bad_q; end
      2'd3:    begin rdata_o = sfft_rdata; err_o = sfft_err || bad_q; end
    endcase
    if (bad_q) rdata_o = '0;
  end

endmodule

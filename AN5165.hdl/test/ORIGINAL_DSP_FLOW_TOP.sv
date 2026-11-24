// ORIGINAL_DSP_FLOW_TOP.sv  (test support)
//
// This module wires the original Microchip RTL to the same models and buffers
// as PFSOC_DSP_FLOW_TOP, following the connections in the original SmartDesign
// (PFSOC_DSP_FLOW_TOP.tcl). run_simulation.py copies the original UART_IF.v
// and FILTER_CONTROL_FSM.v under the names ORIGINAL_UART_IF and
// ORIGINAL_FILTERCONTROL_FSM. The module has the same ports as
// PFSOC_DSP_FLOW_TOP, so the testbench can use either.

module ORIGINAL_DSP_FLOW_TOP (
  input  logic       clk_i,
  input  logic       slow_clk_i,
  input  logic       rst_ni,
  input  logic [7:0] uart_rx_data_i,
  input  logic       uart_rx_ready_i,
  output logic       uart_read_strobe_no,
  input  logic       uart_tx_ready_i,
  output logic [7:0] uart_tx_data_o,
  output logic       uart_write_strobe_no
);

  logic        sel;
  logic        filter_complete;
  logic [15:0] wdata;
  logic        coef_wen, data_wen;
  logic [7:0]  coef_waddr;
  logic [10:0] data_waddr;
  logic [10:0] r_addr;
  logic        fir_out_ren, fft_re_ren, fft_im_ren;
  logic [15:0] fir_out_rdata, fft_re_rdata, fft_im_rdata;

  logic        coef_rd_enable;
  logic [6:0]  coef_raddr;
  logic [15:0] coef_rdata;
  logic        coef_i_valid, coef_on, data_i_valid;
  logic        fir_wr_enable;
  logic [9:0]  fir_wr_addr;
  logic [15:0] fir_in_rdata;
  logic        fft_i_valid, fft_start, fft_wr_enable;
  logic [7:0]  fft_waddr;
  logic [47:0] firo;
  logic [15:0] fft_dato_re, fft_dato_im;

  ORIGINAL_UART_IF u_uart_if (
    .CLK(clk_i), .DATA_IN(uart_rx_data_i), .DATA_OUT(uart_tx_data_o), .RESET_N(rst_ni),
    .WEN(uart_write_strobe_no), .OEN(uart_read_strobe_no),
    .TX_RDY(uart_tx_ready_i), .RX_RDY(uart_rx_ready_i), .WDATA(wdata),
    .FIR_OUT_RDATA(fir_out_rdata), .FFT_RE_RDATA(fft_re_rdata), .FFT_IM_RDATA(fft_im_rdata),
    .COEF_WEN(coef_wen), .DATA_WEN(data_wen), .FIR_OUT_REN(fir_out_ren),
    .FFT_RE_REN(fft_re_ren), .FFT_IM_REN(fft_im_ren), .COEF_WADDR(coef_waddr),
    .DATA_WADDR(data_waddr), .R_ADDR(r_addr), .SEL(sel), .FILTER_COMPLETE(filter_complete));

  ORIGINAL_FILTERCONTROL_FSM u_fsm (
    .CLK(clk_i), .RESET_N(rst_ni), .FILTER_COMPLETE(filter_complete), .FFT_START(fft_start),
    .FIR_WR_ENABLE(fir_wr_enable), .FIR_WR_ADDR(fir_wr_addr), .FFT_WADDR(fft_waddr),
    .SEL(sel), .COEF_RADDR(coef_raddr), .COEF_RD_ENABLE(coef_rd_enable),
    .COEF_I_VALID(coef_i_valid), .DATA_I_VALID(data_i_valid), .FFT_I_VALID(fft_i_valid),
    .COEF_ON(coef_on), .FFT_WR_ENABLE(fft_wr_enable));

  PF_COEF_BUF u_coef (.CLK(clk_i), .W_EN(coef_wen), .W_ADDR(coef_waddr[6:0]), .W_DATA(wdata),
                      .R_EN(coef_rd_enable), .R_ADDR(coef_raddr), .R_DATA(coef_rdata));
  PF_FIR_IN_BUF u_fir_in (.CLK(clk_i), .W_EN(data_wen), .W_ADDR(data_waddr[9:0]), .W_DATA(wdata),
                          .R_EN(fir_wr_enable), .R_ADDR(fir_wr_addr), .R_DATA(fir_in_rdata));
  PF_FIR_OUT_BUF u_fir_out (.CLK(clk_i), .W_EN(fir_wr_enable), .W_ADDR(fir_wr_addr),
                            .W_DATA(firo[29:14]), .R_EN(fir_out_ren), .R_ADDR(r_addr[9:0]),
                            .R_DATA(fir_out_rdata));
  PF_FFT_RE_BUF u_fft_re (.CLK(clk_i), .W_EN(fft_wr_enable), .W_ADDR(fft_waddr),
                          .W_DATA(fft_dato_re), .R_EN(fft_re_ren), .R_ADDR(r_addr[7:0]),
                          .R_DATA(fft_re_rdata));
  PF_FFT_IM_BUF u_fft_im (.CLK(clk_i), .W_EN(fft_wr_enable), .W_ADDR(fft_waddr),
                          .W_DATA(fft_dato_im), .R_EN(fft_im_ren), .R_ADDR(r_addr[7:0]),
                          .R_DATA(fft_im_rdata));

  COREFIR_PF_C0 u_fir (.CLK(clk_i), .NGRST(rst_ni), .RSTN(1'b1), .COEF_ON(coef_on),
                       .COEFI(coef_rdata), .COEFI_VALID(coef_i_valid), .DATAI(fir_in_rdata),
                       .DATAI_VALID(data_i_valid), .FIRO(firo), .FIRO_VALID());
  COREFFT_C0 u_fft (.CLK(clk_i), .SLOWCLK(slow_clk_i), .NGRST(rst_ni), .DATAI_RE(firo[29:14]),
                    .DATAI_IM(16'h0000), .DATAI_VALID(fft_i_valid), .READ_OUTP(1'b1),
                    .DATAO_RE(fft_dato_re), .DATAO_IM(fft_dato_im), .DATAO_VALID(),
                    .OUTP_READY(fft_start), .BUF_READY(), .PONG());

endmodule

// dsp_demo_top.sv
//
// This module is the complete AN5165 DSP demo for any FPGA, with a clock, a
// reset and two UART pins. It joins the UART, FIR and FFT cores of CoreIP/ to
// the control logic in AN5165.hdl/, and speaks the protocol of
// AN5165.hdl/DemoHardware.md section 3, so the host tools (cli.py, gui.py) work
// with it as they do with the original board.
//
// A build needs this directory's PF_BUFFERS.sv, the files CoreIP/core_ram_sdp.sv,
// core_fft_twiddle_rom.sv, core_fft.sv, core_fir.sv and core_uart.sv, and
// AN5165.hdl/PFSOC_DSP_FLOW_TOP.sv, UART_IF.sv, UART_BYTE_RECEIVER.sv,
// UART_BYTE_SENDER.sv and FILTER_CONTROL_FSM.sv. The compatibility modules in
// CoreIP/compat/ are also needed, except COREUART_C0.sv.
//
// ClockHz sets the UART's bit time. Apart from that, the clock rate matters
// only for timing closure of the FIR's 64 multipliers.

module dsp_demo_top #(
  parameter int unsigned ClockHz  = 200_000_000,
  parameter int unsigned BaudRate = 115_200
) (
  input  logic clk_i,
  input  logic rst_ni,       // active low; may be asynchronous
  input  logic uart_rx_i,    // from the host
  output logic uart_tx_o     // to the host
);

  // Clocks per serial bit, rounded to the nearest whole clock.
  localparam int unsigned BitClocks = (ClockHz + BaudRate / 2) / BaudRate;

  // Reset releases synchronously, and the synchronised reset drives the cores'
  // asynchronous reset inputs.
  // verilator lint_off SYNCASYNCNET
  logic [1:0] reset_release_q;
  logic       reset_n;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      reset_release_q <= 2'b00;
    end else begin
      reset_release_q <= {reset_release_q[0], 1'b1};
    end
  end

  assign reset_n = reset_release_q[1];
  // verilator lint_on SYNCASYNCNET

  // UART parallel interface, as in AN5165.hdl/PFSOC_DSP_FLOW_TOP.sv.
  logic [7:0] uart_rx_data;
  logic       uart_rx_ready;
  logic       uart_read_strobe_n;
  logic [7:0] uart_tx_data;
  logic       uart_tx_ready;
  logic       uart_write_strobe_n;
  logic       unused_overflow;
  logic       unused_framing_error;

  core_uart u_uart (
    .clk_i             (clk_i),
    .rst_ni            (reset_n),
    .bit_clocks_i      (18'(BitClocks)),
    .serial_rx_i       (uart_rx_i),
    .serial_tx_o       (uart_tx_o),
    .rx_data_o         (uart_rx_data),
    .rx_ready_o        (uart_rx_ready),
    .read_strobe_ni    (uart_read_strobe_n),
    .rx_overflow_o     (unused_overflow),
    .rx_framing_error_o(unused_framing_error),
    .tx_data_i         (uart_tx_data),
    .tx_ready_o        (uart_tx_ready),
    .write_strobe_ni   (uart_write_strobe_n)
  );

  PFSOC_DSP_FLOW_TOP u_dsp (
    .clk_i               (clk_i),
    .slow_clk_i          (1'b0),
    .rst_ni              (reset_n),
    .uart_rx_data_i      (uart_rx_data),
    .uart_rx_ready_i     (uart_rx_ready),
    .uart_read_strobe_no (uart_read_strobe_n),
    .uart_tx_ready_i     (uart_tx_ready),
    .uart_tx_data_o      (uart_tx_data),
    .uart_write_strobe_no(uart_write_strobe_n)
  );

  wire unused_flags = &{1'b0, unused_overflow, unused_framing_error};

endmodule

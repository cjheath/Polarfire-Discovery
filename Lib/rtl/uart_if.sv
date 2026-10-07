// uart_if.sv
//
// This interface is an asynchronous serial link as the host side sees it. The host modport drives txd
// and reads rxd. The bus modport is the view from whatever carries the signals.

interface uart_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic txd;
  logic rxd;

  modport host (output txd, input  rxd);
  modport bus  (input  txd, output rxd);

endinterface

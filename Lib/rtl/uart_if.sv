// uart_if.sv
//
// An asynchronous serial link as seen by the host side. The host modport drives txd
// and reads rxd. The bus modport is the view of whatever carries the signals on.

interface uart_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic txd;
  logic rxd;

  modport host (output txd, input  rxd);
  modport bus  (input  txd, output rxd);

endinterface

// apb_if.sv
//
// This interface is the AMBA APB3 bus, as the MSS FIC3 port and CoreAPB3 use it.
// The requester drives psel, penable, pwrite, paddr and pwdata; the completer drives prdata, pready
// and pslverr.

interface apb_if #(
  parameter int unsigned AddrWidth = 16,
  parameter int unsigned DataWidth = 32
);
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic [AddrWidth-1:0] paddr;
  logic                 psel;
  logic                 penable;
  logic                 pwrite;
  logic [DataWidth-1:0] pwdata;
  logic [DataWidth-1:0] prdata;
  logic                 pready;
  logic                 pslverr;

  modport requester (output paddr, psel, penable, pwrite, pwdata,
                     input  prdata, pready, pslverr);
  modport completer (input  paddr, psel, penable, pwrite, pwdata,
                     output prdata, pready, pslverr);

endinterface

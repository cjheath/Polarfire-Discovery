// mdio_reg_if.sv
//
// This interface carries one clause 22 register read or write on an MDIO bus. The requester pulses start
// for one clock while the completer is not busy. The completer pulses done for one
// clock when the access ends, with rdata valid for a read and no_response high when
// the PHY did not answer.

interface mdio_reg_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic        start;
  logic        write;
  logic [4:0]  phy_addr;
  logic [4:0]  reg_addr;
  logic [15:0] wdata;

  logic        busy;
  logic        done;
  logic [15:0] rdata;
  logic        no_response;

  modport requester (output start, write, phy_addr, reg_addr, wdata,
                     input  busy, done, rdata, no_response);
  modport completer (input  start, write, phy_addr, reg_addr, wdata,
                     output busy, done, rdata, no_response);

endinterface

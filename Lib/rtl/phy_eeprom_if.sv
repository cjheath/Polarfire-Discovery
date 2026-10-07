// phy_eeprom_if.sv
//
// This interface carries one byte read or write of the EEPROM behind an Ethernet
// PHY. The requester pulses
// start for one clock while busy is low. The completer pulses done for one clock when
// the operation ends, with rdata valid for a read and error giving the result.

interface phy_eeprom_if;
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL
  import phy_eeprom_pkg::*;

  logic              start;
  logic              write;
  logic [10:0]       address;
  logic [7:0]        wdata;

  logic              busy;
  logic              done;
  logic [7:0]        rdata;
  phy_eeprom_error_e error;

  modport requester (output start, write, address, wdata,
                     input  busy, done, rdata, error);
  modport completer (input  start, write, address, wdata,
                     output busy, done, rdata, error);

endinterface

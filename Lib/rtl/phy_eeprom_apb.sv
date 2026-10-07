// phy_eeprom_apb.sv
//
// This module gives MSS software the PHY's EEPROM through FIC3, as APB registers on
// a phy_eeprom driver. Every access completes without wait states. An access to an unknown
// or read-only register returns pslverr. Offsets are in bytes:
//
//   0x00 CONTROL  write: bit 0 starts an operation, bit 1 selects a write;
//                 reads as 0. A start while busy is ignored and sets OVERRUN.
//   0x04 ADDRESS  bits 10:0, the EEPROM byte address
//   0x08 WDATA    bits 7:0, the byte to write
//   0x0c STATUS   read only: bit 0 BUSY, bit 1 DONE (set when an operation ends,
//                 cleared by the next start), bits 4:2 ERROR (phy_eeprom_error_e),
//                 bit 5 OVERRUN (cleared by the next accepted start),
//                 bit 6 FABRIC_OWNS_BUS
//   0x10 RDATA    read only: bits 7:0, the byte of the last read
//   0x14 BUS      bit 0 SELECT_FABRIC: 1 gives the MDIO bus to the fabric driver
//
// The write safeguard inputs of the driver are hardware pins. No register unlocks a
// write.

module phy_eeprom_apb (
  input  logic clk_i,
  input  logic rst_ni,
  apb_if.completer apb,
  phy_eeprom_if.requester eeprom,
  input  logic fabric_owns_bus_i,
  output logic select_fabric_o
);

  localparam logic [15:0] ControlOffset = 16'h00;
  localparam logic [15:0] AddressOffset = 16'h04;
  localparam logic [15:0] WdataOffset   = 16'h08;
  localparam logic [15:0] StatusOffset  = 16'h0c;
  localparam logic [15:0] RdataOffset   = 16'h10;
  localparam logic [15:0] BusOffset     = 16'h14;

  logic [10:0] address_q;
  logic [7:0]  wdata_q;
  logic        done_q;
  logic [2:0]  error_q;
  logic        overrun_q;
  logic [7:0]  rdata_q;
  logic        operation_is_write_q;

  logic access_phase;
  logic write_access;
  logic start_requested;

  assign access_phase = apb.psel && apb.penable;
  assign write_access = access_phase && apb.pwrite;

  assign start_requested = write_access && (apb.paddr[15:0] == ControlOffset) && apb.pwdata[0];

  assign eeprom.start   = start_requested && !eeprom.busy;
  assign eeprom.write   = apb.pwdata[1];
  assign eeprom.address = address_q;
  assign eeprom.wdata   = wdata_q;

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      address_q       <= '0;
      wdata_q         <= '0;
      done_q          <= 1'b0;
      error_q         <= '0;
      overrun_q       <= 1'b0;
      rdata_q         <= '0;
      operation_is_write_q <= 1'b0;
      select_fabric_o <= 1'b0;
    end else begin
      if (eeprom.done) begin
        done_q  <= 1'b1;
        error_q <= eeprom.error;
        if (!operation_is_write_q) rdata_q <= eeprom.rdata;
      end
      if (start_requested) begin
        if (eeprom.busy) begin
          overrun_q <= 1'b1;
        end else begin
          overrun_q            <= 1'b0;
          done_q               <= 1'b0;
          operation_is_write_q <= apb.pwdata[1];
        end
      end
      if (write_access) begin
        unique case (apb.paddr[15:0])
          AddressOffset: address_q       <= apb.pwdata[10:0];
          WdataOffset:   wdata_q         <= apb.pwdata[7:0];
          BusOffset:     select_fabric_o <= apb.pwdata[0];
          default: ;
        endcase
      end
    end
  end

  logic known_register;
  logic read_only_register;

  always_comb begin
    known_register     = 1'b1;
    read_only_register = 1'b0;
    apb.prdata         = '0;
    unique case (apb.paddr[15:0])
      ControlOffset: ;
      AddressOffset: apb.prdata = 32'(address_q);
      WdataOffset:   apb.prdata = 32'(wdata_q);
      StatusOffset: begin
        read_only_register = 1'b1;
        apb.prdata = {25'd0, fabric_owns_bus_i, overrun_q, error_q, done_q, eeprom.busy};
      end
      RdataOffset: begin
        read_only_register = 1'b1;
        apb.prdata = 32'(rdata_q);
      end
      BusOffset:     apb.prdata = {31'd0, select_fabric_o};
      default:       known_register = 1'b0;
    endcase
  end

  assign apb.pready  = 1'b1;
  assign apb.pslverr = access_phase && (!known_register || (apb.pwrite && read_only_register));

endmodule

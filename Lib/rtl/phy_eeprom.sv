// phy_eeprom.sv
//
// Reads and writes single bytes of the EEPROM behind a VSC8221 Ethernet PHY, through
// the PHY's extended registers 21E (control) and 22E (data) on page 1 (VSC8221 data
// sheet VMDS-10106, section 19 and registers 21E and 22E). The extended registers are
// reached by writing 1 to register 31, and this module writes 0 back before it lets
// go of the bus. Each operation runs these steps, each one clause 22 access:
//
//   write register 31 = 1                    select page 1
//   read register 21                         keep bits 15:14, wait for ready (bit 11)
//   write register 22 = data                 writes only
//   write register 21 = start access         bit 13, read or write, address
//   read register 21 until ready
//   read register 22                         reads only
//   write register 31 = 0                    back to page 0
//   wait WriteRecoveryClocks                 writes only
//
// The PHY reads its own start-up configuration from this EEPROM, so a write can
// change how the PHY starts. Writes have two safeguards, both hardware inputs:
//   write_enable_i      must be high for any write
//   protect_override_i  must also be high for a write that touches the protected
//                       window, ProtectBytes bytes from ProtectBase
// A refused write returns an error without any bus activity. Both inputs are checked
// again just before the access starts, and a write whose inputs have dropped by then
// returns an error and leaves the EEPROM untouched. The refused write has written
// nothing to the PHY's EEPROM; the data register 22E may already hold its byte.
// The bus is requested for the whole operation. If it is not granted within
// BusWaitClocks the operation returns EepromBusDenied.

module phy_eeprom
  import phy_eeprom_pkg::*;
#(
  parameter logic [4:0]  PhyAddress          = 5'd11,
  parameter int unsigned EepromBytes         = 2048,
  parameter int unsigned ProtectBase         = 0,
  parameter int unsigned ProtectBytes        = 256,
  parameter int unsigned PollLimit           = 64,
  parameter int unsigned BusWaitClocks       = 1_000_000,
  parameter int unsigned WriteRecoveryClocks = 500_000
) (
  input  logic          clk_i,
  input  logic          rst_ni,
  phy_eeprom_if.completer user,
  input  logic          write_enable_i,
  input  logic          protect_override_i,
  mdio_reg_if.requester mdio,
  output logic          bus_request_o,
  input  logic          bus_grant_i
);

  if (EepromBytes > 2048) begin : g_bad_size
    $error("phy_eeprom: register 21E has an 11-bit address, so EepromBytes cannot exceed 2048");
  end

  localparam logic [4:0]  PageRegister     = 5'd31;
  localparam logic [4:0]  ControlRegister  = 5'd21;
  localparam logic [4:0]  DataRegister     = 5'd22;
  localparam int unsigned ReadyBit         = 11;
  localparam int unsigned WaitBits         = $clog2(BusWaitClocks + WriteRecoveryClocks + 2);

  typedef enum logic [3:0] {
    StIdle,
    StWaitGrant,
    StPageOn,
    StReadControl,
    StWriteData,
    StGuard,
    StStartAccess,
    StPollReady,
    StReadData,
    StPageOff,
    StRelease,
    StRecovery,
    StDone
  } state_e;

  state_e            state_q;
  logic              request_pending_q;  // a register access has been started in this step
  logic              write_q;
  logic [10:0]       address_q;
  logic [7:0]        wdata_q;
  logic [7:0]        rdata_q;
  logic [15:14]      mode_bits_q;
  logic [$clog2(PollLimit + 1)-1:0] polls_q;
  logic [WaitBits-1:0] wait_clocks_q;
  phy_eeprom_error_e error_q;
  logic              page_is_on_q;

  function automatic logic in_protected_window(input logic [10:0] address);
    return (int'(address) >= int'(ProtectBase)) &&
           (int'(address) < int'(ProtectBase) + int'(ProtectBytes));
  endfunction

  function automatic logic write_allowed(input logic [10:0] address);
    return write_enable_i && (!in_protected_window(address) || protect_override_i);
  endfunction

  // Each step issues one register access, described by these signals.
  logic        issue_write;
  logic [4:0]  issue_register;
  logic [15:0] issue_data;

  always_comb begin
    issue_write    = 1'b1;
    issue_register = PageRegister;
    issue_data     = 16'h0001;
    unique case (state_q)
      StPageOn:      begin issue_write = 1'b1; issue_register = PageRegister;    issue_data = 16'h0001; end
      StReadControl: begin issue_write = 1'b0; issue_register = ControlRegister; issue_data = 16'h0000; end
      StWriteData:   begin issue_write = 1'b1; issue_register = DataRegister;    issue_data = {8'h00, wdata_q}; end
      StStartAccess: begin
        issue_write    = 1'b1;
        issue_register = ControlRegister;
        issue_data     = {mode_bits_q, 1'b1, ~write_q, 1'b0, address_q};
      end
      StPollReady:   begin issue_write = 1'b0; issue_register = ControlRegister; issue_data = 16'h0000; end
      StReadData:    begin issue_write = 1'b0; issue_register = DataRegister;    issue_data = 16'h0000; end
      StPageOff:     begin issue_write = 1'b1; issue_register = PageRegister;    issue_data = 16'h0000; end
      default: ;
    endcase
  end

  logic step_issues_access;
  assign step_issues_access = (state_q == StPageOn) || (state_q == StReadControl) ||
                              (state_q == StWriteData) || (state_q == StStartAccess) ||
                              (state_q == StPollReady) || (state_q == StReadData) ||
                              (state_q == StPageOff);

  assign mdio.start    = step_issues_access && !request_pending_q;
  assign mdio.write    = issue_write;
  assign mdio.phy_addr = PhyAddress;
  assign mdio.reg_addr = issue_register;
  assign mdio.wdata    = issue_data;

  assign bus_request_o = (state_q != StIdle) && (state_q != StRelease) &&
                         (state_q != StRecovery) && (state_q != StDone);

  assign user.busy  = (state_q != StIdle);
  assign user.done  = (state_q == StDone);
  assign user.rdata = rdata_q;
  assign user.error = error_q;

  logic ready_bit;
  assign ready_bit = mdio.rdata[ReadyBit];

  // The step to take after an error: restore page 0 if page 1 was selected.
  state_e after_error;
  assign after_error = page_is_on_q ? StPageOff : StRelease;

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      state_q           <= StIdle;
      request_pending_q <= 1'b0;
      write_q           <= 1'b0;
      address_q         <= '0;
      wdata_q           <= '0;
      rdata_q           <= '0;
      mode_bits_q       <= '0;
      polls_q           <= '0;
      wait_clocks_q     <= '0;
      error_q           <= EepromOk;
      page_is_on_q      <= 1'b0;
    end else begin
      if (step_issues_access && !request_pending_q) begin
        request_pending_q <= 1'b1;
      end

      unique case (state_q)
        StIdle: begin
          if (user.start) begin
            write_q       <= user.write;
            address_q     <= user.address;
            wdata_q       <= user.wdata;
            polls_q       <= '0;
            wait_clocks_q <= '0;
            page_is_on_q  <= 1'b0;
            error_q       <= EepromOk;
            if (int'(user.address) >= int'(EepromBytes)) begin
              error_q <= EepromAddressRange;
              state_q <= StDone;
            end else if (user.write && !write_enable_i) begin
              error_q <= EepromWriteLocked;
              state_q <= StDone;
            end else if (user.write && !write_allowed(user.address)) begin
              error_q <= EepromWriteProtected;
              state_q <= StDone;
            end else begin
              state_q <= StWaitGrant;
            end
          end
        end

        StWaitGrant: begin
          if (bus_grant_i) begin
            wait_clocks_q <= '0;
            state_q       <= StPageOn;
          end else if (wait_clocks_q == WaitBits'(BusWaitClocks)) begin
            error_q <= EepromBusDenied;
            state_q <= StDone;
          end else begin
            wait_clocks_q <= wait_clocks_q + 1'b1;
          end
        end

        StPageOn: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            if (mdio.no_response) begin
              error_q <= EepromNoPhy;
              state_q <= StRelease;
            end else begin
              page_is_on_q <= 1'b1;
              state_q      <= StReadControl;
            end
          end
        end

        StReadControl: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            mode_bits_q       <= mdio.rdata[15:14];
            if (mdio.no_response) begin
              error_q <= EepromNoPhy;
              state_q <= after_error;
            end else if (ready_bit) begin
              polls_q <= '0;
              state_q <= write_q ? StWriteData : StGuard;
            end else if (polls_q == ($bits(polls_q))'(PollLimit)) begin
              error_q <= EepromPhyTimeout;
              state_q <= after_error;
            end else begin
              polls_q <= polls_q + 1'b1;
            end
          end
        end

        StWriteData: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            state_q           <= StGuard;
          end
        end

        StGuard: begin
          if (write_q && !write_allowed(address_q)) begin
            error_q <= write_enable_i ? EepromWriteProtected : EepromWriteLocked;
            state_q <= after_error;
          end else begin
            state_q <= StStartAccess;
          end
        end

        StStartAccess: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            polls_q           <= '0;
            state_q           <= mdio.no_response ? after_error : StPollReady;
          end
        end

        StPollReady: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            if (mdio.no_response) begin
              error_q <= EepromNoPhy;
              state_q <= after_error;
            end else if (ready_bit) begin
              state_q <= write_q ? StPageOff : StReadData;
            end else if (polls_q == ($bits(polls_q))'(PollLimit)) begin
              error_q <= EepromPhyTimeout;
              state_q <= after_error;
            end else begin
              polls_q <= polls_q + 1'b1;
            end
          end
        end

        StReadData: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            if (mdio.no_response) begin
              error_q <= EepromNoPhy;
            end else begin
              rdata_q <= mdio.rdata[15:8];
            end
            state_q <= StPageOff;
          end
        end

        StPageOff: begin
          if (mdio.done) begin
            request_pending_q <= 1'b0;
            page_is_on_q      <= 1'b0;
            state_q           <= StRelease;
          end
        end

        StRelease: begin
          wait_clocks_q <= '0;
          state_q       <= (write_q && error_q == EepromOk) ? StRecovery : StDone;
        end

        StRecovery: begin
          if (wait_clocks_q == WaitBits'(WriteRecoveryClocks)) begin
            state_q <= StDone;
          end else begin
            wait_clocks_q <= wait_clocks_q + 1'b1;
          end
        end

        StDone: begin
          state_q <= StIdle;
        end

        default: state_q <= StIdle;
      endcase
    end
  end

endmodule

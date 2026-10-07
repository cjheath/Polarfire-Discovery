// phy_eeprom_apb_tb.sv  (test)
//
// This test drives phy_eeprom_apb through its APB registers, on the same chain as
// phy_eeprom_tb: phy_eeprom, mdio_master, mdio_owner_mux and the bit-level PHY model.
// It stops with $fatal on the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module phy_eeprom_apb_tb;
  import phy_eeprom_pkg::*;

  localparam logic [15:0] ControlOffset = 16'h00;
  localparam logic [15:0] AddressOffset = 16'h04;
  localparam logic [15:0] WdataOffset   = 16'h08;
  localparam logic [15:0] StatusOffset  = 16'h0c;
  localparam logic [15:0] RdataOffset   = 16'h10;
  localparam logic [15:0] BusOffset     = 16'h14;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  int unsigned checks = 0;

  task automatic expect_equal(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: %s: got %h, want %h at %0t", what, got, want, $time);
  endtask

  function automatic logic [7:0] pattern(input int unsigned address);
    return 8'(address * 7 + 3);
  endfunction

  mdio_if       fabric_mdio ();
  mdio_if       mss_mdio ();
  mdio_if       pads ();
  mdio_reg_if   fabric_reg ();
  mdio_reg_if   mss_reg ();
  phy_eeprom_if eeprom ();
  apb_if        apb ();

  logic fabric_request;
  logic fabric_grant;
  logic select_fabric;
  logic write_enable = 1'b0;
  logic protect_override = 1'b0;
  logic model_oe;
  logic model_o;

  assign pads.mdio_i = pads.mdio_oe ? pads.mdio_o : (model_oe ? model_o : 1'b1);

  mdio_master #(.HalfPeriodClocks(4)) u_fabric_master (
    .clk_i(clk), .rst_ni(rst_n), .access(fabric_reg), .mdio(fabric_mdio));

  // Nothing drives the MSS side in this test.
  mdio_master #(.HalfPeriodClocks(4)) u_mss_master (
    .clk_i(clk), .rst_ni(rst_n), .access(mss_reg), .mdio(mss_mdio));

  mdio_owner_mux u_mux (
    .clk_i(clk), .rst_ni(rst_n), .fabric(fabric_mdio), .mss(mss_mdio), .pads(pads),
    .fabric_request_i(fabric_request), .select_fabric_i(select_fabric),
    .fabric_grant_o(fabric_grant));

  phy_eeprom #(
    .PhyAddress(5'd11), .EepromBytes(2000), .ProtectBase(0), .ProtectBytes(256),
    .PollLimit(8), .BusWaitClocks(300), .WriteRecoveryClocks(100)
  ) u_eeprom (
    .clk_i(clk), .rst_ni(rst_n), .user(eeprom), .write_enable_i(write_enable),
    .protect_override_i(protect_override), .mdio(fabric_reg),
    .bus_request_o(fabric_request), .bus_grant_i(fabric_grant));

  model_vsc8221_smi #(.PhyAddress(5'd11), .BusyClocks(10), .WriteRecoveryClocks(100)) u_phy (
    .clk_i(clk), .mdc_i(pads.mdc), .mdio_i(pads.mdio_i), .mdio_o(model_o), .mdio_oe(model_oe),
    .phy_present_i(1'b1), .never_ready_i(1'b0));

  logic fabric_owns;
  assign fabric_owns = fabric_grant;

  phy_eeprom_apb u_apb (
    .clk_i(clk), .rst_ni(rst_n), .apb(apb), .eeprom(eeprom),
    .fabric_owns_bus_i(fabric_owns), .select_fabric_o(select_fabric));

  // ---- APB master -------------------------------------------------------------
  logic [31:0] read_value;
  logic        read_error;

  task automatic apb_access(input logic write, input logic [15:0] address, input logic [31:0] data);
    @(posedge clk);
    #1;
    apb.paddr = address; apb.pwrite = write; apb.pwdata = data; apb.psel = 1'b1; apb.penable = 1'b0;
    @(posedge clk);
    #1;
    apb.penable = 1'b1;
    @(posedge clk);
    // Sampled in the access phase, at the clock that ends it.
    read_value = apb.prdata;
    read_error = apb.pslverr;
    #1;
    apb.psel = 1'b0; apb.penable = 1'b0;
  endtask

  task automatic apb_write(input logic [15:0] address, input logic [31:0] data);
    apb_access(1'b1, address, data);
  endtask

  task automatic apb_read(input logic [15:0] address);
    apb_access(1'b0, address, 32'h0);
  endtask

  task automatic wait_for_done();
    for (int i = 0; i < 100000; i++) begin
      apb_read(StatusOffset);
      if (read_value[1]) return;
    end
    $fatal(1, "FAIL: operation never finished");
  endtask

  function automatic logic [2:0] error_of(input logic [31:0] status);
    return status[4:2];
  endfunction

  // ---- tests ------------------------------------------------------------------
  task automatic test_registers_and_errors();
    apb_read(StatusOffset);
    expect_equal("status after reset", read_value, 0);
    apb_read(BusOffset);
    expect_equal("MSS owns the bus after reset", read_value, 0);
    apb_read(ControlOffset);
    expect_equal("control reads as 0", read_value, 0);
    expect_equal("no error on a valid read", read_error, 0);

    apb_write(AddressOffset, 32'hffff_f7ff);
    apb_read(AddressOffset);
    expect_equal("address keeps 11 bits", read_value, 32'h7ff);
    apb_write(AddressOffset, 32'd0);

    apb_read(16'h20);
    expect_equal("unknown register is an error", read_error, 1);
    apb_write(StatusOffset, 32'h1);
    expect_equal("writing status is an error", read_error, 1);
    apb_write(RdataOffset, 32'h1);
    expect_equal("writing rdata is an error", read_error, 1);
    apb_write(16'h30, 32'h1);
    expect_equal("writing an unknown register is an error", read_error, 1);
  endtask

  task automatic test_bus_denied_then_read();
    apb_write(AddressOffset, 32'd291);
    apb_write(ControlOffset, 32'h1);
    wait_for_done();
    expect_equal("bus denied while the MSS owns it", error_of(read_value), EepromBusDenied);
    expect_equal("denied: not busy", read_value[0], 0);
    expect_equal("denied: fabric does not own", read_value[6], 0);

    apb_write(BusOffset, 32'h1);
    apb_read(BusOffset);
    expect_equal("select_fabric reads back", read_value, 1);
    apb_write(ControlOffset, 32'h1);
    apb_read(StatusOffset);
    expect_equal("start clears done", read_value[1], 0);
    wait_for_done();
    expect_equal("read finished without error", error_of(read_value), EepromOk);
    apb_read(RdataOffset);
    expect_equal("read data", read_value, pattern(291));
  endtask

  task automatic test_safeguard_and_overrun();
    write_enable = 1'b0;
    apb_write(AddressOffset, 32'd1200);
    apb_write(WdataOffset, 32'h42);
    apb_write(ControlOffset, 32'h3);
    wait_for_done();
    expect_equal("locked write", error_of(read_value), EepromWriteLocked);
    expect_equal("locked write did not land", u_phy.eeprom[1200], pattern(1200));

    write_enable = 1'b1;
    apb_write(AddressOffset, 32'd5);
    apb_write(ControlOffset, 32'h3);
    wait_for_done();
    expect_equal("protected write", error_of(read_value), EepromWriteProtected);

    apb_write(AddressOffset, 32'd1200);
    apb_write(ControlOffset, 32'h3);
    apb_read(StatusOffset);
    expect_equal("busy during a write", read_value[0], 1);
    expect_equal("fabric owns the bus during the write", read_value[6], 1);
    apb_write(ControlOffset, 32'h1);
    apb_read(StatusOffset);
    expect_equal("start while busy sets overrun", read_value[5], 1);
    wait_for_done();
    expect_equal("the first write still finished", error_of(read_value), EepromOk);
    expect_equal("write landed", u_phy.eeprom[1200], 8'h42);
    expect_equal("overrun stays set until the next start", read_value[5], 1);

    apb_write(ControlOffset, 32'h1);
    apb_read(StatusOffset);
    expect_equal("accepted start clears overrun", read_value[5], 0);
    wait_for_done();
    apb_read(RdataOffset);
    expect_equal("read back the written byte", read_value, 32'h42);
    expect_equal("no model errors", u_phy.errors, 0);
    write_enable = 1'b0;
  endtask

  initial begin
    apb.paddr = '0; apb.psel = 1'b0; apb.penable = 1'b0; apb.pwrite = 1'b0; apb.pwdata = '0;
    repeat (5) @(posedge clk);
    #1 rst_n = 1'b1;
    repeat (3) @(posedge clk);

    test_registers_and_errors();
    test_bus_denied_then_read();
    test_safeguard_and_overrun();

    $display("%0d checks", checks);
    $display("PASS");
    $finish;
  end

endmodule

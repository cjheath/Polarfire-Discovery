// phy_eeprom_tb.sv  (test)
//
// This test runs phy_eeprom, mdio_master and mdio_owner_mux against the bit-level PHY
// model, with a second mdio_master standing in for the MSS Ethernet controller. It checks reads,
// writes, the write safeguards, bus ownership, timeouts and a PHY that does not answer.
// It stops with $fatal on the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module phy_eeprom_tb;
  import phy_eeprom_pkg::*;

  localparam int unsigned EepromBytes     = 2000;
  localparam int unsigned ProtectBase     = 0;
  localparam int unsigned ProtectBytes    = 256;
  localparam int unsigned BusyClocks      = 40;
  localparam int unsigned RecoveryClocks  = 5000;
  localparam int unsigned PollLimit       = 8;
  localparam int unsigned BusWaitClocks   = 2000;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  int unsigned checks = 0;

  task automatic expect_equal(input string what, input logic [31:0] got, input logic [31:0] want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: %s: got %h, want %h at %0t", what, got, want, $time);
  endtask

  // The model's initial EEPROM contents.
  function automatic logic [7:0] pattern(input int unsigned address);
    return 8'(address * 7 + 3);
  endfunction

  // ---- buses ----------------------------------------------------------------
  mdio_if      fabric_mdio ();
  mdio_if      mss_mdio ();
  mdio_if      pads ();
  mdio_reg_if  fabric_reg ();
  mdio_reg_if  mss_reg ();
  phy_eeprom_if user ();

  logic fabric_request;
  logic fabric_grant;
  logic select_fabric = 1'b1;
  logic write_enable = 1'b0;
  logic protect_override = 1'b0;
  logic phy_present = 1'b1;
  logic never_ready = 1'b0;

  logic model_oe;
  logic model_o;
  assign pads.mdio_i = pads.mdio_oe ? pads.mdio_o : (model_oe ? model_o : 1'b1);

  int unsigned contention = 0;
  always @(posedge clk) if (pads.mdio_oe && model_oe) contention++;

  int unsigned pad_mdc_edges = 0;
  always @(posedge pads.mdc) pad_mdc_edges++;

  mdio_master #(.HalfPeriodClocks(4)) u_fabric_master (
    .clk_i(clk), .rst_ni(rst_n), .access(fabric_reg), .mdio(fabric_mdio));

  mdio_master #(.HalfPeriodClocks(4)) u_mss_master (
    .clk_i(clk), .rst_ni(rst_n), .access(mss_reg), .mdio(mss_mdio));

  mdio_owner_mux u_mux (
    .clk_i(clk), .rst_ni(rst_n), .fabric(fabric_mdio), .mss(mss_mdio), .pads(pads),
    .fabric_request_i(fabric_request), .select_fabric_i(select_fabric),
    .fabric_grant_o(fabric_grant));

  phy_eeprom #(
    .PhyAddress(5'd11), .EepromBytes(EepromBytes), .ProtectBase(ProtectBase),
    .ProtectBytes(ProtectBytes), .PollLimit(PollLimit), .BusWaitClocks(BusWaitClocks),
    .WriteRecoveryClocks(RecoveryClocks)
  ) u_dut (
    .clk_i(clk), .rst_ni(rst_n), .user(user), .write_enable_i(write_enable),
    .protect_override_i(protect_override), .mdio(fabric_reg),
    .bus_request_o(fabric_request), .bus_grant_i(fabric_grant));

  model_vsc8221_smi #(
    .PhyAddress(5'd11), .BusyClocks(BusyClocks), .WriteRecoveryClocks(RecoveryClocks)
  ) u_phy (
    .clk_i(clk), .mdc_i(pads.mdc), .mdio_i(pads.mdio_i), .mdio_o(model_o), .mdio_oe(model_oe),
    .phy_present_i(phy_present), .never_ready_i(never_ready));

  // ---- helpers ----------------------------------------------------------------
  task automatic eeprom_op(input logic write, input logic [10:0] address, input logic [7:0] wdata,
                           output logic [7:0] rdata, output phy_eeprom_error_e error);
    @(posedge clk);
    #1;
    user.write   = write;
    user.address = address;
    user.wdata   = wdata;
    user.start   = 1'b1;
    @(posedge clk);
    #1;
    user.start = 1'b0;
    while (!user.done) @(posedge clk);
    rdata = user.rdata;
    error = user.error;
    #1;
    @(posedge clk);
    #1;
    expect_equal("busy drops after done", user.busy, 0);
  endtask

  task automatic mss_read(input logic [4:0] reg_addr, output logic [15:0] value, output logic no_response);
    @(posedge clk);
    #1;
    mss_reg.write    = 1'b0;
    mss_reg.phy_addr = 5'd11;
    mss_reg.reg_addr = reg_addr;
    mss_reg.wdata    = '0;
    mss_reg.start    = 1'b1;
    @(posedge clk);
    #1;
    mss_reg.start = 1'b0;
    while (!mss_reg.done) @(posedge clk);
    value       = mss_reg.rdata;
    no_response = mss_reg.no_response;
    #1;
    @(posedge clk);
    #1;
  endtask

  logic [7:0]        rd;
  phy_eeprom_error_e err;
  logic [15:0]       word;
  logic              none;

  // ---- tests ----------------------------------------------------------------
  int unsigned probe_addresses [6] = '{0, 1, 255, 256, 1024, 1999};

  task automatic test_reads();
    for (int i = 0; i < 6; i++) begin
      automatic int unsigned address = probe_addresses[i];
      eeprom_op(1'b0, 11'(address), 8'h00, rd, err);
      expect_equal("read error", err, EepromOk);
      expect_equal("read data", rd, pattern(address));
    end
    expect_equal("page 0 is restored", u_phy.page_is_one, 0);
    expect_equal("bus is released", fabric_request, 0);
    expect_equal("no model errors so far", u_phy.errors, 0);
    expect_equal("no contention", contention, 0);
  endtask

  task automatic test_ready_is_polled();
    int unsigned polls_before;
    polls_before = u_phy.ready_polls;
    eeprom_op(1'b0, 11'd777, 8'h00, rd, err);
    expect_equal("read after busy", rd, pattern(777));
    if (u_phy.ready_polls - polls_before < 3) $fatal(1, "FAIL: ready was not polled (%0d reads)", u_phy.ready_polls - polls_before);
    checks++;
  endtask

  task automatic test_write_locked();
    int unsigned frames_before;
    int unsigned edges_before;
    int unsigned writes_before;
    frames_before = u_phy.frames;
    edges_before  = pad_mdc_edges;
    writes_before = u_phy.eeprom_writes;
    write_enable = 1'b0;
    eeprom_op(1'b1, 11'd1000, 8'h5a, rd, err);
    expect_equal("locked write error", err, EepromWriteLocked);
    expect_equal("locked write sends no frame", u_phy.frames, frames_before);
    expect_equal("locked write moves no clock", pad_mdc_edges, edges_before);
    expect_equal("locked write changes nothing", u_phy.eeprom_writes, writes_before);
    expect_equal("locked write byte", u_phy.eeprom[1000], pattern(1000));
  endtask

  task automatic test_write_and_recovery();
    write_enable = 1'b1;
    eeprom_op(1'b1, 11'd1000, 8'h5a, rd, err);
    expect_equal("write error", err, EepromOk);
    expect_equal("written byte", u_phy.eeprom[1000], 8'h5a);
    expect_equal("one write", u_phy.eeprom_writes, 1);
    eeprom_op(1'b0, 11'd1000, 8'h00, rd, err);
    expect_equal("read back", rd, 8'h5a);
    eeprom_op(1'b1, 11'd1001, 8'hc3, rd, err);
    eeprom_op(1'b1, 11'd1002, 8'h3c, rd, err);
    expect_equal("back-to-back writes", {u_phy.eeprom[1001], u_phy.eeprom[1002]}, 16'hc33c);
    expect_equal("page 0 after writes", u_phy.page_is_one, 0);
    expect_equal("no model errors", u_phy.errors, 0);
    write_enable = 1'b0;
  endtask

  task automatic test_protected_window();
    int unsigned frames_before;
    frames_before = u_phy.frames;
    write_enable     = 1'b1;
    protect_override = 1'b0;
    eeprom_op(1'b1, 11'd10, 8'h77, rd, err);
    expect_equal("protected write error", err, EepromWriteProtected);
    expect_equal("protected write sends no frame", u_phy.frames, frames_before);
    eeprom_op(1'b1, 11'd255, 8'h77, rd, err);
    expect_equal("last protected byte", err, EepromWriteProtected);
    eeprom_op(1'b1, 11'd256, 8'h78, rd, err);
    expect_equal("first byte past the window", err, EepromOk);
    expect_equal("past-window write landed", u_phy.eeprom[256], 8'h78);
    protect_override = 1'b1;
    eeprom_op(1'b1, 11'd10, 8'h77, rd, err);
    expect_equal("override error", err, EepromOk);
    expect_equal("override write landed", u_phy.eeprom[10], 8'h77);
    protect_override = 1'b0;
    write_enable     = 1'b0;
    eeprom_op(1'b1, 11'd10, 8'h11, rd, err);
    expect_equal("override alone does not unlock", err, EepromWriteLocked);
    protect_override = 1'b1;
    eeprom_op(1'b1, 11'd10, 8'h11, rd, err);
    expect_equal("override without enable", err, EepromWriteLocked);
    expect_equal("byte unchanged", u_phy.eeprom[10], 8'h77);
    protect_override = 1'b0;
  endtask

  task automatic test_address_range();
    int unsigned frames_before;
    frames_before = u_phy.frames;
    eeprom_op(1'b0, 11'd2000, 8'h00, rd, err);
    expect_equal("read past the end", err, EepromAddressRange);
    write_enable = 1'b1;
    eeprom_op(1'b1, 11'd2047, 8'h01, rd, err);
    expect_equal("write past the end", err, EepromAddressRange);
    write_enable = 1'b0;
    expect_equal("range errors send no frame", u_phy.frames, frames_before);
  endtask

  task automatic test_enable_drops_midway();
    int unsigned frames_at_start;
    int unsigned writes_before;
    frames_at_start = u_phy.frames;
    writes_before   = u_phy.eeprom_writes;
    write_enable    = 1'b1;
    @(posedge clk);
    #1;
    user.write = 1'b1; user.address = 11'd1500; user.wdata = 8'hee; user.start = 1'b1;
    @(posedge clk);
    #1;
    user.start = 1'b0;
    // The frames so far: page on, read control, write data. Drop the enable after the third.
    wait (u_phy.frames == frames_at_start + 3);
    write_enable = 1'b0;
    while (!user.done) @(posedge clk);
    expect_equal("dropped enable error", user.error, EepromWriteLocked);
    expect_equal("dropped enable: no EEPROM write", u_phy.eeprom_writes, writes_before);
    expect_equal("dropped enable: byte unchanged", u_phy.eeprom[1500], pattern(1500));
    @(posedge clk);
    #1;
    expect_equal("dropped enable: page 0 restored", u_phy.page_is_one, 0);
    expect_equal("dropped enable: bus released", fabric_request, 0);
    expect_equal("no model errors", u_phy.errors, 0);
  endtask

  task automatic test_bus_denied_and_shared();
    int unsigned frames_before;
    select_fabric = 1'b0;
    frames_before = u_phy.frames;
    eeprom_op(1'b0, 11'd5, 8'h00, rd, err);
    expect_equal("bus denied", err, EepromBusDenied);
    expect_equal("bus denied sends no frame", u_phy.frames, frames_before);
    mss_read(5'd2, word, none);
    expect_equal("MSS reads while it owns the bus", word, 16'h1002);
    expect_equal("MSS read is answered", none, 0);

    // The fabric operation holds the bus even when select_fabric drops, and the MSS sees an idle bus.
    select_fabric = 1'b1;
    frames_before = u_phy.frames;
    fork
      eeprom_op(1'b0, 11'd9, 8'h00, rd, err);
      begin
        wait (u_phy.frames == frames_before + 1);
        select_fabric = 1'b0;
        mss_read(5'd2, word, none);
      end
    join
    expect_equal("fabric operation completes", err, EepromOk);
    expect_equal("fabric read data", rd, pattern(9));
    expect_equal("MSS gets no answer while the fabric holds the bus", none, 1);
    expect_equal("MSS read of an idle bus is all ones", word, 16'hffff);
    mss_read(5'd2, word, none);
    expect_equal("MSS owns the bus again", word, 16'h1002);
    expect_equal("MSS answered again", none, 0);
    expect_equal("no model errors", u_phy.errors, 0);
    expect_equal("no contention", contention, 0);
    select_fabric = 1'b1;
  endtask

  task automatic test_phy_never_ready();
    never_ready = 1'b1;
    eeprom_op(1'b0, 11'd20, 8'h00, rd, err);
    expect_equal("never ready", err, EepromPhyTimeout);
    expect_equal("timeout restores page 0", u_phy.page_is_one, 0);
    expect_equal("timeout releases the bus", fabric_request, 0);
    never_ready = 1'b0;
    eeprom_op(1'b0, 11'd20, 8'h00, rd, err);
    expect_equal("works again", err, EepromOk);
    expect_equal("data again", rd, pattern(20));
  endtask

  task automatic test_no_phy();
    phy_present = 1'b0;
    eeprom_op(1'b0, 11'd20, 8'h00, rd, err);
    expect_equal("no PHY", err, EepromNoPhy);
    expect_equal("no PHY: bus released", fabric_request, 0);
    phy_present = 1'b1;
    eeprom_op(1'b0, 11'd20, 8'h00, rd, err);
    expect_equal("PHY back", err, EepromOk);
    expect_equal("no model errors", u_phy.errors, 0);
  endtask

  task automatic test_random_mix();
    logic [7:0]  shadow [2048];
    logic        enable;
    logic        override;
    logic [10:0] address;
    logic [7:0]  data;
    logic        write;
    phy_eeprom_error_e want;
    int unsigned writes_expected;
    for (int i = 0; i < 2048; i++) shadow[i] = u_phy.eeprom[i];
    writes_expected = u_phy.eeprom_writes;
    for (int n = 0; n < 250; n++) begin
      write    = ($urandom_range(0, 2) != 0);
      enable   = ($urandom_range(0, 1) == 1);
      override = ($urandom_range(0, 1) == 1);
      address  = ($urandom_range(0, 9) == 0) ? 11'($urandom_range(1990, 2047)) : 11'($urandom_range(0, 1999));
      if ($urandom_range(0, 3) == 0) address = 11'($urandom_range(0, 270));
      data     = 8'($urandom());
      write_enable     = enable;
      protect_override = override;
      want = EepromOk;
      if (int'(address) >= EepromBytes) want = EepromAddressRange;
      else if (write && !enable) want = EepromWriteLocked;
      else if (write && int'(address) >= ProtectBase && int'(address) < ProtectBase + ProtectBytes && !override)
        want = EepromWriteProtected;
      eeprom_op(write, address, data, rd, err);
      expect_equal("random error code", err, want);
      if (want == EepromOk) begin
        if (write) begin
          shadow[address] = data;
          writes_expected++;
        end else begin
          expect_equal("random read", rd, shadow[address]);
        end
      end
    end
    write_enable     = 1'b0;
    protect_override = 1'b0;
    for (int i = 0; i < 2048; i++) expect_equal("final memory", u_phy.eeprom[i], shadow[i]);
    expect_equal("write count", u_phy.eeprom_writes, writes_expected);
    expect_equal("no model errors at the end", u_phy.errors, 0);
    expect_equal("no contention at the end", contention, 0);
  endtask

  initial begin
    user.start   = 1'b0;
    user.write   = 1'b0;
    user.address = '0;
    user.wdata   = '0;
    mss_reg.start    = 1'b0;
    mss_reg.write    = 1'b0;
    mss_reg.phy_addr = '0;
    mss_reg.reg_addr = '0;
    mss_reg.wdata    = '0;
    repeat (5) @(posedge clk);
    #1 rst_n = 1'b1;
    repeat (5) @(posedge clk);

    test_reads();
    test_ready_is_polled();
    test_write_locked();
    test_write_and_recovery();
    test_protected_window();
    test_address_range();
    test_enable_drops_midway();
    test_bus_denied_and_shared();
    test_phy_never_ready();
    test_no_phy();
    test_random_mix();

    $display("%0d checks", checks);
    $display("PASS");
    $finish;
  end

endmodule

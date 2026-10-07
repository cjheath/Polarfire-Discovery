// headers_tb.sv  (test)
//
// This test checks that, in the mikroBUS and Raspberry Pi header adapters and pad
// modules, each signal of an spi_if, i2c_if or uart_if reaches the pad it should and
// each input pad reaches the right place. The Raspberry Pi side runs twice: with the pins the Discovery Kit
// gives the fabric, and with all 28. It stops with $fatal on the first difference.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module headers_tb;
  import rpi_header_pkg::*;

  int unsigned checks = 0;

  task automatic expect_equal(input string what, input logic [63:0] got, input logic [63:0] want);
    checks++;
    if (got !== want) $fatal(1, "FAIL: %s: got %h, want %h at %0t", what, got, want, $time);
  endtask

  // ==========================================================================
  // mikroBUS
  // ==========================================================================
  spi_if #(.NumSelects(1)) mb_spi ();
  i2c_if                   mb_i2c ();
  uart_if                  mb_uart ();
  mikrobus_if              socket ();

  mikrobus_spi  u_mb_spi  (.spi(mb_spi),   .socket(socket));
  mikrobus_i2c  u_mb_i2c  (.i2c(mb_i2c),   .socket(socket));
  mikrobus_uart u_mb_uart (.uart(mb_uart), .socket(socket));

  logic an_pad, miso_pad, int_pad, rx_pad;
  logic rst_pad, cs_pad, sck_pad, mosi_pad, pwm_pad, tx_pad;
  tri1  scl_pad;
  tri1  sda_pad;
  logic scl_pull_low = 1'b0;
  logic sda_pull_low = 1'b0;
  assign scl_pad = scl_pull_low ? 1'b0 : 1'bz;
  assign sda_pad = sda_pull_low ? 1'b0 : 1'bz;

  mikrobus_pads u_mb_pads (
    .socket(socket), .an_pad_i(an_pad), .rst_pad_o(rst_pad), .cs_pad_o(cs_pad), .sck_pad_o(sck_pad),
    .miso_pad_i(miso_pad), .mosi_pad_o(mosi_pad), .pwm_pad_o(pwm_pad), .int_pad_i(int_pad),
    .rx_pad_i(rx_pad), .tx_pad_o(tx_pad), .scl_pad_io(scl_pad), .sda_pad_io(sda_pad));

  task automatic test_mikrobus();
    for (int n = 0; n < 64; n++) begin
      mb_spi.sclk = n[0]; mb_spi.mosi = n[1]; mb_spi.cs_n = n[2];
      mb_uart.txd = n[3];
      socket.rst = n[4]; socket.pwm = n[5];
      miso_pad = n[1]; rx_pad = n[2]; an_pad = n[3]; int_pad = n[4];
      #1;
      expect_equal("sck", sck_pad, n[0]);
      expect_equal("mosi", mosi_pad, n[1]);
      expect_equal("cs", cs_pad, n[2]);
      expect_equal("tx", tx_pad, n[3]);
      expect_equal("rst", rst_pad, n[4]);
      expect_equal("pwm", pwm_pad, n[5]);
      expect_equal("miso", mb_spi.miso, n[1]);
      expect_equal("rx", mb_uart.rxd, n[2]);
      expect_equal("an", socket.an, n[3]);
      expect_equal("irq", socket.irq, n[4]);
    end
    // I2C lines are open drain, with pull-ups.
    mb_i2c.scl_oe = 1'b0; mb_i2c.scl_o = 1'b0; mb_i2c.sda_oe = 1'b0; mb_i2c.sda_o = 1'b0;
    #1;
    expect_equal("released lines float high", {scl_pad, sda_pad, mb_i2c.scl_i, mb_i2c.sda_i}, 4'b1111);
    mb_i2c.sda_oe = 1'b1;
    #1;
    expect_equal("sda pulled low", {sda_pad, mb_i2c.sda_i, scl_pad}, 3'b001);
    mb_i2c.sda_o = 1'b1;
    #1;
    expect_equal("oe with o high releases sda", sda_pad, 1);
    mb_i2c.scl_oe = 1'b1;
    #1;
    expect_equal("scl pulled low", {scl_pad, mb_i2c.scl_i}, 2'b00);
    expect_equal("sda unaffected", sda_pad, 1);
    mb_i2c.scl_oe = 1'b0;
    sda_pull_low = 1'b1;
    #1;
    expect_equal("another device pulls sda low", {mb_i2c.sda_i, mb_i2c.scl_i}, 2'b01);
    sda_pull_low = 1'b0;
  endtask

  // ==========================================================================
  // Raspberry Pi header
  // ==========================================================================
  // A board that gives the fabric 21 of the 28 pins (GPIO2 to GPIO6 and GPIO12 to GPIO27).
  localparam logic [27:0] RpiFabricOwned = 28'hffff07c;
  localparam logic [27:0] AllOwned = '1;
  localparam int unsigned DiscoveryPads = $countones(RpiFabricOwned);

  // The pad index of a pin: the number of owned pins below it.
  function automatic int unsigned pad_index(input logic [27:0] owned, input int unsigned pin);
    return $countones(owned & ((28'd1 << pin) - 28'd1));
  endfunction

  // ---- the Discovery Kit's pins: I2C 1, SPI 1 (three chip selects), UART0 -------------
  rpi_header_if     hdr_d ();
  i2c_if            d_i2c ();
  spi_if #(.NumSelects(3)) d_spi ();
  uart_if           d_uart ();

  logic [27:0] d_i2c_o, d_i2c_oe, d_spi_o, d_spi_oe, d_uart_o, d_uart_oe;

  rpi_header_i2c  #(.Owned(RpiFabricOwned), .Bus(1))                  u_d_i2c  (
    .gpio_i(hdr_d.gpio_i), .gpio_o(d_i2c_o), .gpio_oe(d_i2c_oe), .i2c(d_i2c));
  rpi_header_spi  #(.Owned(RpiFabricOwned), .Port(1), .Selects(3))    u_d_spi  (
    .gpio_i(hdr_d.gpio_i), .gpio_o(d_spi_o), .gpio_oe(d_spi_oe), .spi(d_spi));
  rpi_header_uart #(.Owned(RpiFabricOwned))                           u_d_uart (
    .gpio_i(hdr_d.gpio_i), .gpio_o(d_uart_o), .gpio_oe(d_uart_oe), .uart(d_uart));

  assign hdr_d.gpio_o  = d_i2c_o  | d_spi_o  | d_uart_o;
  assign hdr_d.gpio_oe = d_i2c_oe | d_spi_oe | d_uart_oe;

  tri1  [DiscoveryPads-1:0] d_pad;
  logic [DiscoveryPads-1:0] d_ext_oe = '0;
  logic [DiscoveryPads-1:0] d_ext_o  = '0;
  for (genvar k = 0; k < DiscoveryPads; k++) begin : g_d_ext
    assign d_pad[k] = d_ext_oe[k] ? d_ext_o[k] : 1'bz;
  end

  rpi_header_pads #(.Owned(RpiFabricOwned)) u_d_pads (.hdr(hdr_d), .pad_io(d_pad));

  // ---- the Discovery Kit's pins as plain GPIO, driven by the test ---------------------
  rpi_header_if hdr_u ();
  logic [27:0]  u_o  = '0;
  logic [27:0]  u_oe = '0;
  assign hdr_u.gpio_o  = u_o;
  assign hdr_u.gpio_oe = u_oe;

  tri1  [DiscoveryPads-1:0] u_pad;
  logic [DiscoveryPads-1:0] u_ext_oe = '0;
  for (genvar k = 0; k < DiscoveryPads; k++) begin : g_u_ext
    assign u_pad[k] = u_ext_oe[k] ? 1'b0 : 1'bz;
  end

  rpi_header_pads #(.Owned(RpiFabricOwned)) u_u_pads (.hdr(hdr_u), .pad_io(u_pad));

  // ---- all 28 pins: SPI 0 and the identification I2C bus -----------------------------
  rpi_header_if     hdr_a ();
  i2c_if            a_id ();
  spi_if #(.NumSelects(2)) a_spi ();

  logic [27:0] a_id_o, a_id_oe, a_spi_o, a_spi_oe;
  logic [27:0] a_driven;

  rpi_header_i2c #(.Owned(AllOwned), .Bus(0))                u_a_id  (
    .gpio_i(hdr_a.gpio_i), .gpio_o(a_id_o), .gpio_oe(a_id_oe), .i2c(a_id));
  rpi_header_spi #(.Owned(AllOwned), .Port(0), .Selects(2))  u_a_spi (
    .gpio_i(hdr_a.gpio_i), .gpio_o(a_spi_o), .gpio_oe(a_spi_oe), .spi(a_spi));

  assign hdr_a.gpio_o  = a_id_o  | a_spi_o;
  assign hdr_a.gpio_oe = a_id_oe | a_spi_oe;

  tri1  [27:0] a_pad;
  logic [27:0] a_ext_oe = '0;
  logic [27:0] a_ext_o  = '0;
  for (genvar k = 0; k < 28; k++) begin : g_a_ext
    assign a_pad[k] = a_ext_oe[k] ? a_ext_o[k] : 1'bz;
  end

  rpi_header_pads #(.Owned(AllOwned)) u_a_pads (.hdr(hdr_a), .pad_io(a_pad));

  task automatic test_pad_mapping();
    // Drive each owned pin low from the fabric: exactly its pad goes low, and every
    // other owned pin reads high; unowned pins read 0.
    for (int pin = 0; pin < 28; pin++) begin
      if (RpiFabricOwned[pin]) begin
        u_o  = '0;
        u_oe = 28'd1 << pin;
        #1;
        expect_equal($sformatf("pad of GPIO%0d", pin), 64'(DiscoveryPads'(~u_pad)),
                     64'd1 << pad_index(RpiFabricOwned, pin));
        expect_equal($sformatf("input of GPIO%0d", pin), hdr_u.gpio_i, RpiFabricOwned & ~(28'd1 << pin));
      end
    end
    u_oe = '0;
    u_o  = '1;
    #1;
    expect_equal("owned pins idle high, unowned read 0", hdr_u.gpio_i, RpiFabricOwned);
    // An external driver pulling a pad low reads on the right pin.
    for (int pin = 0; pin < 28; pin++) begin
      if (RpiFabricOwned[pin]) begin
        u_ext_oe = DiscoveryPads'(1) << pad_index(RpiFabricOwned, pin);
        #1;
        expect_equal($sformatf("external low on GPIO%0d", pin), hdr_u.gpio_i, RpiFabricOwned & ~(28'd1 << pin));
        u_ext_oe = '0;
      end
    end
    // An output enabled on an unowned pin reaches no pad and reads 0.
    u_oe = ~RpiFabricOwned;
    u_o  = '0;
    #1;
    expect_equal("unowned outputs touch no pad", 64'(DiscoveryPads'(u_pad)), (64'd1 << DiscoveryPads) - 1);
    expect_equal("unowned pins read 0", hdr_u.gpio_i & ~RpiFabricOwned, 0);
    u_oe = '0;
    // All 28: pad index equals pin number. Pins an adapter drives are skipped.
    a_driven = a_spi_oe | a_id_oe;
    for (int pin = 0; pin < 28; pin++) begin
      if (!a_driven[pin]) begin
        a_ext_oe = 28'd1 << pin;
        a_ext_o  = '0;
        #1;
        // The SPI 0 adapter drives its clock and mosi low and its chip selects high while idle.
        expect_equal($sformatf("all-owned input GPIO%0d", pin), hdr_a.gpio_i,
                     28'hfffffff & ~(28'd1 << pin) & ~((28'd1 << Spi0Sclk) | (28'd1 << Spi0Mosi)));
      end
    end
    a_ext_oe = '0;
  endtask

  task automatic test_partial_ownership_functions();
    // UART0: GPIO14 transmits, GPIO15 receives.
    d_i2c.scl_oe = 1'b0; d_i2c.sda_oe = 1'b0; d_i2c.scl_o = 1'b0; d_i2c.sda_o = 1'b0;
    d_spi.sclk = 1'b0; d_spi.mosi = 1'b0; d_spi.cs_n = 3'b111;
    for (int n = 0; n < 16; n++) begin
      d_uart.txd = n[0];
      d_spi.sclk = n[1]; d_spi.mosi = n[2]; d_spi.cs_n = {n[3], n[0], n[1]};
      d_ext_oe = DiscoveryPads'(1) << pad_index(RpiFabricOwned, Uart0Rxd);
      d_ext_o  = DiscoveryPads'(n[2]) << pad_index(RpiFabricOwned, Uart0Rxd);
      #1;
      expect_equal("uart txd on GPIO14", d_pad[pad_index(RpiFabricOwned, Uart0Txd)], n[0]);
      expect_equal("uart rxd from GPIO15", d_uart.rxd, n[2]);
      expect_equal("spi1 sclk on GPIO21", d_pad[pad_index(RpiFabricOwned, Spi1Sclk)], n[1]);
      expect_equal("spi1 mosi on GPIO20", d_pad[pad_index(RpiFabricOwned, Spi1Mosi)], n[2]);
      expect_equal("spi1 ce0 on GPIO18", d_pad[pad_index(RpiFabricOwned, Spi1Ce0)], n[1]);
      expect_equal("spi1 ce1 on GPIO17", d_pad[pad_index(RpiFabricOwned, Spi1Ce1)], n[0]);
      expect_equal("spi1 ce2 on GPIO16", d_pad[pad_index(RpiFabricOwned, Spi1Ce2)], n[3]);
      expect_equal("no pin has two drivers", (d_i2c_oe & d_spi_oe) | (d_i2c_oe & d_uart_oe) | (d_spi_oe & d_uart_oe), 0);
    end
    d_ext_oe = DiscoveryPads'(1) << pad_index(RpiFabricOwned, Spi1Miso);
    d_ext_o  = '0;
    #1;
    expect_equal("spi1 miso from GPIO19 low", d_spi.miso, 0);
    d_ext_o  = DiscoveryPads'(1) << pad_index(RpiFabricOwned, Spi1Miso);
    #1;
    expect_equal("spi1 miso from GPIO19 high", d_spi.miso, 1);
    d_ext_oe = '0;
    // I2C bus 1 on GPIO2 and GPIO3, open drain.
    #1;
    expect_equal("i2c1 idles high", {d_i2c.sda_i, d_i2c.scl_i}, 2'b11);
    d_i2c.sda_oe = 1'b1;
    #1;
    expect_equal("sda pulled low on GPIO2", {d_pad[pad_index(RpiFabricOwned, I2c1Sda)],
                                              d_pad[pad_index(RpiFabricOwned, I2c1Scl)], d_i2c.sda_i}, 3'b010);
    d_i2c.sda_o = 1'b1;
    #1;
    expect_equal("sda released with o high", d_i2c.sda_i, 1);
    d_i2c.scl_oe = 1'b1;
    #1;
    expect_equal("scl pulled low on GPIO3", {d_pad[pad_index(RpiFabricOwned, I2c1Scl)], d_i2c.scl_i}, 2'b00);
    d_i2c.scl_oe = 1'b0;
  endtask

  task automatic test_all_owned_functions();
    for (int n = 0; n < 8; n++) begin
      a_spi.sclk = n[0]; a_spi.mosi = n[1]; a_spi.cs_n = {n[2], n[0]};
      a_id.scl_oe = 1'b0; a_id.sda_oe = 1'b0; a_id.scl_o = 1'b0; a_id.sda_o = 1'b0;
      a_ext_oe = 28'd1 << Spi0Miso;
      a_ext_o  = 28'(n[1]) << Spi0Miso;
      #1;
      expect_equal("spi0 sclk on GPIO11", a_pad[Spi0Sclk], n[0]);
      expect_equal("spi0 mosi on GPIO10", a_pad[Spi0Mosi], n[1]);
      expect_equal("spi0 ce0 on GPIO8", a_pad[Spi0Ce0], n[0]);
      expect_equal("spi0 ce1 on GPIO7", a_pad[Spi0Ce1], n[2]);
      expect_equal("spi0 miso from GPIO9", a_spi.miso, n[1]);
    end
    a_ext_oe = '0;
    a_id.sda_oe = 1'b1;
    #1;
    expect_equal("id sda pulled low on GPIO0", {a_pad[Id0Sda], a_pad[Id0Scl], a_id.sda_i}, 3'b010);
    a_id.sda_oe = 1'b0;
    a_id.scl_oe = 1'b1;
    #1;
    expect_equal("id scl pulled low on GPIO1", {a_pad[Id0Sda], a_pad[Id0Scl], a_id.scl_i}, 3'b100);
    a_id.scl_oe = 1'b0;
  endtask

  initial begin
    mb_spi.sclk = 0; mb_spi.mosi = 0; mb_spi.cs_n = 1'b1;
    mb_uart.txd = 0;
    socket.rst = 0; socket.pwm = 0;
    mb_i2c.scl_o = 0; mb_i2c.scl_oe = 0; mb_i2c.sda_o = 0; mb_i2c.sda_oe = 0;
    an_pad = 0; miso_pad = 0; int_pad = 0; rx_pad = 0;
    d_i2c.scl_o = 0; d_i2c.sda_o = 0; d_i2c.scl_oe = 0; d_i2c.sda_oe = 0;
    d_spi.sclk = 0; d_spi.mosi = 0; d_spi.cs_n = '1;
    d_uart.txd = 0;
    a_spi.sclk = 0; a_spi.mosi = 0; a_spi.cs_n = '1;
    a_id.scl_o = 0; a_id.sda_o = 0; a_id.scl_oe = 0; a_id.sda_oe = 0;
    #1;

    test_mikrobus();
    test_pad_mapping();
    test_partial_ownership_functions();
    test_all_owned_functions();

    $display("%0d checks", checks);
    $display("PASS");
    $finish;
  end

endmodule

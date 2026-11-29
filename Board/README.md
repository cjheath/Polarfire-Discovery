# Board: the PolarFire SoC Discovery Kit

The PolarFire [SoC](../Acronyms.md#soc) Discovery Kit connects a number of devices and interfaces to the chip. This
directory contains documentation that describes those devices, their pin connections to the chip,
and code to help you write applications that use them.

The kit ([MPFS-DISCO-KIT](../Acronyms.md#mpfs-disco-kit)) carries the [FPGA](../Acronyms.md#fpga) MPFS095T-1FCSG325E. Every one of its 118 user I/O balls
either connects to a named net or is marked unconnected. The per-ball data is listed in `pins.csv`.
The `constraints/` directory contains the pin constraint files, and the `rtl/` directory contains the
board's own demo design. The `tools/` directory contains scripts that build `pins.csv` from
Microchip's documents (see section 7).

The devices supported by these files are specific to this board, but they make use of generic
interfaces defined in `../Lib`, mapping those to the chip's own hardware resources as provided in
`../PolarFire`.

## How to read this

The following tags indicate where each fact is derived from:

- from the Discovery Kit user guide (DS50003630E, July 2025), tag **[UG]**. The tag is followed by a
  table or section number.
- from the board schematic (`PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf`, dated
  26 July 2023), tag **[SCH]**. The tag is followed by a sheet number.
- from the [AN5165](../Acronyms.md#an5165) design files (the [Libero](../Acronyms.md#libero) scripts and the pin file `io_constraints.pdc`), tag
  **[AN]**.
- from the Raspberry Pi, mikroBUS or Raspberry Pi camera connector standard, tag **[std]**. The
  guide gives only ball numbers for those connectors, so the names come from my own knowledge.
  Where the schematic uses the same signal names I checked them. Treat the others as unverified.
- from a net name I read by eye from the rendered schematic drawing, tag **[draw]**. Those names
  are kept in [`schematic_nets.csv`](schematic_nets.csv). The schematic's text does not link a ball
  to its net, so only the picture shows it. Every [draw] entry is checked against the guide's
  tables when `pins.csv` is built, and they agree for every ball that both name.
- from the chip's manuals, tags **[TRM]**, **[DS]**, **[FUG]** and **[CUG]**. These manuals are
  described in `../PolarFire/README.md`.

The download location of each source is given in the References section at the end.

The schematic may not match the newest board revision. The silkscreen (UG page 14) says
"MPFS-DISCO-KIT REV 2", but the schematic file name says Rev1 (REV0P1), and the document number is
DVP-100-000578-002 on the schematic and DVP-102-000578-002 on the silkscreen. The schematic agrees
with the guide's tables wherever they overlap, but you should check anything surprising against the
real board.

## 1. The board at a glance

| Block | Parts | Connects to | Rail | Pins known? |
|---|---|---|---|---|
| FPGA | U1 MPFS095T-1FCSG325E | | | all 118 user I/O balls listed |
| User LEDs | LED1 to LED8 (active high) | LED1 to 7: bank 0; LED8: [MSS](../Acronyms.md#mss) bank 2 | 1.8 V; 3.3 V | yes |
| Push buttons | SW1, SW2 | bank 0 | 1.8 V | yes |
| [DIP](../Acronyms.md#dip) switch | SW8, 8 positions | bank 0 | 1.8 V | yes |
| 7-segment display | J48, 10-pin header for a serial 8-digit board | bank 0 | 1.8 V signals; supply 3.3 or 5 V (J49) | yes (balls, not signal names) |
| Raspberry Pi 4 header | J10, 40-pin | 21 signals bank 1, 7 signals MSS bank 2 | bank 1 at 3.3 V (J45) | yes |
| mikroBUS | J5, J6 | bank 1 | 3.3 V (J45) | yes |
| [MIPI CSI-2](../Acronyms.md#mipi-csi-2) camera | J11, 15-way | 6 balls bank 1 (data and clock), 4 balls bank 0 (control) | bank 1 at 2.5 V (J45) | yes |
| [microSD](../Acronyms.md#microsd) | J17 (GCT MEM2075-00-140-01-A) via level translator U85 (NVT4857UKAZ) | MSS bank 4 | 1.8 V | partly |
| Gigabit Ethernet | U4 VSC8221 [PHY](../Acronyms.md#phy), J3 [RJ45](../Acronyms.md#rj45); [SGMII](../Acronyms.md#sgmii) to the FPGA | MSS bank 5; seven management nets on bank 1 | 2.5 V or 3.3 V (J45) | yes (management) |
| [DDR4](../Acronyms.md#ddr4) | U2 Micron MT40A512M16TB-062E:R, 1 GB, x16 | MSS bank 6 | 1.2 V | no (dedicated balls) |
| [USB](../Acronyms.md#usb) to [JTAG](../Acronyms.md#jtag) and [UART](../Acronyms.md#uart) | U16 [FT4232HL](../Acronyms.md#ft4232hl), "embedded FlashPro5" | JTAG bank 3; UART B and C bank 2; UART D bank 0 | 3.3 V | partly |
| Clock, 50 MHz | X3 DSC1001DL5-050.0000, single-ended | ball R18, bank 0 | 1.8 V | yes |
| Clock, 125 MHz | X1 DSC1123BL5-125.0000, [LVDS](../Acronyms.md#lvds) | MSS reference clock, bank 5, balls P5 and P4 | VDDI1_5 | names only |
| Debug probes | J12, 2x2 header (marked "NL", not loaded, on the schematic) | C20 and C21, bank 1 | VDDI1_5 | yes |
| Configuration [EEPROM](../Acronyms.md#eeprom) | U5 AT24CM01 ([I2C](../Acronyms.md#i2c) address `1010000`) on the PHY sheet | the PHY only; no FPGA ball reaches it | | no |
| Power | USB-C J4 or 5 V jack J7; regulators; test points | | | n/a |

The I2C EEPROM U5 next to the Ethernet PHY [SCH p6] looks like storage for the PHY's configuration,
not for user data. The PolarFire SoC also has non-volatile memory inside the chip
(see `../PolarFire/README.md`).

## 2. Power, jumpers and I/O banks

The board has four jumpers [UG Table 2-1]:

| Jumper | Selects | Pins closed | Default |
|---|---|---|---|
| J45 | bank 1 and bank 5 voltage (VDDI1_5) | 1-2: 3.3 V for Raspberry Pi and mikroBUS; 2-3: 2.5 V for MIPI RX and Ethernet | 1-2 (3.3 V) |
| J46 | VDDAUX1 | 1-2: 3.3 V; 2-3: 2.5 V | 1-2 |
| J47 | power source | 1-2 closed: USB-C J4; open: 5 V jack J7 | 1-2 closed |
| J49 | 7-segment display supply | 1-2: 3.3 V; 2-3: 5 V | 2-3 (5 V) |

If you set VDDI1_5 to 2.5 V, you must also set VDDAUX1 to 2.5 V (J46 to 2-3) [UG]. Ethernet
(bank 5) and the camera port need 2.5 V, but the default is 3.3 V. To use either, you move J45 and
J46, and that also makes the Raspberry Pi header and mikroBUS signals 2.5 V. You cannot use Ethernet,
the camera port, the Raspberry Pi header and mikroBUS at their native voltage at the same time.

The I/O banks divide like this [UG Table 2-4]:

| Bank | Used for | Rail | Voltage |
|---|---|---|---|
| 0 ([HSIO](../Acronyms.md#hsio)) | LEDs 1 to 7, buttons, DIP switch, 7-segment, camera control, UART D, 50 MHz clock | 1P8V | 1.8 V |
| 1 ([GPIO](../Acronyms.md#gpio)) | Raspberry Pi header, mikroBUS, camera data, PHY control | VDDI1_5 | 2.5 or 3.3 V |
| 2 (MSS I/O) | LED8, Raspberry Pi [SPI](../Acronyms.md#spi) and ID pins, UART B and C, [MMUART](../Acronyms.md#mmuart), SPI_1, I2C_0 | 3P3V | 3.3 V |
| 3 (JTAG) | JTAG, debug reset | 3P3V | 3.3 V |
| 4 (MSS [SD](../Acronyms.md#sd)) | microSD | 1P8V | 1.8 V |
| 5 (MSS SGMII) | Ethernet SGMII, 125 MHz MSS reference clock | VDDI1_5 | 2.5 or 3.3 V |
| 6 (MSS [DDR](../Acronyms.md#ddr)) | DDR4 | 1P2V_DDR4 | 1.2 V |

The board uses these rails [UG Tables 1-3, 2-5]: 5P0V, 3P3V, 2P5V, 1P8V, VDD and VDDA at 1 V,
1P2V_DDR4 and 0P6V_VREF_DDR4, plus 3P3V_FT and 1P8V_FT for the [FTDI](../Acronyms.md#ftdi) chip. Power comes from USB-C
(5 V, 3 A) or the 5 V jack. The guide recommends a laptop or PC USB port, not a docking station.
Three power LEDs show 5P0V, VDD and 1P8V.

## 3. Clocks and reset

- The 50 MHz oscillator X3 (10 ppm) drives ball R18 (`HSIO56PB0`, a clock-capable input) on bank 0
  at 1.8 V [UG 3.9, SCH p7]. AN5165 calls this pin `REF_CLK_0` and uses it as the reference of its
  [PLL](../Acronyms.md#pll) (`PLL_IN_FREQ_0:50`) [AN]. The guide does not say what clock the fabric runs at, because that
  depends on how a design configures its PLL. This page therefore does not settle whether AN5165
  runs at 200 MHz or 250 MHz (see `../AN5165.hdl/DemoHardware.md` section 2).
- The 125 MHz LVDS oscillator X1 (10 ppm) drives the MSS reference clock input on bank 5, balls P5
  and P4 [UG 3.10].
- `DEVRST_n` (ball E8) is the chip's full-reset input. A Microchip MCP121T supervisor (U19) drives
  it [UG 3.8, SCH p9].
- The Ethernet PHY also sends a 125 MHz clock to the FPGA as `VSC_CLKOUT_125Mhz` [SCH p7]. It
  arrives on D21 (`GPIO11PB1`, a clock input) [draw, sheet 7].

## 4. The hardware blocks and their pins

The ball numbers come from [UG Appendix B] and the function names from [SCH p4 and p7]. The
Raspberry Pi, mikroBUS and camera connector names are [std].

### 4.1 User LEDs

The board has eight active-high LEDs. LED1 to LED7 sit on bank 0 (1.8 V) and LED8 on MSS bank 2
(3.3 V) [UG 3.5, Table 7-3]. Each ball drives a transistor through 2 k (U14, U83, U86 and U87,
sheet 8) [draw].

| [LED](../Acronyms.md#led) | Ball | Function | Bank |
|---|---|---|---|
| LED1 | T18 | HSIO54PB0 | 0 |
| LED2 | V17 | HSIO77NB0 | 0 |
| LED3 | U20 | HSIO48NB0 | 0 |
| LED4 | U21 | HSIO48PB0 | 0 |
| LED5 | AA18 | HSIO69NB0 | 0 |
| LED6 | V16 | HSIO77PB0 | 0 |
| LED7 | U15 | HSIO75NB0 | 0 |
| LED8 | E1 | MSSIO23B2 | 2 |

### 4.2 Push buttons

| Button | Ball | Function | AN5165 port |
|---|---|---|---|
| SW1 | T19 | HSIO54NB0 | switch_i |
| SW2 | U18 | HSIO57NB0 |  |

Switch 1 on T19 is `switch_i` in AN5165 [AN], and AN5165's `Debounce.v` turns it into the design's
reset. Each button has a 10 k pull-up to 1.8 V and a switch to ground, so a pressed button reads 0
[draw, sheet 8].

### 4.3 DIP switch SW8

The DIP switch has eight positions on bank 0 [UG Table 7-2]. The schematic notes "OFF = logic 1,
ON = logic 0" [SCH p7], and the sheet carries eight 4.7 k resistors (R237 to R244), probably
pull-ups for these inputs. A switch that is on therefore reads 0.

| SW8 position | Ball | Function |
|---|---|---|
| 1 | U17 | HSIO55NB0 |
| 2 | Y16 | HSIO74NB0 |
| 3 | R17 | HSIO56NB0 |
| 4 | AA15 | HSIO76NB0 |
| 5 | AA20 | HSIO66NB0 |
| 6 | Y20 | HSIO66PB0 |
| 7 | V21 | HSIO68NB0 |
| 8 | AA19 | HSIO67NB0 |

### 4.4 7-segment display connector J48

J48 is a 10-pin header for a serial 8-digit display board, and the guide lists its balls by
connector pin only. The display supply is 3.3 or 5 V, while the balls carry 1.8 V bank 0 signals,
and the guide does not say whether the display board accepts 1.8 V logic. The nets are `SEG_DSP_IO1`
to `SEG_DSP_IO8`, and each passes through the level translator U6 (TXB0108PWR, 1.8 V to the display
supply) [draw, sheet 7]. Pin 9 is VCCB (the display supply, set by J49) and pin 10 is ground
[UG Table 7-7].

| J48 pin | Net | Ball | Function |
|---|---|---|---|
| 1 | SEG_DSP_IO8 | Y15 | HSIO74PB0 |
| 2 | SEG_DSP_IO4 | T17 | HSIO55PB0 |
| 3 | SEG_DSP_IO7 | V15 | HSIO75PB0 |
| 4 | SEG_DSP_IO3 | Y19 | HSIO67PB0 |
| 5 | SEG_DSP_IO6 | AA17 | HSIO69PB0 |
| 6 | SEG_DSP_IO2 | W20 | HSIO68PB0 |
| 7 | SEG_DSP_IO5 | W16 | HSIO73PB0 |
| 8 | SEG_DSP_IO1 | V18 | HSIO57PB0 |

### 4.5 The Raspberry Pi 40-pin header J10

The table omits the fixed-function pins (power and ground). Seven of the signals are on MSS bank 2
(3.3 V): `ID_SD`, `ID_SC`, the SPI pins (`MOSI`, `MISO`, `SCLK`, `CE0`) and `CE1`. The other 21 are
on bank 1 [UG 3.4.1]. The names match the schematic's 28 header nets (26 GPIOs and the ID pair)
exactly.

| J10 pin | Signal | Ball | Function | Bank |
|---|---|---|---|---|
| 3 | GPIO2_SDA | E18 | GPIO16NB1 | 1 |
| 5 | GPIO3_SCL | F18 | GPIO16PB1 | 1 |
| 7 | GPIO4_GCLK | E12 | GPIO123PB1 | 1 |
| 8 | GPIO14_TXD | A20 | GPIO5PB1 | 1 |
| 10 | GPIO15_RXD | B21 | GPIO5NB1 | 1 |
| 11 | GPIO17 | G18 | GPIO14NB1 | 1 |
| 12 | GPIO18 | E10 | GPIO120PB1 | 1 |
| 13 | GPIO27 | F21 | GPIO17NB1 | 1 |
| 15 | GPIO22 | F20 | GPIO17PB1 | 1 |
| 16 | GPIO23 | E21 | GPIO11NB1 | 1 |
| 18 | GPIO24 | F19 | GPIO15PB1 | 1 |
| 19 | GPIO10_MOSI | A4 | MSSIO32B2 | 2 |
| 21 | GPIO9_MISO | B4 | MSSIO33B2 | 2 |
| 22 | GPIO25 | A19 | GPIO3PB1 | 1 |
| 23 | GPIO11_SCLK | D6 | MSSIO30B2 | 2 |
| 24 | GPIO8_CE0 | D5 | MSSIO31B2 | 2 |
| 26 | GPIO7_CE1 | B2 | MSSIO34B2 | 2 |
| 27 | ID_SD | D1 | MSSIO36B2 | 2 |
| 28 | ID_SC | C2 | MSSIO35B2 | 2 |
| 29 | GPIO5 | D17 | GPIO2NB1 | 1 |
| 31 | GPIO6 | D18 | GPIO2PB1 | 1 |
| 32 | GPIO12 | B20 | GPIO0NB1 | 1 |
| 33 | GPIO13 | A15 | GPIO131PB1 | 1 |
| 35 | GPIO19 | B19 | GPIO0PB1 | 1 |
| 36 | GPIO16 | B15 | GPIO129NB1 | 1 |
| 37 | GPIO26 | B17 | GPIO1NB1 | 1 |
| 38 | GPIO20 | B14 | GPIO129PB1 | 1 |
| 40 | GPIO21 | E13 | GPIO128NB1 | 1 |

### 4.6 mikroBUS J5 and J6

Both sockets use bank 1. Pin 7 of J5 carries 3.3 V and pin 7 of J6 carries 5 V [UG Table 7-4]. The
signal names are the mikroBUS standard, and the schematic's twelve `MBUS_*` nets match them in
number.

| Socket pin | Signal | Ball | Function |
|---|---|---|---|
| J5.1 | AN | G12 | GPIO123NB1 |
| J5.2 | RST | B16 | GPIO131NB1 |
| J5.3 | CS | C16 | GPIO130NB1 |
| J5.4 | SCK | E17 | GPIO9PB1 |
| J5.5 | [MISO](../Acronyms.md#miso) | A18 | GPIO3NB1 |
| J5.6 | [MOSI](../Acronyms.md#mosi) | E11 | GPIO120NB1 |
| J6.1 | [PWM](../Acronyms.md#pwm) | D13 | GPIO128PB1 |
| J6.2 | INT | G17 | GPIO14PB1 |
| J6.3 | RX | E14 | GPIO126NB1 |
| J6.4 | TX | E15 | GPIO126PB1 |
| J6.5 | SCL | D11 | GPIO124PB1 |
| J6.6 | SDA | D12 | GPIO124NB1 |

### 4.7 MIPI camera connector J11

The connector has differential data and clock pairs on bank 1 (B11/C11, A10/B10, B12/A12) and four
single-ended control balls on bank 0 (Y14, Y17, T21, T20) [UG Table 7-5]. The schematic names the
nets `GPIO_MIPI_RX_N0/P0`, `N1/P1`, `CKN/CKP`, `CAM_I2C_SCL`, `CAM_I2C_SDA`, `CAM_GPIO` and `CAM_EN`
[SCH p7]. The four bank 0 control balls reach the connector through two level translators that
convert 1.8 V to 3.3 V: U79 (TXS0102) for the I2C pair and U29 (TXB0102) for `CAM_EN` and
`CAM_GPIO` [draw, sheets 7 and 8]. The pin numbers agree with the standard Raspberry Pi camera
connector order.

| J11 pin | Signal | Ball | Function | Bank |
|---|---|---|---|---|
| 2 | CAM_D0_N | B11 | GPIO122NB1 | 1 |
| 3 | CAM_D0_P | C11 | GPIO122PB1 | 1 |
| 5 | CAM_D1_N | A10 | GPIO121NB1 | 1 |
| 6 | CAM_D1_P | B10 | GPIO121PB1 | 1 |
| 8 | CAM_CK_N | B12 | GPIO125NB1 | 1 |
| 9 | CAM_CK_P | A12 | GPIO125PB1 | 1 |
| 11 | CAM_EN_B0 | Y14 | HSIO76PB0 | 0 |
| 12 | CAM_GPIO_B0 | Y17 | HSIO73NB0 | 0 |
| 13 | CAM_I2C_SCL_B0 | T21 | HSIO50PB0 | 0 |
| 14 | CAM_I2C_SDA_B0 | T20 | HSIO50NB0 | 0 |

### 4.8 microSD J17

The microSD socket connects to MSS bank 4 (1.8 V) through the NVT4857UKAZ level translator U85
[SCH p4]. The schematic prints the signal names on the connector symbol. Combined with the guide's
ball table, they give `MSSIO0` as clock, `MSSIO1` as command, `MSSIO2` to `MSSIO5` as data 0 to 3
and `MSSIO6` as card detect. Two of the seven remaining bank 4 balls carry nets. `SD_LT_POW` on L7
(`MSSIO8`) joins U85's `CLK_FB` input through the 0 ohm resistor R695, and `SD_LT_SEL` on K7
(`MSSIO9`) goes to U85's `SEL`. The other five (H2, H1, K4, K5, J1) end in wire stubs with no net
[draw, sheet 4].

| J17 pin | Signal | Ball | Function |
|---|---|---|---|
| 1 | SD_DAT2 | M5 | MSSIO4B4 |
| 2 | SD_DAT3_CD | L5 | MSSIO5B4 |
| 3 | SD_CMD | M4 | MSSIO1B4 |
| 5 | SD_CLK | L2 | MSSIO0B4 |
| 7 | SD_DAT0 | L3 | MSSIO2B4 |
| 8 | SD_DAT1 | K1 | MSSIO3B4 |
| 9 | SD_CARD_DETECT | K2 | MSSIO6B4 |

### 4.9 Ethernet (VSC8221, RJ45 J3)

The SGMII data uses the dedicated MSS bank 5 pins [UG 3.3], which are not user I/O, so this table
omits them. The PHY's seven management signals go to bank 1 (VDDI1_5) balls [draw, sheets 6 and 7].
The schematic gives the PHY address as `01011`.

| Net | Ball | Function | PHY pin |
|---|---|---|---|
| VSC_MDC | D15 | GPIO130PB1 | J10 |
| VSC_MDIO | D16 | GPIO9NB1 | J9 |
| VSC_MDINTB | A13 | GPIO127PB1 | H9 |
| VSC_RESET# | A14 | GPIO127NB1 | A2 |
| VSC_TXDIS_SRESET# | E20 | GPIO15NB1 | G8 |
| VSC_RXLOS_SIGDET0 | A17 | GPIO1PB1 | B1 |
| VSC_CLKOUT_125Mhz | D21 | GPIO11PB1 | A1 |

`VSC_CLKOUT_125Mhz` is an output of the PHY and arrives on a clock-capable input ball. Resistors on
the board set the PHY's mode straps (`CMODE0` to `CMODE3`), and the schematic's own table lists
their values [draw, sheet 6]. `CMODE2` is `1111`, which Table 29 of the VSC8221 datasheet decodes
as SGMII to copper with the 625 MHz `SCLK` disabled. `CMODE3` advertises 10/100/1000BASE-T, half
and full duplex. The board is therefore set up for 10, 100 and 1000 Mbit/s over the RJ45 [UG, the
feature list and 3.3]. The MSS Ethernet controller supports full and half duplex at 10 and
100 Mbit/s and full duplex at 1 Gbit/s over SGMII [TRM 3.12.2]. So 1 Gbit/s is the ceiling of this
hardware. The throughput you get in practice depends on the software and [DMA](../Acronyms.md#dma).

The EEPROM U5 (AT24CM01) on the same sheet connects only to the PHY's `EECLK` and `EEDAT` pins
(F9, G9) and to pull-ups. Its nets (`VSC_EEP_SCLK`, `VSC_EEP_SDAT`, `I2C_WP#`) appear on sheet 6
alone, so no FPGA ball can reach it directly. The PHY does pass accesses through [VSC8221 datasheet
VMDS-10106 rev 4.1, section 19]. After start-up, in
IEEE mode, you read or write the EEPROM one byte at a time over [MDC](../Acronyms.md#mdc)/MDIO, using extended registers
21E (address, read/write, start and ready bits) and 22E (data). Three limits apply. Register 21E has
an 11-bit address, so you reach only the first 2 KB of the AT24CM01's 128 KB. The PHY reads its own
configuration from the EEPROM at reset (it looks for the header `0xBDBD`), so a bad write can change
how the PHY starts. You must also wait 10 ms after each write. None of this has been tried on the
board.

### 4.10 DDR4

U2 is a Micron MT40A512M16TB-062E:R: 1 GB, 16 bits wide, on MSS bank 6 at 1.2 V, with a 0.6 V
reference and termination regulator [UG 3.1, Table 2-5]. Its signals use dedicated MSS pins, not
user I/O.

### 4.11 USB, JTAG and UART

The on-board FlashPro5 is an FTDI FT4232HL (U16). It provides JTAG to bank 3 (3.3 V) and three
UARTs. UARTs B and C go to MSS bank 2, and UART D goes to bank 0 [UG 3.3]. AN5165 uses UART D, with
`RX` on W21 (`HSIO71NB0`) and `TX` on Y21 (`HSIO71PB0`) [AN]. On the drawing, the net
`FTDI_UART_D_TXD_B0` is on W21 and `FTDI_UART_D_RXD_B0` is on Y21 (both named for the FTDI side),
through the level translator U3 [draw, sheets 7 and 10]. UARTs B and C reach MSS bank 2 balls
[draw, sheet 7]:

| FTDI pin | Net | Ball | Function |
|---|---|---|---|
| BD0 | FTDI_UART_B_TXD | F2 | MSSIO19B2 (MMUART_1 receive) |
| BD1 | FTDI_UART_B_RXD | F4 | MSSIO20B2 (MMUART_1 transmit) |
| CD0 | FTDI_UART_C_TXD | G2 | MSSIO15B2 (MMUART_4 receive) |
| CD1 | FTDI_UART_C_RXD | H4 | MSSIO16B2 (MMUART_4 transmit) |

USB interfaces 1 to 4 are the FT4232HL's channels A to D. The pin numbers on U16 confirm the order: A carries JTAG on pins 16 to 19 and 21, B has its
transmit and receive on pins 26 and 27, C on pins 38 and 39, and D on pins 48 and 52. Channel A is the FPGA's JTAG, B and C are the MSS UARTs in the table above
(B is MMUART_1 and C is MMUART_4), and D is the fabric UART, which the base design connects to MMUART_0. The EEPROM marks A as `D2XX`, B to D as `VCP`, and all four as the UART type.
The AN5165 design prints a "Microchip MPFS-DISCO-KIT Test" / "DDR Memory Test" banner on interface 3 (C) (`../AN5165.py/ReverseEngineering.txt`).
`Peripherals.md` lists the registers that route each pin, and how to read them on the board.

The AN5165 programming job (read from its `header.xml` in the design files) programs
only the fabric (erased first) and the [sNVM](../Acronyms.md#snvm). It does not touch the [eNVM](../Acronyms.md#envm), and
its Libero flow has no MSS component, so loading it leaves the MSS boot software as it was. The sources
do not say how the MSS pins and clocks are configured, so what loading a different job would do
to them is unknown.

The schematic's bank 2 symbol also lists MMUART_2, `SPI_1` and `I2C_0` as alternate functions, but
no net attaches to them.

### 4.12 Debug probe header J12

Balls C20 and C21 (`GPIO4NB1/LPRB_B` and `GPIO4PB1/LPRB_A`, bank 1) go to pins 1 and 2 of J12, a
2x2 header marked "NL" (not loaded). Pins 3 and 4 go to ground. The schematic asks you to route the
pair differentially [draw, sheet 7].

## 5. Correlation with the AN5165 pin file

AN5165 constrains four pins [AN], and all four agree with the guide and the schematic.

| AN5165 port | Ball | Schematic function | Board resource |
|---|---|---|---|
| `REF_CLK_0` | R18 | `HSIO56PB0/CLKIN_N_8` | 50 MHz oscillator X3 |
| `RX` | W21 | `HSIO71NB0` | FTDI UART D (FPGA receive) |
| `TX` | Y21 | `HSIO71PB0` | FTDI UART D (FPGA transmit) |
| `switch_i` | T19 | `HSIO54NB0` | push button SW1 |

AN5165 does not use the other 114 user I/O balls.

## 6. What is unknown

Every user I/O ball is listed in `pins.csv`, showing what it is connected to or that it is
unconnected. There are 101 balls connected and 17 unconnected [draw]. Several questions are open:

- **The 17 unconnected balls** are A2, A3, B1, B5, C1, E2, E4, E5, E6, F3, G1, G5 (MSS bank 2) and
  H1, H2, J1, K4, K5 (MSS bank 4). A design can use them as spare I/O, but nothing on this board
  listens to them.
- **The dedicated pins** (DDR4, SGMII, transceivers, JTAG, `DEVRST_n`, the MSS reference clock) are
  not user I/O, so the schematic's pin table omits them. The package pin assignment table (PPAT)
  for the MPFS095T-FCSG325 would list them. The table Microchip publishes for FCVG484 (document
  5-22-12037) covers a different package, so you cannot use it here.
- **Does the schematic match your board?** It is dated 26 July 2023 (sheet REV 1.0), and the
  silkscreen says REV 2. The [draw] readings agree with every ball in the guide's tables, which
  supports them, but the guide may come from the same revision.
- **The Raspberry Pi header and mikroBUS names** are [std]. The drawing agrees with them for every
  net it labels, but the ball-to-pin links on the picture of sheet 8 are unchecked.
- **Whether U5 is fitted, and what it holds,** is unknown. Resistors set the PHY's strap settings
  (`CMODE`), and the datasheet explains how to decode them (sections 18 and 19).
- **Do the 17 unconnected balls reach a via, pad or header?** The schematic gives them no net, so
  only the board itself, or the board's [PCB](../Acronyms.md#pcb) layout, can show whether any of them reaches one.
- **Level translators:** this document identifies U6 (7-segment), U29 and U79 (camera), U3 (FTDI
  UART D) and U85 (microSD). The schematic may hold others that it does not list.

## 7. Files and regeneration

| File | What it is |
|---|---|
| `pins.csv` | One row per user I/O ball: bank, schematic function, block, connector, signal, source (`guide`, `schematic`, `drawing` or `standard`), AN5165 port |
| `schematic_nets.csv` | the nets read by eye from the schematic drawing (ball, block, connector pin, net) |
| `rtl/` | the board package (`discovery_board_pkg.sv`, which pins the fabric owns) and the demo design (`discovery_demo_top.sv`) |
| `constraints/discovery_demo.pdc`, `discovery_headers.pdc` | ball numbers of the demo top and of the header pads, written by `tools/make_pdc.py` from `pins.csv` |
| `test/` | the demo's testbench and `run_board_tests.py` (`make all`) |
| `tools/schematic_balls.py` | the ball-to-function table from the schematic text |
| `tools/guide_pins.py` | the guide's Appendix B pin tables |
| `tools/build_pin_map.py` | merges them all with the AN5165 pin file into `pins.csv` and fails if the drawing and the guide disagree |
| `tools/make_pdc.py` | writes the constraint files from `pins.csv` and checks the ownership mask against it |
| `../tools/extract_pdf_text.py` | PDF to text (needs `pypdf`, and `cryptography` for the guide) |

To rebuild `pins.csv`, run `make fetch` in this folder (it downloads the user guide and the schematic into
`vendor/`, which git ignores) and `make fetch-microchip` in `../AN5165.hdl` (the AN5165 design files), then run
these commands from the repository root:

```
DOCS=Board/vendor
.venv/bin/python tools/extract_pdf_text.py /tmp/discovery $DOCS/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf $DOCS/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf
.venv/bin/python Board/tools/schematic_balls.py /tmp/discovery/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.txt /tmp/discovery/balls.csv
.venv/bin/python Board/tools/guide_pins.py /tmp/discovery/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.txt /tmp/discovery/guide.csv
.venv/bin/python Board/tools/build_pin_map.py /tmp/discovery/balls.csv /tmp/discovery/guide.csv AN5165.hdl/microchip/mpfs_an5165_v2024p1_df/TCL_Scripts/src/src_constraints/io_constraints.pdc Board/schematic_nets.csv Board/pins.csv
```

The build checks that every ball the guide names exists in the schematic's table (all 83 do) and
that no ball is claimed twice (none is). `make -C Board` lists the test targets.

## 8. Microchip's reference design

Microchip publishes the design that the kit ships with as [Tcl](../Acronyms.md#tcl) scripts, in a repository on GitHub
([`polarfire-soc-discovery-kit-reference-design`](https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design)).
The scripts make a Libero project with the fabric design and the constraints, and, for the base design, the MSS
(the [RISC-V](../Acronyms.md#risc-v) side of the chip) configured for this board and the Hart Software Services ([HSS](../Acronyms.md#hss)) boot loader in eNVM.
`FIR_DEMO` is the [FIR](../Acronyms.md#fir) filter demo that the kit's user guide calls the pre-programmed design. It is fabric only,
with no MSS: it is Microchip's AN5165 design, so it does not boot Linux. The base design (`REF_DEMO=` empty) does.
Other designs of that repository (I2C loopback, Mi-V soft CPU configurations) take the same steps.

```
make fetch          # clones the repository at tag v2026.10, with the documents
make libero-check   # Libero 2026.1 or later, the MegaVault, the MSS Configurator, the licences, a display
make ref-build      # builds FIR_DEMO in build/ref (about 15 minutes)
make ref-job        # shows the exported job's size and checksum
make verify         # reads the board and compares it with the job (no programming cycle)
```

- The build needs Libero 2026.1 or later, with the PolarFire SoC MSS Configurator installed
  (`../Libero/README.md`, Install the [IP](../Acronyms.md#ip) cores and the MSS Configurator).
- `make ref-build REF_DEMO= REF_HSS=yes` builds the base design, with the HSS in eNVM. The design script downloads the latest HSS
  release when it needs the hex file; `make fetch-hss` (which that build runs) puts the hex file of the same tag in
  place first, so the build does not depend on what "latest" is on the day. `HSS_UPDATE` fails for `FIR_DEMO`, because
  the script writes the eNVM configuration into an `MSS` folder that only designs with an MSS have.
- Designs with an MSS call the MSS Configurator through Tcl's `exec`, which fails when the program writes anything to stderr.
  Microchip's launchers print `cat: /etc/redhat-release: No such file or directory` there on Ubuntu, so the build copy of the
  script (never the fetched one) runs the configurator with `exec -ignorestderr`.
- The script also tries to download cores that the vault already holds, and logs `Error: The command 'download_core'
  failed`. The build goes on, and `make ref-check-build` ignores that line.
- `make ref-build` stops if `build/ref` exists, because it replaces the build. `make ref-clean` removes it.
- The job goes to `build/ref/job/`. `make program CONFIRM=yes` programs it after `make ref-check-build` passes,
  and costs one of the Flash's 1000 programming cycles (`../Libero/README.md`, Protect the Flash).
- `REF_DEMO=I2C_LOOPBACK make ref-build` selects another design of the repository.
- Each design builds in its own folder when you set `REF_BUILD`, and the other targets follow it: `make ref-build REF_DEMO= REF_HSS=yes
  REF_BUILD=build/ref-base`, then `make verify REF_BUILD=build/ref-base` or `make program REF_BUILD=build/ref-base CONFIRM=yes`.
  Libero 2026.1 reproduces the fabric and sNVM of Microchip's prebuilt base-design job bit for bit: the digests in
  `build/ref-base/job/MPFS_DISCOVERY_job.digest` match the ones in Microchip's release. The design version (0 here, 26100 in
  Microchip's job, `DESIGN_VERSION:` in the script arguments) and the eNVM contents differ.

## 9. The hub design

The hub is this repository's own block of fabric logic: an identity, scratch registers, a counter with a timer interrupt, and the DIP switches and
push buttons (`../Lib/rtl/hub_regs.sv`; `../Apps/hub/README.md` has its C++ side and tests). `make ref-build REF_DEMO= REF_HSS=yes HUB=yes
REF_BUILD=build/hub` builds the base design with the hub in it. `HUB=yes` needs the base design, so leave `REF_DEMO` empty.

What the hub adds to the base design:

| Part | Value |
|---|---|
| Register slot | [APB](../Acronyms.md#apb) slot 5 of FIC3, 256 bytes at `0x4000_0500` (the reference design enables slots 0 to 4) |
| Interrupt | `MSS_INT_F2M[5]`, which is [PLIC](../Acronyms.md#plic) source 123 (118 plus the F2M number). The reference design ties that line to ground |
| Inputs | `DIP1` to `DIP8`, `SWITCH1` and `SWITCH2`, the nets that the design already has. They keep their other uses: DIP1 to DIP4 and `SWITCH1` still raise `MSS_INT_F2M[6]` to `[10]`, DIP5 to DIP8 still reach the MSS GPIO, and `SWITCH2` is still the design's reset button |
| Clock | the FIC3 clock, 50 MHz, so `COUNTER` counts 50 million a second |

The build passes with timing met (the worst slack is 4.0 ns). The hub costs 316 4LUTs and 271 DFFs, which takes the design from 13,073 4LUTs to 13,389.
The eNVM and sNVM digests of the job are the same as the base design's, so the HSS and the boot path do not change. The hub passes its tests on the board (`../Apps/hub/README.md`).

**How it gets into Microchip's design.** `ref-hub-patch` works on the build copy and leaves `vendor/` as Microchip wrote it. It copies the hub's SystemVerilog
into the copy, enables slot 5 in `FIC_3_0x4000_0xxx.tcl`, removes the ground tie of `MSS_INT_F2M[5]`, and inserts the Tcl snippets of `hub/` into the three [SmartDesign](../Acronyms.md#smartdesign)
scripts that Microchip's script runs: `addrgen.tcl` (the port of slot 5), `peripherals.tcl` (the hub core and its ports) and `top.tcl` (the connections to the pins and the interrupt).
Each insertion is checked, and the rule fails with a message if Microchip's scripts no longer look the way it expects. It is written for `REF_TAG` v2026.10.

**Libero reads the [HDL](../Acronyms.md#hdl) files in alphabetical order**, whatever order you import them in, so a module that uses a SystemVerilog interface must not need the file of
that interface to come first. Synplify stops with `DE117` ("forward referencing of interface variable") when it reads a file that uses an interface before the file that declares it.

### Working in the Libero GUI and headless

The two ways of working share one rule: `make ref-build` writes a fresh folder, and nothing edits a project in place.

- **Headless:** `make ref-build … HUB=yes` builds into `build/hub` and refuses to replace a folder that is there. `make ref-clean REF_BUILD=build/hub` is the explicit discard.
- **[GUI](../Acronyms.md#gui):** open `build/hub/src/MPFS_DISCOVERY/MPFS_DISCOVERY.prjx` in Libero. It is an ordinary project, and the hub is in its SmartDesign. You can change anything and run any step.
- **The hub's HDL is a copy in the project.** Libero imports the files, so an edit in the GUI does not reach `Lib/rtl`, and an edit of `Lib/rtl` does not reach the project. Either edit `Lib/rtl` and rebuild
  into a fresh folder (the tests of `../Lib/` run on the same files), or work in the GUI and do not rebuild over that folder.
- **Programming does not care which way built the job.** `make program` and `make verify` take the job from `build/hub/job/`, or from any file with `JOB=`, so a job that you export from the GUI works the same way.

### The DSP port

`make ref-build REF_DEMO= REF_HSS=yes HUB=yes DSP=yes REF_BUILD=build/dsp` adds the [DSP](../Acronyms.md#dsp) port of `../AN5165.hdl/dsp_block.sv` to the base design:
the FIR and [FFT](../Acronyms.md#fft) cores of the AN5165 demo (and, with the demo's logic, its UART), behind a register window at 0x4000_0600 (APB slot 6 of FIC3)
that lets Linux take the cores (`../Apps/dsp/README.md`). The interrupt is `MSS_INT_F2M[16]` (PLIC source 134). The block makes its own
200 MHz and 25 MHz clocks (`DSP_CCC`) from the reference pin, so it is a second clock domain beside FIC3; `dsp/sdc.tcl` puts the two in separate
clock groups, because the port crosses with handshakes and synchronisers. The FTDI channel D pins (W21 and Y21), which the base design connects to
MMUART_0, go through a multiplexer in the block: the demo's UART has them after reset, and MMUART_0 has them while Linux owns the cores.
`DSP_MUX=no` leaves the pins on MMUART_0 and the demo's UART unconnected, which is the build to try if the pin change gives trouble.
`ref-dsp-patch` follows `ref-hub-patch`: the snippets in `dsp/` go into Microchip's generator scripts before the line that ends each one, and
the check at the end fails if a script changed. It also splits `MSS_INT_F2M[16]` off the tied-off slice `[58:16]`, and it needs the AN5165 design
files (`make -C ../AN5165.hdl fetch-microchip`) for the scripts that generate the vendor cores.

Two more options add to the DSP port, and the build below uses both:
`make ref-build REF_DEMO= REF_HSS=yes HUB=yes DSP=yes DSP_STREAM=yes DSP_DMA=yes REF_BUILD=build/dsp-dma2`.

- `DSP_STREAM=yes` adds Microchip's streaming FFT beside the buffered one, and a link bit that feeds the FIR's results into it.
- `DSP_DMA=yes` adds an AXI4 window of 16 KB at 0x6002_0000 (slave 2 of the FIC0 interconnect, `dsp/dma_*.tcl`) that the fabric DMA controller uses to stream samples into the FIR and the streaming FFT and
  results out of them (`../Apps/dsp/README.md`, "The DMA window, and the link" and "Streaming with `dsp::Stream` and `dsp::FftStream`"). It also adds counters of clipped samples and overflowing results to each port. The window's
  clock crossing is `dsp/sdc.tcl`'s second clock group; the FIC0 clock is the bus side.

Program the job with `make program REF_BUILD=build/dsp-dma2 CONFIRM=yes` (the board's own tools are `ssh root@<address>` and `make load load-window` in `../Apps/dsp`, then `dsp_test` and `dma_stream_test`).
The build meets timing at 200 MHz with about 0.6 ns to spare, and the tests in `../Apps/dsp` pass on it.

## References

Microchip publishes these documents at the following locations, which the tags above refer to.

- Discovery Kit user guide (DS50003630E), tag **[UG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf
- Discovery Kit schematic (Rev 1, dated 26 July 2023), tag **[SCH]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf
- AN5165 application note, with the design files (`mpfs_an5165_v2024p1_df.zip`), tag **[AN]**:
  https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ApplicationNotes/ApplicationNotes/PolarFire_SoC_FPGA_DSP_FIR_Filter_AN5165.pdf and https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/SOCDesignFiles/mpfs_an5165_v2024p1_df.zip
- MSS Technical Reference Manual (DS60001702), tag **[TRM]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf
- PolarFire SoC datasheet (DS00004248), tag **[DS]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf
- Fabric User Guide (DS60001725B), tag **[FUG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_PolarFire_SoC_FPGA_Fabric_User_Guide_VB.pdf
- Clocking Resources User Guide (DS50003185M), tag **[CUG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/Microchip_PolarFire_FPGA_and_PolarFire_SoC_FPGA_Clocking_Resources_User_Guide_VB.pdf
- VSC8221 datasheet (VMDS-10106): https://www.microchip.com/content/dam/mchp/documents/OTH/ProductDocuments/DataSheets/VMDS-10106.pdf
- mikroBUS specification, for the **[std]** socket names: https://www.mikroe.com/mikrobus
- Raspberry Pi header pin functions, for the **[std]** names (a third-party pinout table):
  https://raspberry.tips/en/raspberry-pi-gpio-pinout

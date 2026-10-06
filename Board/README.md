# Discovery: the PolarFire SoC Discovery Kit hardware

This directory holds SystemVerilog interfaces and drivers for the hardware
block on Microchip's PolarFire SoC Discovery Kit (MPFS-DISCO-KIT, FPGA
MPFS095T-1FCSG325E). This page is the first step, a review: what the board
has, which FPGA balls each block uses, and how that lines up with the four pins
the AN5165 demo constrains. Every one of the 118 user I/O balls now has a net or is
marked unconnected. The first SystemVerilog (LEDs, DIP switches, push buttons) is in
section 10.

## How to read this

Each fact carries a tag that says where it came from.

- **[UG]** the Discovery Kit user guide, DS50003630E (July 2025), by table or section.
- **[SCH]** the board schematic, file `PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf`
  (dated 26 July 2023), by sheet number.
- **[AN]** the AN5165 files in `../mpfs_an5165_v2024p1_df` (Libero scripts and
  the pin file `io_constraints.pdc`).
- **[std]** a name from the Raspberry Pi, mikroBUS or Raspberry Pi camera
  connector standard. The guide gives only ball numbers for those connectors, so
  the names are my own knowledge. Where the schematic has the same signal names I
  checked them; where it does not, treat the name as unverified.
- **[draw]** a net name read by eye from the rendered schematic drawing, kept in
  [`schematic_nets.csv`](schematic_nets.csv). The schematic's text does not link
  a ball to its net, only the picture does. The build checks every [draw] entry
  against the guide's tables, and they agree for all the balls both name.

Both documents are in `../Documents`. The silkscreen in [UG] page 14 says
"MPFS-DISCO-KIT REV 2", while the schematic file name says Rev1 (REV0P1), and the document number is DVP-100-000578-002 on the schematic but DVP-102-000578-002 on the silkscreen, so the schematic may not match the newest board revision. Nothing found so far
contradicts the guide's tables, but it is a reason to check anything surprising
against the real board.

The per-ball data is in [`pins.csv`](pins.csv), built by the scripts in `tools/`
(see the last section).

## 1. The board at a glance

| Block | Parts | Connects to | Rail | Pins known? |
|---|---|---|---|---|
| FPGA | U1 MPFS095T-1FCSG325E | | | all 118 user I/O balls listed |
| User LEDs | LED1 to LED8 (active high) | LED1 to 7: bank 0; LED8: MSS bank 2 | 1.8 V; 3.3 V | yes |
| Push buttons | SW1, SW2 | bank 0 | 1.8 V | yes |
| DIP switch | SW8, 8 positions | bank 0 | 1.8 V | yes |
| 7-segment display | J48, 10-pin header for a serial 8-digit board | bank 0 | 1.8 V signals; supply 3.3 or 5 V (J49) | yes (balls, not signal names) |
| Raspberry Pi 4 header | J10, 40-pin | 21 signals bank 1, 7 signals MSS bank 2 | bank 1 at 3.3 V (J45) | yes |
| mikroBUS | J5, J6 | bank 1 | 3.3 V (J45) | yes |
| MIPI CSI-2 camera | J11, 15-way | 6 balls bank 1 (data and clock), 4 balls bank 0 (control) | bank 1 at 2.5 V (J45) | yes |
| microSD | J17 (GCT MEM2075-00-140-01-A) via level translator U85 (NVT4857UKAZ) | MSS bank 4 | 1.8 V | partly |
| Gigabit Ethernet | U4 VSC8221 PHY, J3 RJ45; SGMII to the FPGA | MSS bank 5; seven management nets on bank 1 | 2.5 V or 3.3 V (J45) | yes (management) |
| DDR4 | U2 Micron MT40A512M16TB-062E:R, 1 GB, x16 | MSS bank 6 | 1.2 V | no (dedicated balls) |
| USB to JTAG and UART | U16 FT4232HL, "embedded FlashPro5" | JTAG bank 3; UART B and C bank 2; UART D bank 0 | 3.3 V | partly |
| Clock, 50 MHz | X3 DSC1001DL5-050.0000, single-ended | ball R18, bank 0 | 1.8 V | yes |
| Clock, 125 MHz | X1 DSC1123BL5-125.0000, LVDS | MSS reference clock, bank 5, balls P5 and P4 | VDDI1_5 | names only |
| Debug probes | J12, 2x2 header (marked "NL", not loaded, on the schematic) | C20 and C21, bank 1 | VDDI1_5 | yes |
| Configuration EEPROM | U5 AT24CM01 (I2C address `1010000`) on the PHY sheet | the PHY only; no FPGA ball reaches it | | no |
| Power | USB-C J4 or 5 V jack J7; regulators; test points | | | n/a |

No SPI flash chip appears in the guide or the schematic. The only extra memory
is the I2C EEPROM U5 next to the Ethernet PHY [SCH p6], which looks like PHY
configuration storage, not user storage. The PolarFire SoC's own non-volatile
memory is inside the chip (see its datasheet in `../Documents`).

## 2. Power, jumpers and I/O banks

**Jumpers** [UG Table 2-1]:

| Jumper | Selects | Pins closed | Default |
|---|---|---|---|
| J45 | bank 1 and bank 5 voltage (VDDI1_5) | 1-2: 3.3 V for Raspberry Pi and mikroBUS; 2-3: 2.5 V for MIPI RX and Ethernet | 1-2 (3.3 V) |
| J46 | VDDAUX1 | 1-2: 3.3 V; 2-3: 2.5 V | 1-2 |
| J47 | power source | 1-2 closed: USB-C J4; open: 5 V jack J7 | 1-2 closed |
| J49 | 7-segment display supply | 1-2: 3.3 V; 2-3: 5 V | 2-3 (5 V) |

If you set VDDI1_5 to 2.5 V, VDDAUX1 must also be 2.5 V (J46 to 2-3) [UG].
Ethernet (bank 5) and the camera port need 2.5 V, but the default is 3.3 V, so
using either means moving J45 and J46, which in turn makes the Raspberry Pi
header and mikroBUS 2.5 V signals. They cannot all be used at their native
voltage at the same time.

**I/O banks** [UG Table 2-4]:

| Bank | Used for | Rail | Voltage |
|---|---|---|---|
| 0 (HSIO) | LEDs 1 to 7, buttons, DIP switch, 7-segment, camera control, UART D, 50 MHz clock | 1P8V | 1.8 V |
| 1 (GPIO) | Raspberry Pi header, mikroBUS, camera data, PHY control | VDDI1_5 | 2.5 or 3.3 V |
| 2 (MSS I/O) | LED8, Raspberry Pi SPI and ID pins, UART B and C, MMUART, SPI_1, I2C_0 | 3P3V | 3.3 V |
| 3 (JTAG) | JTAG, debug reset | 3P3V | 3.3 V |
| 4 (MSS SD) | microSD | 1P8V | 1.8 V |
| 5 (MSS SGMII) | Ethernet SGMII, 125 MHz MSS reference clock | VDDI1_5 | 2.5 or 3.3 V |
| 6 (MSS DDR) | DDR4 | 1P2V_DDR4 | 1.2 V |

**Rails** [UG Tables 1-3, 2-5]: 5P0V, 3P3V, 2P5V, 1P8V, VDD and VDDA at 1 V,
1P2V_DDR4 and 0P6V_VREF_DDR4, plus 3P3V_FT and 1P8V_FT for the FTDI chip. Power
comes from USB-C 5 V 3 A or the 5 V jack; the guide recommends a laptop or PC
USB port, not a docking station. Three power LEDs show 5P0V, VDD and 1P8V.

## 3. Clocks and reset

- The 50 MHz oscillator (X3, 10 ppm) feeds ball R18 (`HSIO56PB0`, a
  clock-capable input), bank 0, 1.8 V [UG 3.9, SCH p7]. This is `REF_CLK_0` in
  AN5165, and the reference of its PLL (`PLL_IN_FREQ_0:50`) [AN]. The guide does
  not say what clock the fabric runs at. That depends on how a design configures
  its PLL, so the question of 200 MHz or 250 MHz for AN5165 is not answered here
  (see `../CoreDSP.md` section 2).
- The 125 MHz LVDS oscillator (X1, 10 ppm) feeds the MSS reference clock input
  on bank 5, balls P5 and P4 [UG 3.10].
- `DEVRST_n` (ball E8) is the chip's full-reset input, driven by a Microchip
  MCP121T supervisor (U19) [UG 3.8, SCH p9].
- The Ethernet PHY also provides a 125 MHz clock to the FPGA as `VSC_CLKOUT_125Mhz`
  [SCH p7]; it enters on D21 (`GPIO11PB1`, a clock input) [draw, sheet 7].

## 4. The hardware blocks and their pins

Ball numbers come from [UG Appendix B]; function names from [SCH p4 and p7].
Names for the Raspberry Pi, mikroBUS and camera connectors are [std].

### 4.1 User LEDs

Eight active-high LEDs, LED1 to LED7 on bank 0 (1.8 V) and LED8 on MSS bank 2
(3.3 V) [UG 3.5, Table 7-3]. Each ball drives a transistor through 2 k (U14, U83,
U86, U87, sheet 8) [draw].

| LED | Ball | Function | Bank |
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

Switch 1 on T19 is `switch_i` in AN5165 [AN]. The debounce logic in AN5165's
`Debounce.v` turns it into the design's reset. Each button has a 10 k pull-up to
1.8 V and a switch to ground, so a pressed button reads 0 [draw, sheet 8].

### 4.3 DIP switch SW8

Eight positions on bank 0 [UG Table 7-2]. The schematic notes "OFF = logic 1, ON = logic 0" [SCH p7], and the sheet carries eight 4.7 k resistors (R237 to R244), probably pull-ups for these inputs, so a switch that is on reads 0.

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

A 10-pin header for a serial 8-digit display board; the guide lists the balls by
connector pin only. The display's supply is 3.3 or 5 V while these balls are 1.8 V bank 0 signals; the guide does not say whether the display board accepts 1.8 V logic. The nets are `SEG_DSP_IO1` to `IO8`, each passing through the level
translator U6 (TXB0108PWR, 1.8 V to the display supply) [draw, sheet 7]. Pin 9 is VCCB (the display supply,
J49) and pin 10 is ground [UG Table 7-7].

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

Fixed-function pins (power, ground) are not listed. The seven pins on MSS bank 2
(3.3 V) are `ID_SD`, `ID_SC`, SPI (`MOSI`, `MISO`, `SCLK`, `CE0`) and `CE1`; the
other 21 are on bank 1 [UG 3.4.1]. The names match the schematic's 28 header
nets (26 GPIOs and the ID pair) exactly.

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

Bank 1, supply 3.3 V on J5 pin 7 and 5 V on J6 pin 7 [UG Table 7-4]. The
signal names are the mikroBUS standard; the schematic's `MBUS_*` nets (12)
agree with them in number.

| Socket pin | Signal | Ball | Function |
|---|---|---|---|
| J5.1 | AN | G12 | GPIO123NB1 |
| J5.2 | RST | B16 | GPIO131NB1 |
| J5.3 | CS | C16 | GPIO130NB1 |
| J5.4 | SCK | E17 | GPIO9PB1 |
| J5.5 | MISO | A18 | GPIO3NB1 |
| J5.6 | MOSI | E11 | GPIO120NB1 |
| J6.1 | PWM | D13 | GPIO128PB1 |
| J6.2 | INT | G17 | GPIO14PB1 |
| J6.3 | RX | E14 | GPIO126NB1 |
| J6.4 | TX | E15 | GPIO126PB1 |
| J6.5 | SCL | D11 | GPIO124PB1 |
| J6.6 | SDA | D12 | GPIO124NB1 |

### 4.7 MIPI camera connector J11

Differential data and clock pairs on bank 1 (B11/C11, A10/B10, B12/A12), and four
single-ended control balls on bank 0 (Y14, Y17, T21, T20) [UG Table 7-5]. The
schematic's net names are `GPIO_MIPI_RX_N0/P0`, `N1/P1`, `CKN/CKP` and
`CAM_I2C_SCL`, `CAM_I2C_SDA`, `CAM_GPIO`, `CAM_EN` [SCH p7]. The four bank 0
control balls reach the connector through two level translators that convert
1.8 V to 3.3 V: U79 (TXS0102) for the I2C pair and U29 (TXB0102) for `CAM_EN` and
`CAM_GPIO` [draw, sheets 7 and 8]. The pin numbers agree with the standard Raspberry
Pi camera connector order.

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

MSS bank 4 (1.8 V) through the NVT4857UKAZ level translator U85 [SCH p4]. The
signal names are printed on the connector symbol in the schematic. Putting the guide's ball table together with those names gives `MSSIO0` as clock, `MSSIO1` as command, `MSSIO2` to `MSSIO5` as data 0 to 3 and `MSSIO6` as card detect. Two of the seven further
bank 4 balls carry nets: `SD_LT_POW` on L7 (`MSSIO8`), which joins U85's `CLK_FB`
input through the 0 ohm resistor R695, and `SD_LT_SEL` on K7 (`MSSIO9`), which goes
to U85's `SEL`. The other five (H2, H1, K4, K5, J1) end in wire stubs with no net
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

SGMII data runs on the dedicated MSS bank 5 pins [UG 3.3], not user I/O, so
those balls are not in this table. The PHY's seven management signals go to bank 1
(VDDI1_5) balls [draw, sheets 6 and 7]. The schematic gives the PHY address as `01011`.

| Net | Ball | Function | PHY pin |
|---|---|---|---|
| VSC_MDC | D15 | GPIO130PB1 | J10 |
| VSC_MDIO | D16 | GPIO9NB1 | J9 |
| VSC_MDINTB | A13 | GPIO127PB1 | H9 |
| VSC_RESET# | A14 | GPIO127NB1 | A2 |
| VSC_TXDIS_SRESET# | E20 | GPIO15NB1 | G8 |
| VSC_RXLOS_SIGDET0 | A17 | GPIO1PB1 | B1 |
| VSC_CLKOUT_125Mhz | D21 | GPIO11PB1 | A1 |

`VSC_CLKOUT_125Mhz` is the PHY's output, on a clock-capable input ball. The PHY's
mode straps (`CMODE0` to `CMODE3`) are set by resistors on the board, and the
schematic's own table gives their values [draw, sheet 6]: `CMODE2` = `1111`, which the
VSC8221 datasheet (Table 29) decodes as SGMII to copper with the 625 MHz `SCLK`
disabled; `CMODE3` advertises 10/100/1000BASE-T, half and full duplex. So the board is
set up for 10, 100 and 1000 Mbit/s over the RJ45 [UG, the feature list and 3.3]. The MSS
Ethernet controller supports full and half duplex at 10 and 100 Mbit/s and full duplex
at 1 Gbit/s over SGMII [TRM 3.12.2]. 1 Gbit/s is the ceiling of this hardware; what
you get in practice depends on the software and DMA, which I have not measured.

The EEPROM U5 (AT24CM01) on the same sheet is wired only to the PHY's `EECLK` and
`EEDAT` pins (F9, G9) and to pull-ups: its nets (`VSC_EEP_SCLK`, `VSC_EEP_SDAT`,
`I2C_WP#`) appear on sheet 6 alone, so no FPGA ball can reach it directly.
The PHY does pass accesses through [VSC8221 datasheet VMDS-10106 rev 4.1, section 19,
in `../Documents/VSC8221_VMDS-10106.pdf`]. After start-up, in IEEE mode, you read
or write the EEPROM one byte at a time over MDC/MDIO with extended registers 21E
(address, read/write, start and ready bits) and 22E (data). Three limits:
register 21E has an 11-bit address, so you reach only the first 2 KB (the AT24CM01
holds 128 KB); the PHY reads its own configuration from the EEPROM at reset
(looking for the header `0xBDBD`), so a bad write can change how the PHY starts;
and you must wait 10 ms after each write. I have not tried any of this on the board.

### 4.10 DDR4

U2 is a Micron MT40A512M16TB-062E:R, 1 GB, 16 bits wide, on MSS bank 6 at 1.2 V,
with a 0.6 V reference/termination regulator [UG 3.1, Table 2-5]. Its signals
are on dedicated MSS pins, not user I/O.

### 4.11 USB, JTAG and UART

The on-board FlashPro5 is an FTDI FT4232HL (U16): JTAG to bank 3 (3.3 V), and three
UARTs. UART B and C go to MSS bank 2; UART D goes to bank 0 [UG 3.3]. AN5165 uses
UART D: `RX` on W21 (`HSIO71NB0`) and `TX` on Y21 (`HSIO71PB0`) [AN]. The
drawing shows the nets `FTDI_UART_D_TXD_B0` on W21 and `FTDI_UART_D_RXD_B0` on Y21
(named for the FTDI side), through the level translator U3 [draw, sheets 7 and 10].
UARTs B and C reach MSS bank 2 balls [draw, sheet 7]:

| FTDI pin | Net | Ball | Function |
|---|---|---|---|
| BD0 | FTDI_UART_B_TXD | F2 | MSSIO19B2 (MMUART_1 receive) |
| BD1 | FTDI_UART_B_RXD | F4 | MSSIO20B2 (MMUART_1 transmit) |
| CD0 | FTDI_UART_C_TXD | G2 | MSSIO15B2 (MMUART_4 receive) |
| CD1 | FTDI_UART_C_RXD | H4 | MSSIO16B2 (MMUART_4 transmit) |

The four channels of the FT4232HL are USB interfaces 1 to 4 (A to D, assumed to be in the
usual order). A is the FPGA's JTAG, B and C are the MSS UARTs above, and D is the fabric
UART. Interface 3 (C) printed a "Microchip MPFS-DISCO-KIT Test" / "DDR Memory Test"
banner when the AN5165 design was loaded (`../ReverseEngineering.txt`); nothing found says
what interface 2 (B) does. The AN5165 programming job (`../../mpfs_an5165_v2024p1_df`,
read from its `header.xml`) programs only the fabric (erased first) and the sNVM; the eNVM
is not part of the job and no SPI flash file is included, and its Libero flow has no MSS
component. So loading it leaves the MSS boot software as it was. I did not find out how
the MSS pins and clocks are configured, so I cannot say what loading a different job
would do to them.

The FTDI chip's channel A is JTAG. MMUART_2, `SPI_1` and `I2C_0` appear on the MSS
bank 2 symbol as alternate functions, but no net is attached.

### 4.12 Debug probe header J12

Balls C20 and C21 (`GPIO4NB1/LPRB_B` and `GPIO4PB1/LPRB_A`, bank 1) go to pins 1
and 2 of J12, a 2x2 header marked "NL" (not loaded). Pins 3 and 4 go to ground. The
schematic asks for the pair to be routed differentially [draw, sheet 7].

## 5. On-chip resources in the AN5165 design

These are not on the board; they live in the FPGA and come from the Libero
scripts [AN]:

| Resource | Where seen | What it is |
|---|---|---|
| PF_CCC_C0 | `PF_CCC_C0.tcl` | PLL and clock conditioning: reference 50 MHz, outputs declared as 200 MHz (`CLK`) and 25 MHz (`SLOWCLK`) |
| COREUART_C0 | `COREUART_C0.tcl` | UART, 115,200 baud from `BAUD_VAL` 107 and fraction 4 |
| COREFIR_PF_C0 | `COREFIR_PF_C0.tcl` | 127-tap symmetric FIR, 16-bit, 48-bit output |
| COREFFT_C0 | `COREFFT_C0.tcl` | 256-point FFT, 16-bit |
| PF_TPSRAM x5 | `PF_*_BUF.tcl` | block RAMs for the coefficient, input, output and FFT buffers |
| CORERESET_PF_C0 | `CORERESET_PF_C0.tcl` | reset sequencing (waits for PLL lock and device initialisation) |
| PFSOC_INIT_MONITOR_C0 | `PFSOC_INIT_MONITOR_C0.tcl` | reports device initialisation; has settings for banks 0, 1, 7 and 8 |
| CLKINT, INV | `top.tcl` | a clock buffer and an inverter |

`../CoreDSP.md` and `../CoreDSP/` describe the UART, FIR and FFT in detail. The
schematic's bank 2 symbol lists MMUART 1, 2 and 4, `SPI_1` and `I2C_0` as the
alternate functions of its balls; the board wires only MMUART_1 and MMUART_4
(FTDI UARTs B and C) and the Raspberry Pi header's SPI and ID balls (4.5, 4.11).

## 6. Correlation with the AN5165 pin file

AN5165 constrains four pins [AN]; every one agrees with the guide and schematic.

| AN5165 port | Ball | Schematic function | Board resource |
|---|---|---|---|
| `REF_CLK_0` | R18 | `HSIO56PB0/CLKIN_N_8` | 50 MHz oscillator X3 |
| `RX` | W21 | `HSIO71NB0` | FTDI UART D (FPGA receive) |
| `TX` | Y21 | `HSIO71PB0` | FTDI UART D (FPGA transmit) |
| `switch_i` | T19 | `HSIO54NB0` | push button SW1 |

The other 114 user I/O balls are unused by AN5165.

## 7. What is still unknown

Every user I/O ball is now accounted for: 101 carry a net and 17 are marked
unconnected [draw]. What remains:

- **The 17 unconnected balls** are A2, A3, B1, B5, C1, E2, E4, E5, E6, F3, G1, G5
  (MSS bank 2) and H1, H2, J1, K4, K5 (MSS bank 4). A design can use them as
  spare I/O, but nothing on this board listens to them.
- **The dedicated pins** (DDR4, SGMII, transceivers, JTAG, `DEVRST_n`, the MSS reference
  clock) are not user I/O, so they are not in the schematic's pin table. The
  package pin assignment table (PPAT) for MPFS095T-FCSG325 would list them. The
  table in `../Documents` is for FCVG484, a different package, so it cannot be used
  here.
- **Whether the schematic matches your board.** It is dated 26 July 2023 (sheet
  REV 1.0) and the silkscreen says REV 2. The [draw] readings agree with every ball
  in the guide's tables, which supports them, but the guide may be drawn from the
  same revision.
- **The Raspberry Pi header and mikroBUS names** are [std]; the drawing agrees with
  them for every net it labels, but I did not check each ball-to-pin link on the
  picture of sheet 8.
- **Whether U5 is fitted and what it holds.** The PHY's strap settings (`CMODE`) come
  from resistors; the datasheet explains how to decode them (sections 18 and 19).
- **Whether the 17 unconnected balls reach a via, pad or header.** The schematic
  gives them no net, and I have no PCB layout (Gerber or Altium) to look at.
  Microchip's "board file" for the kit is a Libero file, not a layout. Without a net,
  a designer rarely fans a ball out, but the only way to know is to look at the
  board, or to ask Microchip for the layout.
- **Level translators:** U6 (7-segment), U29 and U79 (camera), U3 (FTDI UART D) and
  U85 (microSD) are identified. I did not look for others.

## 8. Proposed next steps

Only a proposal; none of this is built. The rules below follow from how the
board is wired and from what the MSS can do ([TRM] is the MSS technical reference
manual, DS60001702Q, in `../Documents`).

### Interfaces

1. One SystemVerilog `interface` per block, with no ball numbers: `led_if`,
   `dip_switch_if`, `push_button_if`, `seven_segment_if`, `rpi_header_if`,
   `mikrobus_if`, `mipi_rx_if`, `microsd_if`, `phy_mdio_if`, `uart_if`.
2. Ball numbers live in per-board constraint files (a PDC for this board, and later
   one for your FCVG484 design), so interfaces and drivers move between boards.
3. **Every bidirectional signal is three wires** (`_i`, `_o`, `_oe`), never a
   `inout`. The top level turns them into a pad (`BIBUF`). This is what lets an MSS
   peripheral and a fabric driver share a pin (see below), and the TRM says MSS I2C
   reaches fabric I/O only through fabric `BIBUF` logic [TRM 3.12.8].
4. Each driver has two layers: a core with a plain request/result port, and an
   optional APB slave wrapper so the MSS software can reach it through FIC3 or
   FIC0 [TRM table 6-1].

### The Ethernet PHY's EEPROM

`phy_mdio_if` carries `mdc_o`, `mdio_i`, `mdio_o` and `mdio_oe`. A driver
`phy_eeprom` uses extended registers 21E and 22E (4.9) to read and write bytes,
and has a safeguard:

- `write_enable_i` is low at reset and every write is refused while it is low. You
  can wire it to a DIP switch position so that a person must set it.
- A protected window (parameters `PROTECT_BASE` and `PROTECT_BYTES`, default the
  first 256 bytes, where the PHY looks for its `0xBDBD` header) refuses writes
  even when `write_enable_i` is high, unless `protect_override_i` is also high.
- A refused write sets `error_o` and an error code; it never returns as if it had
  succeeded.
- It reads the EEPROM before it ever writes, and the driver reports the size it can
  reach (2 KB, 4.9).
- It also holds `VSC_RESET#` low only on request, because a reset makes the PHY
  re-read the EEPROM.

### What the MSS changes

- **The MSS can use the same PHY management bus.** The MSS Ethernet controller
  (GEM) has its own MDIO and says it can route it "through the MSSIO or the FPGA
  I/Os" [TRM 3.12.2]. Here the PHY's MDC and MDIO are fabric balls (D15 and D16), so
  GEM would reach them through the fabric. Two masters on one bus need an owner
  select, so there is an `mdio_owner_mux` module in the plan: GEM and the fabric
  driver each present the same three-wire interface and the mux picks one. Your
  `phy_eeprom` driver must not run while the MSS owns the bus.
- **MDC speed.** GEM divides its APB clock to make MDC and must stay at or below
  2.5 MHz [TRM]. The VSC8221 datasheet says its registers work up to 1 MHz, so the
  GEM divider, or the fabric driver's divider, must give 1 MHz or less.
- **Some pins belong to the MSS.** The seven Raspberry Pi header balls on bank 2
  (SPI and ID: A4, B4, D6, D5, B2, D1, C2) and LED8 are MSS I/O. The schematic labels
  them as `SPI_1` and `I2C_0` alternate functions, so MSS software, not the
  fabric, is meant to drive them. The microSD card is also MSS (bank 4, the SD/eMMC
  controller). The TRM shows an IOMUX that connects MSS peripherals to either the
  MSS I/O pads or the fabric [TRM 3.12.9]. I have not read the IOMUX register
  options, so I do not know whether the fabric can drive an MSS I/O pad directly.
  Until that is checked, treat bank 2 and bank 4 balls as MSS-owned, and bank 0
  and bank 1 balls as fabric-owned. Each interface should say which side owns it.
- **Timing between cores.** The TRM says APB peripherals share one bus, so "multiple
  processor cores and fabric interfaces arbitrate for access ... resulting in a
  variable access latency", and it gives a second "AMP APB" bus for use when two
  operating systems run on different cores [TRM 3.8]. It also says that fetching from
  the L2 LIM (cache ways turned into plain memory) "provides deterministic behavior
  equivalent to an L2 cache hit" [TRM 3.1.6.1.1]. I found no claim of constant-latency
  message passing between cores in the manuals in `../Documents`. A fabric block
  reached through FIC3 shares the main APB bus unless it is mapped to the AMP bus,
  so a driver whose timing matters should say which it expects.
- **Reaching fabric blocks from software.** FIC0 and FIC1 are 64-bit AXI4 ports and
  FIC3 is a 32-bit APB port, all between the MSS and the fabric [TRM table 6-1]. The
  fabric reaches MSS with 16 interrupt lines `MSS_INT_M2F[15:0]` and the MSS gets 64
  interrupt lines `MSS_INT_F2M[63:0]` [TRM 3.12.16]. Each driver should offer an
  interrupt output for these.

### Message passing

I found no hardware inter-core mailbox in the TRM text: a search for "mailbox" hits
only the CAN controller's buffers, and the "message" hits are the debug trace
infrastructure. From memory, unverified, Microchip's software passes messages
between cores through shared memory and software interrupts. If you mean something
else, tell me the name and I will look it up.

### Order of work

1. Done: `led_if`, `dip_switch_if`, `push_button_if` and their drivers, with a
   testbench and a PDC for this board (section 10).
2. Done: `mdio_if`, `phy_eeprom` with its safeguard, `mdio_owner_mux`, an APB wrapper,
   and a simulation model of the PHY's management interface with the EEPROM behind it
   (section 11).
3. Done: `spi_if`, `i2c_if`, `uart_if`, `mikrobus_if` and `rpi_header_if` with their
   adapters (section 12).
4. Next: the camera control signals, the 7-segment display (needs its protocol), and
   wrapping the `CoreDSP/` UART in `uart_if`. The rest, in the order of your needs. The AD9866 board idea is in
   `../PolarBerry.md`.

## 9. Files and regeneration

| File | What it is |
|---|---|
| `pins.csv` | One row per user I/O ball: bank, schematic function, block, connector, signal, source (`guide`, `schematic`, `drawing` or `standard`), AN5165 port |
| `tools/extract_pdf_text.py` | PDF to text (needs `pypdf`, and `cryptography` for the guide) |
| `tools/schematic_balls.py` | the ball-to-function table from the schematic text |
| `tools/guide_pins.py` | the guide's Appendix B pin tables |
| `rtl/` | the interfaces, drivers, adapters and demo top (sections 10 to 12) |
| `test/` | the testbench and `run_discovery_tests.py` (`make disc-all`) |
| `constraints/discovery_demo.pdc`, `discovery_headers.pdc` | ball numbers of the demo top and of the header pads, written by `tools/make_pdc.py` from `pins.csv` |
| `FabricResources.md` | the PLLs and RAMs of the MPFS095T, with how the AN5165 demo uses them |
| `schematic_nets.csv` | the nets read by eye from the schematic drawing (ball, block, connector pin, net) |
| `tools/build_pin_map.py` | merges them all with the AN5165 pin file into `pins.csv` and fails if the drawing and the guide disagree |

To rebuild, from the repository root:

```
.venv/bin/python Discovery/tools/extract_pdf_text.py /tmp/discovery ../Documents/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf ../Documents/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf
.venv/bin/python Discovery/tools/schematic_balls.py /tmp/discovery/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.txt /tmp/discovery/balls.csv
.venv/bin/python Discovery/tools/guide_pins.py /tmp/discovery/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.txt /tmp/discovery/guide.csv
.venv/bin/python Discovery/tools/build_pin_map.py /tmp/discovery/balls.csv /tmp/discovery/guide.csv ../mpfs_an5165_v2024p1_df/TCL_Scripts/src/src_constraints/io_constraints.pdc Discovery/schematic_nets.csv Discovery/pins.csv
```

The build checks that every ball the guide names exists in the schematic's table
(all 83 do), and that no ball is claimed twice (none is).

## 10. The SystemVerilog so far

All of it is in `rtl/`. An interface names the signals and has no ball numbers; a
driver module turns pads into an interface or an interface into pads. The board's
polarity is a parameter of the driver, so the interface always says what is
happening ("lit", "on", "pressed").

| Interface | Signals | Driver | What it does |
|---|---|---|---|
| `led_if` | `lit[Count]` | `led_driver` | registers `lit` onto the pads, unlit in reset; `ActiveHigh` sets the polarity |
| `dip_switch_if` | `on[Count]` | `dip_switch_reader` | two flip-flops from pad to `on`; `ActiveLow` sets the polarity |
| `push_button_if` | `pressed[Count]`, `press[Count]` | `push_button_debouncer` | two flip-flops, then a per-button debounce of `DebounceClocks`; `press` is a one-clock pulse |

`discovery_demo_top` ties them together on the real pins: LED1 to LED7 follow DIP
switches 1 to 7, push button 2 lights all seven, push button 1 is the reset. The
timing is exact and the testbench checks it: a DIP switch shows two clocks after its
pad changes; a button shows `DebounceClocks + 2` clocks after, and a change shorter
than `DebounceClocks` clocks is ignored.

Notes:

- On this board the DIP switches, push buttons and LED1 to LED7 are all bank 0
  balls, so the fabric owns them. LED8 is an MSS I/O ball, so `led_if` has only seven
  bits in the demo and the MSS drives LED8. The DIP switch 8 is read but the demo
  does not use it.
- The PDC uses the `-io_std` option, which is not in AN5165's own PDC. I have not run
  this file through Libero.
- `make disc-selftest` applies three deliberate faults, one per driver, and checks
  that each makes the test fail.
- No clock in the demo is checked against the real board; it uses the 50 MHz
  oscillator on R18 directly.

## 11. The PHY EEPROM and the MDIO bus

How you use it, from the register side down:

| Module | What it does |
|---|---|
| `phy_eeprom` | reads and writes one EEPROM byte at a time, through registers 21E and 22E of the PHY (4.9) |
| `mdio_master` | one clause 22 register read or write at a time; `HalfPeriodClocks` sets mdc (25 gives 1 MHz at 50 MHz) |
| `mdio_owner_mux` | joins the fabric driver and the MSS Ethernet controller to the one MDIO bus |
| `phy_eeprom_apb` | APB registers so the MSS software can use `phy_eeprom` through FIC3 |

The interfaces are `phy_eeprom_if` (a byte operation), `mdio_reg_if` (a register
access), `mdio_if` (mdc, mdio_i, mdio_o, mdio_oe) and `apb_if`.

The write safeguard is two hardware inputs of `phy_eeprom`:

- `write_enable_i` must be high for any write. A write with it low returns
  `EepromWriteLocked` and sends nothing to the PHY.
- `protect_override_i` must also be high for a write inside the protected window
  (`ProtectBase` and `ProtectBytes`, the first 256 bytes by default). Otherwise the write
  returns `EepromWriteProtected` and sends nothing.
- Both inputs are checked again just before the access starts, after the data byte has
  been written to register 22E. A write that has lost its enable by then returns an error
  and the EEPROM is not touched.
- No APB register unlocks a write; wire `write_enable_i` to a DIP switch position, for
  example.

The error codes are in `phy_eeprom_pkg`: `EepromAddressRange`, `EepromWriteLocked`,
`EepromWriteProtected`, `EepromBusDenied`, `EepromNoPhy` and `EepromPhyTimeout`.

Things to know:

- The PHY reads its own configuration from this EEPROM at reset (4.9), so a write can
  change how the PHY starts. Read the whole EEPROM and keep a copy before you write.
- The operation puts the PHY's register page 1 in view and puts page 0 back before it
  lets go of the bus, including after an error. A reset of the FPGA in the middle of an
  operation leaves the PHY on page 1, which hides the standard registers from the MSS
  Ethernet controller until someone writes 0 to register 31.
- `phy_eeprom` waits `WriteRecoveryClocks` after each write (10 ms at 50 MHz by
  default, the VSC8221 datasheet's figure) before it reports done.
- `mdio_owner_mux` gives the bus to the fabric only when `select_fabric_i` is high at
  the moment the driver asks, and keeps it until the driver lets go. The software that
  sets `select_fabric_i` must have the MSS Ethernet controller idle first; the mux cannot
  tell. With `phy_eeprom_apb` that is the BUS register's SELECT_FABRIC bit, which is 0
  after reset, so the MSS owns the bus.
- The datasheet allows the PHY's I/O supply (`VDDIOMICRO`) at 3.3 V or 2.5 V, plus or
  minus 5%. I have not checked which rail of the board feeds that pin.

The testbenches run the real chain against `test/model_vsc8221_smi.sv`, a bit-level
model of the PHY's management interface that I wrote from the datasheet: it counts a
fault for an access started before ready, an access started before the write recovery
has ended, a changed bits 15:14 of register 21E, and an unexpected page value. The
model is not the VSC8221; it knows only what `phy_eeprom` uses.

## 12. The Raspberry Pi header and mikroBUS

The generic buses are `spi_if`, `i2c_if` and `uart_if`. Each has a role modport for the
module that uses the bus (`controller` or `host`) and a `bus` modport for the adapter.
The I2C lines are three wires each and open drain.

mikroBUS (the MIKROE socket specification: AN, RST, CS, SCK, MISO, MOSI | PWM, INT, RX,
TX, SCL, SDA, plus 3.3 V, 5 V and ground):

- `mikrobus_if` names the socket's pins from the host's side. RX is the host's receive
  pin and TX its transmit pin. AN is an analog input on a microcontroller; here it is a
  digital input.
- `mikrobus_spi`, `mikrobus_i2c` and `mikrobus_uart` connect the generic buses to it.
  `mikrobus_pads` connects it to the pad signals.

Raspberry Pi 40-pin header (standard BCM GPIO numbers; the alternate functions are from
my knowledge and a web search, not from the Pi's documentation):

- `rpi_header_pkg` names GPIO0 and GPIO1 (identification I2C), GPIO2 and GPIO3 (I2C 1),
  GPIO7 to GPIO11 (SPI 0), GPIO14 and GPIO15 (UART0) and GPIO16 to GPIO21 (SPI 1, three
  chip selects). GPIO4 (general purpose clock), PWM and PCM are plain pins.
- `rpi_header_if` has the 28 pins by BCM number, each three-wire.
- `rpi_header_spi` (Port 0 or 1), `rpi_header_i2c` (Bus 0 or 1) and `rpi_header_uart`
  map a generic bus onto its pins. Each drives only its own bits, so you combine
  several with OR.
- `rpi_header_pads` joins the interface to the pads, one pad bit for each pin the board
  gives the fabric, in BCM order.

The Discovery Kit gives the fabric only 21 of the 28 pins (`RpiFabricOwned` in
`discovery_board_pkg`). Each adapter checks its pins against the `Owned` mask at
elaboration and stops with an error if the board does not give them to the fabric, so
on this board:

- you can use I2C 1 (GPIO2, GPIO3), UART0 (GPIO14, GPIO15) and SPI 1 (GPIO16 to GPIO21);
- you cannot use SPI 0 or the identification I2C bus, because the MSS owns those pins
  (4.5). The MSS drives them as its `SPI_1` and `I2C_0` (README section 8).

`make disc-owned` checks that. The pad ports' ball numbers are in
`constraints/discovery_headers.pdc` (bank 1 at 3.3 V, which is the jumper J45 default).

## 13. eNVM, sNVM and what the MSS boots from

- **eNVM** is a 128 KB non-volatile memory inside the MSS. It is the MSS's optional boot ROM:
  it holds a bare-metal application or a first-stage boot loader. You program it through
  JTAG along with the device. The MSS can read it and cannot write it [TRM 3.12.4].
- **sNVM** is 56 KB of secure non-volatile memory on the fabric side. You use it to start
  RAMs with data, and the fabric reaches it through system service calls [Fabric User Guide section 2, see `FabricResources.md`].
  In the secure boot mode the system controller copies your boot code out of the sNVM
  into the E51 core's memory [TRM 7].
- **Boot modes** [TRM 7.1]: mode 0 holds all cores in a loop until a debugger connects;
  mode 1 runs non-secured code from the eNVM at power-up; mode 2 is your own secure boot;
  mode 3 is Microchip's factory secure boot of the eNVM.
- **Neither is a SPI flash.** The board has no SPI flash (section 1). Its microSD socket is
  the MSS's SD controller, which can hold an operating system image, but I have not found
  what the kit's pre-programmed demo boots from. From memory, unverified: Microchip's
  boot software runs from the eNVM and loads bigger programs from an SD card, eMMC or QSPI
  flash.
- **The AN5165 job** programs the fabric and the sNVM (with no clients configured) and leaves
  the eNVM alone (section 4.11).
- Libero can take the design-initialization data from the sNVM, the μPROM or a SPI flash
  (a comment in the AN5165 script `5_program_design.tcl`).

The PLLs and RAMs of the fabric, with the demo's use of them, are in
[`FabricResources.md`](FabricResources.md).

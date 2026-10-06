# Board: the PolarFire SoC Discovery Kit

What the Discovery Kit (MPFS-DISCO-KIT, FPGA MPFS095T-1FCSG325E) has, which FPGA ball each part
uses, and how that lines up with the four pins the AN5165 demo constrains. Every one of the 118
user I/O balls has a net or is marked unconnected. The ball numbers are in `pins.csv`; the
constraint files and the board's own demo design are in `constraints/` and `rtl/`. The portable
interfaces and drivers they use are in `../Lib/`, and what applies to the chip itself is in
`../PolarFire/`.

## How to read this

Each fact carries a tag that says where it came from.

- **[UG]** the Discovery Kit user guide, DS50003630E (July 2025), by table or section.
- **[SCH]** the board schematic, file `PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf`
  (dated 26 July 2023), by sheet number.
- **[AN]** the AN5165 files in `../../mpfs_an5165_v2024p1_df` (Libero scripts and
  the pin file `io_constraints.pdc`).
- **[std]** a name from the Raspberry Pi, mikroBUS or Raspberry Pi camera
  connector standard. The guide gives only ball numbers for those connectors, so
  the names are my own knowledge. Where the schematic has the same signal names I
  checked them; where it does not, treat the name as unverified.
- **[draw]** a net name read by eye from the rendered schematic drawing, kept in
  [`schematic_nets.csv`](schematic_nets.csv). The schematic's text does not link
  a ball to its net, only the picture does. The build checks every [draw] entry
  against the guide's tables, and they agree for all the balls both name.

- **[TRM]**, **[DS]**, **[FUG]** and **[CUG]** are the chip's manuals; `../PolarFire/README.md` lists them.

Both documents are in `../../Documents`. The silkscreen in [UG] page 14 says
"MPFS-DISCO-KIT REV 2", while the schematic file name says Rev1 (REV0P1), and the document number is DVP-100-000578-002 on the schematic but DVP-102-000578-002 on the silkscreen, so the schematic may not match the newest board revision. Nothing found so far
contradicts the guide's tables, but it is a reason to check anything surprising
against the real board.

The per-ball data is in [`pins.csv`](pins.csv), built by the scripts in `tools/`
(see section 7).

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
  (see `../AN5165/DemoHardware.md` section 2).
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

## 5. Correlation with the AN5165 pin file

AN5165 constrains four pins [AN]; every one agrees with the guide and schematic.

| AN5165 port | Ball | Schematic function | Board resource |
|---|---|---|---|
| `REF_CLK_0` | R18 | `HSIO56PB0/CLKIN_N_8` | 50 MHz oscillator X3 |
| `RX` | W21 | `HSIO71NB0` | FTDI UART D (FPGA receive) |
| `TX` | Y21 | `HSIO71PB0` | FTDI UART D (FPGA transmit) |
| `switch_i` | T19 | `HSIO54NB0` | push button SW1 |

The other 114 user I/O balls are unused by AN5165.

## 6. What is still unknown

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

To rebuild `pins.csv`, from the repository root:

```
.venv/bin/python tools/extract_pdf_text.py /tmp/discovery ../Documents/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.pdf ../Documents/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.pdf
.venv/bin/python Board/tools/schematic_balls.py /tmp/discovery/PolarFire_SoC_Discovery_Kit_Rev1_SCH_REV0P1_072623_01.txt /tmp/discovery/balls.csv
.venv/bin/python Board/tools/guide_pins.py /tmp/discovery/PolarFire_SoC_FPGA_Discovery_Kit_User_Guide.txt /tmp/discovery/guide.csv
.venv/bin/python Board/tools/build_pin_map.py /tmp/discovery/balls.csv /tmp/discovery/guide.csv ../mpfs_an5165_v2024p1_df/TCL_Scripts/src/src_constraints/io_constraints.pdc Board/schematic_nets.csv Board/pins.csv
```

The build checks that every ball the guide names exists in the schematic's table
(all 83 do), and that no ball is claimed twice (none is). `make -C Board` lists the test targets.

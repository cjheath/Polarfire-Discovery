# PolarFire: the chip

This directory contains notes about the PolarFire [SoC](../Acronyms.md#soc) chip. The notes apply to any board that uses
the chip (the Discovery Kit's [MPFS095T](../Acronyms.md#mpfs095t), and other members of the family where a note says so),
because nothing in them depends on how a board wires the chip.

| Page | What it covers |
|---|---|
| [`FabricResources.md`](FabricResources.md) | the PLLs and RAMs, with the [AN5165](../Acronyms.md#an5165) demo's use of them |
| this page | the boot memories, and how the [MSS](../Acronyms.md#mss) shares pins and buses with the fabric |

A tag after a fact shows where it comes from:

- **[TRM]** is the MSS Technical Reference Manual (DS60001702).
- **[DS]** is the PolarFire SoC datasheet (DS00004248).
- **[FUG]** is the PolarFire and PolarFire SoC Fabric User Guide (DS60001725B).
- **[CUG]** is the PolarFire Family Clocking Resources User Guide (DS50003185M).

The References section at the end links each manual.

## The boot memories

The [eNVM](../Acronyms.md#envm) is a 128 KB non-volatile memory inside the MSS, and it serves as the MSS's optional boot
[ROM](../Acronyms.md#rom). It holds a bare-metal application or a first-stage boot loader. You program it through [JTAG](../Acronyms.md#jtag)
along with the device. The MSS can read the eNVM but cannot write it [TRM 3.12.4].

The [sNVM](../Acronyms.md#snvm) is 56 KB of secure non-volatile memory on the fabric side. You use it to start RAMs with
data, and the fabric reaches it through system service calls [FUG section 2]. In the secure boot
mode, the system controller copies your boot code from the sNVM into the memory of the E51 core
[TRM 7].

The MSS has four boot modes [TRM 7.1]. Mode 0 holds all cores in a loop until a debugger connects.
Mode 1 runs non-secured code from the eNVM at power-up. Mode 2 is your own secure boot, and mode 3
is Microchip's factory secure boot of the eNVM.

The AN5165 programming job programs the fabric and the sNVM (with no clients configured) and leaves
the eNVM alone (`../Board/README.md` section 4.11). A comment in the AN5165 script
`5_program_design.tcl` says that [Libero](../Acronyms.md#libero) can take the design-initialization data from the sNVM, the
μPROM or a [SPI](../Acronyms.md#spi) flash.

The job of the Discovery Kit's base design is different: it puts the [HSS](../Acronyms.md#hss) boot loader in the eNVM and
sets boot mode 1, so the board starts the HSS at power-up, and the HSS boots Linux from the [microSD](../Acronyms.md#microsd) card
(`../Linux/README.md`).

## How the MSS shares pins and buses with the fabric

### The PHY management bus

The MSS Ethernet controller ([GEM](../Acronyms.md#gem)) has its own [MDIO](../Acronyms.md#mdio), and it can route that MDIO "through the MSSIO or
the [FPGA](../Acronyms.md#fpga) I/Os" [TRM 3.12.2]. On the Discovery Kit the [PHY](../Acronyms.md#phy)'s [MDC](../Acronyms.md#mdc) and MDIO pins are fabric balls (D15
and D16), so GEM reaches them through the fabric. Two masters on one bus need an owner select, and
`Lib/rtl/mdio_owner_mux.sv` provides it: GEM and the fabric driver each present the same three-wire
interface, and the mux picks one. The `phy_eeprom` driver must not run while the MSS owns the bus.

GEM divides its [APB](../Acronyms.md#apb) clock to make MDC, and MDC must stay at or below 2.5 MHz [TRM]. The VSC8221
datasheet says its registers work up to 1 MHz, so either the GEM divider or the fabric driver's
divider must give 1 MHz or less.

### Pin ownership

The seven Raspberry Pi header balls on bank 2 (SPI and ID: A4, B4, D6, D5, B2, D1, C2) and LED8 are
MSS I/O. The schematic labels each of them as an `SPI_1` or `I2C_0` alternate function, so MSS
software, not the fabric, is meant to drive them. The microSD socket is also MSS (bank 4, the [SD](../Acronyms.md#sd)/eMMC
controller).

The TRM shows an IOMUX that connects an MSS peripheral either to the MSS I/O pads or to the fabric
[TRM 3.12.9]. Whether the fabric can drive an MSS I/O pad directly depends on the IOMUX register
options, which this page does not cover. Until you have checked, treat each bank 2 and bank 4 ball as
MSS-owned and each bank 0 and bank 1 ball as fabric-owned. Each module that maps pins checks which
side owns them (`../Lib/README.md`).

### Timing between cores

APB peripherals share one bus, so "multiple processor cores and fabric interfaces arbitrate for
access ... resulting in a variable access latency" [TRM 3.8]. The TRM provides a second bus, the "AMP
APB" bus, for use when two operating systems run on different cores. A fabric block that you reach
through FIC3 shares the main APB bus unless you map it to the AMP bus, so a driver whose timing
matters should say which bus it expects.

A fetch from the L2 LIM (cache ways turned into plain memory) "provides deterministic behavior
equivalent to an L2 cache hit" [TRM 3.1.6.1.1].

### Reaching fabric blocks from software

FIC0 and FIC1 are 64-bit AXI4 ports and FIC3 is a 32-bit APB port, all between the MSS and the
fabric [TRM table 6-1]. The MSS sends the fabric 16 interrupt lines (`MSS_INT_M2F[15:0]`), and the
fabric sends the MSS 64 (`MSS_INT_F2M[63:0]`) [TRM 3.12.16]. A driver that needs to interrupt the MSS
offers an interrupt output, which you connect to one of those 64 lines.

## References

- MSS Technical Reference Manual, tag **[TRM]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf
- PolarFire SoC datasheet, tag **[DS]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf
- Fabric User Guide, tag **[FUG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_PolarFire_SoC_FPGA_Fabric_User_Guide_VB.pdf
- Clocking Resources User Guide, tag **[CUG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/Microchip_PolarFire_FPGA_and_PolarFire_SoC_FPGA_Clocking_Resources_User_Guide_VB.pdf

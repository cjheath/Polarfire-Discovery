# Peripherals of the Discovery Kit

This page lists what the PolarFire SoC Discovery Kit's chip connects to, where each block sits in the address map, what
Linux calls it, and whether anyone has tested it. Read it when you want to reach a peripheral from a program on the board,
or when you plan which blocks a design of yours keeps, replaces or adds.

The tags show where a fact comes from:

- **[board]** is something a program or command observed on a running board (Linux 6.18, Buildroot image, base design `REF_DEMO=` empty, built by `make ref-build REF_DEMO= REF_HSS=yes`).
- **[ref]** is Microchip's reference design `v2026.10` (`polarfire-soc-discovery-kit-reference-design`, its README tables and constraint files). The board has not confirmed it.
- **[guide]** is the Discovery Kit User Guide.

The base design is the one on the board. A different fabric design changes the fabric rows below, and the MSS rows stay as they are.

## Serial ports

The board has one USB cable (J4) to a FlashPro5, an FT4232HL chip with four channels. The table follows the signal in both directions.

| FT4232 channel | Linux on your PC | Board end | Used by |
|---|---|---|---|
| 1 (A) | not a serial port | JTAG | Libero and FlashPro Express (programming). `Board/README.md` says JTAG, and nothing here has opened this channel |
| 2 (B) | not bound by `ftdi_sio`; reach it with libusb (`ftdi://0x1514:0x2008/2`) | MMUART0, `ttyS0` at `20100000` | the HSS's messages [board] |
| 3 (C) | `/dev/ttyUSB0`, `/dev/serial/by-id/…-if02-port0` | MMUART1, `ttyS1` at `20106000` | the Linux console, `make console` [board] |
| 4 (D) | not bound; the AN5165 host tools use it through libusb | fabric pins `W21` (RX) and `Y21` (TX), HSIO bank 0 | the AN5165 design. The base design does not use these pins [board] |

Other UARTs on the board:

| UART | Address | Linux | Pins | Reaches | State |
|---|---|---|---|---|---|
| CoreUART (fabric) | `0x4000_0300` | `ttyCOREUART5`, interrupt 73 | `E14`, `E15` | the mikroBUS socket J6 | present [board]. It sent nothing to channel 4 at 9600 or 115200 baud, as the pins say. Nothing is attached to J6, so its output is untested |
| MMUART2, MMUART3, MMUART4 | not in the device tree | none | not traced | not traced | not checked |

`ttyS2` and `ttyS3` in the board's `/dev` are generic 8250 placeholders and have no hardware behind them [board].

## Address map

The addresses are the ones software uses. A fabric block sits behind an AXI or APB bridge (FIC) of the MSS.

| Block | Address | Size | Bridge | Linux | Notes |
|---|---|---|---|---|---|
| Fabric RAM (`MSS_LSRAM`) | `0x6000_0000` | 4 KB | FIC0 | `/dev/uio0` ("fpga_lsram") | [board] reads and writes correctly: 4,096 words, four patterns; 32-bit writes 165 MB/s, reads 27.6 MB/s |
| DMA controller (CoreAXI4DMAController 2.2.107) | `0x6001_0000` | 64 KB in the design, 4 KB mapped | FIC0 | `/dev/uio1`, interrupt via PLIC 120 | [board] 1000 copies in each direction, with an interrupt each, once you set `INTR_0_MASK_REG`. See below |
| CorePWM | `0x4000_0000` | 256 B | FIC3 | `pwmchip0` | [board] present. J6's PWM pin is the output, and nothing is attached |
| CoreGPIO (LEDs) | `0x4000_0100` | 256 B | FIC3 | not in the device tree | [ref] only |
| CoreI2C | `0x4000_0200` | 256 B | FIC3 | `i2c-1`, interrupt via `MSS_INT_F2M[4]` | [board] bus scan found nothing; nothing is attached to the Raspberry Pi header |
| CoreUART | `0x4000_0300` | 256 B | FIC3 | `ttyCOREUART5` | see Serial ports |
| SPI for the 7-segment display | `0x4000_0400` | 256 B | FIC3 | not in the device tree | [ref]. No display is connected |
| `MIV_IHC` | `0x5000_0000` | 1 MB | FIC3 | not in the device tree | [ref] inter-hart communication |

Blocks of the MSS itself, from `/proc/iomem` [board]:

| Block | Address | Linux |
|---|---|---|
| PDMA | `0x0300_0000` | `3000000.dma-controller` |
| SD/eMMC controller | `0x2000_8000` | `mmc0` (the microSD card on J17) |
| MMUART0 | `0x2010_0000` | `ttyS0` |
| Watchdog | `0x2010_1000` | `watchdog@20101000` |
| MMUART1 | `0x2010_6000` | `ttyS1` |
| SPI0, SPI1 | `0x2010_8000`, `0x2010_9000` | `spi@20108000`, `spi@20109000` (no `spidev` device) |
| I2C | `0x2010_a000` | `i2c-0` |
| Ethernet (GEM) | `0x2011_0000` | `end0` (the interface is `end0`, not `eth0`) |
| GPIO0 (24 lines), GPIO2 (32 lines) | `0x2012_1000`, `0x2012_2000` | `gpiochip512`, `gpiochip536` |
| RTC | `0x2012_4000` | `rtc@20124000` |
| Mailbox | `0x3702_0800` | `mailbox@37020800` |

## Interrupts from the fabric

| Source | Line | Linux |
|---|---|---|
| DMA controller | `MSS_INT_F3M[2]` [ref] | PLIC 120 [board] |
| mikroBUS interrupt pin | `MSS_INT_F2M[3]` [ref] | |
| CoreI2C | `MSS_INT_F2M[4]` [ref] | |
| DIP switches SW1 to SW4 | `MSS_INT_F2M[6]` to `[9]` [ref] | no device-tree node |
| Push-button SWITCH 1 | `MSS_INT_F2M[10]` [ref] | no device-tree node |
| CoreUART RX ready, TX ready, parity error, overrun, framing error | `MSS_INT_F2M[11]` to `[15]` [ref] | interrupt 73 [board] |
| `MIV_IHC` | `MSS_INT_F2M[62]` and `[63]` [ref] | |

The DIP switches and the push-button reach the chip only as interrupts. No register gives their level, so Linux cannot read where
the switches are set.

## LEDs, switches and buttons

| Part | How you reach it | State |
|---|---|---|
| LED1 to LED7 | `/sys/class/leds/led1` to `led7` (MSS GPIO2, lines 17 to 23) | [board] lit in sequence and seen |
| LED8 | `/sys/class/leds/led8` (MSS GPIO0, line 9) | [board] lit and seen |
| DIP switches SW8, push-buttons SW1 and SW2 | not reachable from Linux in the base design | see Interrupts |

The reference design's table also lists a fabric CoreGPIO for the LEDs at `0x4000_0100`, and Linux does not use it, so the two LED sets might drive
the same LEDs or different ones. The board shows all eight light from the MSS GPIOs alone.

## Memory

| Region | Address | Size | Linux |
|---|---|---|---|
| DDR, as the kernel sees it | `0x8000_0000` and above | 547 MB | System RAM |
| `udmabuf-ddr-c0` (cached) | `0x8800_0000` | 32 MB | `/dev/udmabuf-ddr-c0` |
| `udmabuf-ddr-nc0` (non-cached) | `0xC800_0000` | 32 MB | `/dev/udmabuf-ddr-nc0` |
| `udmabuf-ddr-nc-wcb0` (non-cached, write-combined) | `0xD800_0000` | 32 MB | `/dev/udmabuf-ddr-nc-wcb0` |
| DMA pools reserved for the fabric | `0xC400_0000`, `0x14_1200_0000` | 64 MB, 256 MB | reserved in the device tree |

The board has 1 GB of DDR4. The device tree reserves the pools above, so Linux sees 547 MB. A fabric DMA engine needs a physical
address, so use a `u-dma-buf` device (a program can `mmap` it and read its address from sysfs) and use the non-cached one unless you manage the cache yourself.

## The DMA controller

CoreAXI4DMAController's registers are in its user guide, which comes with the core (`COREAXI4DMACONTROLLER/2.2.107/fs/p2f0/CoreAXI4DMAController_UG.pdf` in the IP vault). The ones used so far, as offsets from the block's base:

| Offset | Register | Meaning |
|---|---|---|
| `0x00` | `VERSION_REG` | reads `0x00020064` |
| `0x04` | `START_OPERATION_REG` | write bit *n* to start descriptor *n* |
| `0x10` | `INTR_0_STAT_REG` | bit 0 operation complete, bit 1 write error, bit 2 read error, bit 3 invalid descriptor |
| `0x14` | `INTR_0_MASK_REG` | which events can raise the interrupt. It is 0 after reset, and nothing in Linux sets it: **write `0xF` before you start a copy** |
| `0x18` | `INTR_0_CLEAR_REG` | write 1 to clear. It clears only events that the mask lets through |
| `0x60` | `DESC_0_CONFIG_REG` | bit 15 valid, 14 destination ready, 13 source valid, 3:2 destination operation, 1:0 source operation (1 means incrementing) |
| `0x64`, `0x68`, `0x6C`, `0x70` | `DESC_0_BYTE_COUNT_REG`, `SOURCE_ADDR_REG`, `DEST_ADDR_REG`, `NEXT_DESC_ADDR_REG` | |

`Apps/dma_test.c to-fabric 1000` copies 256 bytes from the non-cached DDR buffer into the fabric RAM 1000 times, and `from-fabric` copies the other way. Each copy ends with an interrupt: the PLIC 120 count rose by 2000 over the two runs, no data differed, and the time from the start to the program's wake-up averaged 54 µs (at most 314 µs).

**Set `INTR_0_MASK_REG` first.** After reset it is 0, so every event is masked, and the controller's interrupt queue (its depth is a setting of the core, and one is the default) never empties: the clear register acts only on events that the mask lets through. The first copy completes. The second moves its data and reports nothing, and after that no copy moves any data, with the descriptor's configuration left at `0xE005`. `dma_test ... nomask` shows this. Writing the mask afterwards does not free the controller, but a Linux `reboot` does (a power cycle is not needed).

**The kernel clears the completion event.** The driver (`drivers/uio/uio-microchip-dma.c`, loaded as `uio_microchip_dma`) has an interrupt handler that reads `INTR_0_STAT_REG` and, if the completion bit is set, writes that bit to `INTR_0_CLEAR_REG`. The program then sees `INTR_0_STAT_REG` at 0, so wait for the interrupt and do not poll the status: `poll()` on `/dev/uio1` becomes readable at each interrupt, and `read()` returns the count of interrupts. The device has no interrupt control, so a `write()` to it fails with "Function not implemented", and the interrupt is never switched off.

The handler does not clear the error events (bits 1 to 3). Set all four mask bits, and after each wake-up read the status and clear any error bits yourself, as `dma_test` does: an error event that nobody clears blocks the queue, and the handler reports it as not its own.

## What nobody has tested

- Any device on either I2C bus, any use of the PWM, the CoreUART's mikroBUS pins, the fabric CoreGPIO, the 7-segment SPI, and `MMUART2` to `MMUART4`.
- The prebuilt Yocto image, and the job Microchip publishes (`make fetch-job`).

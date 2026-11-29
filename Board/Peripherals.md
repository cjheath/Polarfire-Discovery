# Peripherals of the Discovery Kit

This page lists what the PolarFire [SoC](../Acronyms.md#soc) Discovery Kit's chip connects to, where each block sits in the address map, what
Linux calls it, and whether anyone has tested it. Read it when you want to reach a peripheral from a program on the board,
or when you plan which blocks a design of yours keeps, replaces or adds.

The tags show where a fact comes from:

- **[board]** is something a program or command observed on a running board (Linux 6.18, [Buildroot](../Acronyms.md#buildroot) image, base design `REF_DEMO=` empty, built by `make ref-build REF_DEMO= REF_HSS=yes`).
- **[ref]** is Microchip's reference design `v2026.10` (`polarfire-soc-discovery-kit-reference-design`, its README tables and constraint files). The board has not confirmed it.
- **[guide]** is the Discovery Kit User Guide.

The base design is the one on the board. A different fabric design changes the fabric rows below, and the [MSS](../Acronyms.md#mss) rows stay as they are.

## Serial ports

The board has one [USB](../Acronyms.md#usb) cable (J4) to a FlashPro5, an [FT4232HL](../Acronyms.md#ft4232hl) chip (U16) with four channels. The table follows the signal in both directions: the [FPGA](../Acronyms.md#fpga)'s receive pin is where the chip's transmit output arrives. The nets and balls come from the board's layout (`U16` and `U1`) and agree with the schematic.

| FT4232 channel | Linux on your PC | FPGA pins (receive, transmit) | Board end | Used by |
|---|---|---|---|---|
| 1 (A) | not a serial port (the [EEPROM](../Acronyms.md#eeprom) marks it `D2XX`) | `PF_JTAG_TCK`, `TDI`, `TDO`, `TMS` and `NTRST` on U16 pins 16 to 19 and 21 | [JTAG](../Acronyms.md#jtag) | [Libero](../Acronyms.md#libero) and FlashPro Express (programming) |
| 2 (B) | not bound by `ftdi_sio`; reach it with libusb (`ftdi://0x1514:0x2008/2`) | `F2` (`MSSIO19B2`), `F4` (`MSSIO20B2`), bank 2, 3.3 V, direct | MMUART1, `ttyS0` at `20100000` | the [HSS](../Acronyms.md#hss)'s messages [board]. Board to PC works; PC to board does not arrive (see below) |
| 3 (C) | `/dev/ttyUSB0`, `/dev/serial/by-id/…-if02-port0` | `G2` (`MSSIO15B2`), `H4` (`MSSIO16B2`), bank 2, 3.3 V, direct | MMUART4, `ttyS1` at `20106000` | the Linux console, `make console` [board] |
| 4 (D) | not bound; the [AN5165](../Acronyms.md#an5165) host tools use it through libusb | `W21`, `Y21`, [HSIO](../Acronyms.md#hsio) bank 0, 1.8 V, through the level translator U3 | MMUART0 through the fabric (the base design connects them; Linux's device tree leaves MMUART0 disabled) | the AN5165 design. With `DSP=yes`, a multiplexer gives the pins to the demo's [UART](../Acronyms.md#uart) or to MMUART0 (`../Apps/dsp/README.md`) |

The [FTDI](../Acronyms.md#ftdi) EEPROM sets all four channels to the UART type, with the same 16 mA drive on each group of pins. Both bank 2 channels share the 3.3 V supply `3P3V_FT`, and no component sits between U16 and the FPGA on either of them.

The MSS routes these pins with system registers that you can read on the board without `/dev/mem`: mount debugfs if it is not mounted (`mount -t debugfs none /sys/kernel/debug`), then:

```
grep -E '^(200|20c|210|214|254|258|25c|260):' /sys/kernel/debug/regmap/dummy-syscon@0x0000000020002000/registers
```

`200` is `IOMUX0_CR`: bit 7 (MMUART0) is 1, which sends MMUART0 to the fabric, and bits 8 (MMUART1) and 11 (MMUART4) are 0, which send them to the MSS I/O pads. `20c`, `210` and `214` (`IOMUX3_CR` to `IOMUX5_CR`) hold one nibble per pad, from pad 14 to pad 37: the value 5 means [MMUART](../Acronyms.md#mmuart), `b` is a [GPIO](../Acronyms.md#gpio), 3 is [SPI](../Acronyms.md#spi) and `f` is tri-state. Pads 15, 16, 19 and 20 read 5. `254` to `260` hold the pad configuration of pads 14 to 21, which reads `0x0829` for every pad: the input buffer on, the weak pull-up on, and the same drive. Pads 15 and 16 (channel C) and 19 and 20 (channel B) are therefore set up the same way.

On channel B, PC to board does not work. The pin that the FTDI chip drives reaches level 1 and 0 when you use it as a GPIO, and MMUART1 receives its own transmit in loopback (`TIOCM_LOOP`), so the chip and the UART block both work. The board's receive counter stays at 0, and a BREAK does not show. The HSS's prompt on this channel would show whether the pin carries data to the MSS at all.

Other UARTs on the board:

| UART | Address | Linux | Pins | Reaches | State |
|---|---|---|---|---|---|
| [CoreUART](../Acronyms.md#coreuart) (fabric) | `0x4000_0300` | `ttyCOREUART5`, interrupt 73 | `E14`, `E15` | the mikroBUS socket J6 | present [board]. It sent nothing to channel 4 at 9600 or 115200 baud, as the pins say. Nothing is attached to J6, so its output is untested |
| MMUART0, MMUART2, MMUART3 | `0x2000_0000`, `0x2010_2000`, `0x2010_4000` | device-tree nodes with `status = "disabled"` | MMUART0: the fabric pins `W21` and `Y21`. MMUART2 appears as the alternate function of pads 21 and 22 in the schematic, and those pads read `f` (tri-state) | MMUART0: channel D. The others reach no connector | not enabled |

`ttyS2` and `ttyS3` in the board's `/dev` are generic 8250 placeholders and have no hardware behind them [board].

## Address map

The addresses are the ones software uses. A fabric block sits behind an [AXI](../Acronyms.md#axi) or [APB](../Acronyms.md#apb) bridge ([FIC](../Acronyms.md#fic)) of the MSS.

| Block | Address | Size | Bridge | Linux | Notes |
|---|---|---|---|---|---|
| Fabric [RAM](../Acronyms.md#ram) (`MSS_LSRAM`) | `0x6000_0000` | 4 KB | FIC0 | `/dev/uio0` ("fpga_lsram") | [board] reads and writes correctly: 4,096 words, four patterns; 32-bit writes 165 MB/s, reads 27.6 MB/s |
| [DMA](../Acronyms.md#dma) controller ([CoreAXI4DMAController](../Acronyms.md#coreaxi4dmacontroller) 2.2.107) | `0x6001_0000` | 64 KB in the design, 4 KB mapped | FIC0 | `/dev/uio1`, interrupt via [PLIC](../Acronyms.md#plic) 120 | [board] 1000 copies in each direction, with an interrupt each, once you set `INTR_0_MASK_REG`. See below |
| DSP DMA window (`dsp_dma_port`, with `DSP_DMA=yes`) | `0x6002_0000` | 16 KB: the FIR at +0, the streaming FFT at +0x1000 | FIC0 | `/dev/uioN` ("dsp-window", `../Apps/dsp/dsp_window.dtso`) | slave 2 of the FIC0 interconnect, AXI4, 32 bits; a write beat queues a sample and a read beat takes a result (`../Apps/dsp/README.md`). [board] the CPU and the DMA controller both stream through it (`../Apps/dsp/dma_stream_test.cpp`): write lengths must be multiples of 16 bytes |
| [CorePWM](../Acronyms.md#corepwm) | `0x4000_0000` | 256 B | FIC3 | `pwmchip0` | [board] present. J6's [PWM](../Acronyms.md#pwm) pin is the output, and nothing is attached |
| [CoreGPIO](../Acronyms.md#coregpio) (LEDs) | `0x4000_0100` | 256 B | FIC3 | not in the device tree | [ref] only |
| [CoreI2C](../Acronyms.md#corei2c) | `0x4000_0200` | 256 B | FIC3 | `i2c-1`, interrupt via `MSS_INT_F2M[4]` | [board] bus scan found nothing; nothing is attached to the Raspberry Pi header |
| CoreUART | `0x4000_0300` | 256 B | FIC3 | `ttyCOREUART5` | see Serial ports |
| SPI for the 7-segment display | `0x4000_0400` | 256 B | FIC3 | not in the device tree | [ref]. No display is connected |
| `MIV_IHC` | `0x5000_0000` | 1 MB | FIC3 | not in the device tree | [ref] inter-hart communication |

Blocks of the MSS itself, from `/proc/iomem` [board]:

| Block | Address | Linux |
|---|---|---|
| PDMA | `0x0300_0000` | `3000000.dma-controller` |
| [SD](../Acronyms.md#sd)/eMMC controller | `0x2000_8000` | `mmc0` (the [microSD](../Acronyms.md#microsd) card on J17) |
| MMUART1 | `0x2010_0000` | `ttyS0` |
| Watchdog | `0x2010_1000` | `watchdog@20101000` |
| MMUART4 | `0x2010_6000` | `ttyS1` |
| SPI0, SPI1 | `0x2010_8000`, `0x2010_9000` | `spi@20108000`, `spi@20109000` (no `spidev` device) |
| [I2C](../Acronyms.md#i2c) | `0x2010_a000` | `i2c-0` |
| Ethernet ([GEM](../Acronyms.md#gem)) | `0x2011_0000` | `end0` (the interface is `end0`, not `eth0`) |
| GPIO0 (24 lines), GPIO2 (32 lines) | `0x2012_1000`, `0x2012_2000` | `gpiochip512`, `gpiochip536` |
| RTC | `0x2012_4000` | `rtc@20124000` |
| Mailbox | `0x3702_0800` | `mailbox@37020800` |

## Interrupts from the fabric

| Source | Line | Linux |
|---|---|---|
| DMA controller | `MSS_INT_F3M[2]` [ref] | PLIC 120 [board] |
| mikroBUS interrupt pin | `MSS_INT_F2M[3]` [ref] | |
| CoreI2C | `MSS_INT_F2M[4]` [ref] | |
| [DIP](../Acronyms.md#dip) switches SW1 to SW4 | `MSS_INT_F2M[6]` to `[9]` [ref] | no device-tree node |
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

The reference design's table also lists a fabric CoreGPIO for the LEDs at `0x4000_0100`, and Linux does not use it, so the two [LED](../Acronyms.md#led) sets might drive
the same LEDs or different ones. The board shows all eight light from the MSS GPIOs alone.

## Memory

| Region | Address | Size | Linux |
|---|---|---|---|
| [DDR](../Acronyms.md#ddr), as the kernel sees it | `0x8000_0000` and above | 547 MB | System RAM |
| `udmabuf-ddr-c0` (cached) | `0x8800_0000` | 32 MB | `/dev/udmabuf-ddr-c0` |
| `udmabuf-ddr-nc0` (non-cached) | `0xC800_0000` | 32 MB | `/dev/udmabuf-ddr-nc0` |
| `udmabuf-ddr-nc-wcb0` (non-cached, write-combined) | `0xD800_0000` | 32 MB | `/dev/udmabuf-ddr-nc-wcb0` |
| DMA pools reserved for the fabric | `0xC400_0000`, `0x14_1200_0000` | 64 MB, 256 MB | reserved in the device tree |

The board has 1 GB of [DDR4](../Acronyms.md#ddr4). The device tree reserves the pools above, so Linux sees 547 MB. A fabric DMA engine needs a physical
address, so use a `u-dma-buf` device (a program can `mmap` it and read its address from sysfs) and use the non-cached one unless you manage the cache yourself.

## The DMA controller

CoreAXI4DMAController's registers are in its user guide, which comes with the core (`COREAXI4DMACONTROLLER/2.2.107/fs/p2f0/CoreAXI4DMAController_UG.pdf` in the [IP](../Acronyms.md#ip) vault). The ones used so far, as offsets from the block's base:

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

- Any device on either I2C bus, any use of the PWM, the CoreUART's mikroBUS pins, the fabric CoreGPIO, the 7-segment SPI, MMUART0, MMUART2 and MMUART3.
- The prebuilt [Yocto](../Acronyms.md#yocto) image, and the job Microchip publishes (`make fetch-job`).

# tour: check every device of the Discovery Kit from Linux

`make run` runs `tour.sh` on the board, over ssh, and prints `ok`, `FAIL` or `skip` for each check. It reads and writes
nothing that matters: it never writes to the [SD](../../Acronyms.md#sd) card or the flash, and it puts the LEDs and the [PWM](../../Acronyms.md#pwm) back as it found them.
`make uart` sends data both ways through the board's [USB](../../Acronyms.md#usb) cable, from the computer that the cable plugs into.

```
make run                          # every section
make run SECTIONS="net sd"        # some sections
make run HOST=10.10.1.13          # ping a computer and measure throughput to it (run iperf3 -s there first)
make uart PYTHON=../../.venv/bin/python
```

`make run` pipes `tour.sh` into `sh` on the board. When you are logged in to the board, copy the script there (`scp tour.sh root@<address>:/tmp/`) and run it:

```
sh /tmp/tour.sh                          # every section
sh /tmp/tour.sh net sd                   # some sections
HOST=10.10.1.13 sh /tmp/tour.sh net      # ping a computer and measure throughput to it
```

## What each section checks

| Section | Device | What the checks do | Needs you |
|---|---|---|---|
| `system` | cores, memory, system controller | four cores online, memory, no failed unit, the chip's temperature against the 100 C junction limit, and three rail voltages (`hwmon`) | |
| `leds` | LED1 to LED8 (`leds-gpio`) | each [LED](../../Acronyms.md#led) switches on and off, and the readback follows | your eyes, to see them light in turn |
| `gpio` | the two [MSS](../../Acronyms.md#mss) [GPIO](../../Acronyms.md#gpio) chips | both chips exist, the eight LED lines are claimed, DIP5 to DIP8 read (GPIO2 lines 25 to 28) | |
| `pwm` | [CorePWM](../../Acronyms.md#corepwm) (16 channels) | channel 0 keeps a period and a duty cycle | a scope on the PWM pin, to see it |
| `i2c` | MSS [I2C](../../Acronyms.md#i2c) (`i2c-0`) and [CoreI2C](../../Acronyms.md#corei2c) (`i2c-1`) | both buses exist and scan without error | a device on the bus, to see an answer |
| `net` | VSC8221 [PHY](../../Acronyms.md#phy) and the MSS Ethernet | link, 1000 Mb/s, ping, throughput | `HOST` |
| `sd` | [microSD](../../Acronyms.md#microsd) | two reads of the first 16 MB match, and the read speed | |
| `rtc` | the RTC | `hwclock` reads | |
| `rng` | the hardware random number generator | 64 KB hold all 256 byte values, and two reads differ | |
| `dma` | the three `udmabuf` regions of [DDR](../../Acronyms.md#ddr) | 1 MB written and read back in each | |
| `uart` | MMUART1, MMUART4, [CoreUART](../../Acronyms.md#coreuart) | each port answers `stty` | `make uart`, for data |

`make uart` runs on the computer that the board's USB cable plugs into. It needs pyserial and pyftdi, and an ssh login to the board
that works without a password. It stops the Linux login on MMUART4 while it runs, and starts it again afterwards.

## What the board did (2026-11-26, the hub design with the Buildroot image)

`make run` passes all 34 checks, and the section `net` with `HOST` set passes 4 more, at 932 Mbit/s to a computer on the same switch. A mutated copy of the script,
with wrong limits and names, fails the right checks, so the checks can fail. `make uart` passes in both directions on MMUART4 at 115200 and 921600 baud, and on MMUART1
from the board to the host. These facts came out of the tour:

- **Which [UART](../../Acronyms.md#uart) is where.** `ttyS0` is MMUART1 ([FTDI](../../Acronyms.md#ftdi) channel B), and `ttyS1` is MMUART4 (FTDI channel C), which carries the Linux login. MSS MMUART_0
  reaches FTDI channel D (pins W21 and Y21) through the fabric in Microchip's base design, and the device tree has no node for it. The fabric CoreUART
  (`ttyCOREUART5`) is on the mikroBUS UART pins E14 and E15, not on the USB cable, so a jumper from its TX to its RX is the only way to test it here.
- **A host reader must run while the board sends.** The first version of `host_uart.py` read after the board had sent, and the host's small receive
  buffer (about 4 KB) dropped the rest. That looked like a fault in the board's UART, and was not one: a `cat` of the port on the host received all 9,400 bytes.
- **MMUART1 receives nothing from the host.** Through pyftdi, 70 bytes written to channel B never reach the board's receive counter, at 115200 and 9600 baud.
  The cause is not found.
- **The chip's temperature.** The system controller reports 57 to 59 C at idle. `temp1_max` is not a limit: the driver sets it to the highest value that it
  has sampled since it loaded (it read 60.3 C early on, and 61.0 C later). The junction limit in Microchip's datasheet for the extended commercial and industrial
  grades is 100 C, so the board is well inside it. The U1P05 rail reads 994 to 998 mV, which is 95% of 1.05 V, and whether that matters is not known.
- **The SD card reads at 8.7 MB/s**, which is slow for a card in a 1.8 V slot. The card's class is not known.
- **The watchdog has no sysfs attributes.** The tour does not open `/dev/watchdog`, because closing it can reset the board.
- **[SPI](../../Acronyms.md#spi) cannot be tested here.** `spidev` is built as a module (`spidev.ko` is in the image) but no SPI device exists, and a loopback needs a jumper wire.
- **Not exercised:** the [DMA](../../Acronyms.md#dma) controller (it wedged in an earlier test), the 7-segment display connector, mikroBUS, the Raspberry Pi header, the camera connector, [DDR4](../../Acronyms.md#ddr4) beyond the `udmabuf` regions, and the PHY's [EEPROM](../../Acronyms.md#eeprom).

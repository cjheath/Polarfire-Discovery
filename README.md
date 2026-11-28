# PolarFire SoC Discovery Kit

The PolarFire [SoC](Acronyms.md#soc) Discovery Kit ([MPFS-DISCO-KIT](Acronyms.md#mpfs-disco-kit)) carries an [MPFS095T](Acronyms.md#mpfs095t) chip in the FCSG325 package.
This repository documents the board and the chip, provides SystemVerilog that you can reuse on any
board, and contains a working demo with a Python host app. Each folder covers one of those topics,
and the table below tells you which folder to open. [`Acronyms.md`](Acronyms.md) says what each abbreviation
means and where to read more.

| You want to... | Go to |
|---|---|
| Drive the board's pre-loaded [FIR](Acronyms.md#fir) and [FFT](Acronyms.md#fft) demo from your computer | [`AN5165.py/`](AN5165.py/README.md) |
| Replace the demo's gateware, or learn what its hardware does | [`AN5165.hdl/`](AN5165.hdl/README.md) and [`DemoHardware.md`](AN5165.hdl/DemoHardware.md) |
| Build for the board with [Libero](Acronyms.md#libero) on Linux, run the licence server, or program the board without wearing out its Flash | [`Libero/`](Libero/README.md) |
| Run Linux on the board: fetch Microchip's image and job, write the [microSD](Acronyms.md#microsd) card, open the console | [`Linux/`](Linux/README.md) |
| Find which [FPGA](Acronyms.md#fpga) ball goes to which [LED](Acronyms.md#led), header pin or chip on the board | [`Board/`](Board/README.md) |
| Use a [PLL](Acronyms.md#pll), a [RAM](Acronyms.md#ram), the [eNVM](Acronyms.md#envm) or the [MSS](Acronyms.md#mss), or understand how the chip boots | [`PolarFire/`](PolarFire/README.md) |
| Use a ready-made interface or driver (LEDs, buttons, [SPI](Acronyms.md#spi), [I2C](Acronyms.md#i2c), [MDIO](Acronyms.md#mdio), the [PHY](Acronyms.md#phy)'s [EEPROM](Acronyms.md#eeprom), the Raspberry Pi header, mikroBUS) | [`Lib/`](Lib/README.md) |
| Put an FIR, FFT or [UART](Acronyms.md#uart) core in your design without Libero's cores | [`CoreIP/`](CoreIP/README.md) |

## What each folder holds

- The `PolarFire/` folder describes the chip, and its notes apply to any PolarFire board. They cover
  the clocking and RAM resources, the boot memories, and the way the MSS (the [RISC-V](Acronyms.md#risc-v) processor side
  of the chip) shares pins and buses with the fabric (the FPGA logic).
- The `Board/` folder describes this one board. It holds the pin map (`pins.csv`), the constraint
  files, the board's own demo design, and the scripts that build the pin map from Microchip's
  documents. A different board would get a folder of its own.
- The `Lib/` folder contains portable SystemVerilog. Each interface and driver in it names signals
  and never ball numbers, so it works on any board, and the ball numbers live in `Board/`.
- The `CoreIP/` folder contains synthesizable SystemVerilog clones of Microchip's [CoreUART](Acronyms.md#coreuart), [CoreFIR](Acronyms.md#corefir)
  and [CoreFFT](Acronyms.md#corefft). It also holds bit-exact Python models, behavioural models, and the test vectors
  captured from the board.
- The `AN5165.py/` folder holds the demo's Python host app: the driver, the command-line run and the
  [GUI](Acronyms.md#gui). It speaks the demo's UART protocol, so you do not need Microchip's Windows-only GUI.
- The `AN5165.hdl/` folder holds the demo's gateware: a clean-room rewrite, the specification of the
  hardware (`DemoHardware.md`), and the targets that fetch and rebuild Microchip's original design to
  compare with it.
- The `Libero/` folder holds what every Libero build here shares on Linux: how to install Libero and
  its [IP](Acronyms.md#ip) cores, how to run the licence server, the [USB](Acronyms.md#usb) set-up for the programmer, and the guard that
  stops you wasting the board's programming cycles.
- The `Linux/` folder fetches Microchip's prebuilt Linux image and FPGA job for the kit, writes the
  microSD card, and opens the serial console.
- The `tools/` folder holds what several folders share: the Verilator test helper and a PDF text
  extractor.

## Getting started

Three commands set up and check the repository:

```
make venv       # once: creates .venv and installs the Python packages
make check      # about a minute: the fast tests and lint of every folder
make test-all   # every simulation too (needs Verilator 5; about half an hour)
```

Each folder has a `Makefile` of its own, and `make` inside a folder lists what that folder can do
(for example `cd Lib && make`). The top-level `Makefile` only calls them all.

On Ubuntu 22.04 you also need to add Python's `venv` module, and to build Verilator 5 from source
because the package is version 4. The header of the top-level `Makefile` lists the commands.

## Building for the board

Libero SoC (2026.1) runs on Linux, and you can drive it without its GUI. `Libero/README.md` takes you
through installing it and its IP cores, setting up the licence server, and the USB access that the
programmer needs. Then, in `AN5165.hdl/`:

```
make fetch-microchip   # download Microchip's AN5165 design files (git does not track them)
make libero-check      # test that Libero, the cores, the licences and a display are ready
make stock-build       # rebuild Microchip's design with Libero (about 12 minutes)
```

Programming the board uses one of the Flash's 1000 specified programming cycles, so `make program`
refuses to run unless you add `CONFIRM=yes`, and `make verify` reads the board without programming it.
`Libero/README.md` has the details.

## Documents and design files

Microchip publishes the datasheets, manuals and schematic that this work cites, and this repository
does not contain them. Each README that cites one ends with a References section that gives its URL.
Two targets download them for you, and git ignores what they fetch:

- `make fetch-microchip` in `AN5165.hdl/` downloads Microchip's [AN5165](Acronyms.md#an5165) design files (without the
  Windows installer). The tests that compare against Microchip's original [RTL](Acronyms.md#rtl) need them, and skip with a
  message when they are missing.
- `make fetch` in `Board/` downloads the Discovery Kit's user guide, schematic and other manuals, and
  Microchip's reference design for the kit.

## Local files

`HANDOFF.md` records the state of the work for whoever continues it, and
`AN5165.py/ReverseEngineering.txt` is a progress log. Git does not track either file.

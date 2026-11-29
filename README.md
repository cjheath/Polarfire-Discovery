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
| Build the compilers and tools in a [Docker](Acronyms.md#docker) image, and compile programs for the board's Linux | [`Docker/`](Docker/README.md) |
| Run programs on the board's Linux that use the fabric: the hub, the DSP port and its [DMA](Acronyms.md#dma) streaming, the memory and the DMA controller | [`Apps/`](Apps/README.md) |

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
- The `Docker/` folder builds the image that holds the RISC-V compiler and everything else that Linux and the apps need, so that you do not install them on your computer.
- The `Apps/` folder holds the C++ programs that run on the board's Linux and use the fabric: `hub/` (the hub's registers), `dsp/` (the FIR and FFT cores, the counters and the DMA streaming),
  `tour/` (a walk through every peripheral), the small tests, `common/` (the bus and DMA classes that they share), and `apps.mk`, which compiles and copies a program to the board.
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

## The normal sequence

Each step names the folder to open and the command to run. Every step needs the ones before it, and the order goes from what costs nothing to what uses a programming cycle.

1. **Set up the repository** (this folder): `make venv`, then `make check` (see Getting started above).
2. **Fetch Microchip's documents and design files.** git does not track them. `make fetch-microchip` in `AN5165.hdl/` downloads the demo's design files, `make fetch` in `Board/`
   downloads the kit's manuals and Microchip's reference design, and `make fetch-hss` in `Board/` downloads the boot loader that the Linux designs carry.
3. **Set up Libero and build once.** Libero SoC (2026.1) runs on Linux, and you can drive it without its GUI. [`Libero/README.md`](Libero/README.md) takes you through installing it and its [IP](Acronyms.md#ip) cores,
   setting up the licence server, and the USB access that the programmer needs. Then `make libero-check` in `AN5165.hdl/` tests that it is ready, and `make stock-build` rebuilds Microchip's demo design
   (about 12 minutes). The build programs nothing, and it shows that your set-up works.
4. **Try the demo.** The kit ships with the AN5165 demo in its Flash, so you do not need to build or program anything for this. Connect the USB-C cable (J4) and run the host app of
   [`AN5165.py/`](AN5165.py/README.md) (its section "Run against the real board" gives the command, and there is a [GUI](Acronyms.md#gui) too). It filters and transforms a signal on the board and checks the result against its model.
5. **Rebuild the demo.** `make rewrite-build` in `AN5165.hdl/` builds this repository's own SystemVerilog for the demo, not Microchip's, with Libero in `build/rewrite`. You program it with
   `make program JOB=build/rewrite/TCL_Scripts/Libero_Project/designer/top/export/top.job CONFIRM=yes`, and the same host app runs it. Programming the board uses one of the Flash's 1000 specified
   programming cycles, so `make program` refuses to run unless you add `CONFIRM=yes`, and `make verify` reads the board without programming it. `Libero/README.md` has the details.
6. **Build the tools image.** `make image` in `Docker/` (about 40 to 100 minutes, once), and `make check` there compiles a program for the board to prove that it works.
7. **Build Linux.** `make build-linux LINUX=built` in `Linux/` builds the kernel and the root file system in a container (an hour or more) into `Linux/images/built/`.
8. **Build the design that Linux runs on.** `make ref-build REF_DEMO= REF_HSS=yes HUB=yes DSP=yes DSP_STREAM=yes DSP_DMA=yes REF_BUILD=build/dsp-dma2` in `Board/` builds Microchip's reference design with the
   HSS, the hub and the DSP port added (about an hour). `Board/README.md` explains each option.
9. **Build the provided apps.** `make all` in `Apps/`, `Apps/hub/` and `Apps/dsp/` compiles them for the board in containers of the tools image.
10. **Program the card and the board, and boot.** Write the card (`make sd DEVICE=/dev/sdX CONFIRM=yes LINUX=built` in `Linux/`, or `dd` on a Mac: see `Linux/README.md`), then
    `make program REF_BUILD=build/dsp-dma2 CONFIRM=yes` in `Board/`, then `make console` in `Linux/` and power-cycle the board. Add your public key to `/root/.ssh/authorized_keys` on the console,
    and `make run APP=lsram_test` in `Apps/` runs your first program on the board.

## Writing your own apps

An app has two halves: logic in the fabric, which you write in [RTL](Acronyms.md#rtl), and software on the board's Linux, which you write in C++. You can write either half alone: the software apps here need only the hub
and the DSP port, and an RTL block can wait for software to drive it.

**RTL apps.** Write a SystemVerilog block that sits on a bus and, if you want interrupts, one of the fabric's interrupt lines, and put it in the design with the same steps that put the hub in (see below).

- **Use the interfaces of `Lib/`.** Each one (`led_if`, `spi_if`, `i2c_if`, `uart_if`, `apb_if` and the others in `Lib/rtl/`) names signals and never ball numbers, and `Board/` maps them to the board's pins, so your block works on any board.
- **Take a slot on the bus.** `hub_block.sv` is the smallest example: a block of registers on one [APB](Acronyms.md#apb) slot of the FIC3 bus (256 bytes at `0x4000_0500`, one interrupt). `dsp_block.sv` in `AN5165.hdl/`
  shows a block with its own clocks, and the DMA window of `Lib/rtl/dsp_dma_port.sv` shows an AXI4 slave on the FIC0 bus at `0x6002_0000`, which the board's DMA controller can reach.
  `Board/Peripherals.md` has the address map and the interrupt numbers that are free.
- **Put it in the design.** `Board/README.md` ("The hub design") describes how the Makefile copies your files into Microchip's reference design and inserts Tcl snippets into its SmartDesign scripts. Copy `Board/hub/`
  and its Makefile rules for a block of your own. Test the block with Verilator first (`Lib/` and `tools/` have the helper), and use the clones in `CoreIP/` when your block contains an FIR, FFT or UART.

**C++ apps.** A program on the board reaches a block through [UIO](Acronyms.md#uio), with no kernel code to write.

- **Describe the block to Linux.** A device-tree overlay (`Apps/hub/hub.dtso` is the model) adds a `generic-uio` node for your block's address range and interrupt. `make load` in the app's folder copies the compiled overlay to the board and
  loads it (`Apps/common/load_overlay.sh`), and `/dev/uioN` appears.
- **Use `UioBus` and `DmaController`.** `Apps/common/uio_bus.hpp` maps the block's registers and waits for its interrupt, and `Apps/common/dma_controller.hpp` runs the fabric DMA controller. `Apps/hub/hub.hpp` and
  `Apps/dsp/dsp.hpp` are examples of a header that names the registers and wraps them in functions that any bus type can use, so the same code runs in simulation and on the board. `dsp::Stream` in `Apps/dsp/dsp_stream.hpp` streams blocks
  through the DMA window.
- **Compile and run.** Your app's Makefile starts with `include ../apps.mk`, and `make run APP=myapp` compiles it in the container, copies it to the board and runs it. `Apps/README.md` has the details.
- **A kernel driver.** If a block needs more than UIO gives (a block device, a network interface), add its options to the kernel with a configuration fragment. `Linux/README.md` ("Building the newest Linux") describes the three fragments that `make build-linux` applies, and
  `kernel.fragment` is the model for another. `Board/Peripherals.md` ("The DMA controller") describes the one driver that Microchip's kernel has for the fabric, which clears the DMA controller's interrupt for you.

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

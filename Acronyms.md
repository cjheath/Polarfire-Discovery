# Acronyms and terms

The documents in this repository use the vocabulary of FPGA design, RISC-V and embedded Linux. This page
says what each acronym stands for, what it means here, and where to read more. Each section is in the order
that you meet the words: the chip, the interfaces, the design, the tools, Linux, and the documents.

## The chip and the board

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| SoC | System on Chip | The PolarFire SoC puts an FPGA and a RISC-V processor cluster on one chip | [Wikipedia](https://en.wikipedia.org/wiki/System_on_a_chip) |
| FPGA | Field-Programmable Gate Array | Logic that you reconfigure by loading a bitstream. On this chip it is the "fabric" | [Wikipedia](https://en.wikipedia.org/wiki/Field-programmable_gate_array) |
| MSS | Microprocessor Subsystem | The hard RISC-V cores, memories and peripherals (UARTs, Ethernet, SD card and others) next to the fabric | [MSS Technical Reference Manual](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf) |
| RISC-V | Reduced Instruction Set Computer, version five | The open instruction set of the MSS cores. Its documents call each core a *hart* (hardware thread) | [riscv.org](https://riscv.org/) |
| MPFS095T | Microchip PolarFire SoC, size class 095 | The chip on the Discovery Kit. FCSG325 is its package, a 325-ball grid | [PolarFire SoC datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| eNVM | embedded Non-Volatile Memory | Flash in the MSS. It holds the boot loader (HSS) | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| sNVM | secure Non-Volatile Memory | Flash in the fabric side, for keys and small amounts of data | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| uPROM | user Programmable Read-Only Memory | Read-only memory in the fabric that a design can initialise | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| LSRAM, uSRAM | Large and micro Static RAM | The two kinds of RAM block in the fabric: 20-kilobit blocks (`RAM1K20`) and 64 × 12-bit blocks (`RAM64X12`) in Libero's reports | [Fabric User Guide](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_PolarFire_SoC_FPGA_Fabric_User_Guide_VB.pdf) |
| RAM, ROM | Random-Access Memory, Read-Only Memory | Memory that you read and write, and memory that you only read | [RAM](https://en.wikipedia.org/wiki/Random-access_memory), [ROM](https://en.wikipedia.org/wiki/Read-only_memory) |
| DDR4 | Double Data Rate 4 (SDRAM) | The kit's main memory for the MSS | [Wikipedia](https://en.wikipedia.org/wiki/DDR4_SDRAM) |
| PLL | Phase-Locked Loop | Makes a fast clock from a slow one (50 MHz in, 200 MHz out in the AN5165 design) | [Wikipedia](https://en.wikipedia.org/wiki/Phase-locked_loop) |
| CCC | Clock Conditioning Circuit | The PolarFire block that holds a PLL, with dividers and delays | [Clocking Resources User Guide](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/Microchip_PolarFire_FPGA_and_PolarFire_SoC_FPGA_Clocking_Resources_User_Guide_VB.pdf) |
| DSN | Device Serial Number | The chip's unique 128-bit number, which FlashPro prints when it verifies. (A `.DSN` file is an unrelated OrCAD schematic) | [`Libero/README.md`](Libero/README.md) |
| PCB | Printed Circuit Board | The kit's board. `Board/` describes its pins | [Wikipedia](https://en.wikipedia.org/wiki/Printed_circuit_board) |
| BRD | board | Cadence Allegro's PCB file format (the published Rev 2 design) | [Wikipedia](https://en.wikipedia.org/wiki/Allegro_(software)) |
| LED, DIP | Light-Emitting Diode, Dual In-line Package | The kit's lights and its row of switches | [LED](https://en.wikipedia.org/wiki/Light-emitting_diode), [DIP switch](https://en.wikipedia.org/wiki/DIP_switch) |
| GPIO | General-Purpose Input/Output | A pin that a design drives or reads, such as the Raspberry Pi header pins | [Wikipedia](https://en.wikipedia.org/wiki/General-purpose_input/output) |

## Interfaces and protocols

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| UART | Universal Asynchronous Receiver-Transmitter | A serial port. The AN5165 demo talks to your computer at 115200 baud through one | [Wikipedia](https://en.wikipedia.org/wiki/Universal_asynchronous_receiver-transmitter) |
| FTDI, FT4232HL | Future Technology Devices International | The company and the USB-to-four-serial chip on the kit. It provides the programmer's JTAG port and three UARTs | [Wikipedia](https://en.wikipedia.org/wiki/FTDI) |
| USB | Universal Serial Bus | The kit's connection to your computer, for power, programming and the UARTs | [Wikipedia](https://en.wikipedia.org/wiki/USB) |
| JTAG | Joint Test Action Group | The interface the programmer uses to load a design into the chip | [Wikipedia](https://en.wikipedia.org/wiki/JTAG) |
| I2C | Inter-Integrated Circuit | A two-wire bus for small chips, such as the Ethernet PHY's EEPROM and the camera | [Wikipedia](https://en.wikipedia.org/wiki/I%C2%B2C) |
| SPI | Serial Peripheral Interface | A four-wire bus for chips such as flash memories and displays | [Wikipedia](https://en.wikipedia.org/wiki/Serial_Peripheral_Interface) |
| EEPROM | Electrically Erasable Programmable Read-Only Memory | A small memory chip that you rewrite over I2C | [Wikipedia](https://en.wikipedia.org/wiki/EEPROM) |
| MDIO | Management Data Input/Output | The two-wire interface that configures an Ethernet PHY. `Lib/` has a driver | [Wikipedia](https://en.wikipedia.org/wiki/Management_Data_Input/Output) |
| PHY | Physical layer (chip) | The Ethernet chip on the kit, a VSC8221, between the MSS and the RJ45 socket | [Wikipedia](https://en.wikipedia.org/wiki/PHY_(chip)) |
| SGMII | Serial Gigabit Media-Independent Interface | The serial link between the MSS's Ethernet MAC and the PHY | [Wikipedia](https://en.wikipedia.org/wiki/Media-independent_interface#SGMII) |
| MAC | Media Access Control (also: Medium Access Control) | Two meanings here: the Ethernet MAC block in the MSS (GEM, below), and a network card's hardware address, which Microchip's licence server is bound to | [Wikipedia](https://en.wikipedia.org/wiki/MAC_address) |
| GEM | Gigabit Ethernet MAC | The Cadence Ethernet controller in the MSS that Linux drives with its `macb` driver | [Linux driver documentation](https://docs.kernel.org/networking/index.html) |
| RJ45 | Registered Jack 45 | The Ethernet socket | [Wikipedia](https://en.wikipedia.org/wiki/Registered_jack#RJ45) |
| MIPI CSI-2 | Mobile Industry Processor Interface, Camera Serial Interface 2 | The kit's camera connector J11 | [Wikipedia](https://en.wikipedia.org/wiki/Camera_Serial_Interface) |
| SD, microSD | Secure Digital | The card socket J17. The HSS boots Linux from a card in it | [Wikipedia](https://en.wikipedia.org/wiki/SD_card) |
| APB, AXI | Advanced Peripheral Bus, Advanced eXtensible Interface | ARM's on-chip buses, which the MSS and the cores in the fabric speak | [AMBA](https://en.wikipedia.org/wiki/Advanced_Microcontroller_Bus_Architecture) |

## The design

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| HDL | Hardware Description Language | Text that describes hardware: Verilog, SystemVerilog and VHDL | [Wikipedia](https://en.wikipedia.org/wiki/Hardware_description_language) |
| RTL | Register-Transfer Level | The style of an HDL design that names registers and the logic between them. "The RTL" is the source of a design | [Wikipedia](https://en.wikipedia.org/wiki/Register-transfer_level) |
| SV | SystemVerilog | The HDL of this repository's own code (`.sv` files) | [Wikipedia](https://en.wikipedia.org/wiki/SystemVerilog) |
| VHDL | VHSIC Hardware Description Language | The HDL of Microchip's CoreFIR | [Wikipedia](https://en.wikipedia.org/wiki/VHDL) |
| FSM | Finite-State Machine | A circuit that steps through a fixed set of states. The demo's control logic is one | [Wikipedia](https://en.wikipedia.org/wiki/Finite-state_machine) |
| FIR | Finite Impulse Response | A digital filter that multiplies recent input samples by fixed coefficients and adds them | [Wikipedia](https://en.wikipedia.org/wiki/Finite_impulse_response) |
| FFT | Fast Fourier Transform | The algorithm that turns a signal into its frequencies | [Wikipedia](https://en.wikipedia.org/wiki/Fast_Fourier_transform) |
| DSP | Digital Signal Processing | Filtering and transforming sampled signals; also the name of the demo's design (`PFSOC_DSP_FLOW_TOP`) | [Wikipedia](https://en.wikipedia.org/wiki/Digital_signal_processing) |
| IP | Intellectual Property (core) | A ready-made block, such as CoreUART, CoreFIR or CoreFFT, that you instantiate in a design | [Wikipedia](https://en.wikipedia.org/wiki/Semiconductor_intellectual_property_core) |
| LUT | Look-Up Table | The basic logic cell of an FPGA (a 4LUT has four inputs). Libero's reports count them | [Wikipedia](https://en.wikipedia.org/wiki/Lookup_table#Hardware_LUTs) |
| SDC | Synopsys Design Constraints | The timing constraints file of a design: clock frequencies and delays | [static timing analysis](https://en.wikipedia.org/wiki/Static_timing_analysis) |
| PDC | Physical Design Constraints | Microchip's pin and placement constraints file, which says which signal goes to which ball. `Board/constraints/` | [Libero SoC](https://www.microchip.com/Libero) |
| SHA-256 | Secure Hash Algorithm, 256 bits | The checksum this repository records for each download and each job | [Wikipedia](https://en.wikipedia.org/wiki/SHA-2) |

## Tools and files

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| Libero | Libero SoC Design Suite | Microchip's FPGA tool: synthesis, place and route, timing, programming. You run it without its GUI | [Libero SoC](https://www.microchip.com/Libero) |
| FPExpress | FlashPro Express | The Libero tool that reads a programming *job* and loads it into the chip over JTAG | [Libero SoC](https://www.microchip.com/Libero) |
| job | FlashPro Express job (`.job`) | A file that holds a bitstream for the fabric, and optionally the sNVM and eNVM contents | [`Libero/README.md`](Libero/README.md) |
| HSS | Hart Software Services | Microchip's boot loader and monitor. It runs from eNVM, starts the RISC-V cores and loads Linux from the SD card | [GitHub](https://github.com/polarfire-soc/hart-software-services) |
| MegaVault | (Microchip's name) | The package of IP cores that Libero needs. It is copied into Libero's *vault* | [`Libero/README.md`](Libero/README.md) |
| FlexLM | Flexible License Manager (now FlexNet Publisher) | The licence server that Libero, Synplify and ModelSim ask. `lmgrd` is its daemon | [Wikipedia](https://en.wikipedia.org/wiki/FlexNet_Publisher) |
| Tcl | Tool Command Language | The scripting language of Libero: the AN5165 and reference-design builds are Tcl scripts | [Wikipedia](https://en.wikipedia.org/wiki/Tcl) |
| HLS | High-Level Synthesis | Turning C++ into hardware. Libero's SmartHLS does this; this repository does not use it | [Wikipedia](https://en.wikipedia.org/wiki/High-level_synthesis) |
| GUI, CLI | Graphical User Interface, Command-Line Interface | The two ways to run `AN5165.py`, and to run Libero | [GUI](https://en.wikipedia.org/wiki/Graphical_user_interface), [CLI](https://en.wikipedia.org/wiki/Command-line_interface) |

## Linux

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| BSP | Board Support Package | The software that makes Linux run on one board: the kernel, device tree and drivers. Microchip's Yocto BSP made the image of `Linux/` | [Wikipedia](https://en.wikipedia.org/wiki/Board_support_package) |
| Yocto | (the Yocto Project) | A build system for embedded Linux images | [yoctoproject.org](https://www.yoctoproject.org/) |
| Buildroot | (name) | A simpler build system for embedded Linux. `make build-linux` uses it | [buildroot.org](https://buildroot.org/) |
| WIC | OpenEmbedded Image Creator | The disk-image format (`.wic`, often `.wic.gz`) of a Yocto SD-card image | [Yocto documentation](https://docs.yoctoproject.org/) |
| U-Boot | Universal Boot Loader | The loader that the HSS starts, and that starts the Linux kernel | [Wikipedia](https://en.wikipedia.org/wiki/Das_U-Boot) |
| DHCP | Dynamic Host Configuration Protocol | How the board gets an address from your router when you plug in Ethernet | [Wikipedia](https://en.wikipedia.org/wiki/Dynamic_Host_Configuration_Protocol) |
| mDNS | multicast Domain Name System | How `mpfs-disco-kit.local` can resolve without a DNS entry | [Wikipedia](https://en.wikipedia.org/wiki/Multicast_DNS) |
| SSH | Secure Shell | Remote login to the board once Linux and the network are up | [Wikipedia](https://en.wikipedia.org/wiki/Secure_Shell) |

## Documents and names in this repository

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| AN5165 | Application Note 5165 | Microchip's document and design files for the demo that the kit ships with: the FIR filter and FFT, driven over a serial port | [Microchip](https://www.microchip.com/en-us/application-notes/an5165.html) |
| UG | User Guide | Microchip's manuals, such as the Discovery Kit User Guide (`[UG 3.10]` cites its section 3.10) | [Board/README.md](Board/README.md) |
| TRM | Technical Reference Manual | The manual of the MSS | [MSS Technical Reference Manual](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf) |
| DS | Datasheet | `DS00004248` is the PolarFire SoC datasheet | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| MPFS-DISCO-KIT | Microchip PolarFire SoC Discovery Kit | The name of the kit | [Microchip](https://www.microchip.com/en-us/development-tool/MPFS-DISCO-KIT) |
| CoreUART, CoreFIR, CoreFFT | (Microchip's IP cores) | The cores of the AN5165 design. `CoreIP/` has clean-room, synthesizable copies | [`CoreIP/README.md`](CoreIP/README.md) |

## Words that are not acronyms

- **Fabric** is the programmable logic of the FPGA, as distinct from the MSS.
- **Bitstream** is the file of bits that configures the fabric. A *job* wraps one for FlashPro Express.
- **Gateware** is the design that you load into the FPGA, as distinct from software that runs on a processor.
- **Hart** is RISC-V's word for a hardware thread: one core of the MSS.
- **Vault** is the folder where Libero keeps the IP cores that its scripts ask for.
- **Verilator** is an open-source simulator that this repository's tests use ([verilator.org](https://verilator.org/)).

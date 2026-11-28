# Acronyms and terms

The documents in this repository use the vocabulary of FPGA design, RISC-V and embedded Linux. This page
says what each acronym stands for, what it means here, and where to read more. Each section is in the order
that you meet the words: the chip, the interfaces, the design, the tools, Linux, and the documents.

## The chip and the board

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| <a id="soc"></a>SoC | System on Chip | The PolarFire SoC puts an [FPGA](#fpga) and a [RISC-V](#risc-v) processor cluster on one chip | [Wikipedia](https://en.wikipedia.org/wiki/System_on_a_chip) |
| <a id="fpga"></a>FPGA | Field-Programmable Gate Array | Logic that you reconfigure by loading a bitstream. On this chip it is the "fabric" | [Wikipedia](https://en.wikipedia.org/wiki/Field-programmable_gate_array) |
| <a id="mss"></a>MSS | Microprocessor Subsystem | The hard [RISC-V](#risc-v) cores, memories and peripherals ([UART](#uart)s, Ethernet, [SD](#sd) card and others) next to the fabric | [MSS Technical Reference Manual](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf) |
| <a id="risc-v"></a>RISC-V | Reduced Instruction Set Computer, version five | The open instruction set of the [MSS](#mss) cores. Its documents call each core a *hart* (hardware thread) | [riscv.org](https://riscv.org/) |
| <a id="mpfs095t"></a>MPFS095T | Microchip PolarFire [SoC](#soc), size class 095 | The chip on the Discovery Kit. FCSG325 is its package, a 325-ball grid | [PolarFire SoC datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| <a id="envm"></a>eNVM | embedded Non-Volatile Memory | Flash in the [MSS](#mss). It holds the boot loader ([HSS](#hss)) | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| <a id="snvm"></a>sNVM | secure Non-Volatile Memory | Flash in the fabric side, for keys and small amounts of data | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| <a id="uprom"></a>uPROM | user Programmable Read-Only Memory | Read-only memory in the fabric that a design can initialise | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| <a id="lsram"></a><a id="usram"></a>LSRAM, uSRAM | Large and micro Static [RAM](#ram) | The two kinds of [RAM](#ram) block in the fabric: 20-kilobit blocks (`RAM1K20`) and 64 × 12-bit blocks (`RAM64X12`) in [Libero](#libero)'s reports | [Fabric User Guide](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_PolarFire_SoC_FPGA_Fabric_User_Guide_VB.pdf) |
| <a id="ram"></a><a id="rom"></a>RAM, ROM | Random-Access Memory, Read-Only Memory | Memory that you read and write, and memory that you only read | [RAM](https://en.wikipedia.org/wiki/Random-access_memory), [ROM](https://en.wikipedia.org/wiki/Read-only_memory) |
| <a id="ddr"></a><a id="ddr4"></a>DDR, DDR4 | Double Data Rate, version 4 (SDRAM) | The kit's main memory for the [MSS](#mss) | [Wikipedia](https://en.wikipedia.org/wiki/DDR4_SDRAM) |
| <a id="pll"></a>PLL | Phase-Locked Loop | Makes a fast clock from a slow one (50 MHz in, 200 MHz out in the [AN5165](#an5165) design) | [Wikipedia](https://en.wikipedia.org/wiki/Phase-locked_loop) |
| <a id="ccc"></a>CCC | Clock Conditioning Circuit | The PolarFire block that holds a [PLL](#pll), with dividers and delays | [Clocking Resources User Guide](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/Microchip_PolarFire_FPGA_and_PolarFire_SoC_FPGA_Clocking_Resources_User_Guide_VB.pdf) |
| <a id="vco"></a><a id="pfd"></a>VCO, PFD | Voltage-Controlled Oscillator, Phase-Frequency Detector | The two main parts of a [PLL](#pll): the PFD compares the divided output with the reference, and the VCO makes the fast clock | [VCO](https://en.wikipedia.org/wiki/Voltage-controlled_oscillator), [phase detector](https://en.wikipedia.org/wiki/Phase_detector) |
| <a id="rfdiv"></a><a id="fbdiv"></a>RFDIV, FBDIV | Reference divider, Feedback divider | The settings of a [CCC](#ccc)'s [PLL](#pll). The frequency at the [PFD](#pfd) is the reference divided by RFDIV, and the [VCO](#vco) runs at that times FBDIV | [`PolarFire/FabricResources.md`](PolarFire/FabricResources.md) |
| <a id="dsn"></a>DSN | Device Serial Number | The chip's unique 128-bit number, which FlashPro prints when it verifies. (A `.DSN` file is an unrelated OrCAD schematic) | [`Libero/README.md`](Libero/README.md) |
| <a id="pcb"></a>PCB | Printed Circuit Board | The kit's board. `Board/` describes its pins | [Wikipedia](https://en.wikipedia.org/wiki/Printed_circuit_board) |
| <a id="brd"></a>BRD | board | Cadence Allegro's [PCB](#pcb) file format (the published Rev 2 design) | [Wikipedia](https://en.wikipedia.org/wiki/Allegro_(software)) |
| <a id="led"></a><a id="dip"></a>LED, DIP | Light-Emitting Diode, Dual In-line Package | The kit's lights and its row of switches | [LED](https://en.wikipedia.org/wiki/Light-emitting_diode), [DIP switch](https://en.wikipedia.org/wiki/DIP_switch) |
| <a id="gpio"></a>GPIO | General-Purpose Input/Output | A pin that a design drives or reads, such as the Raspberry Pi header pins | [Wikipedia](https://en.wikipedia.org/wiki/General-purpose_input/output) |
| <a id="fic"></a>FIC | Fabric Interface Controller | The bridges between the [MSS](#mss) and the fabric. FIC0 and FIC1 are 64-bit AXI4 ports and FIC3 is a 32-bit [APB](#apb) port. The reference design's peripherals sit behind FIC3, and so will the hub | [MSS Technical Reference Manual](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf) |
| <a id="mmuart"></a>MMUART | Multi-Mode Universal Asynchronous Receiver-Transmitter | The [MSS](#mss)'s serial ports, MMUART0 to MMUART4. On the kit, MMUART1 carries the [HSS](#hss)'s messages, MMUART4 is the Linux console, and MMUART0 reaches the USB cable's fourth channel through the fabric | [`Board/Peripherals.md`](Board/Peripherals.md) |
| <a id="plic"></a>PLIC | Platform-Level Interrupt Controller | [RISC-V](#risc-v)'s interrupt router: interrupts from the [MSS](#mss) peripherals and from the fabric reach the cores through it, and Linux lists them in `/proc/interrupts` | [RISC-V PLIC specification](https://github.com/riscv/riscv-plic-spec) |
| <a id="dma"></a>DMA | Direct Memory Access | A block that copies data between memories without the processor moving every word. The base design has a fabric DMA controller ([CoreAXI4DMAController](#coreaxi4dmacontroller)) at `0x6001_0000`, and the [MSS](#mss) has its own (PDMA) | [Wikipedia](https://en.wikipedia.org/wiki/Direct_memory_access) |
| <a id="hsio"></a>HSIO | High-Speed I/O | The kind of I/O pin on bank 0 of this chip, which runs at 1.8 V. The [LED](#led)s, buttons, [DIP](#dip) switch, [UART](#uart) D and the 50 MHz clock are on it | [`Board/README.md`](Board/README.md) |
| <a id="pwm"></a>PWM | Pulse-Width Modulation | A signal that switches on and off quickly, and whose on-time sets the power or brightness. [CorePWM](#corepwm) drives the mikroBUS socket's PWM pin | [Wikipedia](https://en.wikipedia.org/wiki/Pulse-width_modulation) |
| <a id="ecc"></a>ECC | Error-Correcting Code | Extra bits that a memory stores with its data, so that it finds and corrects a flipped bit. Only some of the fabric's [RAM](#ram) shapes have it | [Wikipedia](https://en.wikipedia.org/wiki/ECC_memory) |
| <a id="emmc"></a>eMMC | embedded MultiMediaCard | Flash storage soldered to a board and read through the same kind of controller as an [SD](#sd) card. The [MSS](#mss) has an SD/eMMC controller, and the Discovery Kit has a [microSD](#microsd) socket | [Wikipedia](https://en.wikipedia.org/wiki/EMMC) |

## Interfaces and protocols

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| <a id="uart"></a>UART | Universal Asynchronous Receiver-Transmitter | A serial port. The [AN5165](#an5165) demo talks to your computer at 115200 baud through one | [Wikipedia](https://en.wikipedia.org/wiki/Universal_asynchronous_receiver-transmitter) |
| <a id="rxrdy"></a><a id="txrdy"></a><a id="oen"></a><a id="wen"></a>RXRDY, TXRDY, OEN, WEN | Receive ready, transmit ready, output enable, write enable | The handshake signals of [CoreUART](#coreuart)'s parallel interface. RXRDY says that a received byte waits, and TXRDY says that it can take a byte to send. OEN is the read strobe and WEN the write strobe, both active low | [`AN5165.hdl/README.md`](AN5165.hdl/README.md) |
| <a id="ftdi"></a><a id="ft4232hl"></a>FTDI, FT4232HL | Future Technology Devices International | The company and the USB-to-four-serial chip on the kit. It provides the programmer's [JTAG](#jtag) port and three [UART](#uart)s | [Wikipedia](https://en.wikipedia.org/wiki/FTDI) |
| <a id="usb"></a>USB | Universal Serial Bus | The kit's connection to your computer, for power, programming and the [UART](#uart)s | [Wikipedia](https://en.wikipedia.org/wiki/USB) |
| <a id="jtag"></a>JTAG | Joint Test Action Group | The interface the programmer uses to load a design into the chip | [Wikipedia](https://en.wikipedia.org/wiki/JTAG) |
| <a id="i2c"></a>I2C | Inter-Integrated Circuit | A two-wire bus for small chips, such as the Ethernet [PHY](#phy)'s [EEPROM](#eeprom) and the camera | [Wikipedia](https://en.wikipedia.org/wiki/I%C2%B2C) |
| <a id="spi"></a>SPI | Serial Peripheral Interface | A four-wire bus for chips such as flash memories and displays | [Wikipedia](https://en.wikipedia.org/wiki/Serial_Peripheral_Interface) |
| <a id="sclk"></a><a id="mosi"></a><a id="miso"></a>SCLK, MOSI, MISO | Serial Clock, Master Out Slave In, Master In Slave Out | [SPI](#spi)'s clock wire, the wire from the controller to the device, and the wire back. Newer documents call the last two COPI and CIPO | [Wikipedia](https://en.wikipedia.org/wiki/Serial_Peripheral_Interface) |
| <a id="eeprom"></a>EEPROM | Electrically Erasable Programmable Read-Only Memory | A small memory chip that you rewrite over [I2C](#i2c) | [Wikipedia](https://en.wikipedia.org/wiki/EEPROM) |
| <a id="mdio"></a><a id="mdc"></a>MDIO, MDC | Management Data Input/Output, Management Data Clock | The two-wire interface that configures an Ethernet [PHY](#phy): MDIO carries the data and MDC the clock. `Lib/` has a driver | [Wikipedia](https://en.wikipedia.org/wiki/Management_Data_Input/Output) |
| <a id="phy"></a>PHY | Physical layer (chip) | The Ethernet chip on the kit, a VSC8221, between the [MSS](#mss) and the [RJ45](#rj45) socket | [Wikipedia](https://en.wikipedia.org/wiki/PHY_(chip)) |
| <a id="sgmii"></a>SGMII | Serial Gigabit Media-Independent Interface | The serial link between the [MSS](#mss)'s Ethernet [MAC](#mac) and the [PHY](#phy) | [Wikipedia](https://en.wikipedia.org/wiki/Media-independent_interface#SGMII) |
| <a id="mac"></a>MAC | Media Access Control (also: Medium Access Control) | Two meanings here: the Ethernet MAC block in the [MSS](#mss) ([GEM](#gem), below), and a network card's hardware address, which Microchip's licence server is bound to | [Wikipedia](https://en.wikipedia.org/wiki/MAC_address) |
| <a id="gem"></a>GEM | Gigabit Ethernet [MAC](#mac) | The Cadence Ethernet controller in the [MSS](#mss) that Linux drives with its `macb` driver | [Linux driver documentation](https://docs.kernel.org/networking/index.html) |
| <a id="rj45"></a>RJ45 | Registered Jack 45 | The Ethernet socket | [Wikipedia](https://en.wikipedia.org/wiki/Registered_jack#RJ45) |
| <a id="mipi-csi-2"></a>MIPI CSI-2 | Mobile Industry Processor Interface, Camera Serial Interface 2 | The kit's camera connector J11 | [Wikipedia](https://en.wikipedia.org/wiki/Camera_Serial_Interface) |
| <a id="sd"></a><a id="microsd"></a>SD, microSD | Secure Digital | The card socket J17. The [HSS](#hss) boots Linux from a card in it | [Wikipedia](https://en.wikipedia.org/wiki/SD_card) |
| <a id="apb"></a><a id="axi"></a>APB, AXI | Advanced Peripheral Bus, Advanced eXtensible Interface | ARM's on-chip buses, which the [MSS](#mss) and the cores in the fabric speak | [AMBA](https://en.wikipedia.org/wiki/Advanced_Microcontroller_Bus_Architecture) |
| <a id="irq"></a>IRQ | Interrupt Request | A signal that a block raises to ask the processor for attention. The hub's `irq_o` is one, and the fabric can raise up to 64 of them (`MSS_INT_F2M`) | [Wikipedia](https://en.wikipedia.org/wiki/Interrupt_request) |
| <a id="lvds"></a>LVDS | Low-Voltage Differential Signaling | A signalling standard that sends each signal on a pair of wires. The kit's 125 MHz oscillator uses it | [Wikipedia](https://en.wikipedia.org/wiki/Low-voltage_differential_signaling) |

## The design

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| <a id="hdl"></a>HDL | Hardware Description Language | Text that describes hardware: Verilog, SystemVerilog and [VHDL](#vhdl) | [Wikipedia](https://en.wikipedia.org/wiki/Hardware_description_language) |
| <a id="rtl"></a>RTL | Register-Transfer Level | The style of an [HDL](#hdl) design that names registers and the logic between them. "The RTL" is the source of a design | [Wikipedia](https://en.wikipedia.org/wiki/Register-transfer_level) |
| <a id="sv"></a>SV | SystemVerilog | The [HDL](#hdl) of this repository's own code (`.sv` files) | [Wikipedia](https://en.wikipedia.org/wiki/SystemVerilog) |
| <a id="vhdl"></a>VHDL | VHSIC Hardware Description Language | The [HDL](#hdl) of Microchip's [CoreFIR](#corefir) | [Wikipedia](https://en.wikipedia.org/wiki/VHDL) |
| <a id="fsm"></a>FSM | Finite-State Machine | A circuit that steps through a fixed set of states. The demo's control logic is one | [Wikipedia](https://en.wikipedia.org/wiki/Finite-state_machine) |
| <a id="fir"></a>FIR | Finite Impulse Response | A digital filter that multiplies recent input samples by fixed coefficients and adds them | [Wikipedia](https://en.wikipedia.org/wiki/Finite_impulse_response) |
| <a id="fft"></a>FFT | Fast Fourier Transform | The algorithm that turns a signal into its frequencies | [Wikipedia](https://en.wikipedia.org/wiki/Fast_Fourier_transform) |
| <a id="dsp"></a>DSP | Digital Signal Processing | Filtering and transforming sampled signals; also the name of the demo's design (`PFSOC_DSP_FLOW_TOP`) | [Wikipedia](https://en.wikipedia.org/wiki/Digital_signal_processing) |
| <a id="ip"></a>IP | Intellectual Property (core) | A ready-made block, such as [CoreUART](#coreuart), [CoreFIR](#corefir) or [CoreFFT](#corefft), that you instantiate in a design | [Wikipedia](https://en.wikipedia.org/wiki/Semiconductor_intellectual_property_core) |
| <a id="lut"></a>LUT | Look-Up Table | The basic logic cell of an [FPGA](#fpga) (a 4LUT has four inputs). [Libero](#libero)'s reports count them | [Wikipedia](https://en.wikipedia.org/wiki/Lookup_table#Hardware_LUTs) |
| <a id="sdc"></a>SDC | Synopsys Design Constraints | The timing constraints file of a design: clock frequencies and delays | [static timing analysis](https://en.wikipedia.org/wiki/Static_timing_analysis) |
| <a id="pdc"></a>PDC | Physical Design Constraints | Microchip's pin and placement constraints file, which says which signal goes to which ball. `Board/constraints/` | [Libero SoC](https://www.microchip.com/Libero) |
| <a id="sha-256"></a>SHA-256 | Secure Hash Algorithm, 256 bits | The checksum this repository records for each download and each job | [Wikipedia](https://en.wikipedia.org/wiki/SHA-2) |

## Tools and files

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| <a id="libero"></a>Libero | Libero [SoC](#soc) Design Suite | Microchip's [FPGA](#fpga) tool: synthesis, place and route, timing, programming. You run it without its [GUI](#gui) | [Libero SoC](https://www.microchip.com/Libero) |
| <a id="fpexpress"></a>FPExpress | FlashPro Express | The [Libero](#libero) tool that reads a programming *job* and loads it into the chip over [JTAG](#jtag) | [Libero SoC](https://www.microchip.com/Libero) |
| <a id="job"></a>job | FlashPro Express job (`.job`) | A file that holds a bitstream for the fabric, and optionally the [sNVM](#snvm) and [eNVM](#envm) contents | [`Libero/README.md`](Libero/README.md) |
| <a id="hss"></a>HSS | Hart Software Services | Microchip's boot loader and monitor. It runs from [eNVM](#envm), starts the [RISC-V](#risc-v) cores and loads Linux from the [SD](#sd) card | [GitHub](https://github.com/polarfire-soc/hart-software-services) |
| <a id="megavault"></a>MegaVault | (Microchip's name) | The package of [IP](#ip) cores that [Libero](#libero) needs. It is copied into Libero's *vault* | [`Libero/README.md`](Libero/README.md) |
| <a id="flexlm"></a>FlexLM | Flexible License Manager (now FlexNet Publisher) | The licence server that [Libero](#libero), Synplify and ModelSim ask. `lmgrd` is its daemon | [Wikipedia](https://en.wikipedia.org/wiki/FlexNet_Publisher) |
| <a id="tcl"></a>Tcl | Tool Command Language | The scripting language of [Libero](#libero): the [AN5165](#an5165) and reference-design builds are Tcl scripts | [Wikipedia](https://en.wikipedia.org/wiki/Tcl) |
| <a id="hls"></a>HLS | High-Level Synthesis | Turning C++ into hardware. [Libero](#libero)'s SmartHLS does this; this repository does not use it | [Wikipedia](https://en.wikipedia.org/wiki/High-level_synthesis) |
| <a id="gui"></a><a id="cli"></a>GUI, CLI | Graphical User Interface, Command-Line Interface | The two ways to run `AN5165.py`, and to run [Libero](#libero) | [GUI](https://en.wikipedia.org/wiki/Graphical_user_interface), [CLI](https://en.wikipedia.org/wiki/Command-line_interface) |
| <a id="smartdesign"></a>SmartDesign | ([Libero](#libero)'s name) | [Libero](#libero)'s block-diagram editor, and the [Tcl](#tcl) commands (`sd_instantiate_component` and others) that build a diagram from a script | [Libero SoC](https://www.microchip.com/Libero) |
| <a id="docker"></a>Docker | (the Docker software) | Runs programs in *containers*, isolated environments that share the computer's kernel. An *image* is the stored template that a container starts from. The build image of `Docker/` holds the [RISC-V](#risc-v) compiler | [Docker documentation](https://docs.docker.com/get-started/) |
| <a id="rosetta"></a>Rosetta | (Apple's name) | Apple's translation layer that runs x86-64 programs on an Apple Silicon Mac. [Docker](#docker) Desktop uses it to run the build image there | [Apple support](https://support.apple.com/en-us/102527) |
| <a id="sdk"></a>SDK | Software Development Kit | Here, the [RISC-V](#risc-v) cross compiler and its libraries, in the build image's `/opt/sdk` | [Wikipedia](https://en.wikipedia.org/wiki/Software_development_kit) |
| <a id="gcc"></a>GCC | GNU Compiler Collection | The C and C++ compiler that [Buildroot](#buildroot) builds for [RISC-V](#risc-v) | [gcc.gnu.org](https://gcc.gnu.org/) |
| <a id="glibc"></a>glibc | GNU C Library | The C library that the board's programs link against, as on a desktop Linux | [Wikipedia](https://en.wikipedia.org/wiki/Glibc) |
| <a id="gpl"></a>GPL | GNU General Public License | The licence of the Linux kernel and [GCC](#gcc). An image that holds GPL software must come with its sources, which is why this repository has you build the build image yourself | [Wikipedia](https://en.wikipedia.org/wiki/GNU_General_Public_License) |

## Linux

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| <a id="bsp"></a>BSP | Board Support Package | The software that makes Linux run on one board: the kernel, device tree and drivers. Microchip's [Yocto](#yocto) BSP made the image of `Linux/` | [Wikipedia](https://en.wikipedia.org/wiki/Board_support_package) |
| <a id="yocto"></a>Yocto | (the Yocto Project) | A build system for embedded Linux images | [yoctoproject.org](https://www.yoctoproject.org/) |
| <a id="buildroot"></a>Buildroot | (name) | A simpler build system for embedded Linux. `make build-linux` uses it | [buildroot.org](https://buildroot.org/) |
| <a id="wic"></a>WIC | OpenEmbedded Image Creator | The disk-image format (`.wic`, often `.wic.gz`) of a [Yocto](#yocto) SD-card image | [Yocto documentation](https://docs.yoctoproject.org/) |
| <a id="u-boot"></a>U-Boot | Universal Boot Loader | The loader that the [HSS](#hss) starts, and that starts the Linux kernel | [Wikipedia](https://en.wikipedia.org/wiki/Das_U-Boot) |
| <a id="dhcp"></a>DHCP | Dynamic Host Configuration Protocol | How the board gets an address from your router when you plug in Ethernet | [Wikipedia](https://en.wikipedia.org/wiki/Dynamic_Host_Configuration_Protocol) |
| <a id="mdns"></a>mDNS | multicast Domain Name System | How `mpfs-disco-kit.local` can resolve without a DNS entry | [Wikipedia](https://en.wikipedia.org/wiki/Multicast_DNS) |
| <a id="llmnr"></a>LLMNR | Link-Local Multicast Name Resolution | How a name with no dot, such as `pf`, can resolve on your network without a DNS entry: the asker multicasts the question and the owner of the name replies, like [mDNS](#mdns) does for `.local` names. When nobody replies, the board waits about 4 seconds before it reports that the name is unknown | [RFC 4795](https://www.rfc-editor.org/rfc/rfc4795) |
| <a id="ssh"></a>SSH | Secure Shell | Remote login to the board once Linux and the network are up | [Wikipedia](https://en.wikipedia.org/wiki/Secure_Shell) |
| <a id="lan"></a>LAN | Local Area Network | Your home or office network, which the board joins by [DHCP](#dhcp) | [Wikipedia](https://en.wikipedia.org/wiki/Local_area_network) |
| <a id="uio"></a>UIO | Userspace I/O | A Linux framework that shows a device's registers as a file (`/dev/uioN`) that a program maps into memory, and its interrupt as a `read()` of that file. The fabric blocks use it | [Linux documentation](https://docs.kernel.org/driver-api/uio-howto.html) |
| <a id="dts"></a><a id="dtb"></a><a id="dtbo"></a><a id="dtc"></a>DTS, DTB, DTBO, dtc | Device Tree Source, Blob, Overlay blob, device tree compiler | The device tree tells Linux what hardware the board has. `dtc` compiles source (`.dts`, or `.dtso` for an overlay) into a binary (`.dtb`, `.dtbo`). An overlay adds nodes to the tree while Linux runs, which is how the hub's registers will appear | [Linux overlay notes](https://docs.kernel.org/devicetree/overlay-notes.html), [devicetree.org](https://www.devicetree.org/specifications/) |
| <a id="configfs"></a>configfs | (configuration file system) | A Linux file system where you make a directory to create a kernel object, and write files to configure it. Overlays load through `/sys/kernel/config/device-tree/overlays` | [Linux documentation](https://docs.kernel.org/filesystems/configfs.html) |

## Documents and names in this repository

| Acronym | Stands for | What it is here | Read more |
|---|---|---|---|
| <a id="an5165"></a>AN5165 | Application Note 5165 | Microchip's document and design files for the demo that the kit ships with: the [FIR](#fir) filter and [FFT](#fft), driven over a serial port | [Microchip](https://www.microchip.com/en-us/application-notes/an5165.html) |
| <a id="ug"></a>UG | User Guide | Microchip's manuals, such as the Discovery Kit User Guide (`[UG 3.10]` cites its section 3.10) | [Board/README.md](Board/README.md) |
| <a id="trm"></a>TRM | Technical Reference Manual | The manual of the [MSS](#mss) | [MSS Technical Reference Manual](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf) |
| <a id="ds"></a>DS | Datasheet | `DS00004248` is the PolarFire [SoC](#soc) datasheet | [datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf) |
| <a id="mpfs-disco-kit"></a>MPFS-DISCO-KIT | Microchip PolarFire [SoC](#soc) Discovery Kit | The name of the kit | [Microchip](https://www.microchip.com/en-us/development-tool/MPFS-DISCO-KIT) |
| <a id="coreuart"></a><a id="corefir"></a><a id="corefft"></a>CoreUART, CoreFIR, CoreFFT | (Microchip's [IP](#ip) cores) | The cores of the [AN5165](#an5165) design. `CoreIP/` has clean-room, synthesizable copies | [`CoreIP/README.md`](CoreIP/README.md) |
| <a id="coreapb3"></a><a id="coreaxi4dmacontroller"></a><a id="corepwm"></a><a id="corei2c"></a><a id="coregpio"></a>CoreAPB3, CoreAXI4DMAController, CorePWM, CoreI2C, CoreGPIO | (Microchip's [IP](#ip) cores) | The cores of the reference design's base design: CoreAPB3 splits [FIC3](#fic) into 256-byte slots, one for each of the [PWM](#pwm), [GPIO](#gpio), [I2C](#i2c), [UART](#uart) and 7-segment [SPI](#spi) blocks (the hub is planned for a free one), and CoreAXI4DMAController is the [DMA](#dma) controller, on FIC0 | [`Board/Peripherals.md`](Board/Peripherals.md) |

## Words that are not acronyms

- **Fabric** is the programmable logic of the [FPGA](#fpga), as distinct from the [MSS](#mss).
- **Bitstream** is the file of bits that configures the fabric. A *job* wraps one for FlashPro Express.
- **Gateware** is the design that you load into the [FPGA](#fpga), as distinct from software that runs on a processor.
- **Hart** is [RISC-V](#risc-v)'s word for a hardware thread: one core of the [MSS](#mss).
- **Vault** is the folder where [Libero](#libero) keeps the [IP](#ip) cores that its scripts ask for.
- **Verilator** is an open-source simulator that this repository's tests use ([verilator.org](https://verilator.org/)).
- **The hub** is this repository's own block of fabric logic that Linux will reach through [FIC3](#fic): registers, a timer, the [DIP](#dip) switches and the buttons. It exists as [HDL](#hdl) with a simulation, and not yet in a bitstream (`Lib/rtl/hub_regs.sv`, `Apps/hub/`).
- **mikroBUS** is a socket standard for small add-on "click" boards. The kit's J5 and J6 are mikroBUS sockets ([mikroe.com/mikrobus](https://www.mikroe.com/mikrobus)).

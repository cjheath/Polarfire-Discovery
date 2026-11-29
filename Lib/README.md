# Lib: portable interfaces and drivers

This folder contains SystemVerilog that works on any board. Each interface in it names signals and
never ball numbers, and the ball numbers live in the folder of each board (`../Board/` for the
Discovery Kit). The `rtl/` folder holds the code, and the `test/` folder holds the testbenches and
the test driver. It has three kinds of module:

- **Pin-level blocks** that turn pads into interfaces: LEDs, DIP switches, push buttons, the PHY's
  EEPROM and its MDIO bus, mikroBUS and the Raspberry Pi header.
- **Register blocks** that the board's Linux reaches over a bus: the hub and the DSP port, with the
  FIFOs and the clock crossings that they use.
- **Interfaces** (`*_if.sv`) that connect the two.

If you write a block of your own, start with [Conventions](#conventions) and
[Blocks that Linux reaches](#blocks-that-linux-reaches-the-hub-and-the-dsp-port).

The following tag indicates where a fact is derived from:

- from the MSS Technical Reference Manual, tag **[TRM]** (its URL is in `../PolarFire/README.md`).

## Conventions

Three conventions apply to the interfaces and drivers:

- Each interface describes one kind of block, with no ball numbers: `led_if`, `dip_switch_if`,
  `push_button_if`, `spi_if`, `i2c_if`, `uart_if`, `mdio_if`, `mdio_reg_if`, `phy_eeprom_if`,
  `apb_if`, `mikrobus_if` and `rpi_header_if`.
- Each bidirectional signal is three wires (`_i`, `_o`, `_oe`), never an `inout`. The top level
  turns the three wires into a pad (`BIBUF`). That lets an MSS peripheral and a fabric driver share
  a pin (see `../PolarFire/README.md`), and the TRM says that MSS I2C reaches fabric I/O only
  through fabric `BIBUF` logic [TRM 3.12.8].
- A driver that MSS software needs to reach has two layers: a core with a plain request and result
  port, and an APB slave wrapper that the MSS reaches through FIC3 or FIC0 [TRM table 6-1]. The
  PHY EEPROM driver below is one example, and the hub and the DSP port are others.
- A block that Libero's SmartDesign instantiates has flat ports, because a SmartDesign cannot
  connect SystemVerilog interfaces. Keep the interfaces inside such a block (`hub_block` does).

## I/O blocks: LEDs, DIP switches and push buttons

An interface says what is happening ("lit", "on", "pressed"), and a driver module turns pads into an
interface or an interface into pads. The polarity of the board is a parameter of the driver, so the
interface does not depend on it.

| Interface | Signals | Driver | What it does |
|---|---|---|---|
| `led_if` | `lit[Count]` | `led_driver` | registers `lit` onto the pads, unlit in reset; `ActiveHigh` sets the polarity |
| `dip_switch_if` | `on[Count]` | `dip_switch_reader` | two flip-flops from pad to `on`; `ActiveLow` sets the polarity |
| `push_button_if` | `pressed[Count]`, `press[Count]` | `push_button_debouncer` | two flip-flops, then a per-button debounce of `DebounceClocks`; `press` is a one-clock pulse |

The timing is exact, and `test/io_blocks_tb.sv` checks it. A DIP switch shows two clocks after its
pad changes. A button shows `DebounceClocks + 2` clocks after its pad changes, and it ignores a
change shorter than `DebounceClocks` clocks. The demo design `../Board/rtl/discovery_demo_top.sv`
ties the three blocks together on the Discovery Kit's pins.

## Blocks that Linux reaches: the hub and the DSP port

These blocks sit on a bus of the MSS, and the board's Linux reaches them as `/dev/uioN` (see
`../Apps/README.md`). Each has a header comment that lists its registers and says what every access
does, and the table gives the modules from the bus side inward:

| Module | What it does |
|---|---|
| `hub_block` | the hub as one SmartDesign block: `hub_regs` with its inputs conditioned, behind flat APB slave ports (APB slot 5 of FIC3, 256 bytes at `0x4000_0500`, interrupt `MSS_INT_F2M[5]`) |
| `hub_regs` | the hub's registers: an identity, four scratch registers, a counter with a one-shot compare, the DIP switches and the push buttons, and one interrupt. An unknown or unaligned offset, and a write to a read-only register, return PSLVERR |
| `apb_cdc_bridge` | carries an APB access from the bus clock to a register block on another clock and returns the result. If the block does not answer within `TimeoutClocks`, the access ends with PSLVERR, so a bus master never waits for ever |
| `dsp_access` | the DSP port's registers (APB slot 6 of FIC3 at `0x4000_0600`, interrupt `MSS_INT_F2M[16]`): the ownership of the FIR and FFT cores, four blocks of 64 bytes for the FIR, the FFT and the streaming FFT, and the link between the FIR and the streaming FFT |
| `dsp_fir_port`, `dsp_fft_port`, `dsp_sfft_port` | the register view of one core: a FIFO of samples in, a FIFO of results out, watermarks, an interrupt, and (for the FIR and the streaming FFT) the counters |
| `dsp_stats` | four saturating counters and a peak for a port, with a snapshot and windows that set flags: how many samples clipped, and how many results wrapped |
| `dsp_dma_port` | an AXI4 slave of 16 KB at `0x6002_0000` (slave 2 of FIC0) that the DMA controller uses to write samples into the FIR and the streaming FFT and read their results. It never stalls the bus: a full port drops a sample and an empty one returns 0, and each sets a flag |
| `sync_fifo`, `async_fifo` | a FIFO on one clock, and one between two clocks with any relation (Gray-code pointers) |

How these blocks get into a design is in `../Board/README.md` ("The hub design" and "The DSP port"), and
the software side is in `../Apps/hub/README.md` and `../Apps/dsp/README.md`.

### Writing a block of your own

Follow the hub, which is the smallest of them:

1. **Write the registers as one module with the bus signals as ports.** Put an identity word at offset 0
   and a version at offset 4, so that software can tell whether the block is there (`hub_regs` answers
   `0x48554231`, "HUB1", and `dsp_access` `0x44535031`, "DSP1"). Make every access complete in a known
   number of clocks, and answer an access to an offset that does not exist with PSLVERR.
2. **Take a clock of your own through `apb_cdc_bridge`** when the block runs on a different clock from the bus, as the DSP
   port does at 200 MHz. Reset both domains together.
3. **Wrap it for SmartDesign** with flat ports (`hub_block` is the model), and keep the interfaces inside.
4. **Test it** with a testbench in `test/` that you add to `test/run_lib_tests.py` (`hub_regs_tb.sv` and
   `hub_block_tb.sv` are the models), and add its target to the `Makefile` here.
5. **Put it in the design** with the Tcl snippets in `../Board/` (`../Board/hub/` is the model) and a rule in `../Board/Makefile`.

The DSP port's simulations are in `../Apps/dsp/sim/` (with the clones of the cores in `../CoreIP/`), because they run
the same C++ as the board does.

## The PHY EEPROM and the MDIO bus

The `phy_eeprom` module reads and writes one byte of the EEPROM behind the Ethernet PHY. The table
lists it together with the modules beneath it, from the register side down:

| Module | What it does |
|---|---|
| `phy_eeprom` | reads and writes one EEPROM byte at a time, through registers 21E and 22E of the PHY (`../Board/README.md` section 4.9) |
| `mdio_master` | performs one clause 22 register read or write at a time; `HalfPeriodClocks` sets mdc (25 gives 1 MHz at 50 MHz) |
| `mdio_owner_mux` | joins the fabric driver and the MSS Ethernet controller to the one MDIO bus |
| `phy_eeprom_apb` | provides APB registers, so that MSS software can use `phy_eeprom` through FIC3 |

Four interfaces connect the modules: `phy_eeprom_if` (a byte operation), `mdio_reg_if` (a register
access), `mdio_if` (`mdc`, `mdio_i`, `mdio_o` and `mdio_oe`) and `apb_if`.

Two hardware inputs of `phy_eeprom` guard each write:

- `write_enable_i` must be high for any write. A write with it low returns `EepromWriteLocked` and
  sends nothing to the PHY.
- `protect_override_i` must also be high for a write inside the protected window (`ProtectBase` and
  `ProtectBytes`; the window is the first 256 bytes by default). Otherwise the write returns
  `EepromWriteProtected` and sends nothing.

The module checks both inputs again just before the access starts, after the data byte has been
written to register 22E. A write that has lost its enable by then returns an error, and the EEPROM
stays untouched. No APB register unlocks a write, so you can wire `write_enable_i` to a DIP switch
position, for example.

The package `phy_eeprom_pkg` defines the error codes: `EepromAddressRange`, `EepromWriteLocked`,
`EepromWriteProtected`, `EepromBusDenied`, `EepromNoPhy` and `EepromPhyTimeout`.

### Behaviour to know about

- The PHY reads its own configuration from this EEPROM at reset (`../Board/README.md` section 4.9),
  so a write can change how the PHY starts. Read the whole EEPROM and keep a copy before you write.
- Each operation puts the PHY's register page 1 in view, and it puts page 0 back before it lets go of
  the bus, including after an error. A reset of the FPGA in the middle of an operation leaves the PHY
  on page 1, which hides the standard registers from the MSS Ethernet controller until someone
  writes 0 to register 31.
- The `phy_eeprom` module waits `WriteRecoveryClocks` after each write (10 ms at 50 MHz by default,
  the figure in the VSC8221 datasheet) before it reports done.
- The `mdio_owner_mux` module gives the bus to the fabric only when `select_fabric_i` is high at the
  moment the driver asks, and it keeps the bus until the driver lets go. The software that sets
  `select_fabric_i` must first make sure that the MSS Ethernet controller is idle, because the mux
  cannot tell. With `phy_eeprom_apb`, `select_fabric_i` is the SELECT_FABRIC bit of the BUS
  register, which is 0 after reset, so the MSS owns the bus.
- The datasheet allows the PHY's I/O supply (`VDDIOMICRO`) at 3.3 V or 2.5 V, plus or minus 5%. The
  rail that feeds that pin on the board is unchecked.

The testbenches run the real chain against `test/model_vsc8221_smi.sv`, a bit-level model of the
PHY's management interface that was written from the datasheet. The model counts a fault for an
access that starts before ready, an access that starts before the write recovery has ended, a change
to bits 15:14 of register 21E, and an unexpected page value. It is not the VSC8221, and it knows only
what `phy_eeprom` uses.

## The Raspberry Pi header and mikroBUS

The generic buses are `spi_if`, `i2c_if` and `uart_if`. Each bus has a role modport (`controller` or
`host`) for the module that uses it and a `bus` modport for the adapter. The I2C lines are three
wires each and open drain.

### mikroBUS

The mikroBUS socket (MIKROE specification) has the pins AN, RST, CS, SCK, MISO, MOSI, PWM, INT, RX,
TX, SCL and SDA, plus 3.3 V, 5 V and ground.

- The `mikrobus_if` interface names the pins of the socket from the host's side: RX is the host's
  receive pin and TX is its transmit pin. AN is an analog input on a microcontroller but a digital
  input here.
- The modules `mikrobus_spi`, `mikrobus_i2c` and `mikrobus_uart` each connect a generic bus to the
  interface, and `mikrobus_pads` connects the interface to the pad signals.

### The 40-pin header

The Raspberry Pi 40-pin header numbers its pins with standard BCM GPIO numbers. The alternate
functions in `rpi_header_pkg` come from general knowledge and a web search, not from the Pi's own
documentation.

- The package `rpi_header_pkg` names GPIO0 and GPIO1 (identification I2C), GPIO2 and GPIO3 (I2C 1),
  GPIO7 to GPIO11 (SPI 0), GPIO14 and GPIO15 (UART0) and GPIO16 to GPIO21 (SPI 1, with three chip
  selects). GPIO4 (general purpose clock), the PWM pins and the PCM pins are plain pins.
- The interface `rpi_header_if` has the 28 pins by BCM number, each of them three wires.
- The modules `rpi_header_spi` (Port 0 or 1), `rpi_header_i2c` (Bus 0 or 1) and `rpi_header_uart`
  each map a generic bus onto its pins. Each module drives only its own bits, so you combine several
  with OR.
- The module `rpi_header_pads` joins the interface to the pads, with one pad bit for each pin that
  the board gives the fabric, in BCM order.

A board may give the fabric only some of the 28 pins. Each adapter checks its pins against the
`Owned` mask at elaboration, and it stops with an error if the board does not give those pins to the
fabric. The Discovery Kit gives the fabric 21 of the 28 pins (`RpiFabricOwned` in
`discovery_board_pkg`), so on this board:

- you can use I2C 1 (GPIO2 and GPIO3), UART0 (GPIO14 and GPIO15) and SPI 1 (GPIO16 to GPIO21);
- you cannot use SPI 0 or the identification I2C bus, because the MSS owns those pins
  (`../Board/README.md` section 4.5) and drives them as its `SPI_1` and `I2C_0`.

The command `make -C ../Board owned` checks this. The ball numbers of the pad ports are in
`../Board/constraints/discovery_headers.pdc`, which assumes bank 1 at 3.3 V (the default of jumper
J45).

## Tests

The driver `test/run_lib_tests.py` builds each testbench with Verilator and stops on the first
difference. `make` in this folder lists the targets:

| Target | What it checks |
|---|---|
| `make sim` | the LED, DIP switch and push button blocks (`test/io_blocks_tb.sv`) |
| `make eeprom` | `phy_eeprom`, `mdio_master` and `mdio_owner_mux` against a bit-level model of the PHY (`test/model_vsc8221_smi.sv`) |
| `make apb` | the EEPROM driver's APB registers |
| `make headers` | the mikroBUS and Raspberry Pi header adapters and pads |
| `make hub` | the hub's register block (`test/hub_regs_tb.sv`) |
| `make block` | the hub with its input conditioning, as Libero uses it (`test/hub_block_tb.sv`) |
| `make lint` | strict Verilator lint of every module |
| `make selftest` | applies 13 deliberate faults and checks that each makes a test fail |
| `make test-all` | all of the above through pytest, including the faults |

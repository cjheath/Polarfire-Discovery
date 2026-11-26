# PLLs and RAMs in the MPFS095T, and how the AN5165 demo uses them

The MPFS095T on the Discovery Kit offers a number of clocking and memory resources to a fabric
design. This page lists each resource and then shows how the AN5165 demo uses it.

The following tags indicate where each fact is derived from:

- from the Fabric User Guide (DS60001725B), tag **[FUG]**.
- from the Clocking Resources User Guide (DS50003185M), tag **[CUG]**.
- from the SoC datasheet (DS00004248), tag **[DS]**.
- from the MSS Technical Reference Manual (DS60001702), tag **[TRM]**.
- from the AN5165 Libero scripts (`TCL_Scripts/src/src_components/` in the design files), tag
  **[TCL]**.
- from my own arithmetic on those numbers, or my reading of them, tag **[mine]**. Libero has not
  checked these.

The References section at the end links each source.

## 1. What the device has

| Resource | MPFS095T | Source |
|---|---|---|
| Logic elements (4-input LUT and flip-flop) | 93,000 | [FUG] table 3 |
| LSRAM blocks, 20 Kbit each | 308 | [FUG] table 3 |
| μSRAM blocks, 768 bit each (64 × 12) | 876 | [FUG] table 3 |
| Total fabric RAM | 6.7 Mbit | [FUG] table 3 |
| μPROM | 387 Kbit | [FUG] table 3 |
| Math blocks (18 × 18 multiply-accumulate) | 292 | [FUG] table 3 |
| CCCs (clock conditioning circuits), one in each corner | 4 | [CUG] 4 |
| PLLs, two in each CCC | 8 | [CUG] 4.1 |
| DLLs, two in each CCC | 8 | [CUG] 4.1 |
| On-chip RC oscillators | 2 MHz and 160 MHz | [CUG] |
| sNVM (secure non-volatile memory) | 56 KB | [FUG] 2 |
| eNVM (non-volatile memory in the MSS) | 128 KB | [FUG] 2, [TRM] 3.12.4 |

The MSS has its own PLL, which this table omits. The reference clock of that PLL must be 100 MHz or
125 MHz from the dedicated input [DS table 4-2], and the board's 125 MHz oscillator X1 supplies it
(`../Board/README.md`, section 3).

## 2. PLLs

### What a CCC and a PLL give you

Each CCC contains two PLLs, two DLLs, and clock routing between them [CUG] 4. Each PLL provides:

- integer or fractional frequency synthesis;
- two reference clock inputs with a fabric-controlled switch (`REF_CLK_SEL`);
- four independent outputs, `OUT0` to `OUT3`, each with its own divider (1 to 127);
- phase selection, a programmable delay line, spread-spectrum, glitch-free start and stop of
  each output, and a power-down input.

Each PLL also drives `PLL_LOCK` high when frequency and phase are locked. The outputs of the PLL are
valid only while `PLL_LOCK` is high, and they stay low during power-up and programming [CUG] 4.3.

### The limits you design within

These limits apply to each PLL [CUG 4.3, DS table 4-49]:

| Quantity | Integer mode | Fractional mode |
|---|---|---|
| Reference clock into the PLL | 1 to 1250 MHz | 10 to 1250 MHz |
| Reference divider `RFDIV` | 1 to 63 | 1 to 63 |
| Frequency at the phase detector (PFD) | 1 to 312 MHz | 10 to 225 MHz (the guide says 250) |
| Feedback divider `FBDIV` | 8 to 10 and 12 to 4095 | 20 to 500, plus a 24-bit fraction |
| VCO frequency | 800 to 5000 MHz | 800 to 5000 MHz |
| Output frequency | 0.05 to 1250 MHz [DS] (1 to 1250 MHz [CUG]) | same |
| Lock time | the larger of 6 μs and 625 PFD clocks | same |

The loop bandwidth of the PLL must be less than (0.0017 × VCO frequency) − 0.4863 MHz, and Libero
enforces this when it makes a configuration [DS] 4.3.2.

A PLL that uses internal post-divider feedback or external feedback needs you to drive
`PLL_POWERDOWN_N` and to release it synchronously [CUG] 4.3.1.5.

You create a CCC in Libero with the `PF_CCC` configurator. It writes a core that you instantiate in
your design.

### How the AN5165 demo uses it

The demo's script `PF_CCC_C0.tcl` [TCL] configures one CCC with these settings:

| Setting | Value | Meaning |
|---|---|---|
| `PLL_IN_FREQ_0` | 50 | the 50 MHz oscillator, fed in as `REF_CLK_0` |
| `PLL_REFDIV_0` | 25 | the phase detector sees 50 / 25 = 2 MHz [mine] |
| `GL0_0_OUT_FREQ`, `GL0_0_DIV` | 200, 4 | output 0, 200 MHz, the design's `CLK` |
| `GL1_0_OUT_FREQ`, `GL1_0_DIV` | 25, 41 | output 1, 25 MHz, the design's `SLOWCLK` |
| `PLL_FEEDBACK_MODE_0`, `PLL_FB_CLK_0` | Post-VCO, `GL0_0` | the feedback comes from output 0 |
| `PLL_EXPORT_PWRDWN` | true | the power-down input is brought out to the fabric |

The script `top.tcl` wires the generated core as follows:

1. The pin on ball R18 (`REF_CLK_0`) reaches the `REF_CLK_0` input of the CCC through a `CLKINT`
   macro, which is a buffer that puts a signal on the global clock network.
2. The output `OUT0_FABCLK_0` (200 MHz) clocks `COREUART`, `Debounce`, `CORERESET_PF` and
   `PFSOC_DSP_FLOW_TOP` (the FIR, FFT, RAMs and sequencer).
3. The output `OUT1_FABCLK_0` (25 MHz) feeds the `SLOWCLK` input of `PFSOC_DSP_FLOW_TOP`, which
   passes it to the `SLOWCLK` input of the FFT.
4. The `PLL_LOCK_0` output of the CCC feeds the `PLL_LOCK` input of `CORERESET_PF_C0`, and the
   `PLL_POWERDOWN_B` output of `CORERESET_PF_C0` feeds `PLL_POWERDOWN_N_0` of the CCC. The reset block
   holds the design in reset until the PLL has locked, which is the controlled power-down release
   that [CUG] 4.3.1.5 asks for.

A PLL output therefore clocks the whole design, and push button 1 (through `Debounce`) resets it
through `CORERESET_PF_C0` (`../AN5165.hdl/DemoHardware.md`, section 3).

The PLL arithmetic works out in part. With a 2 MHz phase detector input and feedback taken from
output 0, the output frequency would be 2 MHz × `FBDIV`, so an `FBDIV` of 100 gives 200 MHz [mine].
If the VCO then runs at the divider of output 0 times 200 MHz, a divider of 4 gives 800 MHz, which is
exactly the VCO's minimum [mine]. The `DIV` values 4 and 41 give both 200 MHz and 25 MHz under none
of the divider formulas tried, so the arithmetic is unchecked. That is the same doubt about the clock
rate that `../AN5165.hdl/DemoHardware.md`, section 2, records.

### A worked example: 76.8 MHz and 153.6 MHz from the 50 MHz oscillator

The AD9866 board idea in `../PolarBerry.md` needs 76.8 MHz and 153.6 MHz. The fractional mode can
make both from R18 [mine]:

- `RFDIV` = 1, so the phase detector sees 50 MHz (inside the 10 to 225 MHz fractional range);
- total feedback divide of 24.576, which is `FBDIV` = 24 with a fraction of 0.576 (inside the
  20 to 500 range), so the VCO runs at 1228.8 MHz (inside 800 to 5000 MHz);
- `OUTDIV` = 16 on one output gives 76.8 MHz, and `OUTDIV` = 8 on another gives 153.6 MHz.

The 24-bit fraction can only approximate 0.576, so the result is 76.8 MHz to better than one part in
10^8. Fractional mode also has a different loop bandwidth and jitter, which have not been checked
against what the AD9866 needs.

## 3. RAMs

### The memory blocks

The properties of each block come from [FUG] table 2-1:

| | LSRAM | μSRAM | μPROM | sNVM | eNVM (SoC only) |
|---|---|---|---|---|---|
| Size | 20,480 bits per block | 768 bits per block | 387 Kbit total | 56 KB | 128 KB |
| Shapes | 16K×1, 8K×2, 4K×5, 2K×10, 1K×20, 512×40 and 512×33 with ECC | 64 × 12 | up to 64K × 9 | n/a | n/a |
| Ports | 2 read and 2 write | 1 read and 1 write | 1 read | n/a | n/a |
| Modes | true dual-port and two-port | two-port | single-port | n/a | n/a |
| Read | synchronous | synchronous or asynchronous | asynchronous | through system services | asynchronous |
| Write | simple, feed-through, read-before-write | simple | only when programming | when programming and by system service calls | when programming |
| ECC | two-port 512 × 33 only | no | n/a | n/a | n/a |

A design can start each LSRAM or μSRAM with data at power-up from the μPROM or the sNVM [FUG] 2.
An LSRAM offers the ×40 and ×33 shapes in two-port mode only.

### How the AN5165 demo uses them

The demo has five `PF_TPSRAM` buffers [TCL]. Each buffer is a two-port RAM with its write clock
`W_CLK` and read clock `R_CLK` tied together, 16 bits wide, and without ECC:

| Instance | Depth | Used for |
|---|---|---|
| `PF_COEF_BUF` | 128 | the 64 FIR coefficients (the upper half is unused) |
| `PF_FIR_IN_BUF` | 1024 | the 1024 input samples |
| `PF_FIR_OUT_BUF` | 1024 | the 1024 FIR results |
| `PF_FFT_RE_BUF` | 256 | the FFT result, real part |
| `PF_FFT_IM_BUF` | 256 | the FFT result, imaginary part |

The script `PFSOC_DSP_FLOW_TOP.tcl` wires the buffers as follows. The UART side writes the
coefficients and the samples into the first two buffers. The sequencer reads those two to feed the
FIR, and writes the FIR and FFT results into the other three. The UART side then reads those three
back to send them to the host. Each buffer has one writer and one reader, so the two sides never
share a port. `../AN5165.hdl/DemoHardware.md`, section 4, gives the address order in each direction.

Libero chooses the block type for each buffer, and the scripts do not say which. The table shows how
each buffer fits by size [mine]:

| Instance | Fits in one LSRAM | Or in μSRAMs (64 × 12 each) |
|---|---|---|
| `PF_COEF_BUF` 128 × 16 | yes, as 1K × 20 | 2 deep × 2 wide = 4 |
| `PF_FIR_IN_BUF`, `PF_FIR_OUT_BUF` 1024 × 16 | yes, as 1K × 20 | 16 deep × 2 wide = 32 |
| `PF_FFT_RE_BUF`, `PF_FFT_IM_BUF` 256 × 16 | yes, as 1K × 20 | 4 deep × 2 wide = 8 |

Even in the worst case, the five buffers fit in five LSRAMs, which is under 2% of the 308 available.
The synthesis report from Libero shows which block type it chose.

Each of the COREFIR and COREFFT cores keeps its own memory inside the core. The demo sets the FIR's
`COEF_RAM` and `DATA_RAM` to false, the `URAM_MAXDEPTH` of both cores to 512, and the FFT's `MEMBUF`
to 1 [TCL]. The handbooks of the two cores, which this page does not cover, explain what these
options do to the block choice.

### A synthesizable equivalent

`../CoreIP/core_ram_sdp.sv` is a plain SystemVerilog version of the same RAM, with one write port,
one read port, one clock, and a registered read with an enable. Synthesis tools usually turn that
style into block RAM, but this one has not been through Libero.

## 4. Where to find out more

- The `src_components` folder of the AN5165 design files holds the generated `PF_CCC` and
  `PF_TPSRAM` cores with their parameters.
- The `PF_CCC` configurator in Libero enforces the PLL limits above and writes the settings.
- The CoreFFT and CoreFIR_PF handbooks describe the internal memory of each core.

## References

- Fabric User Guide, tag **[FUG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/PolarFire_PolarFire_SoC_FPGA_Fabric_User_Guide_VB.pdf
- Clocking Resources User Guide, tag **[CUG]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/UserGuides/Microchip_PolarFire_FPGA_and_PolarFire_SoC_FPGA_Clocking_Resources_User_Guide_VB.pdf
- PolarFire SoC datasheet, tag **[DS]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/DataSheets/PolarFire-SoC-Datasheet-DS00004248.pdf
- MSS Technical Reference Manual, tag **[TRM]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/ProductDocuments/ReferenceManuals/PolarFire_SoC_FPGA_MSS_Technical_Reference_Manual_VC.pdf
- AN5165 design files, tag **[TCL]**: https://ww1.microchip.com/downloads/aemDocuments/documents/FPGA/SOCDesignFiles/mpfs_an5165_v2024p1_df.zip

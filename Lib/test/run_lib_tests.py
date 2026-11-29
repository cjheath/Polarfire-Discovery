#!/usr/bin/env python3
"""Build and run the Lib/ tests with Verilator.

    python Lib/test/run_lib_tests.py sim      # LED, DIP switch and push button blocks
    python Lib/test/run_lib_tests.py eeprom   # phy_eeprom, mdio_master and mdio_owner_mux
    python Lib/test/run_lib_tests.py apb      # phy_eeprom_apb on the same chain
    python Lib/test/run_lib_tests.py headers  # mikroBUS and Raspberry Pi header adapters and pads
    python Lib/test/run_lib_tests.py hub      # hub_regs, the register block of the hub
    python Lib/test/run_lib_tests.py block    # hub_block, the hub with its input conditioning, as Libero uses it
    python Lib/test/run_lib_tests.py cdc      # sync_fifo and apb_cdc_bridge, the blocks of the DSP port
    python Lib/test/run_lib_tests.py lint     # strict lint of every module in Lib/rtl
    python Lib/test/run_lib_tests.py all

Each command exits 0 when everything matches. --mutate applies a deliberate fault so the
test must fail.
"""

from __future__ import annotations

import argparse
import pathlib
import shutil
import subprocess
import sys

LIB = pathlib.Path(__file__).resolve().parent.parent
ROOT = LIB.parent
sys.path.insert(0, str(ROOT / "tools"))

import verilator_sim as hdl_driver  # noqa: E402

PACKAGES = ["phy_eeprom_pkg.sv", "rpi_header_pkg.sv"]
INTERFACES = ["led_if.sv", "dip_switch_if.sv", "push_button_if.sv", "mdio_if.sv", "mdio_reg_if.sv",
              "phy_eeprom_if.sv", "apb_if.sv", "spi_if.sv", "i2c_if.sv", "uart_if.sv", "mikrobus_if.sv",
              "rpi_header_if.sv"]
IO_BLOCKS = ["led_driver.sv", "dip_switch_reader.sv", "push_button_debouncer.sv"]
PHY_BLOCKS = ["mdio_master.sv", "mdio_owner_mux.sv", "phy_eeprom.sv", "phy_eeprom_apb.sv"]
HEADER_BLOCKS = ["mikrobus_spi.sv", "mikrobus_i2c.sv", "mikrobus_uart.sv", "mikrobus_pads.sv",
                 "rpi_header_spi.sv", "rpi_header_i2c.sv", "rpi_header_uart.sv", "rpi_header_pads.sv"]
HUB_REGS = ["hub_regs.sv"]
HUB_BLOCK = ["dip_switch_reader.sv", "push_button_debouncer.sv", "hub_regs.sv", "hub_block.sv"]
CDC_BLOCKS = ["sync_fifo.sv", "apb_cdc_bridge.sv"]
DSP_BLOCKS = CDC_BLOCKS + ["dsp_stats.sv", "dsp_fir_port.sv", "dsp_fft_port.sv", "dsp_sfft_port.sv", "dsp_access.sv"]
MODULES = IO_BLOCKS + PHY_BLOCKS + HEADER_BLOCKS + ["hub_regs.sv", "hub_block.sv"] + DSP_BLOCKS

TESTS = {
    "sim": ("io_blocks_tb", ["io_blocks_tb.sv"], IO_BLOCKS),
    "eeprom": ("phy_eeprom_tb", ["model_vsc8221_smi.sv", "phy_eeprom_tb.sv"], PHY_BLOCKS[:3]),
    "apb": ("phy_eeprom_apb_tb", ["model_vsc8221_smi.sv", "phy_eeprom_apb_tb.sv"], PHY_BLOCKS),
    "headers": ("headers_tb", ["headers_tb.sv"], HEADER_BLOCKS),
    "hub": ("hub_regs_tb", ["hub_regs_tb.sv"], HUB_REGS),
    "block": ("hub_block_tb", ["hub_block_tb.sv"], HUB_BLOCK),
    "cdc": ("dsp_cdc_tb", ["dsp_cdc_tb.sv"], CDC_BLOCKS),
}

# Deliberate faults: name -> (test it must fail, file, text, replacement).
MUTATIONS = {
    "debounce": ("sim", "push_button_debouncer.sv", "CounterBits'(DebounceClocks - 1)",
                 "CounterBits'(DebounceClocks - 2)"),
    "dip": ("sim", "dip_switch_reader.sv", "assign switches.on = ActiveLow ? ~pad_second_q : pad_second_q;",
            "assign switches.on = ActiveLow ? ~pad_first_q : pad_first_q;"),
    "led": ("sim", "led_driver.sv", "pad_o <= ActiveHigh ? leds.lit : ~leds.lit;",
            "pad_o <= ActiveHigh ? ~leds.lit : leds.lit;"),
    "guard": ("eeprom", "phy_eeprom.sv", "return write_enable_i && (!in_protected_window(address) || protect_override_i);",
              "return 1'b1;"),
    "recheck": ("eeprom", "phy_eeprom.sv", "if (write_q && !write_allowed(address_q)) begin",
                "if (1'b0) begin"),
    "page": ("eeprom", "phy_eeprom.sv",
             "StPageOff:     begin issue_write = 1'b1; issue_register = PageRegister;    issue_data = 16'h0000; end",
             "StPageOff:     begin issue_write = 1'b1; issue_register = PageRegister;    issue_data = 16'h0001; end"),
    "mode": ("eeprom", "phy_eeprom.sv", "issue_data     = {mode_bits_q, 1'b1, ~write_q, 1'b0, address_q};",
             "issue_data     = {2'b00, 1'b1, ~write_q, 1'b0, address_q};"),
    "mux": ("eeprom", "mdio_owner_mux.sv", "end else if (select_fabric_i) begin", "end else begin"),
    "recovery": ("eeprom", "phy_eeprom_tb.sv", ".WriteRecoveryClocks(RecoveryClocks)\n  ) u_dut",
                 ".WriteRecoveryClocks(RecoveryClocks / 4)\n  ) u_dut"),
    "spi_pins": ("headers", "rpi_header_spi.sv", "localparam int unsigned MosiPin = (Port == 0) ? Spi0Mosi : Spi1Mosi;",
                 "localparam int unsigned MosiPin = (Port == 0) ? Spi0Mosi : Spi1Sclk;"),
    "pad_order": ("headers", "rpi_header_pads.sv", "localparam int unsigned PadIndex = $countones(Owned & ((28'd1 << pin) - 28'd1));",
                  "localparam int unsigned PadIndex = pin % $countones(Owned);"),
    "mb_i2c": ("headers", "mikrobus_pads.sv", "assign sda_pad_io = (socket.sda_oe && !socket.sda_o) ? 1'b0 : 1'bz;",
               "assign sda_pad_io = socket.sda_oe ? 1'b0 : 1'bz;"),
    "overrun": ("apb", "phy_eeprom_apb.sv", "          overrun_q <= 1'b1;", "          overrun_q <= 1'b0;"),
    "hub_clear": ("hub", "hub_regs.sv", "status_d = status_d & ~apb.pwdata[3:0];", "status_d = status_d | apb.pwdata[3:0];"),
    "hub_readonly": ("hub", "hub_regs.sv", "assign apb.pslverr = access && (!known || (apb.pwrite && !writable));",
                     "assign apb.pslverr = access && !known;"),
    "hub_oneshot": ("hub", "hub_regs.sv", "if (timer_match) armed_d = 1'b0;", "if (timer_match) armed_d = 1'b1;"),
    "cdc_ready": ("cdc", "apb_cdc_bridge.sv", "assign pready_o  = (finished || failed_now) && access_phase;",
                  "assign pready_o  = (waiting_q || failed_now) && access_phase;"),
    "cdc_timeout": ("cdc", "apb_cdc_bridge.sv", "wire timed_out   = waiting_q && !answered && (wait_count_q == CountBits'(TimeoutClocks));",
                   "wire timed_out   = 1'b0;"),
    "cdc_full": ("cdc", "sync_fifo.sv", "assign full_o         = (level_q == (DepthLog2 + 1)'(Depth));",
                 "assign full_o         = (level_q == (DepthLog2 + 1)'(Depth - 1));"),
}


def source(name: str, build: pathlib.Path, mutate: str | None) -> str:
    """Returns the path of an rtl or test file, or of a copy with the fault named by --mutate applied."""
    path = LIB / ("test" if name.endswith("_tb.sv") or name.startswith("model_") else "rtl") / name
    if mutate and MUTATIONS[mutate][1] == name:
        _, _, old, new = MUTATIONS[mutate]
        text = path.read_text()
        assert old in text, f"mutation text for {name} not found"
        path = build / ("MUTATED_" + name)
        path.write_text(text.replace(old, new))
    return str(path)


def run_test(name: str, args) -> int:
    top, test_files, blocks = TESTS[name]
    build = LIB / "test" / "build" / name
    build.mkdir(parents=True, exist_ok=True)
    mutate = args.mutate if args.mutate and MUTATIONS[args.mutate][0] == name else None
    files = [source(n, build, mutate) for n in PACKAGES + INTERFACES + blocks + test_files]
    if not hdl_driver.build_simulation(build, top, files, [], []):
        return 1
    return hdl_driver.run_simulation(build, [])


def run_lint(args) -> int:
    rtl = [str(LIB / "rtl" / n) for n in PACKAGES + INTERFACES + MODULES]
    status = 0
    for module in MODULES:
        status |= subprocess.run(["verilator", "--lint-only", "-Wall", "--top-module",
                                  module.removesuffix(".sv"), *rtl]).returncode
    return status


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("test", choices=[*TESTS, "lint", "all"])
    ap.add_argument("--mutate", choices=sorted(MUTATIONS), help="self-test: apply a deliberate fault")
    args = ap.parse_args()
    if shutil.which("verilator") is None:
        print("verilator not found on PATH", file=sys.stderr)
        return 2
    steps = {name: (lambda a, n=name: run_test(n, a)) for name in TESTS}
    steps.update({"lint": run_lint})
    chosen = steps if args.test == "all" else {args.test: steps[args.test]}
    status = 0
    for name, step in chosen.items():
        print(f"== {name}")
        status |= step(args)
    print("PASS" if status == 0 else "FAIL")
    return status


if __name__ == "__main__":
    raise SystemExit(main())

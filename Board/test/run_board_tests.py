#!/usr/bin/env python3
"""Build and run the Discovery Kit's board-level tests.

    python Board/test/run_board_tests.py demo    # discovery_demo_top on its pads
    python Board/test/run_board_tests.py owned   # an adapter refuses pins the board does not give the fabric
    python Board/test/run_board_tests.py lint    # strict lint of discovery_demo_top
    python Board/test/run_board_tests.py pdc     # fail if constraints/*.pdc is out of date
    python Board/test/run_board_tests.py all

Lib/test tests the reusable blocks that these tests use. Each command exits 0 when everything matches.
"""

from __future__ import annotations

import argparse
import pathlib
import shutil
import subprocess
import sys

BOARD = pathlib.Path(__file__).resolve().parent.parent
ROOT = BOARD.parent
LIB = ROOT / "Lib" / "rtl"
sys.path.insert(0, str(ROOT / "tools"))

import verilator_sim as sim  # noqa: E402

BOARD_RTL = [BOARD / "rtl" / "discovery_board_pkg.sv", BOARD / "rtl" / "discovery_demo_top.sv"]
DEMO_LIB = ["led_if.sv", "dip_switch_if.sv", "push_button_if.sv", "led_driver.sv", "dip_switch_reader.sv",
            "push_button_debouncer.sv"]
OWNED_LIB = ["rpi_header_pkg.sv", "spi_if.sv", "i2c_if.sv", "uart_if.sv", "rpi_header_spi.sv",
             "rpi_header_i2c.sv", "rpi_header_uart.sv"]


def run_demo(args) -> int:
    build = BOARD / "test" / "build" / "demo"
    build.mkdir(parents=True, exist_ok=True)
    files = [str(LIB / n) for n in DEMO_LIB] + [str(p) for p in BOARD_RTL] + [str(BOARD / "test" / "demo_top_tb.sv")]
    if not sim.build_simulation(build, "demo_top_tb", files, [], []):
        return 1
    return sim.run_simulation(build, [])


def run_lint(args) -> int:
    files = [str(LIB / n) for n in DEMO_LIB] + [str(p) for p in BOARD_RTL]
    return subprocess.run(["verilator", "--lint-only", "-Wall", "--top-module", "discovery_demo_top", *files]).returncode


def run_owned(args) -> int:
    """Each adapter must refuse pins the Discovery Kit gives the MSS, and accept the ones it gives the fabric."""
    build = BOARD / "test" / "build" / "owned"
    build.mkdir(parents=True, exist_ok=True)
    probes = {
        "spi_port1": ("rpi_header_spi #(.Owned(RpiFabricOwned), .Port(1), .Selects(3))", "spi_if #(3) spi ();", True),
        "spi_port0": ("rpi_header_spi #(.Owned(RpiFabricOwned), .Port(0), .Selects(2))", "spi_if #(2) spi ();", False),
        "i2c_bus1": ("rpi_header_i2c #(.Owned(RpiFabricOwned), .Bus(1))", "i2c_if i2c ();", True),
        "i2c_bus0": ("rpi_header_i2c #(.Owned(RpiFabricOwned), .Bus(0))", "i2c_if i2c ();", False),
        "uart": ("rpi_header_uart #(.Owned(RpiFabricOwned))", "uart_if uart ();", True),
    }
    status = 0
    rtl = [str(LIB / n) for n in OWNED_LIB] + [str(BOARD / "rtl" / "discovery_board_pkg.sv")]
    for name, (module, interface, accepted) in probes.items():
        port = interface.split()[-2]
        probe = build / f"probe_{name}.sv"
        probe.write_text(f"module probe_{name};\n  import discovery_board_pkg::*;\n  {interface}\n"
                         f"  logic [27:0] gpio_i, gpio_o, gpio_oe;\n"
                         f"  {module} u (.gpio_i, .gpio_o, .gpio_oe, .{port}({port}));\nendmodule\n")
        run = subprocess.run(["verilator", "--lint-only", "--top-module", f"probe_{name}", *rtl, str(probe)],
                             capture_output=True, text=True)
        refused = run.returncode != 0 and "does not give the fabric" in run.stderr
        good = (run.returncode == 0) if accepted else refused
        print(f"{name}: {'accepted' if run.returncode == 0 else 'refused'}"
              f" ({'as expected' if good else 'WRONG'})")
        if not good:
            print(run.stderr[-1500:])
            status = 1
    return status


def run_pdc(args) -> int:
    return subprocess.run([sys.executable, str(BOARD / "tools" / "make_pdc.py"), "--check"]).returncode


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("test", choices=["demo", "owned", "lint", "pdc", "all"])
    args = ap.parse_args()
    if shutil.which("verilator") is None:
        print("verilator not found on PATH", file=sys.stderr)
        return 2
    steps = {"demo": run_demo, "owned": run_owned, "lint": run_lint, "pdc": run_pdc}
    chosen = steps if args.test == "all" else {args.test: steps[args.test]}
    status = 0
    for name, step in chosen.items():
        print(f"== {name}")
        status |= step(args)
    print("PASS" if status == 0 else "FAIL")
    return status


if __name__ == "__main__":
    raise SystemExit(main())

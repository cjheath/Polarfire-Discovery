#!/usr/bin/env python3
"""Write the constraints files in constraints/ from pins.csv.

    python Discovery/tools/make_pdc.py            # write the files
    python Discovery/tools/make_pdc.py --check    # fail if a file is out of date

discovery_demo.pdc has the ball numbers of discovery_demo_top.
discovery_headers.pdc has the pad ports of a top level that uses rpi_header_pads and
mikrobus_pads. Connect rpi_pad_io to the pad_io of rpi_header_pads, and each
mikrobus_*_pad_* port to the same-named port of mikrobus_pads without the prefix. Its
rpi_pad_io[n] is the n-th fabric-owned Raspberry Pi pin, lowest BCM number first. The set of owned pins must equal RpiFabricOwned in
rtl/discovery_board_pkg.sv, or the script stops. A net that is not in pins.csv, or that
sits in a bank without a known I/O standard, also stops it.
"""

import argparse
import csv
import pathlib
import re
import sys

DISCOVERY = pathlib.Path(__file__).resolve().parent.parent
CONSTRAINTS = DISCOVERY / "constraints"

# Bank 0 runs at 1.8 V. Bank 1 takes its voltage from jumper J45, which is at 3.3 V by default.
IO_STANDARD = {"0": "LVCMOS18", "1": "LVCMOS33"}

DEMO_PORTS = (
    [("clk_i", "INPUT", "CLK_50MHZ")]
    + [(f"button_pad_i[{n}]", "INPUT", f"SWITCH{n + 1}") for n in range(2)]
    + [(f"dip_pad_i[{n}]", "INPUT", f"DIP{n + 1}") for n in range(8)]
    + [(f"led_pad_o[{n}]", "OUTPUT", f"LED{n + 1}") for n in range(7)]
)

# mikroBUS: (port, direction, connector, pin name)
MIKROBUS_PORTS = [
    ("mikrobus_an_pad_i", "INPUT", "J5", "AN"), ("mikrobus_rst_pad_o", "OUTPUT", "J5", "RST"),
    ("mikrobus_cs_pad_o", "OUTPUT", "J5", "CS"), ("mikrobus_sck_pad_o", "OUTPUT", "J5", "SCK"),
    ("mikrobus_miso_pad_i", "INPUT", "J5", "MISO"), ("mikrobus_mosi_pad_o", "OUTPUT", "J5", "MOSI"),
    ("mikrobus_pwm_pad_o", "OUTPUT", "J6", "PWM"), ("mikrobus_int_pad_i", "INPUT", "J6", "INT"),
    ("mikrobus_rx_pad_i", "INPUT", "J6", "RX"), ("mikrobus_tx_pad_o", "OUTPUT", "J6", "TX"),
    ("mikrobus_scl_pad_io", "BIDIRECTIONAL", "J6", "SCL"), ("mikrobus_sda_pad_io", "BIDIRECTIONAL", "J6", "SDA"),
]

HEADER = """\
# I/O constraints for {what} on the PolarFire SoC Discovery Kit
# (MPFS095T, FCSG325). Written by Discovery/tools/make_pdc.py from Discovery/pins.csv.
# The -io_std option is not in AN5165's own constraints file, and this file has not
# been through Libero.{extra}

"""


def load_rows():
    return list(csv.DictReader(open(DISCOVERY / "pins.csv")))


def entry(port, direction, row):
    if row["bank"] not in IO_STANDARD:
        sys.exit(f"{port}: ball {row['ball']} is on bank {row['bank']}, which has no I/O standard here")
    return (f"set_io -port_name {port} \\\n"
            f"    -pin_name {row['ball']} \\\n"
            f"    -io_std {IO_STANDARD[row['bank']]} \\\n"
            f"    -fixed true \\\n"
            f"    -DIRECTION {direction}\n\n")


def render_demo(rows) -> str:
    by_net = {}
    for row in rows:
        if row["signal"]:
            if row["signal"] in by_net:
                sys.exit(f"net {row['signal']} is on two balls in pins.csv")
            by_net[row["signal"]] = row
    text = HEADER.format(what="discovery_demo_top", extra="")
    for port, direction, net in DEMO_PORTS:
        if net not in by_net:
            sys.exit(f"net {net} (port {port}) is not in pins.csv")
        text += entry(port, direction, by_net[net])
    return text


def bcm_number(signal: str):
    if signal == "ID_SD":
        return 0
    if signal == "ID_SC":
        return 1
    match = re.match(r"GPIO(\d+)(_|$)", signal)
    return int(match.group(1)) if match else None


def package_mask() -> int:
    text = (DISCOVERY / "rtl" / "discovery_board_pkg.sv").read_text()
    match = re.search(r"RpiFabricOwned\s*=\s*28'h([0-9a-fA-F_]+)", text)
    if not match:
        sys.exit("RpiFabricOwned not found in rtl/discovery_board_pkg.sv")
    return int(match.group(1).replace("_", ""), 16)


def render_headers(rows) -> str:
    pins = {}
    for row in rows:
        if row["block"] == "raspberry_pi":
            number = bcm_number(row["signal"])
            if number is None or number in pins:
                sys.exit(f"cannot place Raspberry Pi signal {row['signal']}")
            pins[number] = row
    owned = {n for n, row in pins.items() if row["bank"] == "1"}
    mask = sum(1 << n for n in owned)
    if mask != package_mask():
        sys.exit(f"RpiFabricOwned is {package_mask():#x} in rtl/discovery_board_pkg.sv "
                 f"but pins.csv says {mask:#x}")
    text = HEADER.format(
        what="the Raspberry Pi header and mikroBUS pads",
        extra="\n# Bank 1 must be at 3.3 V (jumper J45, the default).")
    for index, number in enumerate(sorted(owned)):
        text += entry(f"rpi_pad_io[{index}]", "BIDIRECTIONAL", pins[number])
    by_pin = {(r["connector"], r["signal"]): r for r in rows if r["block"] == "mikrobus"}
    for port, direction, connector, name in MIKROBUS_PORTS:
        if (connector, name) not in by_pin:
            sys.exit(f"mikroBUS {connector} {name} is not in pins.csv")
        text += entry(port, direction, by_pin[(connector, name)])
    return text


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    rows = load_rows()
    files = {"discovery_demo.pdc": render_demo(rows), "discovery_headers.pdc": render_headers(rows)}
    status = 0
    for name, text in files.items():
        path = CONSTRAINTS / name
        if args.check:
            if not path.exists() or path.read_text() != text:
                print(f"{path} is out of date; run Discovery/tools/make_pdc.py")
                status = 1
            else:
                print(f"{name} is up to date")
        else:
            CONSTRAINTS.mkdir(exist_ok=True)
            path.write_text(text)
            print(f"wrote {path}")
    return status


if __name__ == "__main__":
    raise SystemExit(main())

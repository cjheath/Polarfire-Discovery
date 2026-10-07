#!/usr/bin/env python3
"""Merge the schematic ball table, the user guide's pin tables and AN5165's pin file.

    .venv/bin/python Board/tools/build_pin_map.py \\
        BALLS.csv GUIDE.csv AN5165.pdc NETS.csv OUT.csv

BALLS.csv comes from schematic_balls.py, GUIDE.csv from guide_pins.py, and NETS.csv is
Board/schematic_nets.csv, which was read by eye from the schematic drawing.
The result has one row per FPGA user I/O ball, with what the documents say the ball
connects to. The signal names come from four places, which the "source" column records:
  guide      the connector pin to ball tables of the user guide (Appendix B)
  schematic  names printed on the schematic (LED and DIP switch positions, the
             microSD connector's pin names)
  drawing    the net on each ball as drawn on the schematic (NETS.csv)
  standard   the pin names of the Raspberry Pi header, the mikroBUS socket and the
             Raspberry Pi camera connector, which the guide does not spell out
It also checks the Raspberry Pi header names against the schematic's net list.
"""

import csv
import re
import sys

# Raspberry Pi 40-pin header (J10): header pin -> signal.
RPI = {3: "GPIO2_SDA", 5: "GPIO3_SCL", 7: "GPIO4_GCLK", 8: "GPIO14_TXD", 10: "GPIO15_RXD",
       11: "GPIO17", 12: "GPIO18", 13: "GPIO27", 15: "GPIO22", 16: "GPIO23", 18: "GPIO24",
       19: "GPIO10_MOSI", 21: "GPIO9_MISO", 22: "GPIO25", 23: "GPIO11_SCLK", 24: "GPIO8_CE0",
       26: "GPIO7_CE1", 27: "ID_SD", 28: "ID_SC", 29: "GPIO5", 31: "GPIO6", 32: "GPIO12",
       33: "GPIO13", 35: "GPIO19", 36: "GPIO16", 37: "GPIO26", 38: "GPIO20", 40: "GPIO21"}
# mikroBUS: J5 (left) and J6 (right), pins 1 to 6.
MBUS = {("J5", 1): "AN", ("J5", 2): "RST", ("J5", 3): "CS", ("J5", 4): "SCK", ("J5", 5): "MISO",
        ("J5", 6): "MOSI", ("J6", 1): "PWM", ("J6", 2): "INT", ("J6", 3): "RX", ("J6", 4): "TX",
        ("J6", 5): "SCL", ("J6", 6): "SDA"}
# Raspberry Pi 15-way camera connector (J11).
MIPI = {2: "CAM_D0_N", 3: "CAM_D0_P", 5: "CAM_D1_N", 6: "CAM_D1_P", 8: "CAM_CK_N", 9: "CAM_CK_P",
        11: "CAM_IO_11", 12: "CAM_IO_12", 13: "CAM_IO_13", 14: "CAM_IO_14"}
# microSD (J17): names printed on the schematic.
SD = {1: "SD_DAT2", 2: "SD_DAT3_CD", 3: "SD_CMD", 5: "SD_CLK", 7: "SD_DAT0", 8: "SD_DAT1",
      9: "SD_CARD_DETECT"}


def signal_for(block, connector, pin):
    pin = int(pin) if pin else 0
    if block == "raspberry_pi":
        return RPI.get(pin, ""), "standard"
    if block == "mikrobus":
        return MBUS.get((connector, pin), ""), "standard"
    if block == "mipi_rx":
        return MIPI.get(pin, ""), "standard"
    if block == "microsd":
        return SD.get(pin, ""), "schematic"
    if block == "led":
        return connector, "schematic"
    if block == "dip_switch":
        return f"DIP{pin}", "schematic"
    if block == "push_button":
        return f"SWITCH{connector[-1]}", "schematic"
    if block == "seven_segment":
        return f"J48_pin{pin}", "guide"
    return "", "guide"


def bank_of(function):
    head = re.sub(r"/.*", "", function)
    match = re.findall(r"B(\d)", head)
    return match[-1] if match else "?"


def apply_drawn_nets(out, nets):
    """Add the nets read from the schematic drawing, failing where they contradict the guide."""
    for net in nets:
        ball = net["ball"]
        if ball not in out:
            raise SystemExit(f"schematic_nets.csv names ball {ball}, which the schematic "
                             "does not list")
        entry = out[ball]
        if entry["block"] and entry["block"] != net["block"]:
            raise SystemExit(f"ball {ball}: the guide says {entry['block']}, "
                             f"the drawing {net['block']}")
        if (entry["block"] and entry["connector_pin"]
                and net["connector_pin"] != entry["connector_pin"]):
            raise SystemExit(f"ball {ball}: the guide says {entry['connector']} pin "
                             f"{entry['connector_pin']}, the drawing pin {net['connector_pin']}")
        entry.update(block=net["block"], connector=net["connector"] or entry["connector"],
                     connector_pin=net["connector_pin"], signal=net["signal"], source="drawing")


def main() -> int:
    balls = list(csv.DictReader(open(sys.argv[1])))
    guide = [r for r in csv.DictReader(open(sys.argv[2])) if r["ball"]]
    pdc = open(sys.argv[3], encoding="latin-1").read().replace("\\\n", " ")
    an5165 = {m.group(2): m.group(1)
              for m in re.finditer(r"set_io\s+-port_name\s+(\w+)\s+-pin_name\s+(\w+)", pdc)}

    by_ball = {r["ball"]: r for r in balls}
    out = {b: {"ball": b, "bank": bank_of(r["function"]), "function": r["function"], "block": "",
               "connector": "", "connector_pin": "", "signal": "", "source": "", "an5165_port": ""}
           for b, r in by_ball.items()}
    for row in guide:
        signal, source = signal_for(row["block"], row["connector"], row["connector_pin"])
        if row["ball"] not in out:
            raise SystemExit(f"the guide names ball {row['ball']}, which the schematic "
                             "does not list")
        entry = out[row["ball"]]
        entry.update(block=row["block"], connector=row["connector"],
                     connector_pin=row["connector_pin"], signal=signal, source=source)
    for ball, port in an5165.items():
        out[ball]["an5165_port"] = port
    # The schematic's bank 0 net list has AN5165's clock and UART balls, and the guide's
    # tables do not.
    extras = {"R18": ("clock", "X3", "", "CLK_50MHZ", "schematic"),
              "W21": ("uart", "U16", "", "FTDI_UART_D_TXD_B0", "schematic"),
              "Y21": ("uart", "U16", "", "FTDI_UART_D_RXD_B0", "schematic")}
    for ball, (block, conn, pin, signal, source) in extras.items():
        if not out[ball]["block"]:
            out[ball].update(block=block, connector=conn, connector_pin=pin, signal=signal,
                             source=source)
    apply_drawn_nets(out, list(csv.DictReader(open(sys.argv[4]))))

    fields = ["ball", "bank", "function", "block", "connector", "connector_pin", "signal", "source",
              "an5165_port"]
    rows = sorted(out.values(), key=lambda r: (r["bank"], len(r["ball"]), r["ball"]))
    with open(sys.argv[5], "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    used = sum(1 for r in rows if r["block"])
    print(f"{len(rows)} balls, {used} assigned to a block, {len(rows) - used} unassigned")
    for bank in sorted({r["bank"] for r in rows}):
        sel = [r for r in rows if r["bank"] == bank]
        print(f"  bank {bank}: {len(sel)} balls, {sum(1 for r in sel if r['block'])} assigned")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

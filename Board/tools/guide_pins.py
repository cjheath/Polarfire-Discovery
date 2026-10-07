#!/usr/bin/env python3
"""Read the pin tables of the Discovery Kit user guide (Appendix B) into a CSV.

    .venv/bin/python Board/tools/guide_pins.py GUIDE.txt OUT.csv

GUIDE.txt is the output of extract_pdf_text.py for the user guide (DS50003630).
Each row is one connection, with its block, connector, connector pin and FPGA ball.
A rail or ground on a connector (3.3V, 5V, GND, VCCB) keeps its row, with an empty ball.
"""

import csv
import re
import sys

BALL = r"(?:A[A-H,J,K]|[A-HJ-NPRT-WY])\d{1,2}"
RAIL = r"(?:3\.3V|5V|GND|VCCB)"


def section(text, start, end):
    """Return the lines after the one containing start, up to the one containing end."""
    lines = text.split("\n")
    first = next(i for i, l in enumerate(lines) if start in l)
    last = next((i for i, l in enumerate(lines) if i > first and end in l), len(lines))
    return lines[first + 1:last]


def main() -> int:
    text = open(sys.argv[1]).read()
    rows = []

    def add(block, connector, pin, value):
        ball = value if re.fullmatch(BALL, value) else ""
        rail = "" if ball else value
        rows.append((block, connector, pin, ball, rail))

    # Table 7-1: "left_fpga pin_odd pin_even right_fpga"
    for line in section(text, "Table 7-1. Raspberry Pi Connector Pinout", "Table 7-2"):
        m = re.fullmatch(rf"\s*({BALL}|{RAIL})\s+(\d+)\s+(\d+)\s+({BALL}|{RAIL})\s*", line)
        if m:
            add("raspberry_pi", "J10", m.group(2), m.group(1))
            add("raspberry_pi", "J10", m.group(3), m.group(4))

    # Table 7-2: SW8, "pin ball"
    for line in section(text, "Table 7-2. Debug Switch", "Table 7-3"):
        m = re.fullmatch(rf"\s*(\d)\s+({BALL})\s*", line)
        if m:
            add("dip_switch", "SW8", m.group(1), m.group(2))

    # Table 7-3: LEDs, on pages 21 and 22 (the table continues across a page break)
    for line in section(text, "Table 7-3. Debug LED Pinout", "Table 7-4"):
        m = re.fullmatch(rf"\s*([1-8])\s+({BALL})\s*", line)
        if m:
            add("led", f"LED{m.group(1)}", "", m.group(2))

    # Table 7-4: mikroBUS, "pin ball pin ball"
    for line in section(text, "Table 7-4. mikroBUS Socket", "Table 7-5"):
        m = re.fullmatch(rf"\s*(\d)\s+({BALL}|{RAIL})\s+(\d)\s+({BALL}|{RAIL})\s*", line)
        if m:
            add("mikrobus", "J5", m.group(1), m.group(2))
            add("mikrobus", "J6", m.group(3), m.group(4))

    # Table 7-5: MIPI RX, "pin ball"
    for line in section(text, "Table 7-5. MIPI RX Connector", "Table 7-6"):
        m = re.fullmatch(rf"\s*(\d+)\s+({BALL}|{RAIL})\s*", line)
        if m:
            add("mipi_rx", "J11", m.group(1), m.group(2))

    # Table 7-6: microSD, "pin ball" (continues on the next page)
    for line in section(text, "Table 7-6. microSD Connector (J17)", "Table 7-7"):
        m = re.fullmatch(rf"\s*(\d)\s+({BALL}|{RAIL})\s*", line)
        if m:
            add("microsd", "J17", m.group(1), m.group(2))

    # Table 7-7: 7-segment, "ball pin pin ball"
    for line in section(text, "Table 7-7. 7 Segment Display (J48)", "Table 7-8"):
        m = re.fullmatch(rf"\s*({BALL}|{RAIL})\s+(\d+)\s+(\d+)\s+({BALL}|{RAIL})\s*", line)
        if m:
            add("seven_segment", "J48", m.group(2), m.group(1))
            add("seven_segment", "J48", m.group(3), m.group(4))

    # Table 7-8: push buttons
    for line in section(text, "Table 7-8. Push-Button Switches", "Revision History"):
        m = re.fullmatch(rf"\s*Switch ([12])\s+({BALL})\s*", line)
        if m:
            add("push_button", f"SW{m.group(1)}", "", m.group(2))

    with open(sys.argv[2], "w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["block", "connector", "connector_pin", "ball", "rail"])
        writer.writerows(rows)
    counts = {}
    for block, *_rest, ball, _rail in rows:
        counts.setdefault(block, [0, 0])
        counts[block][0] += 1
        counts[block][1] += bool(ball)
    for block, (n, with_ball) in counts.items():
        print(f"{block:14s} {n:3d} rows, {with_ball:3d} with an FPGA ball")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

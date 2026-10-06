#!/usr/bin/env python3
"""List the FPGA balls and their functions from the extracted Discovery Kit schematic text.

    .venv/bin/python Discovery/tools/schematic_balls.py SCHEMATIC.txt OUT.csv

The schematic draws the MPFS095T-1FCSG325E as several symbols; each pin is text
like "HSIO71NB0" next to its ball ("W21"), and the extractor glues them together.
Ball row letters in this package skip I, O, Q, S, X and Z, which is what lets
"...DQSG18" be split as the function "...DQS" and the ball "G18".

This gives the ball-to-function table. It does not give which net each ball
connects to: that is drawn, not written next to the pin.
"""

import csv
import re
import sys

ROWS = "ABCDEFGHJKLMNPRTUVWY"
BALL = re.compile(r"((?:A[A-H,J,K])|[%s])(\d{1,2})$" % ROWS)
FUNCTION = re.compile(r"^(GPIO\d+[NP]B\d|HSIO\d+[NP]B\d|MSSIO\d+B\d)")


def main() -> int:
    text = open(sys.argv[1]).read()
    page = 0
    found = []
    for line in text.split("\n"):
        marker = re.match(r"===== PAGE (\d+)", line)
        if marker:
            page = int(marker.group(1))
            continue
        for token in re.split(r"\s+(?=(?:GPIO|HSIO|MSSIO)\d)", line.strip()):
            token = token.strip()
            if not FUNCTION.match(token):
                continue
            ball = BALL.search(token)
            if ball:
                found.append((ball.group(1) + ball.group(2), token[:ball.start()].strip(), page))
    found.sort(key=lambda row: (len(row[0]), row[0]))
    with open(sys.argv[2], "w", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["ball", "function", "schematic_page"])
        writer.writerows(found)
    print(f"{len(found)} balls written to {sys.argv[2]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

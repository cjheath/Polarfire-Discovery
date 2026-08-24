#!/usr/bin/env python3

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import serial, pyftdi.serialext
from pyftdi.ftdi import Ftdi 
Ftdi.add_custom_vendor(0x1514, "Microsemi")
Ftdi.add_custom_product(0x1514, 0x2008, "Embedded FlashPro5")

for baud in [9600, 19200, 38400, 57600, 115200, 230400, 460800]:
  ser = serial.serial_for_url("ftdi://0x1514:0x2008/4", baudrate=baud, timeout=1)
  ser.reset_input_buffer()
  ser.write(b"\x39")
  import time; time.sleep(0.2)
  data = ser.read(16)
  print(f"{baud:>7}: {data!r}")
  ser.close()

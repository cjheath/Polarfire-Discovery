#!/usr/bin/env python3

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import serial, pyftdi.serialext
from pyftdi.ftdi import Ftdi
Ftdi.add_custom_vendor(0x1514, "Microsemi")
Ftdi.add_custom_product(0x1514, 0x2008, "Embedded FlashPro5")

ser = serial.serial_for_url("ftdi://0x1514:0x2008/3", baudrate=115200, timeout=2)
ser.reset_input_buffer()
import time; time.sleep(1)
print(repr(ser.read(512)))


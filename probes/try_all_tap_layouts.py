#!/usr/bin/env python3

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np
from an5165.protocol import open_serial, AN5165Link, N_COEFFS, N_SAMPLES

ser = open_serial("ftdi://0x1514:0x2008/4")
link = AN5165Link(ser)
link.connect()

samples = np.zeros(N_SAMPLES, dtype=np.int16)
samples[0] = 16384

for k in range(N_COEFFS):
  coeffs = np.zeros(N_COEFFS, dtype=np.int16)
  coeffs[k] = 10000
  fir_out, _, _ = link.run(coeffs, samples)
  nz = [(i, int(v)) for i, v in enumerate(fir_out.tolist()) if v != 0]
  print(f"coeff[{k:2d}] -> {nz}")
  
ser.close()


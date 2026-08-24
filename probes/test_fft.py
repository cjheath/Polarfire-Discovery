#!/usr/bin/env python3

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np
from an5165 import dsp                                                                                                             
from an5165.protocol import open_serial, AN5165Link, N_COEFFS, N_SAMPLES, N_FFT                                                    
                                                                                                                                 
ser = open_serial("ftdi://0x1514:0x2008/4")                                                                                        
link = AN5165Link(ser)                                                                                                             
link.connect()                                                                                                                     
                                                                                                                                 
coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))                                                                   
samples = dsp.quantize(dsp.generate_signal(200e6, N_SAMPLES, 5e6, 50e6, amplitude=0.25))                                           
                                                                                                                                 
fir_out, fft_re, fft_im = link.run(coeffs, samples)                                                                                
ser.close()                                                                                                                        
                                                                                                                                 
hw_fft = fft_re.astype(np.float64) + 1j * fft_im.astype(np.float64)                                                                
                                                                                                                                 
candidates = {                                                                                                                     
  "0:256 (old assumption)": slice(0, 256),                                                                                       
  "47:303 (first 256 live samples)": slice(47, 303),                                                                             
  "768:1024 (last 256)": slice(768, 1024),                                                                                       
  "-256: (numpy tail)": slice(-256, None),                                                                                       
}                                                                                                                                  
                                                                                                                                 
for name, sl in candidates.items():
  window = fir_out[sl].astype(np.float64)
  spectrum = np.fft.fft(window)
  nz = np.abs(spectrum) > 1e-6
  if not nz.any():                                                                                                               
      print(f"{name}: candidate spectrum is all-zero, skipping")                                                                 
      continue                                                                                                                   
  ratios = hw_fft[nz] / spectrum[nz]                                                                                             
  rel_std = np.std(np.abs(ratios)) / (np.mean(np.abs(ratios)) + 1e-9)
  print(f"{name}: mean|ratio|={np.mean(np.abs(ratios)):.4g}  relative_std={rel_std:.4g}  (near 0 = good match)")

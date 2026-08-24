#!/usr/bin/env python3

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np                                                                                                                 
from an5165.protocol import open_serial, AN5165Link, N_COEFFS, N_SAMPLES                                                           
                                                                                                                                 
ser = open_serial("ftdi://0x1514:0x2008/4")                                                                                        
link = AN5165Link(ser, log=print)                                                                                                  
link.connect()                                                                                                                     
                                                                                                                                 
# Distinctive per-position values (100, 200, 300, ...) instead of a real                                                           
# filter's coefficients, so each tap is individually identifiable in the output.                                                   
coeffs = (np.arange(1, N_COEFFS + 1, dtype=np.int64) * 100).astype(np.int16)                                                       
                                                                                                                                 
# Impulse at sample 0, scaled by 2**14 so the >>14 hardware shift exactly                                                          
# cancels out: fir_out[n] == coeffs[n] (as hardware orders/uses them), exactly.                                                    
samples = np.zeros(N_SAMPLES, dtype=np.int16)                                                                                      
samples[0] = 16384                                                                                                                 
                                                                                                                                 
fir_out, fft_re, fft_im = link.run(coeffs, samples)                                                                                

nz = [i for i, v in enumerate(fir_out.tolist()) if v != 0]
print("nonzero range:", nz[0], "to", nz[-1], f"({len(nz)} samples)")
print(list(zip(range(nz[0], nz[-1]+1), fir_out[nz[0]:nz[-1]+1].tolist())))

ser.close()                                                                                                                        
                                                                                                                                 
print("sent coeffs:      ", coeffs.tolist())                                                                                       
print("fir_out[0:70]:    ", fir_out[:70].tolist())                                                                                 
print("fir_out[57:130]:  ", fir_out[57:130].tolist())                                                                              

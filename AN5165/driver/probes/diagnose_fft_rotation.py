#!/usr/bin/env python3
"""Hardware diagnostic (not a pytest test, and it needs a real board).

The script tests whether CoreFFT's input window has the right content in the
wrong rotational order. FILTERCONTROL_FSM.v asserts FFT_I_VALID for 897 cycles
(input addresses 127 through 1023), not just the 256 that CoreFFT needs, which
suggests a circular modulo-256 write buffer that the stream keeps overwriting.
That buffer could hold the right 256 values with the wrong rotational start
point. A circular rotation changes the phase of each FFT bin but never its
magnitude (the DFT shift theorem), so the script first scores every offset
with a magnitude-only metric, which ignores rotation. It then tries all 256
rotations of the best candidates with a phase-sensitive metric to find the
exact alignment.

Usage: python probes/diagnose_fft_rotation.py [ftdi-url]
The default port is ftdi://0x1514:0x2008/4.
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165 import dsp
from an5165.protocol import AN5165Link, N_FFT, N_FIR_OUT, N_SAMPLES, open_serial


def magnitude_rel_std(hw_fft: np.ndarray, candidate: np.ndarray) -> float:
    nz = np.abs(candidate) > 1e-6
    if not nz.any():
        return float("inf")
    ratios = np.abs(hw_fft[nz]) / np.abs(candidate[nz])
    return np.std(ratios) / (np.mean(ratios) + 1e-9)


def complex_rel_std(hw_fft: np.ndarray, candidate: np.ndarray) -> tuple[float, complex]:
    nz = np.abs(candidate) > 1e-6
    if not nz.any():
        return float("inf"), 0j
    ratios = hw_fft[nz] / candidate[nz]
    mean_ratio = np.mean(ratios)
    if abs(mean_ratio) < 1e-9:
        return float("inf"), mean_ratio
    spread = np.std(np.abs(ratios - mean_ratio))
    return spread / abs(mean_ratio), mean_ratio


def main() -> int:
    port = sys.argv[1] if len(sys.argv) > 1 else "ftdi://0x1514:0x2008/4"

    coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
    samples = dsp.quantize(np.random.default_rng(42).uniform(-0.5, 0.5, N_SAMPLES))

    ser = open_serial(port)
    try:
        link = AN5165Link(ser, log=print)
        link.connect()
        fir_out, fft_re, fft_im = link.run(coeffs, samples)
    finally:
        ser.close()

    hw_fft = fft_re.astype(np.float64) + 1j * fft_im.astype(np.float64)
    fir = fir_out.astype(np.float64)

    print("\n--- Step 1: magnitude-ONLY match, every offset (insensitive to rotation) ---")
    mag_results = []
    for offset in range(0, N_FIR_OUT - N_FFT + 1):
        spectrum = np.fft.fft(fir[offset:offset + N_FFT])
        rel_std = magnitude_rel_std(hw_fft, spectrum)
        if rel_std != float("inf"):
            mag_results.append((rel_std, offset))
    mag_results.sort(key=lambda r: r[0])
    for rel_std, offset in mag_results[:8]:
        print(f"  offset={offset:4d}  magnitude_relative_std={rel_std:.4g}")

    top_offsets = [offset for _, offset in mag_results[:3]]
    print(f"\n--- Step 2: for top magnitude-only offsets {top_offsets}, try all 256 circular rotations ---")
    rot_results = []
    for offset in top_offsets:
        window = fir[offset:offset + N_FFT]
        for rot in range(N_FFT):
            rotated = np.concatenate([window[rot:], window[:rot]])
            spectrum = np.fft.fft(rotated)
            rel_std, mean_ratio = complex_rel_std(hw_fft, spectrum)
            if rel_std != float("inf"):
                rot_results.append((rel_std, offset, rot, mean_ratio))

    rot_results.sort(key=lambda r: r[0])
    print("\nBest 10 (offset, rotation) combinations (phase-sensitive metric):")
    for rel_std, offset, rot, mean_ratio in rot_results[:10]:
        angle = np.degrees(np.angle(mean_ratio)) if abs(mean_ratio) > 1e-9 else 0.0
        print(f"  offset={offset:4d} rotation={rot:4d}  relative_std={rel_std:.4g}  "
              f"|ratio|={abs(mean_ratio):.4g}  angle={angle:+.1f} deg")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

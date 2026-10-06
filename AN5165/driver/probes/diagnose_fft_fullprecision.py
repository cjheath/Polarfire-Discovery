#!/usr/bin/env python3
"""Diagnostic (not a pytest test -- needs real hardware): test whether
CoreFFT is actually fed the FULL-PRECISION (pre >>14 shift) FIR accumulator
values, not the same 16-bit truncated fir_out we read back over UART.
ReverseEngineering.txt notes AN5165's SmartDesign wiring has both a
FIRO[47:0] net and a separate FIRO[29:14] slice "feeding onward" -- it was
never confirmed both go to the same destination. Since FIR is already
proven bit-exact, we can reconstruct the untruncated signal in software and
window-search THAT against real hardware's FFT output, using a random
(non-periodic) test signal for real discriminating power -- a plain window
search over the already-truncated fir_out (diagnose_fft_window_real.py)
found no good match at all, so this tests a structurally different
hypothesis rather than just more window offsets.

Usage: python probes/diagnose_fft_fullprecision.py [ftdi-url]
Default port: ftdi://0x1514:0x2008/4
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165 import dsp
from an5165.protocol import AN5165Link, N_FFT, N_FIR_OUT, N_SAMPLES, open_serial


def full_precision_fir(coeffs_i16: np.ndarray, samples_i16: np.ndarray) -> np.ndarray:
    """Same convolution as dsp.reference_fir_fft(), but WITHOUT the final
    >>FIRO_SHIFT truncation to int16 -- the wider signal CoreFFT might
    actually see, per the open question in this script's docstring."""
    coeffs = np.asarray(coeffs_i16, dtype=np.int64)
    samples = np.asarray(samples_i16, dtype=np.int64)
    full_coeffs = np.concatenate([coeffs, coeffs[-2::-1]])
    full = np.convolve(samples, full_coeffs, mode="full")
    delayed = np.concatenate([np.zeros(dsp.PIPELINE_DELAY, dtype=full.dtype), full])
    return delayed[:N_FIR_OUT]


def ratio_consistency(hw_fft: np.ndarray, candidate: np.ndarray) -> tuple[float, complex]:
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
    # Same random (non-periodic) signal as diagnose_fft_window_real.py, so
    # this is directly comparable to that earlier (negative) result.
    samples = dsp.quantize(np.random.default_rng(42).uniform(-0.5, 0.5, N_SAMPLES))

    ser = open_serial(port)
    try:
        link = AN5165Link(ser, log=print)
        link.connect()
        fir_out, fft_re, fft_im = link.run(coeffs, samples)
    finally:
        ser.close()

    hw_fft = fft_re.astype(np.float64) + 1j * fft_im.astype(np.float64)

    fir_full = full_precision_fir(coeffs, samples).astype(np.float64)
    print(f"\nfull-precision fir range: min={fir_full.min():.4g} max={fir_full.max():.4g} "
          f"(vs int16 range +-32767 -- CoreFFT would need its own internal scaling for this)")

    results = []
    for offset in range(0, N_FIR_OUT - N_FFT + 1):
        spectrum = np.fft.fft(fir_full[offset:offset + N_FFT])
        rel_std, mean_ratio = ratio_consistency(hw_fft, spectrum)
        if rel_std != float("inf"):
            results.append((rel_std, offset, mean_ratio))

    results.sort(key=lambda r: r[0])
    print("\nBest 10 offsets using FULL-PRECISION (untruncated) fir values:")
    for rel_std, offset, mean_ratio in results[:10]:
        angle = np.degrees(np.angle(mean_ratio)) if abs(mean_ratio) > 1e-9 else 0.0
        print(f"  offset={offset:4d}  relative_std={rel_std:.4g}  |ratio|={abs(mean_ratio):.4g}  angle={angle:+.1f} deg")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

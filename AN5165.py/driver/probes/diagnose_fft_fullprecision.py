#!/usr/bin/env python3
"""Hardware diagnostic (not a pytest test, and it needs a real board).

The script tests whether CoreFFT reads the full-precision FIR accumulator
values (before the >>14 shift) instead of the 16-bit fir_out you read back
over UART. AN5165.py/ReverseEngineering.txt notes that AN5165's SmartDesign
wiring has both a FIRO[47:0] net and a separate FIRO[29:14] slice "feeding
onward", and nothing shows that both go to the same destination. The FIR is
bit-exact, so the script rebuilds the untruncated signal in software and
searches every window of it against the board's FFT output. It uses a random
(non-periodic) test signal, which discriminates between offsets far better
than a periodic one. diagnose_fft_window_real.py runs the same search over
the truncated fir_out.

Usage: python probes/diagnose_fft_fullprecision.py [ftdi-url]
The default port is ftdi://0x1514:0x2008/4.
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165 import dsp
from an5165.protocol import AN5165Link, N_FFT, N_FIR_OUT, N_SAMPLES, open_serial


def full_precision_fir(coeffs_i16: np.ndarray, samples_i16: np.ndarray) -> np.ndarray:
    """Return the convolution of dsp.reference_fir_fft() without its final >>FIRO_SHIFT truncation to int16.

    The result is the wider signal that CoreFFT would see under the
    hypothesis in the module docstring.
    """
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
    # This is the same random (non-periodic) signal as diagnose_fft_window_real.py,
    # so the two results are directly comparable.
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

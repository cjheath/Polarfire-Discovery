#!/usr/bin/env python3
"""Diagnostic (not a pytest test -- needs real hardware): redo the FFT
input-window offset search using a REAL (non-impulse) filter+signal run,
where fir_out is densely nonzero across nearly the full 1024 samples --
much more discriminating between candidate offsets than the earlier
impulse-based search (diagnose_fft_window.py), where fir_out was sparse and
many nearby offsets looked similarly plausible. Since FIR is already proven
bit-exact against real hardware, hardware's own fir_out from this run IS
the ground truth -- no separate software model needed for it.

Usage: python probes/diagnose_fft_window_real.py [ftdi-url]
Default port: ftdi://0x1514:0x2008/4
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165 import dsp
from an5165.protocol import AN5165Link, N_FFT, N_FIR_OUT, N_SAMPLES, open_serial


def main() -> int:
    port = sys.argv[1] if len(sys.argv) > 1 else "ftdi://0x1514:0x2008/4"

    coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
    # Random (not periodic two-tone) input: a periodic input makes fir_out
    # periodic too, which ties every window offset that's an exact multiple
    # of the period apart -- exactly what produced the repeated-every-40
    # offsets in the two-tone version of this test. Noise has no repeating
    # structure, so no two window positions can look alike.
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
    nz_idx = np.nonzero(fir_out)[0]
    print(f"\nnonzero fir_out range: {nz_idx.min()} to {nz_idx.max()} "
          f"({len(nz_idx)} of {N_FIR_OUT} nonzero)")

    def ratio_consistency(candidate: np.ndarray) -> tuple[float, complex]:
        nz = np.abs(candidate) > 1e-6
        if not nz.any():
            return float("inf"), 0j
        ratios = hw_fft[nz] / candidate[nz]
        mean_ratio = np.mean(ratios)
        if abs(mean_ratio) < 1e-9:
            return float("inf"), mean_ratio
        spread = np.std(np.abs(ratios - mean_ratio))
        return spread / abs(mean_ratio), mean_ratio

    results = []
    for offset in range(0, N_FIR_OUT - N_FFT + 1):
        spectrum = np.fft.fft(fir[offset:offset + N_FFT])
        rel_std, mean_ratio = ratio_consistency(spectrum)
        if rel_std != float("inf"):
            results.append((rel_std, offset, mean_ratio))

    results.sort(key=lambda r: r[0])
    print("\nBest 10 offsets (lower relative_std = better match; angle should be ~0 deg for a real positive scale):")
    for rel_std, offset, mean_ratio in results[:10]:
        angle = np.degrees(np.angle(mean_ratio)) if abs(mean_ratio) > 1e-9 else 0.0
        print(f"  offset={offset:4d}  relative_std={rel_std:.4g}  |ratio|={abs(mean_ratio):.4g}  angle={angle:+.1f} deg")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

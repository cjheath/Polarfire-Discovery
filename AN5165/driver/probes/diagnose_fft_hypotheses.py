#!/usr/bin/env python3
"""Diagnostic (not a pytest test -- needs real hardware): properly re-test
every FFT-input hypothesis (contiguous window of fir_out, contiguous window
of raw input samples, decimation, bit-reversed bin order, conjugate) against
a single real hardware run using a NON-PERIODIC random test signal.

Earlier rule-outs for decimation/bit-reversal/raw-samples
(diagnose_fft_window.py) used a sparse impulse-response signal, which turned
out to have weak discriminating power -- multiple wrong hypotheses looked
"OK" against it. This script redoes all of them against the same kind of
signal that already gave a real (negative) result for the plain-window
hypothesis (diagnose_fft_window_real.py), so a genuine match here would be
much more trustworthy than the earlier ones.

Usage: python probes/diagnose_fft_hypotheses.py [ftdi-url]
Default port: ftdi://0x1514:0x2008/4
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165 import dsp
from an5165.protocol import AN5165Link, N_FFT, N_FIR_OUT, N_SAMPLES, open_serial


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


def fmt(rel_std: float, mean_ratio: complex) -> str:
    angle = np.degrees(np.angle(mean_ratio)) if abs(mean_ratio) > 1e-9 else 0.0
    return f"relative_std={rel_std:.4g}  |ratio|={abs(mean_ratio):.4g}  angle={angle:+.1f} deg"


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
    raw = samples.astype(np.float64)

    n_bits = N_FFT.bit_length() - 1
    bitrev = np.array([int(format(i, f"0{n_bits}b")[::-1], 2) for i in range(N_FFT)])

    print("\n--- Contiguous window of fir_out: natural / bitrev / conj / bitrev+conj, all offsets ---")
    results = []
    for offset in range(0, N_FIR_OUT - N_FFT + 1):
        spectrum = np.fft.fft(fir[offset:offset + N_FFT])
        if not np.any(spectrum):
            continue
        for label, cand in [("natural", spectrum), ("bitrev", spectrum[bitrev]),
                             ("conj", np.conj(spectrum)), ("bitrev+conj", np.conj(spectrum[bitrev]))]:
            rel_std, mean_ratio = ratio_consistency(hw_fft, cand)
            if rel_std != float("inf"):
                results.append((rel_std, f"fir_out offset={offset:4d} {label:12s}", mean_ratio))
    results.sort(key=lambda r: r[0])
    for rel_std, label, mean_ratio in results[:8]:
        print(f"  {label}  {fmt(rel_std, mean_ratio)}")

    print("\n--- Contiguous window of raw input samples: natural / bitrev / conj / bitrev+conj, all offsets ---")
    results = []
    for offset in range(0, N_SAMPLES - N_FFT + 1):
        spectrum = np.fft.fft(raw[offset:offset + N_FFT])
        if not np.any(spectrum):
            continue
        for label, cand in [("natural", spectrum), ("bitrev", spectrum[bitrev]),
                             ("conj", np.conj(spectrum)), ("bitrev+conj", np.conj(spectrum[bitrev]))]:
            rel_std, mean_ratio = ratio_consistency(hw_fft, cand)
            if rel_std != float("inf"):
                results.append((rel_std, f"samples offset={offset:4d} {label:12s}", mean_ratio))
    results.sort(key=lambda r: r[0])
    for rel_std, label, mean_ratio in results[:8]:
        print(f"  {label}  {fmt(rel_std, mean_ratio)}")

    print("\n--- Decimated (every 4th sample, 4 phases): natural / bitrev / conj / bitrev+conj ---")
    results = []
    for name, arr in [("fir_out", fir), ("samples", raw)]:
        for phase in range(4):
            spectrum = np.fft.fft(arr[phase::4])
            for label, cand in [("natural", spectrum), ("bitrev", spectrum[bitrev]),
                                 ("conj", np.conj(spectrum)), ("bitrev+conj", np.conj(spectrum[bitrev]))]:
                rel_std, mean_ratio = ratio_consistency(hw_fft, cand)
                results.append((rel_std, f"{name} phase={phase} {label:12s}", mean_ratio))
    results.sort(key=lambda r: r[0])
    for rel_std, label, mean_ratio in results[:8]:
        print(f"  {label}  {fmt(rel_std, mean_ratio)}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

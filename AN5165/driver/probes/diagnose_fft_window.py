#!/usr/bin/env python3
"""Diagnostic (not a pytest test -- needs real hardware): find which 256-sample
window of fir_out actually feeds CoreFFT, by brute-forcing every possible
window offset against a real hardware run and checking which one's FFT is a
consistent SINGLE COMPLEX multiple of the real fft_re/fft_im hardware
returned (magnitude AND phase, not just magnitude -- a plain right-shift
scaling should leave phase completely unchanged, so phase mismatches are
just as disqualifying as magnitude mismatches).

Usage: python probes/diagnose_fft_window.py [ftdi-url]
Default port: ftdi://0x1514:0x2008/4
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165.protocol import AN5165Link, N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES, open_serial


def main() -> int:
    port = sys.argv[1] if len(sys.argv) > 1 else "ftdi://0x1514:0x2008/4"

    ser = open_serial(port)
    try:
        link = AN5165Link(ser, log=print)
        link.connect()

        # Distinctive ramp coefficients + a single impulse sample, so fir_out
        # is exactly known (zero everywhere except a known 127-sample span).
        coeffs = (np.arange(1, N_COEFFS + 1, dtype=np.int64) * 100).astype(np.int16)
        samples = np.zeros(N_SAMPLES, dtype=np.int16)
        samples[0] = 16384

        fir_out, fft_re, fft_im = link.run(coeffs, samples)
    finally:
        ser.close()

    hw_fft = fft_re.astype(np.float64) + 1j * fft_im.astype(np.float64)
    fir = fir_out.astype(np.float64)
    raw = samples.astype(np.float64)

    mag = np.abs(hw_fft)
    print(f"\nhw FFT magnitude: min={mag.min():.4g} max={mag.max():.4g} "
          f"mean={mag.mean():.4g} std/mean={mag.std() / (mag.mean() + 1e-9):.4g} "
          f"(near 0 std/mean = flat spectrum, consistent with FFT-of-raw-impulse)")
    print("hw_fft[:8] =", [complex(round(v.real), round(v.imag)) for v in hw_fft[:8]])

    def ratio_consistency(candidate: np.ndarray) -> tuple[float, complex]:
        """relative spread of hw_fft/candidate around its complex mean.

        Uses the FULL complex ratio, not just magnitude: a real right-shift
        scaling changes magnitude only and leaves phase untouched, so a
        candidate that's right except for a phase/ordering error must still
        score badly here, unlike a magnitude-only comparison.
        """
        nz = np.abs(candidate) > 1e-6
        if not nz.any():
            return float("inf"), 0j
        ratios = hw_fft[nz] / candidate[nz]
        mean_ratio = np.mean(ratios)
        if abs(mean_ratio) < 1e-9:
            return float("inf"), mean_ratio
        spread = np.std(np.abs(ratios - mean_ratio))
        return spread / abs(mean_ratio), mean_ratio

    def report(label: str, candidate: np.ndarray) -> tuple[float, str]:
        rel_std, mean_ratio = ratio_consistency(candidate)
        angle_deg = np.degrees(np.angle(mean_ratio)) if abs(mean_ratio) > 1e-9 else 0.0
        line = (f"  {label:32s} relative_std={rel_std:.4g}  "
                f"mean_ratio={mean_ratio.real:+.4g}{mean_ratio.imag:+.4g}j  "
                f"(|ratio|={abs(mean_ratio):.4g}, angle={angle_deg:+.1f} deg)")
        return rel_std, line

    print("\n--- Hypothesis: contiguous window of fir_out (every offset) ---")
    results = []
    for offset in range(0, N_FIR_OUT - N_FFT + 1):
        spectrum = np.fft.fft(fir[offset:offset + N_FFT])
        if not np.any(spectrum):
            continue
        rel_std, line = report(f"offset={offset}", spectrum)
        results.append((rel_std, line))
    results.sort(key=lambda r: r[0])
    for _, line in results[:5]:
        print(line)

    print("\n--- Hypothesis: contiguous window of raw input samples (every offset) ---")
    results = []
    for offset in range(0, N_SAMPLES - N_FFT + 1):
        spectrum = np.fft.fft(raw[offset:offset + N_FFT])
        if not np.any(spectrum):
            continue
        rel_std, line = report(f"offset={offset}", spectrum)
        results.append((rel_std, line))
    results.sort(key=lambda r: r[0])
    for _, line in results[:5]:
        print(line)

    print("\n--- Hypothesis: decimated (every 4th sample, 4 phases) ---")
    for name, arr in [("fir_out", fir), ("samples", raw)]:
        for phase in range(4):
            spectrum = np.fft.fft(arr[phase::4])
            _, line = report(f"{name} phase={phase}", spectrum)
            print(line)

    # fir_out windows near ~130 were clearly the best of everything above (by
    # the OLD magnitude-only metric), but not a clean match. Test bit-reversed
    # bin order (common in hardware FFT cores) and conjugate (imaginary-sign
    # convention) properly this time, using the phase-sensitive metric.
    print("\n--- Refining near the best fir_out offsets: natural vs bit-reversed order, vs conjugate ---")
    n_bits = N_FFT.bit_length() - 1  # 8 for N_FFT=256
    bitrev = np.array([int(format(i, f"0{n_bits}b")[::-1], 2) for i in range(N_FFT)])

    refined = []
    for offset in range(100, 161):
        spectrum = np.fft.fft(fir[offset:offset + N_FFT])
        variants = {
            "natural": spectrum,
            "bitrev": spectrum[bitrev],
            "natural conj": np.conj(spectrum),
            "bitrev conj": np.conj(spectrum[bitrev]),
        }
        for label, cand in variants.items():
            rel_std, line = report(f"offset={offset} {label}", cand)
            refined.append((rel_std, line))

    refined.sort(key=lambda r: r[0])
    for _, line in refined[:12]:
        print(line)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

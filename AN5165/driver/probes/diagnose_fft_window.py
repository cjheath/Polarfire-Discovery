#!/usr/bin/env python3
"""Hardware diagnostic (not a pytest test, and it needs a real board).

The script finds the 256-sample window of fir_out that feeds CoreFFT. It tries
every window offset against one board run, and looks for the offset whose FFT
is a single complex multiple of the fft_re and fft_im the board returned. The
test covers phase as well as magnitude, because a plain right-shift scaling
leaves the phase unchanged, so a phase mismatch disqualifies an offset as much
as a magnitude mismatch does. The input is a sparse impulse response, which
discriminates weakly between offsets, so diagnose_fft_window_real.py and
diagnose_fft_hypotheses.py repeat the search with a random signal.

Usage: python probes/diagnose_fft_window.py [ftdi-url]
The default port is ftdi://0x1514:0x2008/4.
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

        # Ramp coefficients and a single impulse sample make fir_out exactly
        # known: zero everywhere except a known 127-sample span.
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
        """Return the relative spread of hw_fft/candidate around its complex mean.

        The spread uses the full complex ratio, not just the magnitude. A
        right-shift scaling changes the magnitude only, so a candidate with a
        phase or ordering error scores badly here, which a magnitude-only
        comparison would miss.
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

    # The fir_out windows near offset 130 score best of the hypotheses above
    # but are not a clean match. This step scores bit-reversed bin order
    # (common in hardware FFT cores) and the conjugate (imaginary-sign
    # convention) with the phase-sensitive metric.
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

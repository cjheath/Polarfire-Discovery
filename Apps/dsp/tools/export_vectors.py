#!/usr/bin/env python3
"""Writes the file of test vectors that dsp_tests.hpp reads.

    python3 tools/export_vectors.py build/dsp_vectors.bin

The FFT vectors are the 303 windows that CoreIP/test/data/corefft_golden.npz captured from the board, each with the bins that the
CoreFFT model gives (bin 0 first). The script checks the model against the captured bins, which the board returned rotated by one. The
FIR cases come from the filter designs of AN5165.py and a few hard cases, with the results that the filter gives as each sample
enters it: result k is the sum over t of h[t] * x[k - 46 - t], with zeros before the first sample, then bits 29 to 14.

It needs numpy and scipy (the repository's Python environment has both: make venv in the top folder).
"""

from __future__ import annotations

import pathlib
import struct
import sys

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "CoreIP" / "model"))
sys.path.insert(0, str(ROOT / "AN5165.py" / "driver"))

import corefft  # noqa: E402
from an5165 import dsp  # noqa: E402

FIR_LATENCY = 39     # samples that enter before the first result
DEMO_DELAY = 47      # the AN5165 demo's output n is the convolution's output n - 47


def fir_results(coefficients: np.ndarray, samples: np.ndarray) -> np.ndarray:
    """The port's results: result j is bits 29 to 14 of the filter's output j (the convolution) for j below n - FIR_LATENCY, and 0 after that."""
    kernel = dsp.full_kernel(np.asarray(coefficients, dtype=np.int64))
    full = np.convolve(np.asarray(samples, dtype=np.int64), kernel)
    n = len(samples)
    delayed = np.zeros(n, dtype=np.int64)
    delayed[:n - FIR_LATENCY] = full[:n - FIR_LATENCY]
    return (((np.right_shift(delayed, dsp.FIRO_SHIFT) + 32768) & 0xFFFF) - 32768).astype(np.int16)


def fir_cases() -> list[tuple[np.ndarray, np.ndarray]]:
    fs = dsp.DEFAULT_SAMPLING_HZ
    cases = []
    rng = np.random.default_rng(7)
    for kind, low, high, f1, f2 in (("lowpass", 10e6, None, 5e6, 50e6), ("highpass", 40e6, None, 5e6, 60e6),
                                    ("bandpass", 20e6, 40e6, 5e6, 30e6)):
        coefficients = dsp.quantize(dsp.design_filter(kind, fs, low, high))
        samples = dsp.quantize(dsp.generate_signal(fs, 2048, f1, f2, amplitude=0.25))
        cases.append((coefficients, samples))
    # Random coefficients and full-scale random samples: the sum wraps in the 16-bit slice.
    cases.append((rng.integers(-1024, 1024, dsp.N_COEFFS).astype(np.int16), rng.integers(-32768, 32768, 1500).astype(np.int16)))
    # A centre tap of one and nothing else: the output is the input, delayed.
    impulse = np.zeros(dsp.N_COEFFS, dtype=np.int16)
    impulse[dsp.N_COEFFS - 1] = dsp.SCALE
    ramp = (np.arange(1200) * 13 % 20000 - 10000).astype(np.int16)
    cases.append((impulse, ramp))
    return cases


def fft_vectors() -> list[tuple[np.ndarray, np.ndarray, np.ndarray]]:
    golden = np.load(ROOT / "CoreIP" / "test" / "data" / "corefft_golden.npz")
    vectors = []
    for window, board_re, board_im in zip(golden["window"], golden["re"], golden["im"]):
        re, im, _ = corefft.transform(window)
        # The board sends bin i + 1 in position i, so the model's natural order is the board's order rotated back by one.
        if not (np.array_equal(re, np.roll(board_re, dsp.FFT_READBACK_OFFSET)) and np.array_equal(im, np.roll(board_im, dsp.FFT_READBACK_OFFSET))):
            raise SystemExit("the CoreFFT model does not match a captured vector")
        vectors.append((window.astype(np.int16), re.astype(np.int16), im.astype(np.int16)))
    return vectors


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    out = pathlib.Path(sys.argv[1])
    out.parent.mkdir(parents=True, exist_ok=True)

    # The same function as the AN5165's own reference model, shifted: its output n is result n - DEMO_DELAY.
    coefficients, samples = fir_cases()[0]
    reference = dsp.reference_fir_fft(coefficients, samples[:dsp.N_SAMPLES])[0]
    if not np.array_equal(reference[DEMO_DELAY:], fir_results(coefficients, samples[:dsp.N_SAMPLES])[:dsp.N_SAMPLES - DEMO_DELAY]):
        raise SystemExit("the FIR results disagree with AN5165.py's reference model")

    ffts = fft_vectors()
    firs = fir_cases()
    with out.open("wb") as f:
        f.write(b"DSPV" + struct.pack("<III", 1, len(ffts), len(firs)))
        for window, re, im in ffts:
            f.write(window.astype("<i2").tobytes() + re.astype("<i2").tobytes() + im.astype("<i2").tobytes())
        for coefficients, samples in firs:
            f.write(struct.pack("<I", len(samples)) + np.asarray(coefficients).astype("<i2").tobytes()
                    + np.asarray(samples).astype("<i2").tobytes() + fir_results(coefficients, samples).astype("<i2").tobytes())
    print(f"wrote {out}: {len(ffts)} FFT vectors and {len(firs)} FIR cases, {out.stat().st_size} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

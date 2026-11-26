#!/usr/bin/env python3
"""Hardware check (not a pytest test, and it needs a real board).

The script replays the golden CoreFFT vectors in
CoreIP/test/data/corefft_golden.npz and compares the board's FFT output with
both the stored result and the corefft model (CoreIP/model). It sends each
vector as the input samples under an identity filter (center tap 1.0), so
fir_out[128:384] equals the vector's window exactly.

Usage: python probes/replay_corefft_golden.py [ftdi-url] [stride]
The default port is ftdi://0x1514:0x2008/4, and a stride of N replays every
Nth vector. The script exits 1 if any vector differs. It connects first, and the board accepts the connect
request once per reset: press SW1 or power-cycle the board before each run.
"""

from __future__ import annotations

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent.parent))  # so `an5165` is importable when run directly

import numpy as np

from an5165 import dsp
import corefft  # CoreIP/model, put on the import path by an5165
from an5165.protocol import AN5165Link, N_COEFFS, N_SAMPLES, open_serial

# Identity filter: the center tap is the last of the N_COEFFS wire coefficients.
IDENTITY = np.zeros(N_COEFFS, dtype=np.int16)
IDENTITY[N_COEFFS - 1] = dsp.SCALE

# Under the identity filter, input[k] reaches fir_out[k + 110].
FIR_OFFSET = dsp.PIPELINE_DELAY + N_COEFFS - 1


def main() -> int:
    port = sys.argv[1] if len(sys.argv) > 1 else "ftdi://0x1514:0x2008/4"
    stride = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    golden = np.load(pathlib.Path(__file__).resolve().parents[3] / "CoreIP" / "test" / "data" / "corefft_golden.npz")
    first = dsp.FFT_INPUT_SLICE.start - FIR_OFFSET

    conn = open_serial(port, timeout=5.0)
    try:
        link = AN5165Link(conn)
        link.connect()
        failures = 0
        indices = range(0, len(golden["names"]), stride)
        for i in indices:
            samples = np.zeros(N_SAMPLES, dtype=np.int16)
            samples[first:first + len(golden["window"][i])] = golden["window"][i]
            _, re, im = link.run(IDENTITY, samples)

            model_re, model_im, _ = corefft.transform(golden["window"][i])
            model_re = np.roll(model_re, -dsp.FFT_READBACK_OFFSET)
            model_im = np.roll(model_im, -dsp.FFT_READBACK_OFFSET)
            stored = np.array_equal(re, golden["re"][i]) and np.array_equal(im, golden["im"][i])
            modelled = np.array_equal(re, model_re) and np.array_equal(im, model_im)
            if not (stored and modelled):
                failures += 1
                print(f"DIFF {golden['names'][i]}: matches stored={stored} matches model={modelled}")
        print(f"{len(indices) - failures} of {len(indices)} vectors match the board exactly")
    finally:
        conn.close()
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())

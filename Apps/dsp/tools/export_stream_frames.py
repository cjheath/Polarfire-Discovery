#!/usr/bin/env python3
"""Write build/dsp_stream_frames.bin: frames of the capture's corpus with the bins that Microchip's streaming CoreFFT gives for them (the model of CoreIP/model/corefft_stream.py,
which matches every captured frame bit for bit), for stream_frames.cpp to push through the streaming FFT of the board.

    python tools/export_stream_frames.py build/dsp_stream_frames.bin [count]

The file holds a 32-bit count, then for each frame: a 32-bit inverse flag, 256 real and 256 imaginary int16 samples, and 256 real and 256 imaginary int16 bins.
"""

import pathlib
import struct
import sys

import numpy as np

CORE = pathlib.Path(__file__).resolve().parent.parent.parent.parent / "CoreIP"
sys.path.insert(0, str(CORE / "model"))
sys.path.insert(0, str(CORE / "stream_capture"))

import corefft_stream  # noqa: E402
import gen_corpus  # noqa: E402


def main() -> int:
    out = pathlib.Path(sys.argv[1])
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 120
    frames = gen_corpus.corpus_frames()
    # every kind of frame: spread the choice over the corpus, and always include the inverse frames
    pick = sorted(set(list(range(0, len(frames), max(1, len(frames) // count))) + [i for i, f in enumerate(frames) if f[1] == 1]))
    out.parent.mkdir(parents=True, exist_ok=True)
    with open(out, "wb") as f:
        f.write(struct.pack("<I", len(pick)))
        for i in pick:
            name, inverse, re, im = frames[i]
            re = ((np.asarray(re, dtype=np.int64) + 32768) & 0xFFFF) - 32768   # the capture's stimulus carries the low 16 bits, as the pins do
            im = ((np.asarray(im, dtype=np.int64) + 32768) & 0xFFFF) - 32768
            bins_re, bins_im, _ = corefft_stream.transform(re, im, bool(inverse))
            f.write(struct.pack("<I", int(inverse)))
            for arr in (re, im, bins_re, bins_im):
                f.write(np.asarray(arr, dtype="<i2").tobytes())
    print(f"{len(pick)} frames written to {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

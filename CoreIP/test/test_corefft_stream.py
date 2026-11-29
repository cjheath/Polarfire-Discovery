"""These tests check the streaming CoreFFT model against the exact transform, against the capture of Microchip's core, and the clone's twiddle ROM against the model.

CoreIP/stream_capture holds the testbench that captured the core, and CoreIP/test/data/stream_capture_*.txt.gz the captures: every clock of every pin of COREFFT_S0
while frames of all kinds went through it (see CoreIP/stream_capture/gen_corpus.py).
"""

import gzip
import pathlib
import subprocess
import sys

import numpy as np
import pytest

import corefft_stream  # CoreIP/model, put on the import path by CoreIP/test/conftest.py

CORE = pathlib.Path(__file__).resolve().parent.parent
N = corefft_stream.N_POINTS


def test_the_bins_are_the_transform_divided_by_512_to_within_a_count():
    rng = np.random.default_rng(3)
    for inverse in (False, True):
        for amplitude in (30, 3000, 32767):
            re = rng.integers(-amplitude, amplitude + 1, N)
            im = rng.integers(-amplitude, amplitude + 1, N)
            bins_re, bins_im, overflow = corefft_stream.transform(re, im, inverse)
            x = re + 1j * im
            exact = (np.fft.ifft(x) * N if inverse else np.fft.fft(x)) / 512
            assert np.abs(bins_re - exact.real).max() < 1.0 and np.abs(bins_im - exact.imag).max() < 1.0
            assert not overflow


def test_an_impulse_and_zeros():
    zeros = np.zeros(N, dtype=np.int64)
    re, im, overflow = corefft_stream.transform(zeros)
    assert not re.any() and not im.any() and not overflow
    x = zeros.copy()
    x[0] = 16384
    re, im, _ = corefft_stream.transform(x)
    assert (re == 32).all() and not im.any()          # 16384 / 512


def test_no_input_can_overflow_the_cut_of_a_section():
    """The largest value that a cut sees, over every input in [-32768, 32767], leaves headroom: the flag of the core never rises. The sections' cuts are linear, so a bound
    comes from the sum of the absolute coefficients of a result (the corners of the input cube reach it); the model's own flag stays low for the sign patterns that approach it."""
    rng = np.random.default_rng(4)
    for _ in range(40):
        sign = rng.choice([-1, 1], N)
        sign2 = rng.choice([-1, 1], N)
        re = np.where(sign > 0, 32767, -32768)
        im = np.where(sign2 > 0, 32767, -32768)
        for inverse in (False, True):
            assert not corefft_stream.transform(re, im, inverse)[2]


def _captures():
    return sorted((CORE / "test" / "data").glob("stream_capture_*.txt.gz"))


@pytest.mark.skipif(not _captures(), reason="no capture of the streaming CoreFFT in CoreIP/test/data")
@pytest.mark.parametrize("capture", _captures(), ids=lambda p: p.name)
def test_every_frame_of_each_capture_is_bit_exact(capture):
    sys.path.insert(0, str(CORE / "stream_capture"))
    import analyze  # noqa: E402
    import tempfile

    with tempfile.TemporaryDirectory() as tmp:
        plain = pathlib.Path(tmp) / "capture.txt"
        with gzip.open(capture, "rb") as f:
            plain.write_bytes(f.read())
        d = analyze.load(str(plain))
    n = len(d["cycle"])
    starts = [t for t in range(1, n) if d["start"][t] and d["clken"][t] and d["ngrst"][t] and not d["rst"][t] and d["rfs"][t]]
    checked = 0
    for t in starts:
        a, b = t + 549, t + 549 + N
        if b >= n or not d["dv"][a:b].all() or d["clken"][t:b].min() == 0:
            continue
        re = d["re"][t + 1:t + 1 + N]
        im = d["im"][t + 1:t + 1 + N]
        bins_re, bins_im, overflow = corefft_stream.transform(re, im, bool(d["inv"][t]))
        assert np.array_equal(d["ore"][a:b], bins_re) and np.array_equal(d["oim"][a:b], bins_im), f"frame at clock {t}"
        assert d["ov"][a:b].max() == int(overflow)
        checked += 1
    assert checked >= {"std": 150, "junk": 30, "resets": 0}[capture.stem.split("_")[-1].replace(".txt", "")]


def test_the_twiddle_rom_of_the_clone_is_the_model_s():
    result = subprocess.run([sys.executable, str(CORE / "tools" / "generate_stream_twiddle_rom.py"), "--check"], capture_output=True, text=True)
    assert result.returncode == 0, result.stdout

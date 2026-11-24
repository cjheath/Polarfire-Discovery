"""The demo's reference model matches vectors captured from the board.

The vectors live in CoreIP/test/data and AN5165.py/driver/tests/data.
"""

import pathlib

import numpy as np
import pytest

from an5165 import dsp
import corefft  # CoreIP/model, which an5165 puts on the import path

HERE = pathlib.Path(__file__).resolve().parent
GOLDEN = HERE.parents[2] / "CoreIP" / "test" / "data"
DATA = HERE / "data"


def test_matches_hardware_on_every_golden_vector():
    g = np.load(GOLDEN / "corefft_golden.npz")
    failures = []
    for name, window, re, im in zip(g["names"], g["window"], g["re"], g["im"]):
        bins_re, bins_im, _ = corefft.transform(window)
        if not (np.array_equal(np.roll(bins_re, -dsp.FFT_READBACK_OFFSET), re)
                and np.array_equal(np.roll(bins_im, -dsp.FFT_READBACK_OFFSET), im)):
            failures.append(str(name))
    assert not failures, f"{len(failures)} of {len(g['names'])} differ: {failures[:5]}"



def test_reference_fir_fft_matches_hardware_run_sequence():
    s = np.load(DATA / "fir_fft_sequence.npz")
    previous = np.zeros(dsp.N_SAMPLES, dtype=np.int16)
    for i in range(len(s["coeffs"])):
        fir, re, im, _ = dsp.reference_fir_fft(s["coeffs"][i], s["samples"][i], previous_samples=previous)
        assert np.array_equal(fir[dsp.PIPELINE_DELAY:], s["fir"][i][dsp.PIPELINE_DELAY:]), f"run {i} FIR"
        assert np.array_equal(re, s["re"][i]), f"run {i} FFT re"
        assert np.array_equal(im, s["im"][i]), f"run {i} FFT im"
        previous = s["samples"][i]



def test_reference_fft_reads_back_the_hardware_fir_output():
    s = np.load(DATA / "fir_fft_sequence.npz")
    for i in range(len(s["coeffs"])):
        re, im, _ = dsp.reference_fft(s["fir"][i])
        assert np.array_equal(re, s["re"][i])
        assert np.array_equal(im, s["im"][i])



def test_reference_fir_fft_without_history_matches_from_the_history_span():
    s = np.load(DATA / "fir_fft_sequence.npz")
    fir, _, _, _ = dsp.reference_fir_fft(s["coeffs"][3], s["samples"][3])
    assert np.array_equal(fir[dsp.FIR_HISTORY_SPAN:], s["fir"][3][dsp.FIR_HISTORY_SPAN:])



def test_dc_arrives_in_the_last_uart_bin():
    fir = np.zeros(dsp.N_FIR_OUT, dtype=np.int16)
    fir[dsp.FFT_INPUT_SLICE] = 10
    re, im, n_scaled = dsp.reference_fft(fir)
    assert n_scaled == 0
    assert re[-1] == 2560 and not re[:-1].any() and not im.any()



def test_reference_fft_rejects_wrong_length():
    with pytest.raises(ValueError):
        dsp.reference_fft(np.zeros(10, dtype=np.int16))

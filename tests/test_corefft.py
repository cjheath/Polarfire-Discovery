"""CoreFFT model: bit-exact against vectors captured from real hardware."""

import pathlib

import numpy as np
import pytest

from an5165 import corefft, dsp

DATA = pathlib.Path(__file__).parent / "data"


def test_matches_hardware_on_every_golden_vector():
    g = np.load(DATA / "corefft_golden.npz")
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


def test_zero_input_gives_zero_output_and_no_scaling():
    re, im, n_scaled = corefft.transform(np.zeros(corefft.N_POINTS, dtype=np.int16))
    assert not re.any() and not im.any() and n_scaled == 0


def test_stage_one_scales_at_16384_but_not_at_minus_16384():
    x = np.zeros(corefft.N_POINTS, dtype=np.int64)
    x[0] = 16384
    assert corefft.transform(x)[2] == 2
    x[0] = -16384
    assert corefft.transform(x)[2] == 1


def test_later_stages_scale_at_8192_but_not_at_minus_8192():
    x = np.zeros(corefft.N_POINTS, dtype=np.int64)
    x[0] = 8192
    assert corefft.transform(x)[2] == 1
    x[0] = -8192
    assert corefft.transform(x)[2] == 0


def test_scaled_result_is_the_exact_fft_divided_by_two_to_the_stages():
    rng = np.random.default_rng(5)
    x = rng.integers(-8000, 8000, corefft.N_POINTS)
    re, im, n_scaled = corefft.transform(x)
    exact = np.fft.fft(x) / 2**n_scaled
    assert np.abs(re - exact.real).max() < 16 and np.abs(im - exact.imag).max() < 16


def test_twiddle_table_ends():
    assert (corefft._TWIDDLE_RE[0], corefft._TWIDDLE_IM[0]) == (32767, 0)
    assert (corefft._TWIDDLE_RE[64], corefft._TWIDDLE_IM[64]) == (0, -32767)


def test_rejects_wrong_shape_and_out_of_range_input():
    with pytest.raises(ValueError):
        corefft.transform(np.zeros(5, dtype=np.int16))
    with pytest.raises(ValueError):
        corefft.transform(np.full(corefft.N_POINTS, 40000))
    with pytest.raises(ValueError):
        corefft.transform(np.zeros(corefft.N_POINTS), np.zeros(7))


def test_reference_fft_rejects_wrong_length():
    with pytest.raises(ValueError):
        dsp.reference_fft(np.zeros(10, dtype=np.int16))

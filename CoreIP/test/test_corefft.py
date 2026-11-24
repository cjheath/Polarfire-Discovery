"""These tests check the CoreFFT model's scaling, accuracy and input handling.

AN5165.py/driver/tests/test_reference_model.py compares the model with vectors
captured from hardware, because the capture goes through the demo's UART.
"""

import numpy as np
import pytest


import corefft  # CoreIP/model, put on the import path by CoreIP/test/conftest.py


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



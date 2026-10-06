import numpy as np
import pytest

from an5165 import dsp
from an5165.protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES


def test_design_filter_shapes_and_kinds():
    for kind, kwargs in [
        ("lowpass", {}),
        ("highpass", {}),
        ("bandpass", {"high_hz": 30e6}),
        ("bandstop", {"high_hz": 30e6}),
    ]:
        taps = dsp.design_filter(kind, fs=200e6, low_hz=10e6, **kwargs)
        assert taps.shape == (N_COEFFS,)
        assert np.isfinite(taps).all()


def test_design_filter_unknown_kind_raises():
    with pytest.raises(ValueError):
        dsp.design_filter("notarealfilter", fs=200e6, low_hz=10e6)


def test_bandpass_without_high_hz_raises():
    with pytest.raises(ValueError):
        dsp.design_filter("bandpass", fs=200e6, low_hz=10e6)


def test_generate_signal_shape_and_range():
    sig = dsp.generate_signal(fs=200e6, n_samples=N_SAMPLES, f1_hz=5e6, f2_hz=50e6)
    assert sig.shape == (N_SAMPLES,)
    assert np.abs(sig).max() <= 2.0 + 1e-9  # sum of two unit-amplitude sines


def test_quantize_dequantize_round_trip():
    x = np.array([0.0, 0.5, -0.5, 1.0, -1.0])
    q = dsp.quantize(x, scale=1000)
    assert q.dtype == np.int16
    back = dsp.dequantize(q, scale=1000)
    assert np.allclose(back, x, atol=1e-3)


def test_quantize_raises_on_overflow():
    with pytest.raises(ValueError):
        dsp.quantize(np.array([10.0]), scale=dsp.SCALE)


def test_reference_fir_fft_shapes():
    coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
    samples = dsp.quantize(dsp.generate_signal(200e6, N_SAMPLES, 5e6, 50e6, amplitude=0.25))
    fir_out, fft_re, fft_im, scale_exp = dsp.reference_fir_fft(coeffs, samples)
    assert fir_out.shape == (N_FIR_OUT,)
    assert fft_re.shape == (N_FFT,)
    assert fft_im.shape == (N_FFT,)
    assert fir_out.dtype == np.int16
    assert fft_re.dtype == np.int16
    assert fft_im.dtype == np.int16
    assert scale_exp >= 0


def test_reference_fir_fft_is_deterministic():
    coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
    samples = dsp.quantize(dsp.generate_signal(200e6, N_SAMPLES, 5e6, 50e6, amplitude=0.25))
    result_a = dsp.reference_fir_fft(coeffs, samples)
    result_b = dsp.reference_fir_fft(coeffs, samples)
    for a, b in zip(result_a, result_b):
        assert np.array_equal(np.asarray(a), np.asarray(b))


def test_reference_fir_fft_zero_input_gives_zero_output():
    coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
    samples = np.zeros(N_SAMPLES, dtype=np.int16)
    fir_out, fft_re, fft_im, scale_exp = dsp.reference_fir_fft(coeffs, samples)
    assert np.all(fir_out == 0)
    assert np.all(fft_re == 0)
    assert np.all(fft_im == 0)


def test_reference_fir_fft_rejects_wrong_shapes():
    with pytest.raises(ValueError):
        dsp.reference_fir_fft(np.zeros(5, dtype=np.int16), np.zeros(N_SAMPLES, dtype=np.int16))
    with pytest.raises(ValueError):
        dsp.reference_fir_fft(np.zeros(N_COEFFS, dtype=np.int16), np.zeros(5, dtype=np.int16))


def test_reference_fir_output_wraps_like_the_hardware_bit_slice():
    # (center tap, impulse amplitude, fir_out[128] measured on the board)
    for gain, amplitude, measured in ((32767, 30000, -5538), (32767, -30000, 5537),
                                      (-32768, 32767, 2), (-32768, -32768, 0),
                                      (16384, 32767, 32767)):
        coeffs = np.zeros(N_COEFFS, dtype=np.int16)
        coeffs[N_COEFFS - 1] = gain
        samples = np.zeros(N_SAMPLES, dtype=np.int16)
        samples[18] = amplitude
        fir_out = dsp.reference_fir_fft(coeffs, samples)[0]
        assert fir_out[128] == measured


def _tone_window(bin_number):
    """A fir_out whose FFT input window is a tone in the given bin."""
    n = np.arange(N_FFT)
    window = np.round(8000 * np.cos(2 * np.pi * bin_number * n / N_FFT)).astype(np.int16)
    fir_out = np.zeros(N_FIR_OUT, dtype=np.int16)
    fir_out[dsp.FFT_INPUT_SLICE] = window
    return fir_out


def test_fft_spectrum_puts_a_tone_at_its_frequency_in_hz():
    fs = 200e6
    for bin_number in (1, 32, 100, 127):
        re, im, _ = dsp.reference_fft(_tone_window(bin_number))
        freqs, magnitude = dsp.fft_spectrum(re, im, fs)
        assert freqs[np.argmax(magnitude)] == pytest.approx(bin_number * fs / N_FFT)


def test_fft_spectrum_axis_follows_the_sampling_clock():
    re, im, _ = dsp.reference_fft(_tone_window(32))
    freqs_200, magnitude_200 = dsp.fft_spectrum(re, im, 200e6)
    freqs_250, magnitude_250 = dsp.fft_spectrum(re, im, 250e6)
    assert freqs_250 == pytest.approx(freqs_200 * 1.25)
    assert np.array_equal(magnitude_200, magnitude_250)


def test_fft_spectrum_runs_from_zero_to_half_the_clock():
    re, im, _ = dsp.reference_fft(_tone_window(5))
    freqs, magnitude = dsp.fft_spectrum(re, im, 200e6)
    assert len(freqs) == len(magnitude) == N_FFT // 2 + 1
    assert freqs[0] == 0.0
    assert freqs[-1] == pytest.approx(100e6)


def test_fft_spectrum_puts_dc_at_zero_hz_despite_the_readback_rotation():
    fir_out = np.zeros(N_FIR_OUT, dtype=np.int16)
    fir_out[dsp.FFT_INPUT_SLICE] = 1000
    re, im, _ = dsp.reference_fft(fir_out)
    assert re[-1] != 0                      # the board returns DC in the last word
    freqs, magnitude = dsp.fft_spectrum(re, im, 200e6)
    assert freqs[0] == 0.0
    assert magnitude[0] > 0 and not magnitude[1:].any()     # all of it at 0 Hz


def test_fft_spectrum_rejects_wrong_lengths():
    with pytest.raises(ValueError):
        dsp.fft_spectrum(np.zeros(10), np.zeros(10), 200e6)


def test_full_kernel_mirrors_the_unique_taps_about_the_center_tap():
    unique = np.arange(N_COEFFS)
    kernel = dsp.full_kernel(unique)
    assert len(kernel) == dsp.N_TAPS
    assert np.array_equal(kernel[:N_COEFFS], unique)
    assert np.array_equal(kernel, kernel[::-1])
    assert kernel[N_COEFFS - 1] == N_COEFFS - 1                # the center tap, once


def test_full_kernel_rejects_the_wrong_length():
    with pytest.raises(ValueError):
        dsp.full_kernel(np.zeros(dsp.N_TAPS))


def test_frequency_response_is_that_of_the_full_127_tap_filter():
    taps = dsp.design_filter("lowpass", 200e6, 10e6)
    freqs, db = dsp.frequency_response(taps, 200e6)
    assert db[0] == pytest.approx(0.0, abs=0.5)                 # passband gain 1
    assert db[np.argmin(abs(freqs - 20e6))] < -30               # well into the stop band
    assert db[np.argmin(abs(freqs - 50e6))] < -40
    assert freqs[-1] < 100e6


def test_frequency_response_scales_with_the_clock():
    taps = dsp.design_filter("lowpass", 200e6, 10e6)
    freqs_200, db_200 = dsp.frequency_response(taps, 200e6)
    freqs_250, db_250 = dsp.frequency_response(taps, 250e6)
    assert freqs_250 == pytest.approx(freqs_200 * 1.25)
    assert np.array_equal(db_200, db_250)

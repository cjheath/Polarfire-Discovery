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

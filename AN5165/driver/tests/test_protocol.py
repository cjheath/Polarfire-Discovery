import numpy as np
import pytest

from an5165 import dsp
from an5165.mock_fpga import MockLink
from an5165.protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES, ProtocolError


def _zeros_response(coeffs, samples):
    return (
        np.zeros(N_FIR_OUT, dtype=np.int16),
        np.zeros(N_FFT, dtype=np.int16),
        np.zeros(N_FFT, dtype=np.int16),
    )


def test_connect_and_run_round_trip():
    with MockLink(response_fn=_zeros_response) as link:
        link.connect()
        coeffs = np.zeros(N_COEFFS, dtype=np.int16)
        samples = np.arange(N_SAMPLES, dtype=np.int16)
        fir_out, fft_re, fft_im = link.run(coeffs, samples)

    assert fir_out.shape == (N_FIR_OUT,)
    assert fft_re.shape == (N_FFT,)
    assert fft_im.shape == (N_FFT,)
    assert np.all(fir_out == 0)


def test_run_can_be_called_multiple_times_without_reconnecting():
    """As in the real FSM, "h" repeats after one "9"/"F" handshake."""
    with MockLink(response_fn=_zeros_response) as link:
        link.connect()
        coeffs = np.zeros(N_COEFFS, dtype=np.int16)
        samples = np.zeros(N_SAMPLES, dtype=np.int16)
        for _ in range(3):
            link.run(coeffs, samples)  # should not raise


def test_run_reflects_reference_model_through_the_wire():
    with MockLink(response_fn=lambda c, s: dsp.reference_fir_fft(c, s)[:3]) as link:
        link.connect()
        coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
        samples = dsp.quantize(dsp.generate_signal(200e6, N_SAMPLES, 5e6, 50e6, amplitude=0.25))
        fir_out, fft_re, fft_im = link.run(coeffs, samples)

    exp_fir, exp_fft_re, exp_fft_im, _ = dsp.reference_fir_fft(coeffs, samples)
    assert np.array_equal(fir_out, exp_fir)
    assert np.array_equal(fft_re, exp_fft_re)
    assert np.array_equal(fft_im, exp_fft_im)


def test_wrong_length_coeffs_raises_value_error():
    with MockLink(response_fn=_zeros_response) as link:
        link.connect()
        with pytest.raises(ValueError):
            link.run(np.zeros(10, dtype=np.int16), np.zeros(N_SAMPLES, dtype=np.int16))


def test_missing_connect_ack_raises_protocol_error():
    """The link raises ProtocolError, and does not hang, when the device never answers the connect request."""
    import os

    import serial

    from an5165.protocol import AN5165Link

    master_fd, slave_fd = os.openpty()
    slave_name = os.ttyname(slave_fd)
    os.close(slave_fd)
    ser = serial.Serial(slave_name, baudrate=115200, timeout=0.2)
    try:
        link = AN5165Link(ser)
        with pytest.raises(ProtocolError):
            link.connect()  # nothing on the other end of the pty answers
    finally:
        ser.close()
        os.close(master_fd)

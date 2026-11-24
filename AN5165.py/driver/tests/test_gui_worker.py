import numpy as np

from an5165 import dsp
from an5165.gui.worker import MOCK_PORT, LinkWorker
from an5165.protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES


def test_do_connect_mock_emits_connected(qtbot):
    worker = LinkWorker()
    with qtbot.waitSignal(worker.connected, timeout=2000, raising=True):
        worker.do_connect(MOCK_PORT)
    worker.do_disconnect()


def test_do_connect_bad_port_emits_error_not_exception(qtbot):
    worker = LinkWorker()
    with qtbot.waitSignal(worker.error, timeout=2000, raising=True) as blocker:
        worker.do_connect("/dev/definitely_not_a_real_port_xyz")
    assert isinstance(blocker.args[0], str)
    assert blocker.args[0]  # non-empty message


def test_do_run_after_mock_connect_matches_reference_model(qtbot):
    worker = LinkWorker()
    with qtbot.waitSignal(worker.connected, timeout=2000, raising=True):
        worker.do_connect(MOCK_PORT)

    coeffs = dsp.quantize(dsp.design_filter("lowpass", 200e6, 10e6))
    samples = dsp.quantize(dsp.generate_signal(200e6, N_SAMPLES, 5e6, 50e6, amplitude=0.25))

    with qtbot.waitSignal(worker.run_finished, timeout=2000, raising=True) as blocker:
        worker.do_run(coeffs, samples)

    fir_out, fft_re, fft_im = blocker.args
    assert fir_out.shape == (N_FIR_OUT,)
    assert fft_re.shape == (N_FFT,)
    assert fft_im.shape == (N_FFT,)

    exp_fir, exp_fft_re, exp_fft_im, _ = dsp.reference_fir_fft(coeffs, samples)
    assert np.array_equal(fir_out, exp_fir)
    assert np.array_equal(fft_re, exp_fft_re)
    assert np.array_equal(fft_im, exp_fft_im)

    worker.do_disconnect()


def test_do_run_without_connecting_emits_error(qtbot):
    worker = LinkWorker()
    coeffs = np.zeros(N_COEFFS, dtype=np.int16)
    samples = np.zeros(N_SAMPLES, dtype=np.int16)
    with qtbot.waitSignal(worker.error, timeout=2000, raising=True) as blocker:
        worker.do_run(coeffs, samples)
    assert "not connected" in blocker.args[0]


def test_do_disconnect_emits_disconnected(qtbot):
    worker = LinkWorker()
    with qtbot.waitSignal(worker.connected, timeout=2000, raising=True):
        worker.do_connect(MOCK_PORT)
    with qtbot.waitSignal(worker.disconnected, timeout=2000, raising=True):
        worker.do_disconnect()

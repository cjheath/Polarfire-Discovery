"""The GUI has one sampling-clock setting, which its frequency plots follow."""

import numpy as np
import pytest

from an5165 import dsp
from an5165.gui.clock import SamplingClock
from an5165.gui.filter_tab import FilterSettingTab
from an5165.gui.input_tab import FilterInputTab
from an5165.gui.main_window import MainWindow
from an5165.gui.worker import MOCK_PORT
from an5165.gui.output_tab import FilterOutputTab
from an5165.protocol import N_FFT, N_FIR_OUT


def plotted_x(plot):
    """Return the x values of the first curve drawn on a pyqtgraph PlotWidget."""
    x, _ = plot.listDataItems()[0].getData()
    return np.asarray(x)


def test_clock_announces_only_real_changes(qtbot):
    clock = SamplingClock(200e6)
    with qtbot.waitSignal(clock.changed, timeout=1000) as blocker:
        clock.set_hz(250e6)
    assert blocker.args == [250e6]
    with qtbot.assertNotEmitted(clock.changed):
        clock.set_hz(250e6)


def test_clock_must_be_positive():
    with pytest.raises(ValueError):
        SamplingClock(0)
    with pytest.raises(ValueError):
        SamplingClock(200e6).set_hz(-1.0)


def test_output_spectrum_is_in_hz_and_follows_the_clock(qtbot):
    clock = SamplingClock(200e6)
    tab = FilterOutputTab(clock)
    qtbot.addWidget(tab)
    fir_out = np.zeros(N_FIR_OUT, dtype=np.int16)
    fir_out[dsp.FFT_INPUT_SLICE] = np.round(
        8000 * np.cos(2 * np.pi * 32 * np.arange(N_FFT) / N_FFT)).astype(np.int16)
    re, im, _ = dsp.reference_fft(fir_out)

    assert tab.fft_plot.getAxis("bottom").labelUnits == "Hz"
    tab.update_result(fir_out, re, im)
    x = plotted_x(tab.fft_plot)
    assert x[0] == 0.0 and x[-1] == pytest.approx(100e6)

    clock.set_hz(250e6)                       # redraws without a new run
    x = plotted_x(tab.fft_plot)
    assert x[-1] == pytest.approx(125e6)


def test_output_tab_waits_for_a_result_before_drawing(qtbot):
    clock = SamplingClock(200e6)
    tab = FilterOutputTab(clock)
    qtbot.addWidget(tab)
    clock.set_hz(250e6)
    assert tab.fft_plot.listDataItems() == []


def test_filter_response_follows_the_clock(qtbot):
    clock = SamplingClock(200e6)
    tab = FilterSettingTab(clock)
    qtbot.addWidget(tab)
    assert not hasattr(tab, "fs_mhz")
    tab._on_generate()
    before = plotted_x(tab.response_plot)[-1]
    coefficients = tab.get_quantized().copy()

    clock.set_hz(250e6)
    after = plotted_x(tab.response_plot)[-1]
    assert after / before == pytest.approx(1.25)
    assert np.array_equal(tab.get_quantized(), coefficients)   # the filter itself is unchanged


def test_input_spectrum_follows_the_clock(qtbot):
    clock = SamplingClock(200e6)
    tab = FilterInputTab(clock)
    qtbot.addWidget(tab)
    assert not hasattr(tab, "fs_mhz")
    tab._on_generate()
    assert plotted_x(tab.fft_plot)[-1] == pytest.approx(100e6)

    clock.set_hz(250e6)
    assert plotted_x(tab.fft_plot)[-1] == pytest.approx(125e6)


def test_main_window_has_the_single_clock_control(qtbot):
    window = MainWindow()
    qtbot.addWidget(window)
    assert window.clock.hz == dsp.DEFAULT_SAMPLING_HZ
    assert window.clock_mhz.value() == pytest.approx(dsp.DEFAULT_SAMPLING_HZ / 1e6)

    window.clock_mhz.setValue(250.0)
    assert window.clock.hz == pytest.approx(250e6)
    for tab in (window.filter_tab, window.input_tab, window.output_tab):
        assert tab._clock is window.clock
    window.close()


def test_typed_port_is_used_instead_of_the_selected_mock(qtbot):
    window = MainWindow()
    qtbot.addWidget(window)
    assert window._selected_port() == MOCK_PORT

    window.port_combo.lineEdit().setText("ftdi://0x1514:0x2008/4")
    assert window._selected_port() == "ftdi://0x1514:0x2008/4"
    assert window._current_port_label() == "ftdi://0x1514:0x2008/4"

    window.port_combo.setCurrentIndex(0)
    assert window._selected_port() == MOCK_PORT
    window.close()

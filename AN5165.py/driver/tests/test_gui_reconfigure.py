"""A run after you change the settings equals a run of a freshly started window with the same settings."""

import numpy as np
import pytest

from an5165 import dsp
from an5165.gui.main_window import MainWindow

SETTINGS = [
    ("lowpass", 10.0, 20.0, 200.0),
    ("highpass", 15.0, 20.0, 200.0),
    ("bandpass", 5.0, 30.0, 200.0),
    ("bandstop", 5.0, 30.0, 200.0),
    ("lowpass", 10.0, 20.0, 100.0),
    ("lowpass", 10.0, 20.0, 200.0),
    ("bandpass", 10.0, 20.0, 200.0, "Hamming"),
    ("bandpass", 10.0, 20.0, 200.0, "Blackman"),
    ("bandpass", 10.0, 20.0, 200.0, "Rectangle"),
]


def configure(window, kind, low, high, clock_mhz, filter_window="Rectangle"):
    window.filter_tab.filter_window.setCurrentText(filter_window)
    window.clock_mhz.setValue(clock_mhz)
    window.filter_tab.filter_type.setCurrentText(kind)
    window.filter_tab.low_mhz.setValue(low)
    window.filter_tab.high_mhz.setValue(high)


def start(qtbot, window):
    """Press Connect if needed, press Start, and return the (fir, re, im) of the run."""
    if not window._connected:
        with qtbot.waitSignal(window._worker.connected, timeout=3000):
            window.connect_btn.click()
    qtbot.waitUntil(window.start_btn.isEnabled, timeout=3000)
    with qtbot.waitSignal(window._worker.run_finished, timeout=3000) as blocker:
        window.start_btn.click()
    return blocker.args


def test_run_after_reconfiguring_equals_run_after_restart(qtbot):
    window = MainWindow()
    qtbot.addWidget(window)
    for kind, low, high, clock_mhz, *win in SETTINGS:
        filter_window = win[0] if win else "Rectangle"
        configure(window, kind, low, high, clock_mhz, filter_window)       # no Generate: Start must use these settings
        fir, re, im = start(qtbot, window)

        fresh = MainWindow()
        qtbot.addWidget(fresh)
        configure(fresh, kind, low, high, clock_mhz, filter_window)
        exp = start(qtbot, fresh)
        fresh.close()

        assert np.array_equal(fir, exp[0]), (kind, low, high, clock_mhz)
        assert np.array_equal(re, exp[1]) and np.array_equal(im, exp[2])

        fs = clock_mhz * 1e6
        coeffs = dsp.quantize(dsp.design_filter(kind, fs, low * 1e6, high * 1e6 if kind.startswith("band") else None,
                                              window=filter_window.lower()))
        assert np.array_equal(window._last_coeffs, coeffs)
    window.close()


def test_a_zoomed_plot_refits_to_the_next_result(qtbot):
    from an5165.gui.clock import SamplingClock
    from an5165.gui.output_tab import FilterOutputTab

    tab = FilterOutputTab(SamplingClock(200e6))
    qtbot.addWidget(tab)
    tab.resize(800, 600)
    tab.show()                                                      # pyqtgraph refits only a shown plot

    def result(kind, low, high):
        c = dsp.quantize(dsp.design_filter(kind, 200e6, low, high))
        s = dsp.quantize(dsp.generate_signal(200e6, 1024, 5e6, 50e6, 0.25))
        return dsp.reference_fir_fft(c, s)[:3]

    tab.update_result(*result("lowpass", 10e6, 20e6))
    tab.time_plot.getViewBox().setYRange(-5000, 5000, padding=0)   # what a mouse zoom does
    tab.fft_plot.getViewBox().setXRange(0, 1e6, padding=0)

    fir, re, im = result("bandpass", 15e6, 30e6)
    tab.update_result(fir, re, im)
    qtbot.wait(50)                                                  # pyqtgraph refits on the next event-loop pass
    low, high = tab.time_plot.getViewBox().viewRange()[1]
    assert low <= fir.min() and fir.max() <= high and high - low < 1000
    assert tab.fft_plot.getViewBox().viewRange()[0][1] > 50e6


def test_output_plot_shows_the_attenuation_on_the_input_scale(qtbot):
    from an5165.gui.clock import SamplingClock
    from an5165.gui.output_tab import FilterOutputTab

    tab = FilterOutputTab(SamplingClock(200e6))
    qtbot.addWidget(tab)
    tab.resize(800, 600)
    tab.show()
    c = dsp.quantize(dsp.design_filter("bandpass", 200e6, 10e6, 20e6))
    s = dsp.quantize(dsp.generate_signal(200e6, 1024, 5e6, 50e6, 0.25))
    fir, re, im, _ = dsp.reference_fir_fft(c, s)
    tab.update_result(fir, re, im, s)

    low, high = tab.time_plot.getViewBox().viewRange()[1]
    assert high >= np.abs(s).max() and high > 20 * np.abs(fir).max()      # the output is a thin line on the input's scale
    assert len(tab.time_plot.listDataItems()) == 2 and len(tab.fft_plot.listDataItems()) == 2
    assert tab.fft_plot.getViewBox().viewRange()[1] == pytest.approx([-120.0, 0.0])
    assert "-3" in tab.summary.text() and "dB" in tab.summary.text()

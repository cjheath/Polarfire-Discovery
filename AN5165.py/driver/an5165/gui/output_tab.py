"""Filter Output tab: shows the hardware or mock FIR result and its FFT spectrum, against the input."""

from __future__ import annotations

import numpy as np
import pyqtgraph as pg
from PySide6.QtWidgets import QLabel, QVBoxLayout, QWidget

from .. import dsp
from .clock import SamplingClock
from .plotting import show_curves

_INPUT_PEN = pg.mkPen(color=(150, 150, 150), width=1)


class FilterOutputTab(QWidget):
    """Shows empty plots until a run() succeeds.

    When you pass the run's input samples, both plots draw the input in grey behind the output, on the
    same scale: the time plot shares one amplitude axis, and the spectrum is in dB below full scale for
    both, so the attenuation that the filter applies shows as the gap between the two curves. The
    spectrum runs from 0 to half the sampling clock, and redraws when the clock changes.
    """

    def __init__(self, clock: SamplingClock, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self._clock = clock
        self._fir_out: np.ndarray | None = None
        self._fft_re: np.ndarray | None = None
        self._fft_im: np.ndarray | None = None
        self._samples: np.ndarray | None = None

        self.summary = QLabel("")

        self.time_plot = pg.PlotWidget(title="Filtered Output Signal")
        self.time_plot.setLabel("bottom", "Sample")
        self.time_plot.setLabel("left", "Value (int16)")
        self.time_plot.addLegend()

        self.fft_plot = pg.PlotWidget(title="Filtered Output Signal FFT")
        self.fft_plot.setLabel("bottom", "Frequency", units="Hz")
        self.fft_plot.setLabel("left", "Level (dB below full scale)")
        self.fft_plot.addLegend()

        layout = QVBoxLayout(self)
        layout.addWidget(self.summary)
        layout.addWidget(self.time_plot)
        layout.addWidget(self.fft_plot)

        clock.changed.connect(self._redraw_spectrum)

    def update_result(self, fir_out: np.ndarray, fft_re: np.ndarray, fft_im: np.ndarray,
                      samples: np.ndarray | None = None) -> None:
        self._fir_out = fir_out
        self._fft_re = fft_re
        self._fft_im = fft_im
        self._samples = samples

        curves = []
        peak = float(np.abs(fir_out.astype(np.float64)).max())
        if samples is not None:
            in_peak = float(np.abs(samples.astype(np.float64)).max())
            curves.append((np.arange(len(samples)), samples.astype(np.float64), dict(pen=_INPUT_PEN, name="input")))
            peak = max(peak, in_peak)
            settled = float(np.abs(fir_out[dsp.FIR_HISTORY_SPAN:].astype(np.float64)).max())
            self.summary.setText(self._summary(in_peak, settled))
        else:
            self.summary.setText("")
        curves.append((np.arange(len(fir_out)), fir_out.astype(np.float64), dict(pen="c", name="output")))
        limit = max(peak, 1.0) * 1.1
        show_curves(self.time_plot, curves, y_range=(-limit, limit))
        self._redraw_spectrum()

    @staticmethod
    def _summary(in_peak: float, out_peak: float) -> str:
        if in_peak <= 0 or out_peak <= 0:
            return f"Peak of the input {in_peak:.0f}, of the output after sample {dsp.FIR_HISTORY_SPAN} {out_peak:.0f}"
        return (f"Peak of the input {in_peak:.0f}, of the output after sample {dsp.FIR_HISTORY_SPAN} {out_peak:.0f}: "
                f"the settled output is {20 * np.log10(out_peak / in_peak):+.1f} dB relative to the input")

    def _redraw_spectrum(self) -> None:
        if self._fft_re is None or self._fft_im is None or self._fir_out is None:
            return
        curves = []
        if self._samples is not None:
            freqs, level = dsp.spectrum_dbfs(self._samples[dsp.FFT_INPUT_SLICE], self._clock.hz)
            curves.append((freqs, level, dict(pen=_INPUT_PEN, name="input")))
        freqs, level = dsp.fft_spectrum_dbfs(self._fir_out, self._fft_re, self._fft_im, self._clock.hz)
        curves.append((freqs, level, dict(pen="y", name="output")))
        show_curves(self.fft_plot, curves, y_range=(-120.0, 0.0))

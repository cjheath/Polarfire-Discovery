"""Filter Output tab: shows the hardware/mock FIR result and its FFT spectrum."""

from __future__ import annotations

import numpy as np
import pyqtgraph as pg
from PySide6.QtWidgets import QVBoxLayout, QWidget

from .. import dsp
from .clock import SamplingClock


class FilterOutputTab(QWidget):
    """Populated only after a successful run() -- otherwise shows empty plots.

    The spectrum is drawn against frequency in Hz, from 0 to half the sampling
    clock, and is redrawn when the clock changes.
    """

    def __init__(self, clock: SamplingClock, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self._clock = clock
        self._fft_re: np.ndarray | None = None
        self._fft_im: np.ndarray | None = None

        self.time_plot = pg.PlotWidget(title="Filtered Output Signal")
        self.time_plot.setLabel("bottom", "Sample")
        self.time_plot.setLabel("left", "Value (int16)")

        self.fft_plot = pg.PlotWidget(title="Filtered Output Signal FFT")
        self.fft_plot.setLabel("bottom", "Frequency", units="Hz")
        self.fft_plot.setLabel("left", "Magnitude")

        layout = QVBoxLayout(self)
        layout.addWidget(self.time_plot)
        layout.addWidget(self.fft_plot)

        clock.changed.connect(self._redraw_spectrum)

    def update_result(self, fir_out: np.ndarray, fft_re: np.ndarray, fft_im: np.ndarray) -> None:
        self.time_plot.clear()
        self.time_plot.plot(np.arange(len(fir_out)), fir_out.astype(np.float64), pen="c")

        self._fft_re = fft_re
        self._fft_im = fft_im
        self._redraw_spectrum()

    def _redraw_spectrum(self) -> None:
        if self._fft_re is None or self._fft_im is None:
            return
        freqs, magnitude = dsp.fft_spectrum(self._fft_re, self._fft_im, self._clock.hz)
        self.fft_plot.clear()
        self.fft_plot.plot(freqs, magnitude, pen="y")

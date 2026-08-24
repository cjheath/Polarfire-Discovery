"""Filter Output tab: shows the hardware/mock FIR result and its FFT magnitude."""

from __future__ import annotations

import numpy as np
import pyqtgraph as pg
from PySide6.QtWidgets import QVBoxLayout, QWidget


class FilterOutputTab(QWidget):
    """Populated only after a successful run() -- otherwise shows empty plots."""

    def __init__(self, parent: QWidget | None = None) -> None:
        super().__init__(parent)

        self.time_plot = pg.PlotWidget(title="Filtered Output Signal")
        self.time_plot.setLabel("bottom", "Sample")
        self.time_plot.setLabel("left", "Value (int16)")

        self.fft_plot = pg.PlotWidget(title="Filtered Output Signal FFT")
        self.fft_plot.setLabel("bottom", "FFT bin")
        self.fft_plot.setLabel("left", "Magnitude")

        layout = QVBoxLayout(self)
        layout.addWidget(self.time_plot)
        layout.addWidget(self.fft_plot)

    def update_result(self, fir_out: np.ndarray, fft_re: np.ndarray, fft_im: np.ndarray) -> None:
        self.time_plot.clear()
        self.time_plot.plot(np.arange(len(fir_out)), fir_out.astype(np.float64), pen="c")

        magnitude = np.sqrt(fft_re.astype(np.float64) ** 2 + fft_im.astype(np.float64) ** 2)
        self.fft_plot.clear()
        self.fft_plot.plot(np.arange(len(magnitude)), magnitude, pen="y")

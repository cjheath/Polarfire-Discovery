"""Filter Input tab: generate a two-tone test signal and preview its spectrum."""

from __future__ import annotations

import numpy as np
import pyqtgraph as pg
from PySide6.QtCore import Signal
from PySide6.QtWidgets import (
    QDoubleSpinBox,
    QFormLayout,
    QHBoxLayout,
    QLabel,
    QPushButton,
    QVBoxLayout,
    QWidget,
)

from .. import dsp
from ..protocol import N_SAMPLES


class FilterInputTab(QWidget):
    """Mirrors the original GUI's "Filter Input Signal Generation" panel + plots."""

    error = Signal(str)
    generated = Signal()

    def __init__(self, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self._samples_f: np.ndarray | None = None
        self._samples_i16: np.ndarray | None = None
        self._fs_hz: float = 200e6

        self.fs_mhz = _mhz_spinbox(200.0)
        self.f1_mhz = _mhz_spinbox(5.0)
        self.f2_mhz = _mhz_spinbox(50.0)
        self.amplitude = QDoubleSpinBox()
        self.amplitude.setRange(0.0, 1.0)
        self.amplitude.setSingleStep(0.05)
        self.amplitude.setDecimals(2)
        self.amplitude.setValue(0.25)

        self.generate_btn = QPushButton("Generate Signal")
        self.generate_btn.clicked.connect(self._on_generate)

        form = QFormLayout()
        form.addRow("Sampling Frequency (MHz):", self.fs_mhz)
        form.addRow(f"Number of Samples: {N_SAMPLES}", QLabel())  # fixed by the wire protocol
        form.addRow("Input Frequency 1 (MHz):", self.f1_mhz)
        form.addRow("Input Frequency 2 (MHz):", self.f2_mhz)
        form.addRow("Amplitude (fraction of full scale):", self.amplitude)
        form.addRow("", self.generate_btn)

        self.time_plot = pg.PlotWidget(title="Filter Input Signal")
        self.time_plot.setLabel("bottom", "Sample")
        self.time_plot.setLabel("left", "Value (int16)")

        self.fft_plot = pg.PlotWidget(title="Filter Input Signal FFT")
        self.fft_plot.setLabel("bottom", "Frequency", units="Hz")
        self.fft_plot.setLabel("left", "Magnitude")

        plots = QVBoxLayout()
        plots.addWidget(self.time_plot)
        plots.addWidget(self.fft_plot)

        layout = QHBoxLayout(self)
        layout.addLayout(form, stretch=0)
        layout.addLayout(plots, stretch=1)

    def _on_generate(self) -> None:
        fs = self.fs_mhz.value() * 1e6
        f1 = self.f1_mhz.value() * 1e6
        f2 = self.f2_mhz.value() * 1e6
        amplitude = self.amplitude.value()

        samples_f = dsp.generate_signal(fs, N_SAMPLES, f1, f2, amplitude)
        try:
            samples_i16 = dsp.quantize(samples_f)
        except ValueError as exc:
            self.error.emit(str(exc))
            return

        self._fs_hz = fs
        self._samples_f = samples_f
        self._samples_i16 = samples_i16

        self.time_plot.clear()
        self.time_plot.plot(np.arange(N_SAMPLES), samples_i16.astype(np.float64), pen="c")

        freqs, mag = dsp.fft_magnitude(samples_f, fs)
        self.fft_plot.clear()
        self.fft_plot.plot(freqs, mag, pen="y")

        self.generated.emit()

    def get_quantized(self) -> np.ndarray | None:
        """Returns the 1024 quantized int16 samples, or None if not yet generated."""
        return self._samples_i16


def _mhz_spinbox(default: float) -> QDoubleSpinBox:
    box = QDoubleSpinBox()
    box.setRange(0.0, 1_000_000.0)
    box.setDecimals(3)
    box.setSuffix(" MHz")
    box.setValue(default)
    return box

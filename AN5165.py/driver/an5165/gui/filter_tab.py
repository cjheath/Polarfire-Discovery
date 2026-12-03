"""Filter Setting tab: design a filter and preview its response/coefficients."""

from __future__ import annotations

import numpy as np
import pyqtgraph as pg
from PySide6.QtCore import Signal
from PySide6.QtWidgets import (
    QComboBox,
    QDoubleSpinBox,
    QFormLayout,
    QHBoxLayout,
    QPushButton,
    QVBoxLayout,
    QWidget,
)

from .. import dsp
from ..protocol import N_COEFFS
from .clock import SamplingClock
from .plotting import show_curve

_BANDED_KINDS = ("bandpass", "bandstop")


class FilterSettingTab(QWidget):
    """Mirrors the original GUI's "Filter Generation" panel and Filter Graphs."""

    error = Signal(str)
    generated = Signal()

    def __init__(self, clock: SamplingClock, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self._clock = clock
        self._coeffs_f: np.ndarray | None = None
        self._coeffs_i16: np.ndarray | None = None

        self.filter_type = QComboBox()
        self.filter_type.addItems(["lowpass", "highpass", "bandpass", "bandstop"])
        self.filter_type.currentTextChanged.connect(self._update_high_enabled)

        self.filter_window = QComboBox()
        self.filter_window.addItems([name.capitalize() for name in dsp.WINDOWS])

        self.low_mhz = _mhz_spinbox(10.0)
        self.high_mhz = _mhz_spinbox(20.0)

        self.generate_btn = QPushButton("Generate Filter")
        self.generate_btn.clicked.connect(lambda: self.generate())

        form = QFormLayout()
        form.addRow("Filter Type:", self.filter_type)
        form.addRow("Filter Window:", self.filter_window)
        form.addRow("Low Cut-off Frequency (MHz):", self.low_mhz)
        form.addRow("High Cut-off Frequency (MHz):", self.high_mhz)
        form.addRow(f"Filter Taps: {N_COEFFS}", self.generate_btn)

        self.response_plot = pg.PlotWidget(title="Filter Response")
        self.response_plot.setLabel("bottom", "Frequency", units="Hz")
        self.response_plot.setLabel("left", "Magnitude", units="dB")

        self.coeff_plot = pg.PlotWidget(title="Filter Coefficients")
        self.coeff_plot.setLabel("bottom", "Tap index")
        self.coeff_plot.setLabel("left", "Value (int16)")

        plots = QVBoxLayout()
        plots.addWidget(self.response_plot)
        plots.addWidget(self.coeff_plot)

        layout = QHBoxLayout(self)
        layout.addLayout(form, stretch=0)
        layout.addLayout(plots, stretch=1)

        self._update_high_enabled(self.filter_type.currentText())
        clock.changed.connect(self._redraw_response)

    def _update_high_enabled(self, kind: str) -> None:
        self.high_mhz.setEnabled(kind in _BANDED_KINDS)

    def generate(self) -> np.ndarray | None:
        """Design the filter from the current settings, draw it, and return its quantized coefficients (None after an error)."""
        kind = self.filter_type.currentText()
        fs = self._clock.hz
        low = self.low_mhz.value() * 1e6
        high = self.high_mhz.value() * 1e6 if kind in _BANDED_KINDS else None
        try:
            coeffs_f = dsp.design_filter(kind, fs, low, high, window=self.filter_window.currentText().lower())
            coeffs_i16 = dsp.quantize(coeffs_f)
        except ValueError as exc:
            self.error.emit(str(exc))
            return None

        self._coeffs_f = coeffs_f
        self._coeffs_i16 = coeffs_i16

        self._redraw_response()

        show_curve(self.coeff_plot, np.arange(N_COEFFS), coeffs_i16.astype(np.float64),
                   pen="y", symbol="o", symbolSize=4)

        self.generated.emit()
        return coeffs_i16

    def _redraw_response(self) -> None:
        """Draw the generated filter's response against Hz at the current clock."""
        if self._coeffs_f is None:
            return
        freqs, mag_db = dsp.frequency_response(self._coeffs_f, self._clock.hz)
        show_curve(self.response_plot, freqs, mag_db, pen="c")

    def get_quantized(self) -> np.ndarray | None:
        """Return the N_COEFFS quantized int16 coefficients, or None before you generate a filter."""
        return self._coeffs_i16


def _mhz_spinbox(default: float) -> QDoubleSpinBox:
    box = QDoubleSpinBox()
    box.setRange(0.0, 1_000_000.0)
    box.setDecimals(3)
    box.setSuffix(" MHz")
    box.setValue(default)
    return box

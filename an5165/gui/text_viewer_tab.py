"""Text Viewer tab: raw numeric values in a 4-column table, mirroring the original."""

from __future__ import annotations

import numpy as np
from PySide6.QtWidgets import QTableWidget, QTableWidgetItem, QVBoxLayout, QWidget

_COLUMNS = (
    "Filter Coefficients",
    "Filter Input Signal",
    "Filtered Output Signal",
    "Filtered Output Signal FFT (mag)",
)


class TextViewerTab(QWidget):
    def __init__(self, parent: QWidget | None = None) -> None:
        super().__init__(parent)

        self.table = QTableWidget(0, len(_COLUMNS))
        self.table.setHorizontalHeaderLabels(_COLUMNS)

        layout = QVBoxLayout(self)
        layout.addWidget(self.table)

    def update_values(
        self,
        coeffs_i16: np.ndarray,
        samples_i16: np.ndarray,
        fir_i16: np.ndarray,
        fft_re_i16: np.ndarray,
        fft_im_i16: np.ndarray,
    ) -> None:
        fft_mag = np.sqrt(fft_re_i16.astype(np.float64) ** 2 + fft_im_i16.astype(np.float64) ** 2)
        columns = [coeffs_i16, samples_i16, fir_i16, fft_mag]
        n_rows = max(len(col) for col in columns)

        self.table.setRowCount(n_rows)
        for col_idx, values in enumerate(columns):
            for row_idx in range(n_rows):
                if row_idx < len(values):
                    text = f"{values[row_idx]:.0f}" if isinstance(values[row_idx], (np.floating, float)) else str(values[row_idx])
                    self.table.setItem(row_idx, col_idx, QTableWidgetItem(text))
                else:
                    self.table.setItem(row_idx, col_idx, None)

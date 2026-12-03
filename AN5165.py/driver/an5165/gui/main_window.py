"""Top-level window: Connect/Start bar, the four tabs, and a status bar."""

from __future__ import annotations

import numpy as np
from PySide6.QtCore import QThread, Signal
from PySide6.QtGui import QCloseEvent
from PySide6.QtWidgets import (
    QComboBox,
    QDoubleSpinBox,
    QHBoxLayout,
    QLabel,
    QMainWindow,
    QMessageBox,
    QPushButton,
    QTabWidget,
    QVBoxLayout,
    QWidget,
)

from ..protocol import BAUD
from .clock import SamplingClock
from .filter_tab import FilterSettingTab
from .input_tab import FilterInputTab
from .output_tab import FilterOutputTab
from .text_viewer_tab import TextViewerTab
from .worker import MOCK_PORT, LinkWorker

try:
    from serial.tools import list_ports
except ImportError:  # pragma: no cover - pyserial is required, so this is a fallback
    list_ports = None


class MainWindow(QMainWindow):
    #: Requests to the worker thread. Qt queues them across the thread
    #: boundary because LinkWorker lives on that thread.
    connect_requested = Signal(str)
    run_requested = Signal(object, object)
    disconnect_requested = Signal()

    def __init__(self) -> None:
        super().__init__()
        self.setWindowTitle("AN5165 DSP FIR Filter Demo (unofficial Linux driver)")
        self._connected = False
        self._last_coeffs: np.ndarray | None = None
        self._last_samples: np.ndarray | None = None

        self._build_ui()
        self._start_worker_thread()

    # -- UI construction -----------------------------------------------

    def _build_ui(self) -> None:
        self.port_combo = QComboBox()
        self.port_combo.setEditable(True)
        self._populate_ports()

        self.connect_btn = QPushButton("Connect")
        self.connect_btn.clicked.connect(self._on_connect_clicked)

        self.start_btn = QPushButton("Start")
        self.start_btn.setEnabled(False)
        self.start_btn.clicked.connect(self._on_start_clicked)

        # The tabs read the one sampling-clock setting from self.clock and
        # redraw their frequency axes when it changes.
        self.clock = SamplingClock()
        self.clock_mhz = QDoubleSpinBox()
        self.clock_mhz.setRange(0.001, 1_000_000.0)
        self.clock_mhz.setDecimals(3)
        self.clock_mhz.setSuffix(" MHz")
        self.clock_mhz.setValue(self.clock.hz / 1e6)
        self.clock_mhz.setToolTip("Sampling clock: sets the frequency axes and the filter and signal design")
        self.clock_mhz.valueChanged.connect(lambda mhz: self.clock.set_hz(mhz * 1e6))

        top_bar = QWidget()
        top_layout = QHBoxLayout(top_bar)
        top_layout.addWidget(self.port_combo, stretch=1)
        top_layout.addWidget(QLabel("Sampling clock:"))
        top_layout.addWidget(self.clock_mhz)
        top_layout.addWidget(self.connect_btn)
        top_layout.addWidget(self.start_btn)

        self.filter_tab = FilterSettingTab(self.clock)
        self.input_tab = FilterInputTab(self.clock)
        self.output_tab = FilterOutputTab(self.clock)
        self.text_viewer_tab = TextViewerTab()
        self.filter_tab.error.connect(self._show_error)
        self.input_tab.error.connect(self._show_error)

        tabs = QTabWidget()
        tabs.setTabPosition(QTabWidget.TabPosition.West)
        tabs.addTab(self.filter_tab, "Filter Setting")
        tabs.addTab(self.input_tab, "Filter Input")
        tabs.addTab(self.output_tab, "Filter Output")
        tabs.addTab(self.text_viewer_tab, "Text Viewer")

        central = QWidget()
        layout = QHBoxLayout(central)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.addWidget(tabs)

        outer = QWidget()
        outer_layout = QVBoxLayout(outer)
        outer_layout.addWidget(top_bar)
        outer_layout.addWidget(central)
        self.setCentralWidget(outer)

        self._set_status("None", "None", "Disconnected")

    def _populate_ports(self) -> None:
        self.port_combo.addItem("Mock (no hardware)", MOCK_PORT)
        if list_ports is not None:
            for info in list_ports.comports():
                self.port_combo.addItem(info.device, info.device)

    # -- Worker thread ----------------------------------------------------

    def _start_worker_thread(self) -> None:
        self._thread = QThread(self)
        self._worker = LinkWorker()
        self._worker.moveToThread(self._thread)

        self.connect_requested.connect(self._worker.do_connect)
        self.run_requested.connect(self._worker.do_run)
        self.disconnect_requested.connect(self._worker.do_disconnect)

        self._worker.connected.connect(self._on_connected)
        self._worker.disconnected.connect(self._on_disconnected)
        self._worker.run_finished.connect(self._on_run_finished)
        self._worker.error.connect(self._on_error)

        self._thread.start()

    # -- Connect / Start button handlers -----------------------------------

    def _on_connect_clicked(self) -> None:
        if self._connected:
            self.connect_btn.setEnabled(False)
            self.disconnect_requested.emit()
            return

        port = self._selected_port()
        self.connect_btn.setEnabled(False)
        self._set_status(self._display_port(port), str(BAUD), "Connecting...")
        self.connect_requested.emit(port)

    def _on_start_clicked(self) -> None:
        # Start designs the filter and the signal from the settings on screen, so a run never uses an earlier design.
        coeffs = self.filter_tab.generate()
        samples = self.input_tab.generate()
        if coeffs is None or samples is None:
            return  # the tab that failed has shown its error
        self._last_coeffs = coeffs
        self._last_samples = samples
        self.start_btn.setEnabled(False)
        self._set_status(self._current_port_label(), str(BAUD), "Running...")
        self.run_requested.emit(coeffs, samples)

    # -- Worker signal handlers --------------------------------------------

    def _on_connected(self) -> None:
        self._connected = True
        self.connect_btn.setText("Disconnect")
        self.connect_btn.setEnabled(True)
        self.start_btn.setEnabled(True)
        self._set_status(self._current_port_label(), str(BAUD), "Connected")

    def _on_disconnected(self) -> None:
        self._connected = False
        self.connect_btn.setText("Connect")
        self.connect_btn.setEnabled(True)
        self.start_btn.setEnabled(False)
        self._set_status("None", "None", "Disconnected")

    def _on_run_finished(self, fir_out, fft_re, fft_im) -> None:
        self.start_btn.setEnabled(True)
        self._set_status(self._current_port_label(), str(BAUD), "Connected")
        self.output_tab.update_result(fir_out, fft_re, fft_im, self._last_samples)
        if self._last_coeffs is not None and self._last_samples is not None:
            self.text_viewer_tab.update_values(
                self._last_coeffs, self._last_samples, fir_out, fft_re, fft_im
            )

    def _on_error(self, message: str) -> None:
        self.connect_btn.setEnabled(True)
        self.start_btn.setEnabled(self._connected)
        self._set_status(
            self._current_port_label() if self._connected else "None",
            str(BAUD) if self._connected else "None",
            "Connected" if self._connected else "Disconnected",
        )
        self._show_error(message)

    # -- helpers -----------------------------------------------------------

    def _selected_port(self) -> str:
        """Returns the port to connect to: the listed item you picked, or else the text you typed."""
        index = self.port_combo.currentIndex()
        text = self.port_combo.currentText().strip()
        if index >= 0 and text == self.port_combo.itemText(index):
            return self.port_combo.itemData(index)
        return text

    def _current_port_label(self) -> str:
        return self._display_port(self._selected_port())

    @staticmethod
    def _display_port(port: str) -> str:
        return "Mock" if port == MOCK_PORT else port

    def _set_status(self, port: str, baud: str, state: str) -> None:
        self.statusBar().showMessage(f"{port}  |  {baud}  |  {state}")

    def _show_error(self, message: str) -> None:
        QMessageBox.warning(self, "AN5165", message)

    # -- lifecycle -----------------------------------------------------------

    def closeEvent(self, event: QCloseEvent) -> None:
        # A direct call (not a queued signal) tears the serial port or mock
        # FPGA down promptly, so no queued event races the thread quit.
        self._worker.do_disconnect()
        self._thread.quit()
        self._thread.wait(2000)
        event.accept()

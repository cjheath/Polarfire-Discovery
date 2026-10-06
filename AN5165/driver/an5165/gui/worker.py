"""Background-thread owner of the AN5165 link.

Serial I/O must never run on the Qt GUI thread. LinkWorker is a QObject
meant to be moved to its own QThread (see main_window.py); the GUI talks to
it only via signals (queued automatically across the thread boundary by Qt)
and never touches AN5165Link/serial.Serial/MockFPGA directly.
"""

from __future__ import annotations

from PySide6.QtCore import QObject, Signal, Slot

from .. import dsp, mock_fpga
from ..protocol import AN5165Link, open_serial

#: Sentinel port value the GUI uses to request the hardware-free mock FPGA
#: instead of a real serial device.
MOCK_PORT = "__mock__"


class LinkWorker(QObject):
    connected = Signal()
    disconnected = Signal()
    run_finished = Signal(object, object, object)  # fir_out, fft_re, fft_im (np.ndarray)
    error = Signal(str)

    def __init__(self) -> None:
        super().__init__()
        self._link: AN5165Link | None = None
        self._ser = None
        self._fpga = None

    def _close(self) -> None:
        if self._ser is not None:
            try:
                self._ser.close()
            except Exception:
                pass
        if self._fpga is not None:
            self._fpga.stop()
        self._link = None
        self._ser = None
        self._fpga = None

    @Slot(str)
    def do_connect(self, port: str) -> None:
        """Connect to `port`, or to the mock FPGA if port == MOCK_PORT."""
        self._close()
        try:
            if port == MOCK_PORT:
                self._link, self._fpga, self._ser = mock_fpga.open_mock_link(
                    response_fn=lambda c, s: dsp.reference_fir_fft(c, s)[:3]
                )
            else:
                if not port:
                    raise ValueError("no serial port selected")
                self._ser = open_serial(port)
                self._link = AN5165Link(self._ser)
            self._link.connect()
        except Exception as exc:
            self._close()
            self.error.emit(str(exc))
        else:
            self.connected.emit()

    @Slot()
    def do_disconnect(self) -> None:
        self._close()
        self.disconnected.emit()

    @Slot(object, object)
    def do_run(self, coeffs, samples) -> None:
        try:
            if self._link is None:
                raise RuntimeError("not connected")
            fir_out, fft_re, fft_im = self._link.run(coeffs, samples)
        except Exception as exc:
            self.error.emit(str(exc))
        else:
            self.run_finished.emit(fir_out, fft_re, fft_im)

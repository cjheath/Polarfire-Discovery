"""The one sampling-clock setting that every tab shares."""

from __future__ import annotations

from PySide6.QtCore import QObject, Signal

from .. import dsp


class SamplingClock(QObject):
    """Holds the sampling clock in Hz and announces changes.

    The main window owns the only control that sets the clock. The tabs read
    hz when they design a filter or a signal, and they redraw their frequency
    axes when changed fires.
    """

    changed = Signal(float)

    def __init__(self, hz: float = dsp.DEFAULT_SAMPLING_HZ, parent: QObject | None = None) -> None:
        super().__init__(parent)
        if hz <= 0:
            raise ValueError("sampling clock must be positive")
        self._hz = float(hz)

    @property
    def hz(self) -> float:
        return self._hz

    def set_hz(self, hz: float) -> None:
        """Set the clock, and emit changed if the value differs."""
        if hz <= 0:
            raise ValueError("sampling clock must be positive")
        if hz != self._hz:
            self._hz = float(hz)
            self.changed.emit(self._hz)

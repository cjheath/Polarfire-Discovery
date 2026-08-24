"""A hardware-free test double for the AN5165 FPGA's UART protocol.

Implements the *device* side of the exact state machine in protocol.py
(the same sequence UART_IF.v implements), running over a real Linux pty pair
so the host-side AN5165Link can be exercised through an actual pyserial
connection without any PolarFire hardware attached.
"""

from __future__ import annotations

import os
import threading

import numpy as np

from .protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES

_CONNECT_REQ = 0x39
_CONNECT_ACK = 0x46
_RUN_REQ = 0x68
_RUN_ACK = 0x61
_COEFFS_DONE = 0x72
_SAMPLES_DONE = 0x69


def _zero_response(coeffs: np.ndarray, samples: np.ndarray):
    return (
        np.zeros(N_FIR_OUT, dtype=np.int16),
        np.zeros(N_FFT, dtype=np.int16),
        np.zeros(N_FFT, dtype=np.int16),
    )


class MockFPGA:
    """Serves the FPGA side of the AN5165 protocol over a raw pty file descriptor.

    response_fn(coeffs_i16, samples_i16) -> (fir_i16, fft_re_i16, fft_im_i16)
    computes what to send back for each run; defaults to all-zeros, but tests
    typically pass an5165.dsp.reference_fir_fft to get realistic behavior.
    """

    def __init__(self, master_fd: int, response_fn=None):
        self._fd = master_fd
        self._response_fn = response_fn or _zero_response
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self.error: Exception | None = None

    def start(self) -> None:
        self._thread.start()

    def stop(self, timeout: float = 1.0) -> None:
        self._stop.set()
        try:
            os.close(self._fd)
        except OSError:
            pass
        self._thread.join(timeout)

    def _read_exact(self, n: int) -> bytes:
        buf = b""
        while len(buf) < n:
            if self._stop.is_set():
                raise EOFError("mock fpga stopped")
            chunk = os.read(self._fd, n - len(buf))
            if not chunk:
                raise EOFError("pty closed")
            buf += chunk
        return buf

    def _write(self, data: bytes) -> None:
        os.write(self._fd, data)

    def _serve(self) -> None:
        try:
            b = self._read_exact(1)
            if b[0] != _CONNECT_REQ:
                raise ProtocolViolation(f"expected connect req 0x{_CONNECT_REQ:02X}, got 0x{b[0]:02X}")
            self._write(bytes([_CONNECT_ACK]))

            while not self._stop.is_set():
                b = self._read_exact(1)
                if b[0] != _RUN_REQ:
                    raise ProtocolViolation(f"expected run req 0x{_RUN_REQ:02X}, got 0x{b[0]:02X}")
                self._write(bytes([_RUN_ACK]))

                coeff_bytes = self._read_exact(N_COEFFS * 2)
                coeffs = np.frombuffer(coeff_bytes, dtype=">i2").astype(np.int16)
                self._write(bytes([_COEFFS_DONE]))

                sample_bytes = self._read_exact(N_SAMPLES * 2)
                samples = np.frombuffer(sample_bytes, dtype=">i2").astype(np.int16)
                self._write(bytes([_SAMPLES_DONE]))

                fir, fft_re, fft_im = self._response_fn(coeffs, samples)
                out = np.concatenate(
                    [
                        np.asarray(fir, dtype=np.int16),
                        np.asarray(fft_re, dtype=np.int16),
                        np.asarray(fft_im, dtype=np.int16),
                    ]
                ).astype(">i2")
                self._write(out.tobytes())
        except EOFError:
            pass
        except Exception as exc:  # surfaced to the test via .error
            self.error = exc


class ProtocolViolation(Exception):
    """Raised inside MockFPGA if the host sends something it doesn't expect."""


def open_mock_link(response_fn=None, timeout: float = 2.0, log=None):
    """Create a connected (AN5165Link, MockFPGA, serial.Serial) triple for tests.

    Caller is responsible for calling ser.close() and fpga.stop() when done
    (or use as a context manager via MockLink below).
    """
    import serial

    from .protocol import AN5165Link

    master_fd, slave_fd = os.openpty()
    slave_name = os.ttyname(slave_fd)
    os.close(slave_fd)  # pyserial reopens the slave device node by path

    # Open the slave via pyserial BEFORE starting the mock thread's reads on
    # master_fd: while no fd has the slave open, a read on master_fd can see
    # a transient EOF, which would make MockFPGA think the pty closed and
    # exit its serve loop before ever seeing the host's first byte.
    ser = serial.Serial(slave_name, baudrate=115200, timeout=timeout)

    fpga = MockFPGA(master_fd, response_fn=response_fn)
    fpga.start()

    link = AN5165Link(ser, log=log)
    return link, fpga, ser


class MockLink:
    """Context manager wrapping open_mock_link() for convenient use in tests."""

    def __init__(self, response_fn=None, timeout: float = 2.0, log=None):
        self._response_fn = response_fn
        self._timeout = timeout
        self._log = log
        self.link = None
        self.fpga = None
        self._ser = None

    def __enter__(self) -> "AN5165Link":
        self.link, self.fpga, self._ser = open_mock_link(self._response_fn, self._timeout, self._log)
        return self.link

    def __exit__(self, exc_type, exc, tb) -> None:
        self._ser.close()
        self.fpga.stop()

"""AN5165 UART protocol, reverse-engineered from UART_IF.v.

See ../ReverseEngineering.txt for the full derivation. Summary:

    Connect (once):
      host -> 0x39 ("9")
      fpga -> 0x46 ("F")

    Per run (repeatable without reconnecting):
      host -> 0x68 ("h")
      fpga -> 0x61 ("a")
      host -> 63 x int16 big-endian     (FIR coefficients)
      fpga -> 0x72 ("r")
      host -> 1024 x int16 big-endian   (input signal samples)
      fpga -> 0x69 ("i")
      fpga -> 1024 x int16 big-endian   (FIR output)
           +  256 x int16 big-endian    (FFT real)
           +  256 x int16 big-endian    (FFT imaginary)

115200 baud, 8N1, no flow control.

AN5165Link operates on any "conn" object exposing pyserial's minimal
read(n)/write(data) interface, so it can run against a real serial.Serial
(see open_serial()) or against an in-memory/pty test double (see
mock_fpga.py) without any code changes.
"""

from __future__ import annotations

import numpy as np

BAUD = 115200
N_COEFFS = 63
N_SAMPLES = 1024
N_FIR_OUT = 1024
N_FFT = 256
N_RESULT = N_FIR_OUT + 2 * N_FFT

_CONNECT_REQ = 0x39  # "9"
_CONNECT_ACK = 0x46  # "F"
_RUN_REQ = 0x68  # "h"
_RUN_ACK = 0x61  # "a"
_COEFFS_DONE = 0x72  # "r"
_SAMPLES_DONE = 0x69  # "i"


class ProtocolError(Exception):
    """Raised on any deviation from the expected AN5165 UART byte sequence."""


def open_serial(port: str, timeout: float = 2.0):
    """Open a real serial port configured the way AN5165 expects (115200 8N1)."""
    import serial  # imported lazily so mock-only usage needs no pyserial install

    return serial.Serial(
        port,
        baudrate=BAUD,
        bytesize=serial.EIGHTBITS,
        parity=serial.PARITY_NONE,
        stopbits=serial.STOPBITS_ONE,
        timeout=timeout,
        write_timeout=timeout,
    )


class AN5165Link:
    """Host-side driver for the AN5165 DSP FIR filter demo's UART protocol."""

    def __init__(self, conn):
        """conn must support write(bytes) and read(n) -> bytes (pyserial-style)."""
        self._conn = conn

    def _write_byte(self, value: int) -> None:
        self._conn.write(bytes([value]))

    def _expect_byte(self, expected: int, what: str) -> None:
        data = self._conn.read(1)
        if len(data) != 1:
            raise ProtocolError(
                f"timeout waiting for {what} (expected 0x{expected:02X}, got no data)"
            )
        got = data[0]
        if got != expected:
            raise ProtocolError(
                f"unexpected {what}: expected 0x{expected:02X}, got 0x{got:02X}"
            )

    def _write_i16_be(self, values: np.ndarray) -> None:
        arr = np.asarray(values).astype(">i2")
        self._conn.write(arr.tobytes())

    def _read_i16_be(self, count: int) -> np.ndarray:
        nbytes = count * 2
        data = self._conn.read(nbytes)
        if len(data) != nbytes:
            raise ProtocolError(
                f"timeout/short read: expected {nbytes} bytes, got {len(data)}"
            )
        return np.frombuffer(data, dtype=">i2").astype(np.int16)

    def connect(self) -> None:
        """One-time link handshake (mirrors the GUI's "Connect" icon)."""
        self._write_byte(_CONNECT_REQ)
        self._expect_byte(_CONNECT_ACK, "connect handshake response")

    def run(self, coeffs: np.ndarray, samples: np.ndarray):
        """One filter+FFT pass (mirrors the GUI's "Start" icon).

        coeffs must be 63 int16 values, samples must be 1024 int16 values.
        Returns (fir_out, fft_re, fft_im) as int16 numpy arrays of length
        1024, 256, 256 respectively.
        """
        coeffs = np.asarray(coeffs)
        samples = np.asarray(samples)
        if coeffs.shape != (N_COEFFS,):
            raise ValueError(f"coeffs must have shape ({N_COEFFS},), got {coeffs.shape}")
        if samples.shape != (N_SAMPLES,):
            raise ValueError(f"samples must have shape ({N_SAMPLES},), got {samples.shape}")

        self._write_byte(_RUN_REQ)
        self._expect_byte(_RUN_ACK, "run handshake response")

        self._write_i16_be(coeffs)
        self._expect_byte(_COEFFS_DONE, "coefficient-received ack")

        self._write_i16_be(samples)
        self._expect_byte(_SAMPLES_DONE, "sample-received ack")

        result = self._read_i16_be(N_RESULT)
        fir_out = result[:N_FIR_OUT]
        fft_re = result[N_FIR_OUT : N_FIR_OUT + N_FFT]
        fft_im = result[N_FIR_OUT + N_FFT :]
        return fir_out, fft_re, fft_im

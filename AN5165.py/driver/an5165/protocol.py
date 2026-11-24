"""AN5165 UART protocol, reverse-engineered from UART_IF.v.

AN5165.py/ReverseEngineering.txt gives the full derivation, and the exchange
goes as follows:

    Connect (once):
      host -> 0x39 ("9")
      fpga -> 0x46 ("F")

    Per run (repeatable without reconnecting):
      host -> 0x68 ("h")
      fpga -> 0x61 ("a")
      host -> 64 x int16 big-endian     (FIR coefficients: the unique half of
                                          a symmetric 127-tap filter, which is
                                          the center tap and 63 mirrored
                                          pairs, because UART_IF.v's
                                          COEF_WADDR transition fires on the
                                          64th write, not the 63rd)
      fpga -> 0x72 ("r")
      host -> 1024 x int16 big-endian   (input signal samples)
      fpga -> 0x69 ("i")
      fpga -> 1024 x int16 big-endian   (FIR output)
           +  256 x int16 big-endian    (FFT real)
           +  256 x int16 big-endian    (FFT imaginary)

115200 baud, 8N1, no flow control.

AN5165Link works with any "conn" object that has pyserial's read(n) and
write(data) methods, so it runs unchanged against a real serial.Serial (see
open_serial()) or a pty test double (see mock_fpga.py).
"""

from __future__ import annotations

import numpy as np

BAUD = 115200
N_COEFFS = 64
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
    """Raised when the AN5165 UART byte sequence deviates from the expected one."""


def open_serial(port: str, timeout: float = 2.0):
    """Open a real serial port configured the way AN5165 expects (115200 8N1).

    port is a plain device path (e.g. /dev/ttyACM0) or a pyftdi URL (e.g.
    ftdi://0x1514:0x2008/4), which talks to the FTDI chip directly over libusb
    and bypasses the OS serial driver. Interface numbers are 1-based, so try
    1 to 4 to find the channel that carries the UART.
    """
    import serial  # imported here so mock-only usage needs no pyserial install

    if port.startswith("ftdi://"):
        import pyftdi.serialext  # noqa: F401  (registers the "ftdi" URL scheme)
        from pyftdi.ftdi import Ftdi

        try:
            Ftdi.add_custom_vendor(0x1514, "Microsemi")
            Ftdi.add_custom_product(0x1514, 0x2008, "Embedded FlashPro5")
        except ValueError:
            pass  # already registered

    return serial.serial_for_url(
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

    def __init__(self, conn, log=None):
        """conn must support write(bytes) and read(n) -> bytes (pyserial-style).

        log, if given, is called with a str message after each successful step
        (byte written, ack received, block transferred), which shows how far a
        real link got before a ProtocolError reported the failed step.
        """
        self._conn = conn
        self._log = log or (lambda msg: None)

    def _write_byte(self, value: int, what: str) -> None:
        self._conn.write(bytes([value]))
        self._log(f"-> {what}: 0x{value:02X}")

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
        self._log(f"<- {what}: 0x{got:02X}")

    def _write_i16_be(self, values: np.ndarray, what: str) -> None:
        arr = np.asarray(values).astype(">i2")
        self._conn.write(arr.tobytes())
        self._log(f"-> {what}: {len(values)} x int16 ({len(values) * 2} bytes)")

    def _read_i16_be(self, count: int, what: str) -> np.ndarray:
        nbytes = count * 2
        data = self._conn.read(nbytes)
        if len(data) != nbytes:
            raise ProtocolError(
                f"timeout/short read: expected {nbytes} bytes, got {len(data)}"
            )
        self._log(f"<- {what}: {count} x int16 ({nbytes} bytes)")
        return np.frombuffer(data, dtype=">i2").astype(np.int16)

    def connect(self) -> None:
        """One-time link handshake (mirrors the GUI's "Connect" icon)."""
        self._write_byte(_CONNECT_REQ, "connect request")
        self._expect_byte(_CONNECT_ACK, "connect handshake response")

    def run(self, coeffs: np.ndarray, samples: np.ndarray):
        """One filter+FFT pass (mirrors the GUI's "Start" icon).

        coeffs must be N_COEFFS (64) int16 values, which are the center tap
        and one mirrored half of a symmetric 127-tap filter (see dsp.py), and
        samples must be 1024 int16 values. The method returns
        (fir_out, fft_re, fft_im) as int16 numpy arrays of length 1024, 256
        and 256.
        """
        coeffs = np.asarray(coeffs)
        samples = np.asarray(samples)
        if coeffs.shape != (N_COEFFS,):
            raise ValueError(f"coeffs must have shape ({N_COEFFS},), got {coeffs.shape}")
        if samples.shape != (N_SAMPLES,):
            raise ValueError(f"samples must have shape ({N_SAMPLES},), got {samples.shape}")

        self._write_byte(_RUN_REQ, "run request")
        self._expect_byte(_RUN_ACK, "run handshake response")

        self._write_i16_be(coeffs, "coefficients")
        self._expect_byte(_COEFFS_DONE, "coefficient-received ack")

        self._write_i16_be(samples, "samples")
        self._expect_byte(_SAMPLES_DONE, "sample-received ack")

        result = self._read_i16_be(N_RESULT, "FIR+FFT result")
        fir_out = result[:N_FIR_OUT]
        fft_re = result[N_FIR_OUT : N_FIR_OUT + N_FFT]
        fft_im = result[N_FIR_OUT + N_FFT :]
        return fir_out, fft_re, fft_im

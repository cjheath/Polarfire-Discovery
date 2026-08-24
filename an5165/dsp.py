"""Filter/signal design, int16 quantization, and a software reference model.

Two things in here are OPEN ASSUMPTIONS, not confirmed facts (see
../ReverseEngineering.txt for the full derivation and caveats), because
they can't be resolved without a real Discovery Kit to calibrate against:

  1. How the 63 wire-format coefficients map onto the "127-tap" filter the
     app note describes. We do NOT assume any tap-mirroring/symmetry here --
     reference_fir_fft() treats the 63 values as a plain 63-tap FIR kernel.
     If real hardware is exploiting CoreFIR_PF's symmetric-coefficient
     optimization to reconstruct a longer kernel, this reference will not
     match hardware output and this mapping needs correcting.
  2. Which 256 of the 1024 FIR output samples feed the 256-point CoreFFT.
     We assume the first 256. This also needs confirming against hardware.

Everything else here (the int16 quantization scale, and the >> 14 bit-slice
CoreFIR_PF's full-precision output is truncated through) comes directly from
reading the CoreFIR_PF/CoreFFT IP user guides and AN5165's SmartDesign
wiring, not guesswork.
"""

from __future__ import annotations

import numpy as np
from scipy.signal import firwin, freqz

from .protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES

#: Fixed-point scale: real-valued coefficients/samples are multiplied by this
#: and rounded to int16 before being sent over the wire. Chosen to leave
#: headroom below int16 full scale (32767) for typical filter/signal shapes.
SCALE = 2**14

#: Right-shift CoreFIR_PF's full-precision (48-bit, sign-extended) output is
#: truncated through in AN5165's own fabric wiring (FIRO[29:14]), per the
#: SmartDesign trace in ReverseEngineering.txt. Fixed by the existing
#: bitstream -- not a free parameter.
FIRO_SHIFT = 14

#: Which of the 1024 FIR output samples are handed to the 256-point FFT.
#: ASSUMPTION (see module docstring) -- unconfirmed against real hardware.
FFT_INPUT_SLICE = slice(0, N_FFT)


def design_filter(kind: str, fs: float, low_hz: float, high_hz: float | None = None,
                   numtaps: int = N_COEFFS) -> np.ndarray:
    """Design a linear-phase FIR filter, mirroring the GUI's Filter Settings tab.

    kind: one of "lowpass", "highpass", "bandpass", "bandstop".
    Uses a rectangular (boxcar) window to match the GUI's default "Rectangle"
    window setting. Returns numtaps float64 coefficients (unit DC/passband
    gain, not yet quantized).
    """
    nyq = fs / 2.0
    if kind == "lowpass":
        return firwin(numtaps, low_hz / nyq, window="boxcar", pass_zero=True)
    if kind == "highpass":
        return firwin(numtaps, low_hz / nyq, window="boxcar", pass_zero=False)
    if kind in ("bandpass", "bandstop"):
        if high_hz is None:
            raise ValueError(f"{kind} filter requires high_hz")
        pass_zero = kind == "bandstop"
        return firwin(numtaps, [low_hz / nyq, high_hz / nyq], window="boxcar", pass_zero=pass_zero)
    raise ValueError(f"unknown filter kind: {kind!r}")


def generate_signal(fs: float, n_samples: int, f1_hz: float, f2_hz: float,
                     amplitude: float = 1.0) -> np.ndarray:
    """Two-tone test signal, mirroring the GUI's Filter Input Signal Generation tab."""
    t = np.arange(n_samples) / fs
    return amplitude * (np.sin(2 * np.pi * f1_hz * t) + np.sin(2 * np.pi * f2_hz * t))


def frequency_response(coeffs_f: np.ndarray, fs: float, n: int = 512):
    """Filter frequency response, for the GUI's "Filter Response" plot.

    Returns (freqs_hz[n], magnitude_db[n]) for the *pre-quantization* float
    coefficients -- this is a design-time preview, not something read back
    from hardware. magnitude_db is clamped at -120 dB to keep deep nulls
    (log(0)) from producing -inf.
    """
    w, h = freqz(np.asarray(coeffs_f, dtype=np.float64), worN=n, fs=fs)
    magnitude_db = 20 * np.log10(np.maximum(np.abs(h), 1e-6))
    return w, np.maximum(magnitude_db, -120.0)


def fft_magnitude(x_f: np.ndarray, fs: float):
    """Local (host-computed) spectrum preview of a real-valued signal.

    Used for the GUI's Filter Input tab, which previews the input signal's
    spectrum independently of the hardware/mock FFT of the *filtered*
    output shown in the Filter Output tab (the original GUI's "Filter Input
    Signal FFT" plot works the same way -- a host-side preview, not a
    round-trip through the device).

    Returns (freqs_hz, magnitude) via a real FFT (numpy.fft.rfft).
    """
    x = np.asarray(x_f, dtype=np.float64)
    spectrum = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), d=1.0 / fs)
    return freqs, np.abs(spectrum)


def quantize(x: np.ndarray, scale: int = SCALE) -> np.ndarray:
    """Round-and-scale float samples to int16, raising if any value would clip."""
    scaled = np.round(np.asarray(x, dtype=np.float64) * scale)
    if np.any(scaled > 32767) or np.any(scaled < -32768):
        raise ValueError("quantize: value out of int16 range -- reduce amplitude or SCALE")
    return scaled.astype(np.int16)


def dequantize(x: np.ndarray, scale: int = SCALE) -> np.ndarray:
    """Inverse of quantize(): int16 -> float64."""
    return np.asarray(x, dtype=np.float64) / scale


def reference_fir_fft(coeffs_i16: np.ndarray, samples_i16: np.ndarray,
                       shift: int = FIRO_SHIFT):
    """Integer-exact software model of the FIR stage, plus a best-effort FFT model.

    The FIR portion is expected to be bit-exact against real hardware (both
    are plain integer MACC + a fixed right-shift, per the CoreFIR_PF guide --
    it applies no adaptive scaling at all). The FFT portion is only a
    best-effort match: CoreFFT's default conditional block-floating-point
    scaling picks its downscale factor internally and doesn't expose it
    (SCALE_EXP_ON=0 by default, and AN5165 doesn't wire that port up), so we
    can't replicate its exact stage-by-stage behavior -- instead we scale the
    *final* FFT result down by the minimum power of two needed to fit int16,
    which approximates what block-floating-point scaling is trying to
    achieve without being cycle-accurate to it.

    Returns (fir_i16[1024], fft_re_i16[256], fft_im_i16[256], fft_scale_exp).
    """
    coeffs = np.asarray(coeffs_i16, dtype=np.int64)
    samples = np.asarray(samples_i16, dtype=np.int64)
    if coeffs.shape != (N_COEFFS,):
        raise ValueError(f"coeffs must have shape ({N_COEFFS},), got {coeffs.shape}")
    if samples.shape != (N_SAMPLES,):
        raise ValueError(f"samples must have shape ({N_SAMPLES},), got {samples.shape}")

    full = np.convolve(samples, coeffs, mode="full")  # int64, no overflow risk here
    fir_full_precision = full[:N_FIR_OUT]  # causal, same-length-as-input convolution
    fir_out = np.right_shift(fir_full_precision, shift)
    fir_out = np.clip(fir_out, -32768, 32767).astype(np.int16)

    fft_input = fir_out[FFT_INPUT_SLICE].astype(np.float64)
    spectrum = np.fft.fft(fft_input)

    peak = max(np.abs(spectrum.real).max(), np.abs(spectrum.imag).max(), 1.0)
    fft_scale_exp = max(0, int(np.ceil(np.log2(peak / 32767.0))))
    denom = float(2**fft_scale_exp)
    fft_re = np.clip(np.round(spectrum.real / denom), -32768, 32767).astype(np.int16)
    fft_im = np.clip(np.round(spectrum.imag / denom), -32768, 32767).astype(np.int16)

    return fir_out, fft_re, fft_im, fft_scale_exp

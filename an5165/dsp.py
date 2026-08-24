"""Filter/signal design, int16 quantization, and a software reference model.

FIR is fully resolved and BIT-EXACT against real hardware (see below). FFT
is a genuinely UNRESOLVED open question -- not just unconfirmed, but
extensively tested against real hardware and NOT determined, despite
several rounds of probing (full derivation, everything ruled out, and why,
is in ../ReverseEngineering.txt). Summary: using a real (non-periodic
random-noise) test signal for proper discriminating power, none of the
following came anywhere close to matching real hardware's FFT output:
  - a plain contiguous 256-sample window of fir_out, at ANY of the 769
    possible offsets (best relative_std ~0.28-0.30, not the near-0 a real
    match would show)
  - the same, using the FULL-PRECISION (untruncated) FIR accumulator value
    instead of the 16-bit fir_out read back over UART
  - a contiguous window of the raw (pre-filter) input samples
  - decimation (every 4th sample)
  - bit-reversed bin order, or a conjugate/sign-convention flip
  - circular rotation of the best-matching windows (checked via a
    magnitude-ONLY metric, which a pure rotation wouldn't affect at all --
    still ~0.28, ruling this out too)
FILTERCONTROL_FSM.v gives a real structural clue (FFT_I_VALID asserts once
FIR_WR_ADDR==127==N_TAPS, i.e. once the FIR's history is fully populated,
and stays asserted for the rest of the 1024-sample input stream rather than
just 256 cycles -- suggesting a circular/continuously-overwritten buffer),
but resolving this further needs information not available from the RTL we
have: CoreFFT's exact SmartDesign netlist wiring and its internal (closed
IP core) timing/rounding behavior. FFT_INPUT_SLICE below is left at the
original doc-inferred guess (first 256 samples) as a neutral placeholder,
not a validated value -- don't trust reference_fir_fft()'s FFT output
against real hardware; only its FIR output is meaningful for that.

(FIR-side questions, both resolved bit-exactly against real hardware:
  - The wire-format coefficient count and tap-mirroring: UART_IF.v's
    COEF_WADDR reset value (0xFF) and its pre-increment compare-to-0x3E
    transition check mean the FSM only reaches COEF_W_LAST after the 64th
    coefficient write, not the 63rd. So the wire carries N_COEFFS=64 unique
    values -- the center tap plus 63 mirrored pairs of a symmetric 127-tap
    filter -- and both design_filter() and reference_fir_fft() below mirror
    accordingly. Confirmed empirically on a real Discovery Kit: sending a
    single nonzero coefficient at wire index k, in turn for each of the 64
    positions, showed it lands on exactly output samples (PIPELINE_DELAY+k,
    PIPELINE_DELAY+126-k) -- exactly h[t]=h[126-t] mirroring.
  - There's a fixed PIPELINE_DELAY=47-sample latency before any FIR output
    appears at all (measured the same way: an impulse response is otherwise
    zero everywhere outside samples 47..173). This is a hardware pipeline
    depth, not a DSP/scaling detail -- undocumented anywhere, only found by
    testing.)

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

#: Fixed hardware pipeline latency (in samples) between the input stream and
#: the first valid FIR output sample -- measured empirically on real
#: hardware via impulse response (see module docstring), not documented
#: anywhere. Constant regardless of filter/signal content.
PIPELINE_DELAY = 47

#: Which of the 1024 FIR output samples are handed to the 256-point FFT.
#: UNRESOLVED (see module docstring) -- extensively tested against real
#: hardware and NOT determined. Left at the original doc-inferred guess
#: (first 256 samples) as a neutral placeholder; don't trust this module's
#: FFT output against real hardware.
FFT_INPUT_SLICE = slice(0, N_FFT)

#: Full symmetric filter length. UART_IF.v only carries the N_COEFFS unique
#: values (center tap + mirrored pairs); see module docstring.
N_TAPS = 2 * N_COEFFS - 1


def design_filter(kind: str, fs: float, low_hz: float, high_hz: float | None = None,
                   numtaps: int = N_TAPS) -> np.ndarray:
    """Design a linear-phase FIR filter, mirroring the GUI's Filter Settings tab.

    kind: one of "lowpass", "highpass", "bandpass", "bandstop".
    Uses a rectangular (boxcar) window to match the GUI's default "Rectangle"
    window setting. numtaps is the full symmetric filter length (127 by
    default); returns only the first N_COEFFS (64) taps -- the center tap
    and one mirrored half -- since that's all UART_IF.v reads off the wire.
    """
    nyq = fs / 2.0
    if kind == "lowpass":
        taps = firwin(numtaps, low_hz / nyq, window="boxcar", pass_zero=True)
    elif kind == "highpass":
        taps = firwin(numtaps, low_hz / nyq, window="boxcar", pass_zero=False)
    elif kind in ("bandpass", "bandstop"):
        if high_hz is None:
            raise ValueError(f"{kind} filter requires high_hz")
        pass_zero = kind == "bandstop"
        taps = firwin(numtaps, [low_hz / nyq, high_hz / nyq], window="boxcar", pass_zero=pass_zero)
    else:
        raise ValueError(f"unknown filter kind: {kind!r}")
    return taps[:N_COEFFS]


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

    # coeffs is the center tap + one mirrored half (N_COEFFS values); rebuild
    # the full N_TAPS-length symmetric kernel the way CoreFIR_PF does in
    # hardware before convolving.
    full_coeffs = np.concatenate([coeffs, coeffs[-2::-1]])
    full = np.convolve(samples, full_coeffs, mode="full")  # int64, no overflow risk here
    # Real hardware doesn't emit the first valid sample until PIPELINE_DELAY
    # samples in (measured via impulse response); shift our causal
    # convolution the same way so the two line up sample-for-sample.
    delayed = np.concatenate([np.zeros(PIPELINE_DELAY, dtype=full.dtype), full])
    fir_full_precision = delayed[:N_FIR_OUT]  # causal, same-length-as-input convolution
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

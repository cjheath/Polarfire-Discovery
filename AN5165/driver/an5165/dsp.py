"""Filter/signal design, int16 quantization, and a software reference model.

The FIR and the FFT are both bit-exact against real hardware.

FIR: UART_IF.v carries N_COEFFS=64 unique coefficients -- the center tap plus
63 mirrored pairs of a symmetric 127-tap filter. A coefficient sent at wire
index k lands on output samples PIPELINE_DELAY+k and PIPELINE_DELAY+126-k. The
first valid output appears PIPELINE_DELAY=47 samples after its input. The FIR
keeps its delay line between runs, so the first FIR_HISTORY_SPAN outputs of a
run depend on the last samples of the previous run; reference_fir_fft() takes
them as previous_samples. Outputs below PIPELINE_DELAY are the previous run's
pipeline tail, which the model approximates with the new coefficients.

FFT: CoreFFT reads fir_out[FFT_INPUT_SLICE], the 16-bit values you read back
over UART, not the full-precision FIR sum. corefft (CoreIP/model) models the transform.
The UART returns its bins rotated by FFT_READBACK_OFFSET: out[i] is bin
(i + 1) % 256, so DC arrives last.

The FIR output is FIRO[29:14], a bit-slice of the 48-bit sum: results outside
int16 wrap around instead of saturating.

The quantization scale and the >> FIRO_SHIFT bit-slice come from the
CoreFIR_PF/CoreFFT user guides and AN5165's SmartDesign wiring.
"""

from __future__ import annotations

import numpy as np
from scipy.signal import firwin, freqz

import corefft  # CoreIP/model; an5165/__init__.py puts it on the import path
from .protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES

#: Sampling clock, in Hz, that the CLI and GUI assume unless you set another.
DEFAULT_SAMPLING_HZ = 200e6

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

#: The 256 FIR output samples handed to the 256-point FFT.
FFT_INPUT_SLICE = slice(128, 128 + N_FFT)

#: UART bin i carries FFT bin (i + FFT_READBACK_OFFSET) % N_FFT.
FFT_READBACK_OFFSET = 1

#: Full symmetric filter length. UART_IF.v only carries the N_COEFFS unique
#: values (center tap + mirrored pairs); see module docstring.
N_TAPS = 2 * N_COEFFS - 1

#: FIR outputs below this index depend on the previous run's samples.
FIR_HISTORY_SPAN = PIPELINE_DELAY + N_TAPS - 1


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


def full_kernel(coeffs: np.ndarray) -> np.ndarray:
    """Return the N_TAPS-long symmetric filter from its N_COEFFS unique taps.

    design_filter() and the wire protocol carry only the first N_COEFFS taps
    (the outer tap first, the center tap last); the FIR mirrors them about the
    center tap.
    """
    coeffs = np.asarray(coeffs)
    if coeffs.shape != (N_COEFFS,):
        raise ValueError(f"coeffs must have shape ({N_COEFFS},), got {coeffs.shape}")
    return np.concatenate([coeffs, coeffs[-2::-1]])


def frequency_response(coeffs_f: np.ndarray, fs: float, n: int = 512):
    """Filter frequency response, for the GUI's "Filter Response" plot.

    coeffs_f is the N_COEFFS unique taps from design_filter(); the response is
    that of the full N_TAPS-long filter the FIR applies. Returns
    (freqs_hz[n], magnitude_db[n]) for the *pre-quantization* float
    coefficients -- this is a design-time preview, not something read back
    from hardware. magnitude_db is clamped at -120 dB to keep deep nulls
    (log(0)) from producing -inf.
    """
    w, h = freqz(full_kernel(np.asarray(coeffs_f, dtype=np.float64)), worN=n, fs=fs)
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


def fft_spectrum(fft_re_i16: np.ndarray, fft_im_i16: np.ndarray, fs: float):
    """Return (freqs_hz, magnitude) for plotting the board's FFT output.

    The inputs are the N_FFT real and imaginary words read back over UART, in
    UART order: index i holds bin (i + FFT_READBACK_OFFSET) % N_FFT. The FFT
    is of N_FFT consecutive samples taken at the sampling clock fs, so bin k
    is at k * fs / N_FFT. The result puts the bins in order and keeps bins 0 to
    N_FFT / 2, which cover 0 Hz to fs / 2: the FIR output is real, so the
    upper half repeats the lower. Magnitudes are the board's integers, scaled
    down by the FFT's own block scaling.
    """
    re = np.asarray(fft_re_i16, dtype=np.float64)
    im = np.asarray(fft_im_i16, dtype=np.float64)
    if re.shape != (N_FFT,) or im.shape != (N_FFT,):
        raise ValueError(f"fft_re and fft_im must have shape ({N_FFT},)")
    bins = np.roll(re + 1j * im, FFT_READBACK_OFFSET)
    half = N_FFT // 2 + 1
    freqs = np.arange(half) * (fs / N_FFT)
    return freqs, np.abs(bins[:half])


def quantize(x: np.ndarray, scale: int = SCALE) -> np.ndarray:
    """Round-and-scale float samples to int16, raising if any value would clip."""
    scaled = np.round(np.asarray(x, dtype=np.float64) * scale)
    if np.any(scaled > 32767) or np.any(scaled < -32768):
        raise ValueError("quantize: value out of int16 range -- reduce amplitude or SCALE")
    return scaled.astype(np.int16)


def dequantize(x: np.ndarray, scale: int = SCALE) -> np.ndarray:
    """Inverse of quantize(): int16 -> float64."""
    return np.asarray(x, dtype=np.float64) / scale


def reference_fft(fir_out_i16: np.ndarray):
    """Return (fft_re_i16[256], fft_im_i16[256], n_scaled) the hardware sends for fir_out.

    fir_out_i16 is the 1024 FIR output samples. The bins come back in UART
    order, rotated by FFT_READBACK_OFFSET. n_scaled counts the FFT stages that
    scaled by 1/2.
    """
    fir_out = np.asarray(fir_out_i16)
    if fir_out.shape != (N_FIR_OUT,):
        raise ValueError(f"fir_out must have shape ({N_FIR_OUT},), got {fir_out.shape}")
    re, im, n_scaled = corefft.transform(fir_out[FFT_INPUT_SLICE])
    return (np.roll(re, -FFT_READBACK_OFFSET), np.roll(im, -FFT_READBACK_OFFSET), n_scaled)


def reference_fir_fft(coeffs_i16: np.ndarray, samples_i16: np.ndarray,
                       shift: int = FIRO_SHIFT, previous_samples: np.ndarray | None = None):
    """Integer-exact software model of the FIR and FFT stages.

    previous_samples is the 1024 samples of the previous run (zeros if you give
    none, as after a reset). The FIR output matches the hardware from
    FIR_HISTORY_SPAN on whatever you pass, and below that when you pass the
    previous run's samples. The FFT matches the hardware whenever fir_out does
    over its input slice.

    Returns (fir_i16[1024], fft_re_i16[256], fft_im_i16[256], fft_scale_exp),
    where fft_scale_exp counts the FFT stages that scaled by 1/2.
    """
    coeffs = np.asarray(coeffs_i16, dtype=np.int64)
    samples = np.asarray(samples_i16, dtype=np.int64)
    if coeffs.shape != (N_COEFFS,):
        raise ValueError(f"coeffs must have shape ({N_COEFFS},), got {coeffs.shape}")
    if samples.shape != (N_SAMPLES,):
        raise ValueError(f"samples must have shape ({N_SAMPLES},), got {samples.shape}")
    if previous_samples is None:
        history = np.zeros(N_SAMPLES, dtype=np.int64)
    else:
        history = np.asarray(previous_samples, dtype=np.int64)
        if history.shape != (N_SAMPLES,):
            raise ValueError(f"previous_samples must have shape ({N_SAMPLES},), got {history.shape}")

    # coeffs is the center tap + one mirrored half (N_COEFFS values); rebuild
    # the full N_TAPS-length symmetric kernel the way CoreFIR_PF does in
    # hardware before convolving the previous and current runs as one stream.
    stream = np.convolve(np.concatenate([history, samples]), full_kernel(coeffs))
    first = N_SAMPLES - PIPELINE_DELAY
    fir_full_precision = stream[first:first + N_FIR_OUT]
    # The hardware keeps 16 bits of the shifted sum without saturating, so
    # results beyond int16 wrap around.
    fir_out = (((np.right_shift(fir_full_precision, shift) + 32768) & 0xFFFF) - 32768).astype(np.int16)

    fft_re, fft_im, fft_scale_exp = reference_fft(fir_out)
    return fir_out, fft_re, fft_im, fft_scale_exp

"""Filter/signal design, int16 quantization, and a software reference model.

The FIR and the FFT are both bit-exact against real hardware.

FIR: UART_IF.v carries N_COEFFS=64 unique coefficients, which are the
center tap plus 63 mirrored pairs of a symmetric 127-tap filter. A
coefficient sent at wire index k lands on output samples PIPELINE_DELAY+k and
PIPELINE_DELAY+126-k, and the first valid output appears PIPELINE_DELAY=47
samples after its input. The FIR keeps its delay line between runs, so the
first FIR_HISTORY_SPAN outputs of a run depend on the last samples of the
previous run, and reference_fir_fft() takes those as previous_samples.
Outputs below PIPELINE_DELAY are the previous run's pipeline tail, which the
model approximates with the new coefficients.

The FIR output is FIRO[29:14], a bit-slice of the 48-bit sum, so results
outside int16 wrap around instead of saturating. The quantization scale and
the >> FIRO_SHIFT bit-slice come from the CoreFIR_PF and CoreFFT user guides
and AN5165's SmartDesign wiring.

FFT: CoreFFT reads fir_out[FFT_INPUT_SLICE], which holds the 16-bit values
you read back over UART, not the full-precision FIR sum. The corefft module
(CoreIP/model) models the transform. The UART returns the bins rotated by
FFT_READBACK_OFFSET, so out[i] is bin (i + 1) % 256 and DC arrives last.

Both the FIR and the FFT are bit-exact against real hardware.
"""

from __future__ import annotations

import numpy as np
from scipy.signal import firwin, freqz

import corefft  # CoreIP/model; an5165/__init__.py puts it on the import path
from .protocol import N_COEFFS, N_FFT, N_FIR_OUT, N_SAMPLES

#: Sampling clock, in Hz, that the CLI and GUI assume unless you set another.
DEFAULT_SAMPLING_HZ = 200e6

#: Fixed-point scale: coefficients and samples are multiplied by this and
#: rounded to int16 before they go over the wire, which leaves headroom below
#: int16 full scale (32767) for typical filter and signal shapes.
SCALE = 2**14

#: Right-shift that AN5165's fabric wiring (FIRO[29:14]) applies to the
#: 48-bit sign-extended CoreFIR_PF output, per the SmartDesign trace in
#: AN5165.py/ReverseEngineering.txt. The bitstream fixes it, so it is not a free
#: parameter.
FIRO_SHIFT = 14

#: Hardware pipeline latency, in samples, between the input stream and the
#: first valid FIR output sample. Impulse-response measurements on real
#: hardware give this value, and it does not depend on the filter or signal.
PIPELINE_DELAY = 47

#: The 256 FIR output samples handed to the 256-point FFT.
FFT_INPUT_SLICE = slice(128, 128 + N_FFT)

#: UART bin i carries FFT bin (i + FFT_READBACK_OFFSET) % N_FFT.
FFT_READBACK_OFFSET = 1

#: Full symmetric filter length, of which UART_IF.v carries only the N_COEFFS
#: unique values.
N_TAPS = 2 * N_COEFFS - 1

#: FIR outputs below this index depend on the previous run's samples.
FIR_HISTORY_SPAN = PIPELINE_DELAY + N_TAPS - 1


#: The window names design_filter() accepts, and the scipy window each one uses.
WINDOWS = {"rectangle": "boxcar", "hamming": "hamming", "blackman": "blackman"}


def design_filter(kind: str, fs: float, low_hz: float, high_hz: float | None = None,
                   numtaps: int = N_TAPS, window: str = "rectangle") -> np.ndarray:
    """Design a linear-phase FIR filter, mirroring the GUI's Filter Settings tab.

    kind is one of "lowpass", "highpass", "bandpass" or "bandstop". window is one of WINDOWS: the
    rectangle (the GUI's default) has the narrowest transition and the weakest stopband (about 30 dB
    for the bands near an edge), and Hamming and Blackman trade a wider transition for a stopband
    about 30 and 50 dB deeper. numtaps is the full symmetric filter length (127 by default). The
    function returns the first N_COEFFS (64) taps, which are one mirrored half and the center tap,
    because UART_IF.v reads only those off the wire. The passband gain is 1 for every window.
    """
    if window not in WINDOWS:
        raise ValueError(f"unknown window: {window!r} (use one of {', '.join(WINDOWS)})")
    win = WINDOWS[window]
    nyq = fs / 2.0
    if kind == "lowpass":
        taps = firwin(numtaps, low_hz / nyq, window=win, pass_zero=True)
    elif kind == "highpass":
        taps = firwin(numtaps, low_hz / nyq, window=win, pass_zero=False)
    elif kind in ("bandpass", "bandstop"):
        if high_hz is None:
            raise ValueError(f"{kind} filter requires high_hz")
        pass_zero = kind == "bandstop"
        taps = firwin(numtaps, [low_hz / nyq, high_hz / nyq], window=win, pass_zero=pass_zero)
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

    design_filter() and the wire protocol carry only the first N_COEFFS taps,
    with the outer tap first and the center tap last, and the FIR mirrors
    them about the center tap.
    """
    coeffs = np.asarray(coeffs)
    if coeffs.shape != (N_COEFFS,):
        raise ValueError(f"coeffs must have shape ({N_COEFFS},), got {coeffs.shape}")
    return np.concatenate([coeffs, coeffs[-2::-1]])


def frequency_response(coeffs_f: np.ndarray, fs: float, n: int = 512):
    """Filter frequency response, for the GUI's "Filter Response" plot.

    coeffs_f is the N_COEFFS unique taps from design_filter(), and the
    response is that of the full N_TAPS-long filter the FIR applies. The
    function returns (freqs_hz[n], magnitude_db[n]) for the float coefficients
    before quantization, so it previews the design and does not read anything
    back from hardware. It clamps magnitude_db at -120 dB so that deep nulls
    (log(0)) do not produce -inf.
    """
    w, h = freqz(full_kernel(np.asarray(coeffs_f, dtype=np.float64)), worN=n, fs=fs)
    magnitude_db = 20 * np.log10(np.maximum(np.abs(h), 1e-6))
    return w, np.maximum(magnitude_db, -120.0)


def fft_magnitude(x_f: np.ndarray, fs: float):
    """Host-computed spectrum preview of a real-valued signal.

    The GUI's Filter Input tab uses this preview of the input signal's
    spectrum, which is independent of the hardware (or mock) FFT of the
    filtered output that the Filter Output tab shows. The original GUI's
    "Filter Input Signal FFT" plot works the same way. The function returns
    (freqs_hz, magnitude) from a real FFT (numpy.fft.rfft).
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


def spectrum_dbfs(x_i16: np.ndarray, fs: float):
    """Return (freqs_hz, level_dbfs) of N_FFT consecutive samples, in dB below the amplitude of a full-scale sine.

    The levels match fft_spectrum_dbfs(), so you can plot an input and an output on one axis. A sine
    of amplitude 32768 reads 0 dB, and levels below -120 dB read -120 dB.
    """
    x = np.asarray(x_i16, dtype=np.float64)
    if x.shape != (N_FFT,):
        raise ValueError(f"x must have shape ({N_FFT},), got {x.shape}")
    amplitude = 2.0 * np.abs(np.fft.rfft(x)) / N_FFT
    return np.arange(N_FFT // 2 + 1) * (fs / N_FFT), _dbfs(amplitude)


def fft_spectrum_dbfs(fir_out_i16: np.ndarray, fft_re_i16: np.ndarray, fft_im_i16: np.ndarray, fs: float):
    """Return (freqs_hz, level_dbfs) for the board's FFT of fir_out, on the scale of spectrum_dbfs().

    The FFT scales its output down by 2**n, and the model gives n from fir_out, which the board
    returns, so the levels are absolute and not relative to the largest bin.
    """
    _, _, n_scaled = reference_fft(fir_out_i16)
    freqs, magnitude = fft_spectrum(fft_re_i16, fft_im_i16, fs)
    return freqs, _dbfs(2.0 * magnitude * 2.0**n_scaled / N_FFT)


def _dbfs(amplitude: np.ndarray) -> np.ndarray:
    return np.maximum(20.0 * np.log10(np.maximum(amplitude, 1e-12) / 32768.0), -120.0)


def quantize(x: np.ndarray, scale: int = SCALE) -> np.ndarray:
    """Scale and round float samples to int16, raising if any value would clip."""
    scaled = np.round(np.asarray(x, dtype=np.float64) * scale)
    if np.any(scaled > 32767) or np.any(scaled < -32768):
        raise ValueError("quantize: value out of int16 range -- reduce amplitude or SCALE")
    return scaled.astype(np.int16)


def dequantize(x: np.ndarray, scale: int = SCALE) -> np.ndarray:
    """Inverse of quantize(): int16 -> float64."""
    return np.asarray(x, dtype=np.float64) / scale


def reference_fft(fir_out_i16: np.ndarray):
    """Return (fft_re_i16[256], fft_im_i16[256], n_scaled), as the hardware sends them for fir_out.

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

    # coeffs holds the center tap and one mirrored half (N_COEFFS values). The
    # full N_TAPS-length symmetric kernel is rebuilt as CoreFIR_PF does in
    # hardware, then convolved with the previous and current runs as one stream.
    stream = np.convolve(np.concatenate([history, samples]), full_kernel(coeffs))
    first = N_SAMPLES - PIPELINE_DELAY
    fir_full_precision = stream[first:first + N_FIR_OUT]
    # The hardware keeps 16 bits of the shifted sum without saturating, so
    # results beyond int16 wrap around.
    fir_out = (((np.right_shift(fir_full_precision, shift) + 32768) & 0xFFFF) - 32768).astype(np.int16)

    fft_re, fft_im, fft_scale_exp = reference_fft(fir_out)
    return fir_out, fft_re, fft_im, fft_scale_exp

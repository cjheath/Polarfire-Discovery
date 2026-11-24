"""Bit-exact model of the 256-point CoreFFT block in AN5165's bitstream.

You give transform() 256 complex int16 samples and it returns the 256 complex
int16 bins the hardware produces, in natural order, plus the number of stages
that scaled by 1/2. It matches real hardware bit for bit; see
CoreIP/test/test_corefft.py, AN5165.py/driver/tests/test_reference_model.py and
AN5165.py/driver/probes/replay_corefft_golden.py.

The block is a radix-2 decimation-in-time FFT with 16-bit data and
conditional block scaling:

  - The input is permuted into bit-reversed order. Each of the 8 stages pairs
    a with c, multiplies c by a twiddle, and returns a + t and a - t.
  - Twiddles are round(cos * 32767) and round(sin * 32767), 16-bit values with
    an effective scale of 2**15 - 1, for W = exp(-2*pi*j*k/256).
  - t is the exact complex product c*W, shifted right and rounded half up. It
    is not rounded again after the add or subtract.
  - A stage scales by 1/2 when any real or imaginary component of its input
    lies outside the two's-complement range [-L, L-1]. L is 2**14 for stage 1
    and 2**13 for stages 2 to 8. A scaling stage shifts a right by 1 (floor)
    and shifts the product by 16 instead of 15, so c is never shifted before
    the multiply.
"""

from __future__ import annotations

import numpy as np

N_POINTS = 256
N_STAGES = 8

#: Component range [-limit, limit-1] a stage input must fit to skip scaling.
STAGE1_LIMIT = 1 << 14
STAGE_LIMIT = 1 << 13

#: Twiddle ROM entries are round(cos or sin * TWIDDLE_SCALE).
TWIDDLE_SCALE = 32767
#: Right shift that removes the twiddle scale after the multiply.
TWIDDLE_SHIFT = 15

_BIT_REVERSE = np.array(
    [int(format(i, f"0{N_STAGES}b")[::-1], 2) for i in range(N_POINTS)]
)
_ANGLE = -2.0 * np.pi * np.arange(N_POINTS // 2) / N_POINTS
_TWIDDLE_RE = np.round(np.cos(_ANGLE) * TWIDDLE_SCALE).astype(np.int64)
_TWIDDLE_IM = np.round(np.sin(_ANGLE) * TWIDDLE_SCALE).astype(np.int64)


def _as_samples(x, name: str) -> np.ndarray:
    arr = np.asarray(x)
    if arr.shape != (N_POINTS,):
        raise ValueError(f"{name} must have shape ({N_POINTS},), got {arr.shape}")
    arr = arr.astype(np.int64)
    if arr.min() < -32768 or arr.max() > 32767:
        raise ValueError(f"{name} has values outside the int16 range")
    return arr


def transform(re, im=None):
    """Return (bins_re_i16[256], bins_im_i16[256], n_scaled) for the input samples.

    im defaults to all zeros. n_scaled counts the stages that scaled by 1/2, so
    bins are the exact FFT divided by 2**n_scaled, up to rounding.
    """
    x_re = _as_samples(re, "re")
    x_im = _as_samples(np.zeros(N_POINTS) if im is None else im, "im")
    x_re = x_re[_BIT_REVERSE]
    x_im = x_im[_BIT_REVERSE]

    n_scaled = 0
    for stage in range(1, N_STAGES + 1):
        limit = STAGE1_LIMIT if stage == 1 else STAGE_LIMIT
        scale = int(
            np.any((x_re >= limit) | (x_re < -limit) | (x_im >= limit) | (x_im < -limit))
        )
        n_scaled += scale

        half = 1 << (stage - 1)
        pairs_re = x_re.reshape(-1, 2, half)
        pairs_im = x_im.reshape(-1, 2, half)
        a_re, c_re = pairs_re[:, 0] >> scale, pairs_re[:, 1]
        a_im, c_im = pairs_im[:, 0] >> scale, pairs_im[:, 1]

        twiddle = np.arange(half) * (N_POINTS // (2 * half))
        w_re, w_im = _TWIDDLE_RE[twiddle], _TWIDDLE_IM[twiddle]
        shift = TWIDDLE_SHIFT + scale
        rounding = 1 << (shift - 1)
        t_re = (c_re * w_re - c_im * w_im + rounding) >> shift
        t_im = (c_re * w_im + c_im * w_re + rounding) >> shift

        x_re = np.stack([a_re + t_re, a_re - t_re], axis=1).reshape(N_POINTS)
        x_im = np.stack([a_im + t_im, a_im - t_im], axis=1).reshape(N_POINTS)

    for name, bins in (("re", x_re), ("im", x_im)):
        if bins.min() < -32768 or bins.max() > 32767:
            raise OverflowError(f"FFT {name} output does not fit int16")
    return x_re.astype(np.int16), x_im.astype(np.int16), n_scaled

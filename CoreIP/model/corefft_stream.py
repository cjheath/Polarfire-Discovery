"""Bit-exact model of the streaming 256-point CoreFFT (COREFFT_S0) of the DSP port.

transform() takes 256 complex int16 samples and returns the 256 complex int16 bins that the core puts out, in natural order, and whether the core raises
OVFLOW_FLAG for the frame. The model matches the core's output bit for bit; CoreIP/stream_capture holds the capture of the core that proves it
(CoreIP/test/test_corefft_stream.py compares the two).

The core is a pipeline of four radix-2^2 sections, each with two radix-2 butterflies, a rotation by -j, and (in the first three) a multiplication by 18-bit
twiddle factors; the last section multiplies by 1. Each section works on groups of M = 256 / 4**s samples, which arrive in time order. For each n below
M/4, the four samples x0..x3 at n, n + M/4, n + M/2 and n + 3M/4 give four results without any rounding:

    u0 = x0 + x2    u1 = x1 + x3    u2 = x0 - x2    u3 = x1 - x3
    u3 = -j u3 (forward) or +j u3 (inverse)
    o0 = u0 + u1    o2 = u0 - u1    o1 = u2 + u3    o3 = u2 - u3

and leave in the order o0, o2, o1, o3, one quarter of the group each. The core then multiplies each result by the twiddle
W = exp(-2 pi j k n / M) (conjugated for the inverse), where k is the index of the result (0, 2, 1, 3 for the four quarters), as an 18-bit value
round(cos or sin * 131071). The product is cut back to 16 bits by the section's scale field (3, 2, 2 and 2 for the sections; the core is generated with a
scale schedule of 171): the product is shifted right by 16 bits (floor), then by `field` more bits, and rounded half up on the last bit; the bits above the 16 that
the field keeps are dropped, which wraps a value that does not fit and raises the core's overflow flag. The output is the transform divided by 2**9.
"""

from __future__ import annotations

import numpy as np

N_POINTS = 256
N_SECTIONS = 4

#: The scale field of each section (SCALE_SCH = 171, two bits for each section, section 0 in the lowest bits).
SCALE_FIELDS = (3, 2, 2, 2)

#: Twiddle values are round(cos or sin * TWIDDLE_SCALE), 18 bits wide.
TWIDDLE_SCALE = 131071

#: The order of the four results in a group, as the index k of the transform that each carries: the quarters hold o0, o2, o1 and o3.
RESULT_ORDER = (0, 2, 1, 3)


def _twiddle_table(group: int):
    """The (re, im) twiddles of a section with groups of `group` samples, for each position in the group (forward direction)."""
    quarter = group // 4
    pos = np.arange(group)
    k = np.array(RESULT_ORDER)[pos // quarter]
    n = pos % quarter
    angle = -2.0 * np.pi * k * n / group
    return np.round(np.cos(angle) * TWIDDLE_SCALE).astype(np.int64), np.round(np.sin(angle) * TWIDDLE_SCALE).astype(np.int64)


def _final_position_to_bin() -> np.ndarray:
    """The bin that each position of the last section's output holds: the digits j0..j3 of the position (base 4) give k(j0) + 4 k(j1) + 16 k(j2) + 64 k(j3)."""
    out = np.zeros(N_POINTS, dtype=np.int64)
    for p in range(N_POINTS):
        digits = [(p >> (6 - 2 * s)) & 3 for s in range(N_SECTIONS)]
        out[p] = sum(RESULT_ORDER[d] << (2 * s) for s, d in enumerate(digits))
    return out


_POSITION_TO_BIN = _final_position_to_bin()
_TWIDDLES = [_twiddle_table(N_POINTS >> (2 * s)) for s in range(N_SECTIONS - 1)]


def _as_samples(x, name: str) -> np.ndarray:
    arr = np.asarray(x)
    if arr.shape != (N_POINTS,):
        raise ValueError(f"{name} must have shape ({N_POINTS},), got {arr.shape}")
    arr = arr.astype(np.int64)
    if arr.min() < -32768 or arr.max() > 32767:
        raise ValueError(f"{name} has values outside the int16 range")
    return arr


def _wrap(value: np.ndarray, bits: int) -> np.ndarray:
    """Two's complement of the low `bits` bits of value."""
    mask = (1 << bits) - 1
    v = value & mask
    return np.where(v >> (bits - 1), v - (1 << bits), v)


def _cut(product_re, product_im, field: int):
    """The section's cut of a product (the exact complex product, 18-bit data times 18-bit twiddle) back to 16 bits.

    Returns (re, im, overflow), where overflow is an array of bool that is True where a component lost a significant bit."""
    out = []
    ov = np.zeros(product_re.shape, dtype=bool)
    for p in (product_re, product_im):
        h = p >> 16                                   # a 20-bit value
        sel = (h >> field) & 0x1FFFF                  # 17 bits
        rounded = ((sel + 1) & 0x1FFFF) >> 1          # the add wraps in 17 bits
        out.append(_wrap(rounded, 16))
        # Bits [19 : 16 + field] of h must all be equal for the value to fit (field 3 drops nothing).
        if field < 3:
            above = h >> (16 + field)                 # sign-extended bits [19 : 16 + field]: all equal means 0 or -1
            ov |= (above != 0) & (above != -1)
    return out[0], out[1], ov


def transform(re, im=None, inverse: bool = False):
    """Return (bins_re_i16[256], bins_im_i16[256], overflow) for one frame.

    overflow is True when any section dropped a significant bit, which is when the core raises OVFLOW_FLAG for the frame (see overflow_detail() for where).
    im defaults to all zeros."""
    bins_re, bins_im, ov = overflow_detail(re, im, inverse)
    return bins_re, bins_im, bool(ov.any())


def overflow_detail(re, im=None, inverse: bool = False):
    """Like transform(), but the third result is a bool array of shape (4, 256): which element of each section's output (in the section's output order) overflowed."""
    x_re = _as_samples(re, "re")
    x_im = _as_samples(np.zeros(N_POINTS) if im is None else im, "im")
    ov_all = np.zeros((N_SECTIONS, N_POINTS), dtype=bool)

    for s in range(N_SECTIONS):
        group = N_POINTS >> (2 * s)
        quarter = group // 4
        groups = N_POINTS // group
        r = x_re.reshape(groups, 4, quarter)
        i = x_im.reshape(groups, 4, quarter)
        x0r, x1r, x2r, x3r = r[:, 0], r[:, 1], r[:, 2], r[:, 3]
        x0i, x1i, x2i, x3i = i[:, 0], i[:, 1], i[:, 2], i[:, 3]
        u0r, u0i = x0r + x2r, x0i + x2i
        u1r, u1i = x1r + x3r, x1i + x3i
        u2r, u2i = x0r - x2r, x0i - x2i
        u3r, u3i = x1r - x3r, x1i - x3i
        if inverse:
            u3r, u3i = -u3i, u3r        # times +j
        else:
            u3r, u3i = u3i, -u3r        # times -j
        o0r, o0i = u0r + u1r, u0i + u1i
        o2r, o2i = u0r - u1r, u0i - u1i
        o1r, o1i = u2r + u3r, u2i + u3i
        o3r, o3i = u2r - u3r, u2i - u3i
        y_re = np.stack([o0r, o2r, o1r, o3r], axis=1).reshape(N_POINTS)
        y_im = np.stack([o0i, o2i, o1i, o3i], axis=1).reshape(N_POINTS)

        if s < N_SECTIONS - 1:
            t_re = np.tile(_TWIDDLES[s][0], groups)
            t_im = np.tile(_TWIDDLES[s][1], groups)
            if inverse:
                t_im = -t_im
            p_re = y_re * t_re - y_im * t_im
            p_im = y_im * t_re + y_re * t_im
        else:
            p_re, p_im = y_re << 17, y_im << 17      # the last section multiplies by 1.0 (2**17)
        x_re, x_im, ov = _cut(p_re, p_im, SCALE_FIELDS[s])
        ov_all[s] = ov

    bins_re = np.zeros(N_POINTS, dtype=np.int64)
    bins_im = np.zeros(N_POINTS, dtype=np.int64)
    bins_re[_POSITION_TO_BIN] = x_re
    bins_im[_POSITION_TO_BIN] = x_im
    return bins_re.astype(np.int16), bins_im.astype(np.int16), ov_all

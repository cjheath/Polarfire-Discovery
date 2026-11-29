"""Writes stim.txt, the script of pin values that stream_capture_tb.sv plays on Microchip's streaming CoreFFT (COREFFT_S0).

    python gen_corpus.py build/stim.txt

The corpus is a list of segments. A segment is a timeline of clocks (one dict of pin values for each clock), and a "W" line between two segments waits for
RFS, because the core takes a while after a reset to load its twiddle tables. Inside a segment, frames are placed by the clock of their START: the first
sample is on the next clock, and 256 samples follow one a clock. Frames may overlap START with the last sample of the frame before.
"""

import sys

import numpy as np

N = 256
rng = np.random.default_rng(20261129)


def clock(**kw):
    c = dict(start=0, clken=1, inv=0, ngrst=1, refresh=0, rst=0, re=0, im=0)
    c.update(kw)
    return c


JUNK = "zero"   # what the data pins carry when no frame sample is on them: "zero", "hold" (the last sample, as the DSP port's FIFO does) or "random"


class Timeline:
    def __init__(self, length):
        self.c = [clock() for _ in range(length)]
        self.sample = [False] * length

    def frame(self, at, inverse, re, im, data_offset=1, inverse_after=None):
        """START at clock `at`, samples from clock at + data_offset. inverse_after: the INVERSE pin during the samples (default: as at START)."""
        self.c[at]["start"] = 1
        self.c[at]["inv"] = inverse
        hold = inverse if inverse_after is None else inverse_after
        for i in range(N):
            k = at + data_offset + i
            self.c[k]["re"] = int(re[i]) & 0xFFFF
            self.c[k]["im"] = int(im[i]) & 0xFFFF
            self.sample[k] = True
            if k != at:
                self.c[k]["inv"] = hold
        return at + data_offset + N - 1   # the clock of the last sample

    def set(self, at, **kw):
        self.c[at].update(kw)


def lines(tl):
    """Script lines for a timeline: C lines, with runs of idle clocks compressed to an I line."""
    if JUNK != "zero":
        last = (0, 0)
        for k, c in enumerate(tl.c):
            if tl.sample[k]:
                last = (c["re"], c["im"])
            elif JUNK == "hold":
                c["re"], c["im"] = last
            else:
                c["re"], c["im"] = int(rng.integers(0, 65536)), int(rng.integers(0, 65536))
    out = []
    idle = 0
    for c in tl.c:
        if c == clock():
            idle += 1
            continue
        if idle:
            out.append(f"I {idle}")
            idle = 0
        out.append("C %x %x %x %x %x %x %04x %04x" % (c["start"], c["clken"], c["inv"], c["ngrst"], c["refresh"], c["rst"], c["re"], c["im"]))
    if idle:
        out.append(f"I {idle}")
    return out


def i16(x):
    return np.clip(np.round(x), -32768, 32767).astype(np.int64)


def tone(k, amp, phase=0.0):
    n = np.arange(N)
    z = amp * np.exp(1j * (2 * np.pi * k * n / N + phase))
    return i16(z.real), i16(z.imag)


def corpus_frames():
    """(name, inverse, re, im) for the single frames, forward and inverse."""
    fr = []
    z = np.zeros(N, dtype=np.int64)
    fr.append(("zeros", 0, z, z))
    for v in (1, 1000, -1000, 32767, -32768, 8191, 8192, -8192, 16383, 16384, -16384, 16385):
        fr.append((f"dc_re_{v}", 0, np.full(N, v), z))
    for v in (1000, 32767, -32768, 23170, -23170):
        fr.append((f"dc_cplx_{v}", 0, np.full(N, v), np.full(N, v)))
        fr.append((f"dc_cplx_conj_{v}", 0, np.full(N, v), np.full(N, -v)))
    for pos in (0, 1, 2, 3, 63, 64, 127, 128, 129, 192, 254, 255):
        for amp in (32767, -32768, 1000):
            x = np.zeros(N, dtype=np.int64)
            x[pos] = amp
            fr.append((f"impulse_{pos}_{amp}", 0, x, z))
    x = np.zeros(N, dtype=np.int64); y = np.zeros(N, dtype=np.int64)
    x[5] = 32767; y[5] = 32767
    fr.append(("impulse_cplx", 0, x, y))
    for k in (0, 1, 2, 5, 17, 64, 100, 127, 128, 129, 200, 255):
        for amp in (32767, 20000, 4000, 100):
            re, im = tone(k, amp)
            fr.append((f"tone_{k}_{amp}", 0, re, im))
    for k, k2 in ((3, 77), (10, 11), (64, 192), (1, 255), (30, 130)):
        re1, im1 = tone(k, 16000)
        re2, im2 = tone(k2, 16000, 0.7)
        fr.append((f"two_tones_{k}_{k2}", 0, re1 + re2, im1 + im2))
    for k in (1, 7, 100):
        re, im = tone(k, 32767, np.pi / 4)
        fr.append((f"tone_{k}_45deg", 0, re, im))
    alt = np.where(np.arange(N) % 2 == 0, 32767, -32768)
    fr.append(("alternating", 0, alt, z))
    fr.append(("alternating_cplx", 0, alt, alt))
    fr.append(("alternating_cplx_conj", 0, alt, -alt - 1))
    fr.append(("squarewave_8", 0, np.where((np.arange(N) // 8) % 2 == 0, 32767, -32768), z))
    for amp, count in ((32767, 24), (16000, 12), (4000, 8), (1000, 8), (100, 6), (8, 4), (1, 3)):
        for j in range(count):
            re = rng.integers(-amp - (1 if amp == 32767 else 0), amp + 1, N)
            im = rng.integers(-amp - (1 if amp == 32767 else 0), amp + 1, N)
            fr.append((f"random_{amp}_{j}", 0, re, im))
    for j in range(6):
        fr.append((f"random_real_{j}", 0, rng.integers(-32768, 32768, N), z))
        fr.append((f"random_imag_{j}", 0, z, rng.integers(-32768, 32768, N)))
    for j in range(8):   # saturated random: every sample at a corner
        fr.append((f"corners_{j}", 0, rng.choice([32767, -32768], N), rng.choice([32767, -32768], N)))
    # frames built to overflow the sections: components at 45 degrees and full scale through the whole chain
    for j in range(6):
        sgn = rng.choice([-1, 1], N)
        fr.append((f"signs_{j}", 0, sgn * 32767, sgn * 32767))
    # forward frames repeated in inverse mode
    base = list(fr)
    for name, inv, re, im in base:
        if name.startswith(("zeros", "impulse_5", "impulse_0", "impulse_128", "dc_re_1000", "dc_cplx_32767", "tone_1_", "tone_127_", "tone_255_", "two_tones",
                            "alternating", "random_32767_0", "random_32767_1", "random_32767_2", "random_32767_3", "random_16000_0", "random_16000_1", "random_4000_0",
                            "random_1000_0", "random_100_0", "random_8_0", "corners_0", "corners_1", "signs_0", "signs_1", "dc_re_32767", "dc_re_-32768",
                            "dc_re_16384", "dc_re_-16384", "impulse_cplx")):
            fr.append((name + "_inv", 1, re, im))
    return fr


def reset_sweep(segs):
    """Resets released in each of the 8 phases of the 25 MHz clock, and with widths of 1 to 3 clocks: the twiddle tables take a time that depends on the phase."""
    for k in range(24):
        segs.append(lines(Timeline(k % 8)))
        tl = Timeline(10)
        for j in range(1 + k // 8):
            tl.set(j, ngrst=0)
        segs.append(lines(tl))
        segs.append(["W"])


def junk_demo(segs):
    """A small corpus for the repository: frames of several kinds with random data on the pins between samples, alone, back to back and with gaps of 44 and 144 clocks."""
    frames = corpus_frames()
    pick = [f for f in frames if f[0] in ("zeros", "dc_re_32767", "impulse_cplx", "impulse_128_32767", "tone_17_20000", "two_tones_3_77", "alternating_cplx", "corners_0",
                                           "random_32767_0", "random_32767_1", "random_1000_0", "random_8_0", "signs_0", "random_32767_0_inv", "tone_127_32767_inv",
                                           "random_16000_0_inv")]
    tl = Timeline(40 + len(pick) * 1000 + 800)
    t = 20
    for name, inv, re, im in pick:
        tl.frame(t, inv, re, im)
        t += 1000
    segs.append(lines(tl))
    for spacing in (256, 300, 400):
        tl = Timeline(10 + 6 * spacing + 1200)
        t = 10
        for j in range(6):
            tl.frame(t, j & 1, rng.integers(-32768, 32768, N), rng.integers(-32768, 32768, N))
            t += spacing
        segs.append(lines(tl))


def build(short=False, mode=""):
    segs = []   # lists of script lines; "W" lines separate segments that need a reset's table load

    # 0. Reset, wait for the twiddle tables.
    tl = Timeline(40)
    for k in range(0, 20):
        tl.set(k, ngrst=0)
    segs.append(lines(tl))
    segs.append(["W"])

    if mode == "resets":
        reset_sweep(segs)
        return finish(segs), 0
    if mode == "junkdemo":
        junk_demo(segs)
        return finish(segs), 0

    # 1. The single frames, each started 40 clocks after the previous output frame ended, so frames never overlap (gap 1000).
    frames = corpus_frames()
    if mode == "std":
        frames = frames[::3] + [f for f in frames[1::3] if f[1] == 1][:12]   # the standard corpus: every third frame, and some inverse ones
    GAP = 1000
    tl = Timeline(40 + len(frames) * GAP + 800)
    t = 20
    for name, inv, re, im in frames:
        tl.frame(t, inv, re, im)
        t += GAP
    segs.append(lines(tl))
    seg1_frames = len(frames)

    # 2. Back to back: START spaced 256 apart (the fastest the core accepts), forward, with different content.
    for spacing in (256, 257, 258, 263, 300, 512):
        tl = Timeline(10 + 8 * spacing + 1200)
        t = 10
        for j in range(8):
            re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
            tl.frame(t, 0, re, im)
            t += spacing
        segs.append(lines(tl))
    if short:
        out = []
        for s in segs:
            out.extend(s)
        out.append("I 2000")
        out.append("END")
        return out, seg1_frames
    # 2b. Spacing 255 and 128 (too early: the core ignores an untimely START), then a good frame.
    for spacing in (255, 254, 253, 128, 1):
        tl = Timeline(10 + 4 * 600 + 1200)
        re0, im0 = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10, 0, re0, im0)
        re1, im1 = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        if 10 + spacing + N + 1 < len(tl.c):
            # the early frame: only its START pin and its data matter, written without clobbering the first frame's data
            tl.c[10 + spacing]["start"] = 1
        re2, im2 = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10 + 1500, 0, re2, im2)
        segs.append(lines(tl))

    # 3. Alternating forward and inverse back to back (INVERSE is latched at START).
    tl = Timeline(10 + 10 * 256 + 1500)
    t = 10
    for j in range(10):
        re, im = rng.integers(-5000, 5000, N), rng.integers(-5000, 5000, N)
        tl.frame(t, j & 1, re, im)
        t += 256
    segs.append(lines(tl))
    # 3b. INVERSE changes after START: the frame keeps the mode it started with.
    tl = Timeline(10 + 4 * 1200)
    t = 10
    for j in range(4):
        re, im = rng.integers(-5000, 5000, N), rng.integers(-5000, 5000, N)
        tl.frame(t, j & 1, re, im, inverse_after=1 - (j & 1))
        t += 1200
    segs.append(lines(tl))

    # 4. Overflow neighbours: a normal frame, an overflowing frame, normal frames, spaced 256 (the flag must follow its own frame).
    tl = Timeline(10 + 12 * 256 + 1500)
    t = 10
    for j in range(12):
        if j in (3, 4, 8):
            sgn = rng.choice([-1, 1], N)
            re, im = sgn * 32767, sgn * 32767
        else:
            re, im = rng.integers(-1000, 1000, N), rng.integers(-1000, 1000, N)
        tl.frame(t, 0, re, im)
        t += 256
    segs.append(lines(tl))

    # 5. Data alignment: the samples start at the START clock, and two clocks after it (the core wants one clock).
    for off in (0, 2, 3):
        tl = Timeline(2000)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10, 0, re, im, data_offset=off)
        segs.append(lines(tl))

    # 6. RST (synchronous reset input) in the middle of a frame, during the output, and between frames; then a good frame.
    for rst_at in (100, 255, 300, 500, 700, 1100):
        tl = Timeline(10 + 2600)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10, 0, re, im)
        tl.set(10 + rst_at, rst=1)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10 + 1500, 0, re, im)
        segs.append(lines(tl))
    # 6b. Two-clock RST.
    tl = Timeline(10 + 2600)
    re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
    tl.frame(10, 0, re, im)
    tl.set(10 + 200, rst=1)
    tl.set(10 + 201, rst=1)
    re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
    tl.frame(10 + 1500, 0, re, im)
    segs.append(lines(tl))

    # 7. NGRST low in the middle of a frame, during the output, and after: each needs the twiddle tables again (W), then a good frame.
    for ng_at, width in ((100, 8), (300, 8), (600, 8), (1100, 8), (300, 1), (300, 2), (300, 30)):
        tl = Timeline(10 + 1800)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10, 0, re, im)
        for k in range(width):
            tl.set(10 + ng_at + k, ngrst=0)
        segs.append(lines(tl))
        segs.append(["W"])
        tl = Timeline(1500)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(30, 0, re, im)
        segs.append(lines(tl))

    # 8. REFRESH pulse (the twiddle tables load again) between frames, then a frame at once and after the RFS.
    tl = Timeline(400)
    tl.set(20, refresh=1)
    segs.append(lines(tl))
    segs.append(["W"])
    tl = Timeline(1500)
    re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
    tl.frame(30, 0, re, im)
    segs.append(lines(tl))

    # 9. CLKEN low: for 5 clocks in the middle of the input, in the middle of the output, and for 300 clocks between frames.
    for lo_at, width in ((100, 5), (600, 5), (1100, 3), (260, 300)):
        tl = Timeline(10 + 2200)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10, 0, re, im)
        for k in range(width):
            tl.set(10 + lo_at + k, clken=0)
        re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
        tl.frame(10 + 1500, 0, re, im)
        segs.append(lines(tl))

    # 10. Reset by NGRST, then a frame as soon as RFS rises (the segment starts with the wait).
    segs.append(["W"])
    tl = Timeline(40)
    for k in range(5):
        tl.set(k, ngrst=0)
    segs.append(lines(tl))
    segs.append(["W"])
    tl = Timeline(1500)
    re, im = rng.integers(-3000, 3000, N), rng.integers(-3000, 3000, N)
    tl.frame(0, 0, re, im)
    segs.append(lines(tl))

    return finish(segs), seg1_frames


def finish(segs):
    out = []
    for s in segs:
        out.extend(s)
    out.append("I 2000")
    out.append("END")
    return out


if __name__ == "__main__":
    # usage: gen_corpus.py out.txt [zero|hold|random] [short|resets|junkdemo|std]   ("short" stops after the back-to-back groups, "resets" is the reset-phase sweep, "junkdemo" a small corpus with junk on the pins, "std" the corpus with every third single frame)
    if len(sys.argv) > 2:
        JUNK = sys.argv[2]
    text, nframes = build(short="short" in sys.argv[3:], mode=next((m for m in ("resets", "junkdemo", "std") if m in sys.argv[3:]), ""))
    with open(sys.argv[1], "w") as f:
        f.write("\n".join(text) + "\n")
    # The names of the single frames, in order, for the analysis.
    names = [name for name, _, _, _ in corpus_frames()]
    with open(sys.argv[1] + ".names", "w") as f:
        f.write("\n".join(names) + "\n")
    print(f"{len(text)} script lines, {nframes} single frames")

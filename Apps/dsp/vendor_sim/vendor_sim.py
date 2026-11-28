#!/usr/bin/env python3
"""Writes the script of bus accesses for vendor_sim_tb.sv, and checks what the testbench logged.

    python3 vendor_sim.py commands dsp_cmds.txt --inplace     (or --stream)
    python3 vendor_sim.py compare dsp_out.txt --inplace       (or --stream)

The testbench runs PFSOC_DSP_SHARED_TOP with Microchip's cores. The script loads two FIR designs and streams samples through each, and
it streams three frames through the FFT. With --stream the script instead tests the streaming FFT (frames queued together, an inverse
transform, and a flush in the middle of a frame), and `compare` checks its bins against a floating-point FFT. `compare` does not assume the alignment that Apps/dsp/dsp.hpp documents: it searches for the
delay of the FIR's results and the rotation of the FFT's bins, and reports what it found next to what dsp.hpp says. It also reports the
cores' handshake timing from the logged events. The exit status is 0 when the cores behave as dsp.hpp says.
"""

from __future__ import annotations

import pathlib
import sys

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "CoreIP" / "model"))
sys.path.insert(0, str(ROOT / "AN5165.py" / "driver"))
sys.path.insert(0, str(ROOT / "Apps" / "dsp" / "tools"))

import corefft  # noqa: E402
import export_vectors  # noqa: E402
from an5165 import dsp  # noqa: E402

# Byte offsets in the window of dsp_access.sv.
OWNER, ID, VERSION, CLOCK, DEPTH, CAPS, UPTIME, FFT_COMPUTE = 0x0C, 0x00, 0x04, 0x08, 0x14, 0x18, 0x1C, 0x20
FIR_CONTROL, FIR_STATUS, FIR_OUT_LEVEL, FIR_COEF, FIR_SAMPLE, FIR_RESULT, FIR_IRQ = 0x40, 0x44, 0x4C, 0x54, 0x58, 0x5C, 0x60
FFT_CONTROL, FFT_STATUS, FFT_OUT_LEVEL, FFT_FRAMES, FFT_SAMPLE, FFT_RESULT = 0x80, 0x84, 0x8C, 0x90, 0x94, 0x98
RUN, FLUSH, APPLY = 1, 2, 4
SF_CONTROL, SF_STATUS, SF_IN_LEVEL, SF_OUT_LEVEL, SF_FRAMES, SF_SAMPLE, SF_RESULT, SF_IRQ, SF_IN_FLIGHT = 0xC0, 0xC4, 0xC8, 0xCC, 0xD0, 0xD4, 0xD8, 0xDC, 0xEC
SF_SCALE = 512         # the streaming core divides by 512 in all (the STAGE_n of COREFFT_S0.tcl)
SF_TOLERANCE = 6       # least significant bits of error that the core's rounding may cause
FIR_SAMPLES = 900
FRAME_COUNT = 3
FRAME_INDEXES = (15, 135, 150)    # golden windows with a full-range signal, so that a rotation of the bins shows
SETTLED = 200      # the first results depend on what the filter held before
FIR_LATENCY = 39   # samples that enter before the first result


def fir_cases():
    cases = export_vectors.fir_cases()
    return [(cases[4][0], cases[4][1][:FIR_SAMPLES]), (cases[2][0], cases[2][1][:FIR_SAMPLES])]   # impulse, then the band-pass design


def fft_frames():
    golden = np.load(ROOT / "CoreIP" / "test" / "data" / "corefft_golden.npz")
    return [np.asarray(w, dtype=np.int16) for w in golden["window"][list(FRAME_INDEXES)]]


def stream_frame(seed: int) -> np.ndarray:
    """256 complex samples of a few thousand counts, for the streaming FFT."""
    rng = np.random.default_rng(seed)
    return rng.integers(-8000, 8000, 256) + 1j * rng.integers(-8000, 8000, 256)


def stream_push(frames) -> list[str]:
    return [f"W {SF_SAMPLE:02x} {((int(s.imag) & 0xFFFF) << 16 | (int(s.real) & 0xFFFF)):x}" for f in frames for s in f]


def stream_commands() -> list[str]:
    out = [f"W {SF_CONTROL:02x} 1"] + stream_push([stream_frame(1), stream_frame(2), stream_frame(3)])
    out += ["WAIT 6000", f"R {SF_STATUS:02x}", f"R {SF_FRAMES:02x}", f"R {SF_IN_FLIGHT:02x}", f"DRAIN {SF_OUT_LEVEL:02x} {SF_RESULT:02x} sf1", f"R {SF_IRQ:02x}"]
    # An inverse transform of one frame.
    out += [f"W {SF_CONTROL:02x} 5"] + stream_push([stream_frame(4)]) + ["WAIT 3000", f"DRAIN {SF_OUT_LEVEL:02x} {SF_RESULT:02x} sfi", f"W {SF_CONTROL:02x} 0"]
    # A flush that hits a frame while it goes into the core: 300 samples queued, the first 256 start, then FLUSH.
    out += stream_push([stream_frame(5)]) + stream_push([stream_frame(6)[:44]])
    out += [f"W {SF_CONTROL:02x} 1", f"W {SF_CONTROL:02x} 2", "WAIT 4000", f"R {SF_IN_FLIGHT:02x}", f"R {SF_STATUS:02x}", f"DRAIN {SF_OUT_LEVEL:02x} {SF_RESULT:02x} sfa"]
    out += [f"W {SF_CONTROL:02x} 1"] + stream_push([stream_frame(7), stream_frame(8)]) + ["WAIT 6000", f"DRAIN {SF_OUT_LEVEL:02x} {SF_RESULT:02x} sf2", f"R {SF_FRAMES:02x}"]
    # Three frames queued before RUN start at the core's own pace, one frame right after the other.
    out += [f"W {SF_CONTROL:02x} 0"] + stream_push([stream_frame(9), stream_frame(10), stream_frame(11)])
    out += [f"W {SF_CONTROL:02x} 1", "WAIT 6000", f"DRAIN {SF_OUT_LEVEL:02x} {SF_RESULT:02x} sf3"]
    return out


def demo_case():
    coefficients, samples = export_vectors.fir_cases()[2]
    return coefficients, np.asarray(samples[:1024], dtype=np.int16)


def word_bytes(word: int) -> list[str]:
    return [f"U {(int(word) >> 8) & 0xFF:02x}", f"U {int(word) & 0xFF:02x}"]


def demo_commands() -> list[str]:
    """Hand the cores back to the demo's logic, then play its UART protocol: connect, and one run."""
    coefficients, samples = demo_case()
    out = [f"W {OWNER:02x} 0", "WAIT 300", "UCLEAR", "U 39", "UWAIT 1 20000", "UDRAIN conn", "UCLEAR", "U 68"]
    for c in coefficients:
        out += word_bytes(c)
    for s in samples:
        out += word_bytes(s)
    out += ["UWAIT 3075 4000000", "UDRAIN demo", f"R {OWNER:02x}"]
    return out


# Gapped feeds of the band-pass design: (name, bus clocks to wait after each sample, samples queued before RUN). A CPU feeds the FIR like this;
# the first two cases feed it with no gaps.
GAP_VARIANTS = [("gapA", 0, 0), ("gapB", 4, 0), ("gapC", 40, 0), ("gapMix", 4, 300)]


def gap_commands() -> list[str]:
    coefficients, samples = fir_cases()[1]
    out = []
    for name, wait, burst in GAP_VARIANTS:
        out += [f"W {OWNER:02x} 0", "WAIT 50", f"W {OWNER:02x} 1", "WAIT 50", f"W {FIR_CONTROL:02x} {FLUSH:x}", "WAIT 50", f"W {FIR_CONTROL:02x} 0", "WAIT 50", f"W {FIR_IRQ:02x} 30"]
        out += [f"W {FIR_COEF:02x} {int(coefficients[i]) & 0xFFFF:x}" for i in range(63, -1, -1)]
        out += [f"W {FIR_CONTROL:02x} {APPLY:x}", "WAIT 3000", f"W {FIR_IRQ:02x} 30"]
        out += [f"W {FIR_SAMPLE:02x} {int(s) & 0xFFFF:x}" for s in samples[:burst]]
        out += [f"W {FIR_CONTROL:02x} {RUN:x}"]
        for s in samples[burst:]:
            out += [f"W {FIR_SAMPLE:02x} {int(s) & 0xFFFF:x}"] + ([f"WAIT {wait}"] if wait else [])
        out += ["WAIT 4000", f"DRAIN {FIR_OUT_LEVEL:02x} {FIR_RESULT:02x} {name}", f"W {FIR_CONTROL:02x} 0"]
    # Again with the coefficients that are in force, and no coefficient load: does the fill of 39 samples start again?
    out += [f"W {FIR_CONTROL:02x} {FLUSH:x}", "WAIT 50", f"W {FIR_CONTROL:02x} 0", "WAIT 50"]
    out += [f"W {FIR_SAMPLE:02x} {int(s) & 0xFFFF:x}" for s in samples[:200]]
    out += [f"W {FIR_CONTROL:02x} {RUN:x}", "WAIT 2000", f"DRAIN {FIR_OUT_LEVEL:02x} {FIR_RESULT:02x} noload", f"W {FIR_CONTROL:02x} 0"]
    # And after the cores are reset (an owner change) without a coefficient load.
    out += [f"W {OWNER:02x} 0", "WAIT 50", f"W {OWNER:02x} 1", "WAIT 50", f"W {FIR_CONTROL:02x} {FLUSH:x}", "WAIT 50", f"W {FIR_CONTROL:02x} 0", "WAIT 50"]
    out += [f"W {FIR_SAMPLE:02x} {int(s) & 0xFFFF:x}" for s in samples[:200]]
    out += [f"W {FIR_CONTROL:02x} {RUN:x}", "WAIT 2000", f"DRAIN {FIR_OUT_LEVEL:02x} {FIR_RESULT:02x} afterreset", f"W {FIR_CONTROL:02x} 0"]
    return out


def commands(mode: str) -> list[str]:
    out = [f"W {OWNER:02x} 1"]
    out += [f"R {r:02x}" for r in (ID, VERSION, CLOCK, DEPTH, CAPS, OWNER)]
    if mode == "stream":
        return out + stream_commands() + ["END"]
    for n, (coefficients, samples) in enumerate(fir_cases()):
        out += [f"W {FIR_CONTROL:02x} {FLUSH:x}", "WAIT 50", f"W {FIR_CONTROL:02x} 0", "WAIT 50", f"W {FIR_IRQ:02x} 30"]
        out += [f"W {FIR_COEF:02x} {int(coefficients[i]) & 0xFFFF:x}" for i in range(63, -1, -1)]
        out += [f"W {FIR_CONTROL:02x} {APPLY:x}", "WAIT 3000", f"R {FIR_IRQ:02x}", f"W {FIR_IRQ:02x} 30"]
        out += [f"W {FIR_SAMPLE:02x} {int(s) & 0xFFFF:x}" for s in samples]
        out += [f"W {FIR_CONTROL:02x} {RUN:x}", "WAIT 4000", f"R {FIR_STATUS:02x}", f"DRAIN {FIR_OUT_LEVEL:02x} {FIR_RESULT:02x} fir{n}"]
    out += [f"W {FIR_CONTROL:02x} 0"]
    out += gap_commands()
    out += [f"W {FFT_CONTROL:02x} {RUN:x}"]
    for window in fft_frames():
        out += [f"W {FFT_SAMPLE:02x} {int(s) & 0xFFFF:x}" for s in window]
    out += ["WAIT 6000", f"R {FFT_STATUS:02x}", f"R {FFT_FRAMES:02x}", f"R {FFT_COMPUTE:02x}", f"R {UPTIME:02x}",
            f"DRAIN {FFT_OUT_LEVEL:02x} {FFT_RESULT:02x} fft", f"R {UPTIME:02x}"]
    out += demo_commands()
    if mode == "both":
        out += [f"W {OWNER:02x} 1", "WAIT 300"] + stream_commands()
    out += ["END"]
    return out


def parse(path: pathlib.Path):
    registers, levels, data, events, errors = [], {}, {}, [], []
    for line in path.read_text().splitlines():
        f = line.split()
        if not f:
            continue
        if f[0] == "R":
            registers.append((int(f[1], 16), int(f[2], 16)))
        elif f[0] == "L":
            levels[f[1]] = int(f[2])
        elif f[0] == "D":
            data.setdefault(f[1], []).append(int(f[2], 16))
        elif f[0] == "E":
            events.append((f[1], int(f[2]), f[3]))
        elif f[0] == "B":
            data.setdefault("B:" + f[1], []).append(int(f[2], 16))
        elif f[0] == "T":
            data.setdefault("T", []).append(int(f[1]))
        elif f[0] == "X":
            errors.append(int(f[1], 16))
    return registers, levels, data, events, errors


def s16(v: int) -> int:
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def fir_expected(coefficients, samples, delay: int) -> np.ndarray:
    kernel = dsp.full_kernel(np.asarray(coefficients, dtype=np.int64))
    full = np.convolve(np.asarray(samples, dtype=np.int64), kernel)
    n = len(samples)
    delayed = np.zeros(n, dtype=np.int64)
    if delay >= 0:
        delayed[delay:] = full[:n - delay]
    else:
        delayed[:n + delay] = full[-delay:n]
    return (((np.right_shift(delayed, dsp.FIRO_SHIFT) + 32768) & 0xFFFF) - 32768).astype(np.int64)


def compare(path: pathlib.Path, mode: str) -> int:
    stream = mode != "inplace"
    inplace = mode != "stream"
    registers, levels, data, events, errors = parse(path)
    bad = 0

    def check(ok: bool, text: str) -> None:
        nonlocal bad
        print(("ok    " if ok else "FAIL  ") + text)
        bad += 0 if ok else 1

    values = [v for _, v in registers]
    check(len(values) >= 6 and values[0] == 0x44535031, f"ID reads {values[0]:#x}" if values else "no register reads")
    check(not errors, f"no bus errors (saw {len(errors)})")
    if inplace:
        irq = [v for a, v in registers if a == FIR_IRQ]
        check(all(v & 0x20 and not v & 0x10 for v in irq) and len(irq) == 2, f"FIR coefficient loads finished without error (IRQ_STATUS {[hex(v) for v in irq]})")

        for n, (coefficients, samples) in enumerate(fir_cases()):
            results = np.array([s16(v) for v in data.get(f"fir{n}", [])], dtype=np.int64)
            check(len(results) == len(samples) - FIR_LATENCY, f"FIR case {n}: {len(results)} results for {len(samples)} samples (dsp.hpp says {len(samples)} - {FIR_LATENCY})")
            found = None
            for delay in range(-8, 130):
                expected = fir_expected(coefficients, samples, delay)[:len(results)]
                if len(results) == len(samples) - FIR_LATENCY and np.array_equal(results[SETTLED:], expected[SETTLED:]):
                    found = (found or []) + [delay]
            check(found is not None and 0 in found, f"FIR case {n}: result j is the convolution's output j: delays found {found} (0 is right; a periodic signal also matches at its other multiples)")

        coefficients, samples = fir_cases()[1]
        for name, wait, burst in GAP_VARIANTS:
            results = np.array([s16(v) for v in data.get(name, [])], dtype=np.int64)
            check(len(results) == len(samples) - FIR_LATENCY, f"FIR {name}: {len(results)} results for {len(samples)} samples")
            if len(results) != len(samples) - FIR_LATENCY:
                continue
            expected = {d: fir_expected(coefficients, samples, d) for d in range(-8, 130)}
            windows = []
            for lo in range(SETTLED, len(results) - 100 + 1, 100):
                windows.append([d for d in range(-8, 60) if np.array_equal(results[lo:lo + 100], expected[d][lo:lo + 100])])
            check(all(0 in w for w in windows), f"FIR {name} (wait {wait} bus clocks per sample, {burst} samples queued before RUN): every 100-result window from {SETTLED} matches with delay 0 {windows}")

        print(f"info  FIR with no coefficient load: 200 samples gave {len(data.get('noload', []))} results (200 - {FIR_LATENCY} = {200 - FIR_LATENCY} if the fill starts again, 200 if not)")
        print(f"info  FIR after a reset of the cores, no coefficient load: 200 samples gave {len(data.get('afterreset', []))} results")

        bins = data.get("fft", [])
        check(len(bins) == FRAME_COUNT * 256, f"FFT: {len(bins)} bins for {FRAME_COUNT} frames")
        if len(bins) == FRAME_COUNT * 256:
            for k, window in enumerate(fft_frames()):
                re, im, _ = corefft.transform(window)
                got_re = np.array([s16(v) for v in bins[k * 256:(k + 1) * 256]])
                got_im = np.array([s16(v >> 16) for v in bins[k * 256:(k + 1) * 256]])
                rotation = [r for r in range(256) if np.array_equal(got_re, np.roll(re, r)) and np.array_equal(got_im, np.roll(im, r))]
                check(rotation == [0], f"FFT frame {k}: bins match the model with a rotation of {rotation} (dsp.hpp says 0: bin 0 first)")

        compute = [v for a, v in registers if a == FFT_COMPUTE]
        uptime = [v for a, v in registers if a == UPTIME]
        check(len(compute) == 1 and 1000 <= compute[0] <= 1200, f"FFT_COMPUTE reads {compute} cycles (the events below say how many it took)")
        check(len(uptime) == 2 and uptime[1] > uptime[0], f"UPTIME counts ({uptime})")

    # The streaming FFT: bins match a floating-point FFT divided by the core's scale, within the rounding of the core.
    def stream_bins(tag: str) -> np.ndarray:
        words = data.get(tag, [])
        return np.array([complex(s16(v), s16(v >> 16)) for v in words])

    def stream_error(got: np.ndarray, frame: np.ndarray, inverse: bool = False) -> float:
        want = (np.fft.ifft(frame) * 256 if inverse else np.fft.fft(frame)) / SF_SCALE
        return float(max(np.max(np.abs(got.real - want.real)), np.max(np.abs(got.imag - want.imag))))

    if stream:
        got = stream_bins("sf1")
        check(len(got) == 768, f"streaming FFT: {len(got)} bins for 3 frames queued together")
        if len(got) == 768:
            for k in range(3):
                e = stream_error(got[k * 256:(k + 1) * 256], stream_frame(k + 1))
                check(e <= SF_TOLERANCE, f"streaming FFT frame {k}: largest error {e:.1f} counts (limit {SF_TOLERANCE})")
        got = stream_bins("sfi")
        check(len(got) == 256, f"streaming FFT inverse: {len(got)} bins")
        if len(got) == 256:
            e = stream_error(got, stream_frame(4), inverse=True)
            check(e <= SF_TOLERANCE, f"streaming inverse FFT: largest error {e:.1f} counts (limit {SF_TOLERANCE})")
        check(levels.get("sfa") == 0, f"after a flush in the middle of a frame the output FIFO is empty (level {levels.get('sfa')})")
        got = stream_bins("sf2")
        check(len(got) == 512, f"streaming FFT after the flush: {len(got)} bins for 2 frames")
        if len(got) == 512:
            for k, seed in enumerate((7, 8)):
                e = stream_error(got[k * 256:(k + 1) * 256], stream_frame(seed))
                check(e <= SF_TOLERANCE, f"streaming FFT frame {k} after the flush: largest error {e:.1f} counts")

    if stream:
        got = stream_bins("sf3")
        check(len(got) == 768, f"streaming FFT, frames queued before RUN: {len(got)} bins")
        if len(got) == 768:
            for k, seed in enumerate((9, 10, 11)):
                e = stream_error(got[k * 256:(k + 1) * 256], stream_frame(seed))
                check(e <= SF_TOLERANCE, f"streaming FFT gapless frame {k}: largest error {e:.1f} counts")
        starts = [c for n, c, v in events if n == "sfft_start" and v == "1"]
        gaps = [b - a for a, b in zip(starts[-3:], starts[-2:] + [0])][:2] if len(starts) >= 3 else []
        check(len(gaps) == 2 and all(g == 256 for g in gaps), f"gapless frames start {gaps} cycles apart (256 is one frame a clock a sample)")

    if inplace:
        conn = data.get("B:conn", [])
        check(conn == [0x46], f"after software used the cores, the demo answers its connect byte with {[hex(b) for b in conn]} (0x46 is F)")
        raw = data.get("B:demo", [])
        check(len(raw) == 3075 and raw[:3] == [0x61, 0x72, 0x69] and not data.get("T"), f"the demo completes a run: {len(raw)} bytes, header {[hex(b) for b in raw[:3]]}")
        if len(raw) == 3075:
            coefficients, samples = demo_case()
            fir, fft_re, fft_im, _ = dsp.reference_fir_fft(coefficients, samples)
            word = lambda i: s16((raw[3 + 2 * i] << 8) | raw[4 + 2 * i])
            got_fir = np.array([word(i) for i in range(1024)])
            check(np.array_equal(got_fir[SETTLED:], fir[SETTLED:]), "the demo's FIR results match the reference model from result 200 on")
            got_re = np.array([word(1024 + i) for i in range(256)])
            got_im = np.array([word(1280 + i) for i in range(256)])
            check(np.array_equal(got_re, fft_re) and np.array_equal(got_im, fft_im), "the demo's FFT bins match the reference model")
        owner_after = [v for a, v in registers if a == OWNER][-1:]
        check(owner_after == [0], f"OWNER reads {owner_after} after the hand-back")

    # Handshake timing, from the events.
    def times(name: str, value: str) -> list[int]:
        return [c for n, c, v in events if n == name and v == value]

    print("timing (cycles of the 200 MHz clock):")
    for name in ("fft_buf_ready", "fft_out_ready", "fft_out_valid", "fft_in_valid", "fir_in_valid", "fir_out_valid",
                 "sfft_rfs", "sfft_start", "sfft_out_ready", "sfft_out_valid", "sfft_overflow"):
        ups, downs = times(name, "1"), times(name, "0")
        print(f"  {name:14s} rises {ups[:6]}{' ...' if len(ups) > 6 else ''}  falls {downs[:6]}{' ...' if len(downs) > 6 else ''}")
    fi, fo = times("fir_in_valid", "1"), times("fir_out_valid", "1")
    if fi and fo:
        first = [c for c in fo if c > fi[0]]
        if first:
            print(f"  FIR: first input valid at {fi[0]}, first output valid at {first[0]}: latency {first[0] - fi[0]} cycles")
    ready_up, valid_up = times("fft_out_ready", "1"), times("fft_in_valid", "1")
    if ready_up and valid_up:
        print(f"  FFT: first input at {valid_up[0]}, OUTP_READY rises at {ready_up[0]} ({ready_up[0] - valid_up[0]} cycles)")

    print("FAILED" if bad else "all checks passed")
    return 1 if bad else 0


def main() -> int:
    if len(sys.argv) != 4 or sys.argv[1] not in ("commands", "compare") or sys.argv[3] not in ("--inplace", "--stream", "--both"):
        print(__doc__)
        return 2
    path = pathlib.Path(sys.argv[2])
    mode = sys.argv[3][2:]
    if sys.argv[1] == "commands":
        script = commands(mode)
        path.write_text("\n".join(script) + "\n")
        print(f"wrote {path}: {len(script)} commands")
        return 0
    return compare(path, mode)


if __name__ == "__main__":
    raise SystemExit(main())

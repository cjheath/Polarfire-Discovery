"""Reads capture_out.txt (stream_capture_tb.sv's log of Microchip's streaming CoreFFT) and compares it with CoreIP/model/corefft_stream.py.

    python analyze.py build/capture_out.txt [--dump-frames frames.npz]

It prints the timing of the handshake pins from each START, how many frames the model reproduces bit for bit, and what OVFLOW_FLAG does. It exits with status 1
when a frame that the core put out differs from the model.
"""

import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "model"))
import corefft_stream as model  # noqa: E402

N = 256


def load(path):
    import gzip
    rows = []
    with (gzip.open(path, "rt") if str(path).endswith(".gz") else open(path)) as f:
        for line in f:
            p = line.split()
            if len(p) != 15:
                continue
            unknown = any(("x" in x or "z" in x) for x in p[1:])
            vals = [int(x.replace("x", "0").replace("z", "0"), 16) for x in p[1:]]
            rows.append([int(p[0])] + vals + [int(unknown)])
    a = np.array(rows, dtype=np.int64)
    cols = ["cycle", "start", "clken", "inv", "ngrst", "refresh", "rst", "re", "im", "rfs", "ordy", "dv", "ov", "ore", "oim", "unk"]
    d = {c: a[:, k] for k, c in enumerate(cols)}
    for c in ("re", "im", "ore", "oim"):
        v = d[c]
        d[c] = np.where(v >= 32768, v - 65536, v)
    return d


def runs(x):
    """(first, last) index of each run of ones in the 0/1 array x."""
    x = np.asarray(x).astype(np.int8)
    edge = np.diff(np.concatenate([[0], x, [0]]))
    return list(zip(np.where(edge == 1)[0], np.where(edge == -1)[0] - 1))


def main(path):
    d = load(path)
    n = len(d["cycle"])
    print(f"{n} clocks logged")

    # The frames that the core started: a START with the core able to take it (RFS high) in the clock before.
    starts = [t for t in range(1, n) if d["start"][t] and d["clken"][t] and d["ngrst"][t] and not d["rst"][t] and d["rfs"][t]]
    ignored = [t for t in range(1, n) if d["start"][t] and d["clken"][t] and d["ngrst"][t] and not d["rst"][t] and not d["rfs"][t]]
    print(f"{len(starts)} STARTs with RFS high, {len(ignored)} with RFS low")

    # Output frames: runs of DATAO_VALID.
    dv_runs = runs(d["dv"])
    print(f"{len(dv_runs)} runs of DATAO_VALID; lengths {sorted(set(b - a + 1 for a, b in dv_runs))}")
    ordy = [t for t in range(1, n) if d["ordy"][t] and not d["ordy"][t - 1]]
    print(f"{len(ordy)} rising edges of OUTP_READY; widths {sorted(set(b - a + 1 for a, b in runs(d['ordy'])))}")

    # Timing from each accepted START to the next OUTP_READY rise, first DATAO_VALID, and RFS.
    lat_or, lat_dv, rfs_fall, rfs_rise = [], [], [], []
    ordy_arr = np.array(ordy)
    dv_first = np.array([a for a, _ in dv_runs])
    for t in starts:
        k = np.searchsorted(ordy_arr, t)
        if k < len(ordy_arr) and (t + 1500 > ordy_arr[k]):
            lat_or.append(int(ordy_arr[k] - t))
        k = np.searchsorted(dv_first, t)
        if k < len(dv_first) and (t + 1500 > dv_first[k]):
            lat_dv.append(int(dv_first[k] - t))
        # RFS: first clock after t where it is 0 and the next time it is 1
        k = t + 1
        while k < n and d["rfs"][k]:
            k += 1
        j = k
        while j < n and not d["rfs"][j]:
            j += 1
        if k < n and j < n:
            rfs_fall.append(k - t)
            rfs_rise.append(j - t)
    def hist(v):
        u, c = np.unique(v, return_counts=True)
        return dict(zip(u.tolist(), c.tolist()))
    print("START to OUTP_READY (clocks):", hist(lat_or))
    print("START to first DATAO_VALID:", hist(lat_dv))
    print("START to RFS low:", hist(rfs_fall), " START to RFS high again:", hist(rfs_rise))

    # Compare every frame with the model: the samples are the 256 clocks after START, the bins are the 256 clocks that begin 549 clocks after START.
    checked = bad = skipped = 0
    ov_agree = ov_disagree = 0
    first_bad = []
    ov_const_bad = 0
    ov_patterns = {}
    by_spacing = {}
    prev = None
    for t in starts:
        spacing = None if prev is None else t - prev
        prev = t
        a, b = t + 549, t + 549 + N - 1
        if b >= n:
            skipped += 1
            continue
        if not d["dv"][a:b + 1].all():
            skipped += 1
            by_spacing.setdefault(spacing if spacing is not None and spacing < 2000 else "far", [0, 0, 0])[2] += 1
            continue
        inv = int(d["inv"][t])
        re = d["re"][t + 1:t + 1 + N]
        im = d["im"][t + 1:t + 1 + N]
        mre, mim, ov_detail = model.overflow_detail(re, im, bool(inv))
        got_re, got_im = d["ore"][a:b + 1], d["oim"][a:b + 1]
        checked += 1
        same = np.array_equal(got_re, mre) and np.array_equal(got_im, mim)
        key = spacing if spacing is not None and spacing < 2000 else "far"
        by_spacing.setdefault(key, [0, 0, 0])[0 if same else 1] += 1
        if not same:
            bad += 1
            if len(first_bad) < 12:
                wrong = np.nonzero((got_re != mre) | (got_im != mim))[0]
                first_bad.append((t, spacing, inv, len(wrong), wrong[:6].tolist()))
        ovv = d["ov"][a:b + 1]
        if ovv.min() != ovv.max():
            ov_const_bad += 1
        model_ov = bool(ov_detail.any())
        core_ov = bool(ovv.max())
        if model_ov == core_ov:
            ov_agree += 1
        else:
            ov_disagree += 1
        okey = (model_ov, core_ov, tuple(int(x) for x in ov_detail.any(axis=1)))
        ov_patterns[okey] = ov_patterns.get(okey, 0) + 1
    print(f"frames compared: {checked}, bit-exact: {checked - bad}, different: {bad}, not put out as 256 valid clocks at +549: {skipped}")
    print("by spacing from the previous START (bit-exact, different, not put out):", {k: v for k, v in sorted(by_spacing.items(), key=lambda kv: str(kv[0]))})
    for t, spacing, inv, count, where in first_bad:
        print(f"  START at clock {t} (spacing {spacing}) inverse={inv}: {count} bins differ, first at {where}")
    print(f"OVFLOW_FLAG constant during output frame in all but {ov_const_bad} frames; model and core agree on {ov_agree}, disagree on {ov_disagree}")
    for key, c in sorted(ov_patterns.items(), key=lambda kv: -kv[1]):
        print(f"  model overflow {key[0]} core flag {key[1]} model sections {key[2]}: {c} frames")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))

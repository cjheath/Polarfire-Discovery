#!/usr/bin/env python3
"""Headless end-to-end driver for the AN5165 UART protocol.

Examples:
    python cli.py --mock
    python cli.py --port /dev/ttyACM0 --filter lowpass --low 10e6 --high 20e6
    python cli.py --port ftdi://0x1514:0x2008/4 --filter lowpass  # via libusb

--mock runs against an in-process mock FPGA (an5165.mock_fpga), so the
command also works as a hardware-free integration smoke test. Every run,
mock or hardware, compares the result with the software reference model.
"""

from __future__ import annotations

import argparse
import sys

import numpy as np

from an5165 import dsp
from an5165.protocol import N_SAMPLES, AN5165Link, open_serial


def build_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--mock", action="store_true", help="run against an in-process mock FPGA")
    p.add_argument("--port", help="serial port, e.g. /dev/ttyACM0, or a pyftdi URL like "
                   "ftdi://0x1514:0x2008/4 that talks directly via libusb and bypasses the OS "
                   "serial driver (the URL needs the pyftdi package; --mock ignores this option)")
    p.add_argument("--filter", default="lowpass",
                   choices=["lowpass", "highpass", "bandpass", "bandstop"])
    p.add_argument("--window", default="rectangle", choices=list(dsp.WINDOWS),
                   help="window of the filter design: rectangle has the narrowest transition, "
                        "hamming and blackman have a deeper stopband")
    p.add_argument("--fs", type=float, default=dsp.DEFAULT_SAMPLING_HZ, help="sampling frequency, Hz")
    p.add_argument("--low", type=float, default=10e6, help="low cutoff, Hz")
    p.add_argument("--high", type=float, default=20e6,
                   help="high cutoff, Hz (band* filters only)")
    p.add_argument("--f1", type=float, default=5e6, help="test tone 1, Hz")
    p.add_argument("--f2", type=float, default=50e6, help="test tone 2, Hz")
    p.add_argument("--amplitude", type=float, default=0.25,
                   help="test-signal amplitude as a fraction of full scale (0-1)")
    p.add_argument("--verbose", "-v", action="store_true",
                   help="print each protocol step (bytes sent and received) to stderr as it "
                        "happens, which shows how far a run got before an error")
    args = p.parse_args()
    if not args.mock and not args.port:
        p.error("--port is required unless --mock is given")
    return args


def main() -> int:
    args = build_args()

    log = (lambda msg: print(msg, file=sys.stderr)) if args.verbose else None

    coeffs_f = dsp.design_filter(args.filter, args.fs, args.low, args.high, window=args.window)
    samples_f = dsp.generate_signal(args.fs, N_SAMPLES, args.f1, args.f2, args.amplitude)
    coeffs_i16 = dsp.quantize(coeffs_f)
    samples_i16 = dsp.quantize(samples_f)

    if args.mock:
        from an5165.mock_fpga import MockLink

        response_fn = lambda c, s: dsp.reference_fir_fft(c, s)[:3]
        with MockLink(response_fn=response_fn, log=log) as link:
            link.connect()
            fir_out, fft_re, fft_im = link.run(coeffs_i16, samples_i16)
        source = "mock"
    else:
        ser = open_serial(args.port)
        try:
            link = AN5165Link(ser, log=log)
            link.connect()
            fir_out, fft_re, fft_im = link.run(coeffs_i16, samples_i16)
        finally:
            ser.close()
        source = "hardware"
        print("Run complete.")

    # Compare against the software reference model. The FIR check starts at
    # FIR_HISTORY_SPAN, where the output no longer depends on the previous
    # run. The FFT check uses the fir_out the device returned, so a board that
    # holds an earlier run's samples passes too. In --mock mode both sides
    # come from the same model, so the check exercises only the plumbing.
    exp_fir, _, _, _ = dsp.reference_fir_fft(coeffs_i16, samples_i16)
    settled = slice(dsp.FIR_HISTORY_SPAN, None)
    if not np.array_equal(fir_out[settled], exp_fir[settled]):
        print(f"MISMATCH ({source}): FIR output does not match reference model", file=sys.stderr)
        return 1
    exp_re, exp_im, exp_scale_exp = dsp.reference_fft(fir_out)
    if not (np.array_equal(fft_re, exp_re) and np.array_equal(fft_im, exp_im)):
        print(f"MISMATCH ({source}): FFT output does not match reference model", file=sys.stderr)
        return 1
    print(f"OK ({source}): FIR (from sample {dsp.FIR_HISTORY_SPAN}) and FFT match the "
          f"software reference model (fft_scale_exp={exp_scale_exp})")

    print(f"filter={args.filter} taps={len(coeffs_i16)} "
          f"fir_out[:5]={fir_out[:5].tolist()} "
          f"fft_re[:5]={fft_re[:5].tolist()} fft_im[:5]={fft_im[:5].tolist()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

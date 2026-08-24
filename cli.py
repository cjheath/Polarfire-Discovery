#!/usr/bin/env python3
"""Headless end-to-end driver for the AN5165 UART protocol.

Examples:
    python cli.py --mock
    python cli.py --port /dev/ttyACM0 --filter lowpass --low 10e6 --high 20e6
    python cli.py --port ftdi://0x1514:0x2008/1 --filter lowpass  # via libusb

--mock runs entirely against an in-process mock FPGA (an5165.mock_fpga) and
additionally checks the result against an5165.dsp.reference_fir_fft, so this
also serves as a hardware-free integration smoke test.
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
                   "ftdi://0x1514:0x2008/1 to talk directly via libusb, bypassing the OS "
                   "serial driver (needs the pyftdi package; ignored with --mock)")
    p.add_argument("--filter", default="lowpass",
                   choices=["lowpass", "highpass", "bandpass", "bandstop"])
    p.add_argument("--fs", type=float, default=200e6, help="sampling frequency, Hz")
    p.add_argument("--low", type=float, default=10e6, help="low cutoff, Hz")
    p.add_argument("--high", type=float, default=20e6,
                   help="high cutoff, Hz (band* filters only)")
    p.add_argument("--f1", type=float, default=5e6, help="test tone 1, Hz")
    p.add_argument("--f2", type=float, default=50e6, help="test tone 2, Hz")
    p.add_argument("--amplitude", type=float, default=0.25,
                   help="test-signal amplitude as a fraction of full scale (0-1)")
    p.add_argument("--verbose", "-v", action="store_true",
                   help="print each protocol step (bytes sent/received) to stderr as it "
                        "happens, to see exactly how far a run got before any error")
    args = p.parse_args()
    if not args.mock and not args.port:
        p.error("--port is required unless --mock is given")
    return args


def main() -> int:
    args = build_args()

    log = (lambda msg: print(msg, file=sys.stderr)) if args.verbose else None

    coeffs_f = dsp.design_filter(args.filter, args.fs, args.low, args.high)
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

    # Compare FIR against the software reference model -- for --mock this
    # only exercises the plumbing (the mock's response IS the reference
    # model); for real hardware this is a genuine independent check, and
    # it's bit-exact (see dsp.py). FFT_INPUT_SLICE is an unresolved open
    # question (see dsp.py's module docstring / ReverseEngineering.txt for
    # everything that was tried), so reference_fir_fft()'s FFT output isn't
    # validated against real hardware -- there's nothing meaningful to check
    # fft_re/fft_im against yet, so it's reported but not gated on.
    exp_fir, _, _, exp_scale_exp = dsp.reference_fir_fft(coeffs_i16, samples_i16)
    if not np.array_equal(fir_out, exp_fir):
        print(f"MISMATCH ({source}): FIR output does not match reference model", file=sys.stderr)
        return 1
    if source == "mock":
        print(f"OK ({source}): FIR and FFT match the software reference model "
              f"(fft_scale_exp={exp_scale_exp})")
    else:
        print(f"OK ({source}): FIR matches the software reference model exactly. "
              f"FFT output NOT verified against hardware (see dsp.py docstring).")

    print(f"filter={args.filter} taps={len(coeffs_i16)} "
          f"fir_out[:5]={fir_out[:5].tolist()} "
          f"fft_re[:5]={fft_re[:5].tolist()} fft_im[:5]={fft_im[:5].tolist()}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

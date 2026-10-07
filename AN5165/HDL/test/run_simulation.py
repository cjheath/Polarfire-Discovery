#!/usr/bin/env python3
"""Run the HDL testbench against the Python emulation of the board.

The script writes a stimulus file (filter coefficients and samples for several
runs), computes the results the board gives for them with an5165.dsp, builds
the testbench with Verilator and runs it. The testbench checks every result
word against the emulation.

    python AN5165/HDL/test/run_simulation.py                  # new design
    python AN5165/HDL/test/run_simulation.py --original       # the original RTL
    python AN5165/HDL/test/run_simulation.py --serial-speed full

The --original option builds the Microchip RTL from the AN5165 design files
around the same models. The script copies the files (ORIGINAL_RTL below) with
their modules renamed, so the originals stay untouched. The run checks the
models as well as the rewrite, because the original design must pass exactly
as the board does.
"""

from __future__ import annotations

import argparse
import os
import pathlib
import re
import shutil
import subprocess
import sys

import numpy as np

HDL = pathlib.Path(__file__).resolve().parent.parent
ROOT = HDL.parent.parent
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "AN5165" / "driver"))

from verilator_sim import build_simulation, run_simulation  # noqa: E402
from an5165 import dsp  # noqa: E402
from an5165.protocol import N_COEFFS, N_SAMPLES  # noqa: E402

# Microchip's original RTL lives in the AN5165 design files next to this repository.
# If those files are elsewhere, set AN5165_PACKAGE to the folder that holds TCL_Scripts.
ORIGINAL_RTL = pathlib.Path(os.environ.get("AN5165_PACKAGE", ROOT.parent / "mpfs_an5165_v2024p1_df")) \
    / "TCL_Scripts" / "src" / "src_hdl"

SKIP = 65536  # golden value that tells the testbench not to check a word

NEW_DESIGN_FILES = [
    "top.sv", "PFSOC_DSP_FLOW_TOP.sv", "UART_IF.sv", "UART_BYTE_RECEIVER.sv",
    "UART_BYTE_SENDER.sv", "FILTER_CONTROL_FSM.sv", "Debounce.sv",
]
MODEL_FILES = sorted([*(ROOT / "CoreIP" / "model").glob("*.sv"), *(HDL / "model").glob("*.sv")])


def make_runs(seed: int):
    """Return the list of (coefficients, samples) int16 pairs."""
    rng = np.random.default_rng(seed)
    fs = 200e6
    runs = []

    def filt(kind, low, high=None):
        return dsp.quantize(dsp.design_filter(kind, fs, low, high))

    def tones(f1, f2, amplitude):
        return dsp.quantize(dsp.generate_signal(fs, N_SAMPLES, f1, f2, amplitude))

    centre_only = np.zeros(N_COEFFS, dtype=np.int16)
    centre_only[N_COEFFS - 1] = dsp.SCALE

    runs.append((filt("lowpass", 10e6), tones(5e6, 50e6, 0.25)))
    runs.append((filt("highpass", 30e6), rng.integers(-9000, 9000, N_SAMPLES).astype(np.int16)))
    runs.append((filt("bandpass", 5e6, 30e6), tones(8e6, 40e6, 0.49)))
    runs.append((centre_only, rng.integers(-32768, 32768, N_SAMPLES).astype(np.int16)))
    big_gain = np.zeros(N_COEFFS, dtype=np.int16)
    big_gain[N_COEFFS - 1] = 32767          # overflows the 16-bit result: it wraps
    runs.append((big_gain, rng.integers(-30000, 30000, N_SAMPLES).astype(np.int16)))
    runs.append((filt("bandstop", 20e6, 50e6), np.zeros(N_SAMPLES, dtype=np.int16)))
    runs.append((filt("lowpass", 25e6), tones(12e6, 70e6, 0.45)))
    return runs


def write_stimulus_and_golden(runs, stimulus_path, golden_path):
    previous = np.zeros(N_SAMPLES, dtype=np.int16)
    with open(stimulus_path, "w") as stim, open(golden_path, "w") as gold:
        for coeffs, samples in runs:
            for v in list(coeffs) + list(samples):
                stim.write(f"{int(v)}\n")
            fir, re, im, _ = dsp.reference_fir_fft(coeffs, samples, previous_samples=previous)
            words = [SKIP] * dsp.PIPELINE_DELAY + [int(v) for v in fir[dsp.PIPELINE_DELAY:]]
            words += [int(v) for v in re] + [int(v) for v in im]
            gold.write("\n".join(str(w) for w in words) + "\n")
            previous = samples


def prepare_original(build: pathlib.Path):
    """Copy the original RTL with renamed modules, and return the paths of the copies and the wrapper."""
    src = ORIGINAL_RTL
    if not src.is_dir():
        sys.exit(f"the original RTL is not in {src}; set AN5165_PACKAGE to the folder holding TCL_Scripts")
    out = build / "original"
    out.mkdir(parents=True, exist_ok=True)
    renames = {"UART_IF": "ORIGINAL_UART_IF", "FILTERCONTROL_FSM": "ORIGINAL_FILTERCONTROL_FSM",
               "Debounce": "ORIGINAL_Debounce"}
    for name in ("UART_IF.v", "FILTER_CONTROL_FSM.v", "Debounce.v"):
        text = (src / name).read_bytes().decode("latin-1")
        text = text.replace("\r", "")
        for old, new in renames.items():
            text = re.sub(rf"\bmodule\s+{old}\b", f"module {new}", text)
        # Verilator rejects UART_IF.v's "output signed [15:0] WDATA" followed by
        # "reg [15:0] WDATA", so the copy drops the sign (the bus only carries data).
        text = text.replace("output signed [15:0] WDATA;", "output [15:0] WDATA;")
        # UART_IF.v builds its read-data mux in "always@(R_ADDR)", which lists
        # the address but not the RAM data it selects. Synthesis ignores the
        # incomplete list and builds the combinational mux the board runs, but
        # a simulator would hold stale data. The copy uses the synthesised meaning.
        text = text.replace("always@(R_ADDR)", "always @*")
        (out / ("ORIGINAL_" + name)).write_text(text)
    shutil.copy(HDL / "test" / "ORIGINAL_DSP_FLOW_TOP.sv", out / "ORIGINAL_DSP_FLOW_TOP.sv")
    return {p.name: str(p) for p in out.iterdir() if p.suffix in (".v", ".sv")}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--original", action="store_true", help="test the original RTL instead")
    ap.add_argument("--clone-cores", action="store_true",
                    help="use the synthesizable cores in CoreIP/ instead of the behavioural models")
    ap.add_argument("--lockstep", action="store_true",
                    help="compare the rewritten sequencer and debouncer with the originals clock by clock")
    ap.add_argument("--cycles", type=int, default=2_000_000, help="--lockstep: clocks to simulate")
    ap.add_argument("--corrupt-golden", action="store_true",
                    help="self-test: change one expected word, so the run must fail")
    ap.add_argument("--mutate-sequencer", action="store_true",
                    help="self-test: --lockstep with the FFT window start moved by one, so it must fail")
    ap.add_argument("--serial-speed", choices=["fast", "full"], default="fast",
                    help="fast: 16 clocks per bit; full: the board's 1736 (slow)")
    ap.add_argument("--strict-uart", action="store_true",
                    help="UART model keeps TXRDY low for the whole byte time")
    ap.add_argument("--uart-latency", type=int, default=3,
                    help="clocks the UART model takes to clear RXRDY and accept a write (default 3)")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--runs", type=int, default=None, help="use only the first N runs")
    ap.add_argument("--build-dir", default=None)
    args = ap.parse_args()

    if shutil.which("verilator") is None:
        print("verilator not found on PATH", file=sys.stderr)
        return 2

    build = pathlib.Path(args.build_dir or (HDL / "test" / "build" / (
        "lockstep" if args.lockstep else "original" if args.original else "new")))
    build.mkdir(parents=True, exist_ok=True)

    if args.lockstep:
        originals = prepare_original(build)
        sequencer = HDL / "FILTER_CONTROL_FSM.sv"
        if args.mutate_sequencer:
            mutated = build / "MUTATED_FILTER_CONTROL_FSM.sv"
            text = sequencer.read_text()
            assert "FftFirstInputAddress = 128" in text
            mutated.write_text(text.replace("FftFirstInputAddress = 128", "FftFirstInputAddress = 129"))
            sequencer = mutated
        files = [str(sequencer), str(HDL / "Debounce.sv"),
                 originals["ORIGINAL_FILTER_CONTROL_FSM.v"], originals["ORIGINAL_Debounce.v"],
                 str(HDL / "test" / "lockstep.sv")]
        if not build_simulation(build, "lockstep", files, [], []):
            return 1
        return run_simulation(build, [f"+seed={args.seed}", f"+cycles={args.cycles}"])

    runs = make_runs(args.seed)
    if args.runs:
        runs = runs[:args.runs]
    write_stimulus_and_golden(runs, build / "stimulus.txt", build / "golden.txt")
    if args.corrupt_golden:
        words = (build / "golden.txt").read_text().split("\n")
        words[100] = str(int(words[100]) + 1)
        (build / "golden.txt").write_text("\n".join(words))

    files = [str(HDL / n) for n in NEW_DESIGN_FILES]
    if args.clone_cores:
        # The FIR, FFT, UART and RAM buffers all come from CoreIP/.
        core = ROOT / "CoreIP"
        files += [str(core / n) for n in ("core_ram_sdp.sv", "core_fft_twiddle_rom.sv", "core_fft.sv",
                                          "core_fir.sv", "core_uart.sv")]
        files += [str(p) for p in sorted((core / "compat").glob("*.sv"))]
        files += [str(HDL / "clones" / "PF_BUFFERS.sv")]
    else:
        files += [str(p) for p in MODEL_FILES]
    top_module = "PFSOC_DSP_FLOW_TOP"
    if args.original:
        originals = prepare_original(build)
        files += [originals[n] for n in ("ORIGINAL_UART_IF.v", "ORIGINAL_FILTER_CONTROL_FSM.v",
                                         "ORIGINAL_DSP_FLOW_TOP.sv")]
        top_module = "ORIGINAL_DSP_FLOW_TOP"
    defines = [f"-DDSP_FLOW_TOP_MODULE={top_module}"]
    params = [f"-GUartRxClearClocks={args.uart_latency}", f"-GUartTxAcceptClocks={args.uart_latency}"]
    if args.serial_speed == "full":
        params += ["-GBaudValue=107", "-GBaudFraction=4"]
    if args.strict_uart:
        params += ["-GUartHoldingRegister=0"]

    if not build_simulation(build, "testbench", files, defines, params):
        return 1
    return run_simulation(build, [f"+stimulus={build / 'stimulus.txt'}", f"+golden={build / 'golden.txt'}",
                                  f"+results={build / 'results.txt'}", f"+runs={len(runs)}"])



if __name__ == "__main__":
    raise SystemExit(main())

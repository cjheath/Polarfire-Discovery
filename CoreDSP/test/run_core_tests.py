#!/usr/bin/env python3
"""Build and run the CoreDSP tests with Verilator.

    python CoreDSP/test/run_core_tests.py fft      # core_fft against an5165.corefft
    python CoreDSP/test/run_core_tests.py fir      # core_fir against the behavioural FIR model
    python CoreDSP/test/run_core_tests.py uart     # core_uart against the behavioural UART model
    python CoreDSP/test/run_core_tests.py system   # the HDL/ design with these cores in place of the models
    python CoreDSP/test/run_core_tests.py demo     # dsp_demo_top on its two serial pins
    python CoreDSP/test/run_core_tests.py lint     # strict lint of the cores
    python CoreDSP/test/run_core_tests.py all

Each command exits 0 when everything matches.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import shutil
import subprocess
import sys

import numpy as np

CORE = pathlib.Path(__file__).resolve().parent.parent
ROOT = CORE.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "HDL" / "test"))

import run_simulation as hdl_driver  # noqa: E402
from an5165 import corefft  # noqa: E402

CORE_FILES = ["core_ram_sdp.sv", "core_fft_twiddle_rom.sv", "core_fft.sv", "core_fir.sv", "core_uart.sv"]

# Deliberate faults for --mutate, to show that each test can fail: (file, text, replacement).
MUTATIONS = {
    "fft": ("core_fft.sv", "(sum_re + 33'sd16384) >>> 15", "(sum_re + 33'sd0) >>> 15"),
    "fir": ("core_fir.sv", "OutputDelay           = 46", "OutputDelay           = 45"),
    "uart": ("core_uart.sv", "rx_state_d       = rx_line ? StRxIdle : StRxDataBits;", "rx_state_d       = StRxDataBits;"),
}


def mutated(args, filename: str, build: pathlib.Path) -> str:
    """Path of a core file, or of a copy with the fault named by --mutate applied."""
    if args.mutate and MUTATIONS[args.mutate][0] == filename:
        _, old, new = MUTATIONS[args.mutate]
        text = (CORE / filename).read_text()
        assert old in text, f"mutation text for {filename} not found"
        out = build / ("MUTATED_" + filename)
        out.write_text(text.replace(old, new))
        return str(out)
    return str(CORE / filename)


def core_files(*names):
    return [str(CORE / n) for n in names]


# ----------------------------------------------------------------------------
# FFT
# ----------------------------------------------------------------------------
def make_fft_vectors(seed: int):
    """Return a list of (re, im) int arrays: hardware golden windows first."""
    rng = np.random.default_rng(seed)
    vectors = []

    golden = np.load(ROOT / "tests" / "data" / "corefft_golden.npz")
    for window in golden["window"]:
        vectors.append((window.astype(np.int64), np.zeros(256, dtype=np.int64)))

    t = np.arange(256)

    def shape(kind, amplitude):
        if kind == "uniform":
            return rng.integers(-amplitude, amplitude + 1, 256)
        if kind == "gauss":
            return np.round(rng.normal(size=256) * amplitude / 3)
        if kind == "sparse":
            x = np.zeros(256)
            p = rng.choice(256, int(rng.integers(1, 30)), replace=False)
            x[p] = rng.integers(-amplitude, amplitude + 1, len(p))
            return x
        if kind == "tone":
            return np.round(amplitude * np.sin(2 * np.pi * rng.uniform(0.5, 127) * t / 256 + rng.uniform(0, 6.28)))
        if kind == "square":
            return np.where(np.sin(2 * np.pi * rng.integers(1, 64) * t / 256) > 0, amplitude, -amplitude)
        return np.round(amplitude * np.sin(np.pi * rng.uniform(0.1, 0.9) * t ** 2 / 256))

    kinds = ["uniform", "gauss", "sparse", "tone", "square", "chirp"]
    for amplitude in [3, 40, 300, 1500, 5000, 8000, 8191, 8192, 12000, 16383, 16384, 20000, 32767]:
        for kind in kinds:
            re = np.clip(shape(kind, amplitude), -32768, 32767).astype(np.int64)
            vectors.append((re, np.zeros(256, dtype=np.int64)))
            # The design ties the imaginary input to zero, but the core takes it.
            im = np.clip(shape(kinds[int(rng.integers(len(kinds)))], amplitude), -32768, 32767).astype(np.int64)
            vectors.append((re, im))
    vectors.append((np.full(256, -32768, dtype=np.int64), np.full(256, 32767, dtype=np.int64)))
    vectors.append((np.zeros(256, dtype=np.int64), np.zeros(256, dtype=np.int64)))
    return vectors


def run_fft(args) -> int:
    build = CORE / "test" / "build" / "fft"
    build.mkdir(parents=True, exist_ok=True)
    vectors = make_fft_vectors(args.seed)
    with open(build / "vectors.txt", "w") as out:
        for re, im in vectors:
            # corefft.transform raises OverflowError rather than wrapping.
            bins_re, bins_im, _ = corefft.transform(re, im)
            for arr in (re, im, bins_re, bins_im):
                out.write("\n".join(str(int(v)) for v in arr) + "\n")
    files = [mutated(args, n, build) for n in ("core_ram_sdp.sv", "core_fft_twiddle_rom.sv", "core_fft.sv")]
    files.append(str(CORE / "test" / "fft_tb.sv"))
    if not hdl_driver.build_simulation(build, "fft_tb", files, [], []):
        return 1
    return hdl_driver.run_simulation(build, [f"+vectors={build / 'vectors.txt'}", f"+count={len(vectors)}"])


# ----------------------------------------------------------------------------
# Lockstep tests against the behavioural models in HDL/model/.
# ----------------------------------------------------------------------------
def renamed_model(build: pathlib.Path, filename: str, prefix: str = "MODEL_") -> str:
    """Copy a model file with its modules renamed, so a model and a core can share one build."""
    text = (ROOT / "HDL" / "model" / filename).read_text()
    text = re.sub(r"\bmodule\s+(\w+)", lambda m: f"module {prefix}{m.group(1)}", text)
    out = build / (prefix + filename)
    out.write_text(text)
    return str(out)


def run_lockstep(name: str, top: str, files, model_files, extra_args, params=()) -> int:
    build = CORE / "test" / "build" / name
    build.mkdir(parents=True, exist_ok=True)
    files = [f(build) if callable(f) else f for f in files]
    models = [renamed_model(build, f) for f in model_files]
    if not hdl_driver.build_simulation(build, top, [*files, *models], [], list(params)):
        return 1
    return hdl_driver.run_simulation(build, extra_args)


def run_fir(args) -> int:
    files = [lambda build: mutated(args, "core_fir.sv", build), *core_files("test/fir_lockstep.sv")]
    return run_lockstep("fir", "fir_lockstep", files, ["COREFIR_PF_C0.sv"],
                        [f"+seed={args.seed}", f"+cycles={args.cycles}"])


def run_uart(args) -> int:
    files = [lambda build: mutated(args, "core_uart.sv", build),
             *core_files("test/uart_lockstep.sv", "compat/COREUART_C0.sv")]
    status = 0
    for index, (holding, latency) in enumerate(((1, 3), (0, 3), (1, 1), (1, 2))):
        print(f"UART: holding register {holding}, latency {latency}")
        params = [f"-GHoldingRegister={holding}", f"-GLatency={latency}"]
        status |= run_lockstep("uart", "uart_lockstep", files, ["COREUART_C0.sv"],
                               [f"+seed={args.seed + index}", f"+cycles={args.cycles}"], params)
    return status


# ----------------------------------------------------------------------------
# The whole HDL/ design on the cores, and lint.
# ----------------------------------------------------------------------------
def run_system(args) -> int:
    command = [sys.executable, str(ROOT / "HDL" / "test" / "run_simulation.py"), "--clone-cores",
               "--runs", str(args.runs), "--build-dir", str(CORE / "test" / "build" / "system")]
    return subprocess.run(command).returncode


def run_demo(args) -> int:
    """dsp_demo_top, built from the cores and HDL/, driven through its serial pins."""
    build = CORE / "test" / "build" / "demo"
    build.mkdir(parents=True, exist_ok=True)
    runs = hdl_driver.make_runs(args.seed)[:args.runs]
    hdl_driver.write_stimulus_and_golden(runs, build / "stimulus.txt", build / "golden.txt")
    files = [str(ROOT / "HDL" / n) for n in ("top.sv", "PFSOC_DSP_FLOW_TOP.sv", "UART_IF.sv", "UART_BYTE_RECEIVER.sv",
                                             "UART_BYTE_SENDER.sv", "FILTER_CONTROL_FSM.sv")]
    files += core_files(*CORE_FILES, "dsp_demo_top.sv")
    files += [str(p) for p in sorted((CORE / "compat").glob("*.sv")) if p.name != "COREUART_C0.sv"]
    if not hdl_driver.build_simulation(build, "testbench", files, ["-DDEMO_TOP"], []):
        return 1
    return hdl_driver.run_simulation(build, [f"+stimulus={build / 'stimulus.txt'}", f"+golden={build / 'golden.txt'}",
                                             f"+runs={len(runs)}"])


def run_lint(args) -> int:
    command = ["verilator", "--lint-only", "-Wall", "--top-module", "core_fir", *core_files("core_fir.sv")]
    status = subprocess.run(command).returncode
    for top, names in (("core_fft", ["core_ram_sdp.sv", "core_fft_twiddle_rom.sv", "core_fft.sv"]),
                       ("core_uart", ["core_uart.sv"])):
        command = ["verilator", "--lint-only", "-Wall", "--top-module", top, *core_files(*names)]
        status |= subprocess.run(command).returncode
    compat = sorted(str(p) for p in (CORE / "compat").glob("*.sv"))
    hdl = [str(ROOT / "HDL" / n) for n in ("PFSOC_DSP_FLOW_TOP.sv", "UART_IF.sv", "UART_BYTE_RECEIVER.sv",
                                             "UART_BYTE_SENDER.sv", "FILTER_CONTROL_FSM.sv")]
    command = ["verilator", "--lint-only", "-Wall", "--top-module", "dsp_demo_top",
               *core_files(*CORE_FILES, "dsp_demo_top.sv"), *compat, *hdl]
    status |= subprocess.run(command).returncode
    return status


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("test", choices=["fft", "fir", "uart", "system", "demo", "lint", "all"])
    ap.add_argument("--mutate", choices=sorted(MUTATIONS), help="self-test: apply a deliberate fault, so the test must fail")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--cycles", type=int, default=1_000_000, help="fir and uart: clocks to simulate")
    ap.add_argument("--runs", type=int, default=7, help="system: how many runs of HDL/test/run_simulation.py")
    args = ap.parse_args()
    if shutil.which("verilator") is None:
        print("verilator not found on PATH", file=sys.stderr)
        return 2
    steps = {"fft": run_fft, "fir": run_fir, "uart": run_uart, "system": run_system, "demo": run_demo,
             "lint": run_lint}
    chosen = list(steps) if args.test == "all" else [args.test]
    status = 0
    for step in chosen:
        print(f"== {step}")
        result = steps[step](args)
        print(f"== {step}: {'ok' if result == 0 else 'FAILED'}")
        status |= result
    return status


if __name__ == "__main__":
    raise SystemExit(main())

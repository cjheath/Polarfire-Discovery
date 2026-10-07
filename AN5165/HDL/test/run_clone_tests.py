#!/usr/bin/env python3
"""Run the AN5165 gateware on the synthesizable cores of CoreIP/ instead of Libero's.

    python AN5165/HDL/test/run_clone_tests.py system   # the design with the cores in place of the models
    python AN5165/HDL/test/run_clone_tests.py demo     # dsp_demo_top on its two serial pins
    python AN5165/HDL/test/run_clone_tests.py lint     # strict lint of dsp_demo_top and the design
    python AN5165/HDL/test/run_clone_tests.py all

Each command exits 0 when everything matches.
"""

from __future__ import annotations

import argparse
import pathlib
import shutil
import subprocess
import sys

HDL = pathlib.Path(__file__).resolve().parent.parent
ROOT = HDL.parent.parent
CORE = ROOT / "CoreIP"
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(HDL / "test"))

import run_simulation as hdl_driver  # noqa: E402
import verilator_sim as sim  # noqa: E402

CORE_FILES = ["core_ram_sdp.sv", "core_fft_twiddle_rom.sv", "core_fft.sv", "core_fir.sv", "core_uart.sv"]
DESIGN = ["PFSOC_DSP_FLOW_TOP.sv", "UART_IF.sv", "UART_BYTE_RECEIVER.sv", "UART_BYTE_SENDER.sv",
          "FILTER_CONTROL_FSM.sv"]


def run_system(args) -> int:
    command = [sys.executable, str(HDL / "test" / "run_simulation.py"), "--clone-cores",
               "--runs", str(args.runs), "--build-dir", str(HDL / "test" / "build" / "system")]
    return subprocess.run(command).returncode


def run_demo(args) -> int:
    """Build dsp_demo_top from the cores and the design, and drive it through its serial pins."""
    build = HDL / "test" / "build" / "demo"
    build.mkdir(parents=True, exist_ok=True)
    runs = hdl_driver.make_runs(args.seed)[:args.runs]
    hdl_driver.write_stimulus_and_golden(runs, build / "stimulus.txt", build / "golden.txt")
    files = [str(HDL / n) for n in ("top.sv", *DESIGN)]
    files += [str(CORE / n) for n in CORE_FILES] + [str(HDL / "clones" / "dsp_demo_top.sv")]
    files += [str(p) for p in sorted((CORE / "compat").glob("*.sv")) if p.name != "COREUART_C0.sv"]
    files += [str(HDL / "clones" / "PF_BUFFERS.sv")]
    if not sim.build_simulation(build, "testbench", files, ["-DDEMO_TOP"], []):
        return 1
    return sim.run_simulation(build, [f"+stimulus={build / 'stimulus.txt'}", f"+golden={build / 'golden.txt'}",
                                      f"+runs={len(runs)}"])


def run_lint(args) -> int:
    files = [str(CORE / n) for n in CORE_FILES] + [str(HDL / "clones" / "dsp_demo_top.sv")]
    files += [str(p) for p in sorted((CORE / "compat").glob("*.sv"))] + [str(HDL / "clones" / "PF_BUFFERS.sv")]
    files += [str(HDL / n) for n in DESIGN]
    return subprocess.run(["verilator", "--lint-only", "-Wall", "--top-module", "dsp_demo_top", *files]).returncode


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("test", choices=["system", "demo", "lint", "all"])
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--runs", type=int, default=7, help="how many runs of the stimulus to send")
    args = ap.parse_args()
    if shutil.which("verilator") is None:
        print("verilator not found on PATH", file=sys.stderr)
        return 2
    steps = {"system": run_system, "demo": run_demo, "lint": run_lint}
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

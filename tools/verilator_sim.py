"""Build a SystemVerilog testbench with Verilator and run it. Shared by every test driver."""

from __future__ import annotations

import shutil
import subprocess


def build_simulation(build, top, files, defines, params) -> bool:
    """Build with Verilator and return True on success."""
    cmd = ["verilator", "--binary", "--timing", "--top-module", top, "-Wno-fatal", "-Wno-lint",
           "-Wno-style", "--Mdir", str(build / "obj"), "-o", "simulation", *defines, *params, *files]
    print("building", top, "...")
    built = subprocess.run(cmd, capture_output=True, text=True)
    if built.returncode != 0:
        # Verilator's timing runtime needs C++20 coroutines, and some toolchains
        # (Apple clang 15 with Verilator 5.048) provide them only with -std=gnu++20.
        print("build failed; retrying with the C++20 standard")
        shutil.rmtree(build / "obj", ignore_errors=True)
        built = subprocess.run(
            cmd + ["-MAKEFLAGS", "CFG_CXXFLAGS_STD=-std=gnu++20 CFG_CXXFLAGS_STD_NEWEST=-std=gnu++20 "
                                 "CFG_CXXFLAGS_COROUTINES="],
            capture_output=True, text=True)
        if built.returncode != 0:
            print(built.stdout[-4000:], built.stderr[-4000:], sep="\n")
            return False
    return True


def run_simulation(build, plusargs) -> int:
    run = subprocess.run([str(build / "obj" / "simulation"), *plusargs], capture_output=True, text=True)
    print(run.stdout, end="")
    if run.returncode != 0:
        print(run.stderr, end="")
        return 1
    return 0

"""The SystemVerilog design in AN5165/HDL/, simulated with Verilator against the Python emulation.

Each test builds and runs a simulation, which takes about half a minute, and
skips when Verilator is not installed. You can run only these tests with
`pytest -m hdl`, or leave them out with `pytest -m "not hdl"`.
"""

import os
import pathlib
import shutil
import subprocess
import sys

import pytest

HDL = pathlib.Path(__file__).resolve().parent.parent
ROOT = HDL.parent.parent
DRIVER = HDL / "test" / "run_simulation.py"
CLONE_DRIVER = HDL / "test" / "run_clone_tests.py"
ORIGINAL_RTL = pathlib.Path(os.environ.get("AN5165_PACKAGE", ROOT.parent / "mpfs_an5165_v2024p1_df")) / "TCL_Scripts"
needs_original_rtl = pytest.mark.skipif(
    not ORIGINAL_RTL.is_dir(),
    reason="Microchip's AN5165 design files are not next to this repository (set AN5165_PACKAGE)")

pytestmark = [
    pytest.mark.hdl,
    pytest.mark.skipif(shutil.which("verilator") is None, reason="verilator is not installed"),
]


def simulate(tmp_path, *args):
    return subprocess.run(
        [sys.executable, str(DRIVER), "--build-dir", str(tmp_path / "build"), *args],
        capture_output=True, text=True, timeout=900)


def test_new_design_matches_the_emulation(tmp_path):
    result = simulate(tmp_path, "--runs", "4")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS" in result.stdout


def test_new_design_matches_with_the_strictest_uart(tmp_path):
    result = simulate(tmp_path, "--runs", "2", "--strict-uart", "--uart-latency", "1")
    assert result.returncode == 0, result.stdout + result.stderr


@needs_original_rtl
def test_original_rtl_matches_the_emulation(tmp_path):
    """The models reproduce the board: the original RTL passes on them."""
    result = simulate(tmp_path, "--original", "--runs", "2")
    assert result.returncode == 0, result.stdout + result.stderr


def test_testbench_fails_when_a_result_is_wrong(tmp_path):
    result = simulate(tmp_path, "--runs", "1", "--corrupt-golden")
    assert result.returncode != 0
    assert "differ from the expected results" in result.stdout + result.stderr


@needs_original_rtl
def test_sequencer_and_debouncer_are_identical_to_the_originals(tmp_path):
    result = simulate(tmp_path, "--lockstep", "--cycles", "1000000")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "0 differences" in result.stdout


@needs_original_rtl
def test_lockstep_fails_when_the_sequencer_changes(tmp_path):
    result = simulate(tmp_path, "--lockstep", "--cycles", "200000", "--mutate-sequencer")
    assert result.returncode != 0
    assert "differs from the original" in result.stdout + result.stderr


def test_design_files_are_lint_clean():
    files = ["Debounce.sv", "FILTER_CONTROL_FSM.sv", "UART_IF.sv", "UART_BYTE_RECEIVER.sv",
             "UART_BYTE_SENDER.sv", "PFSOC_DSP_FLOW_TOP.sv"]
    models = sorted(str(p) for p in [*(ROOT / "CoreIP" / "model").glob("*.sv"), *(HDL / "model").glob("*.sv")])
    lint = subprocess.run(
        ["verilator", "--lint-only", "-Wall", "--top-module", "PFSOC_DSP_FLOW_TOP",
         *[str(HDL / f) for f in files], *models],
        capture_output=True, text=True)
    assert lint.returncode == 0, lint.stderr


def clone_run(*args):
    return subprocess.run([sys.executable, str(CLONE_DRIVER), *args], capture_output=True, text=True, timeout=1200)


def test_the_design_passes_on_the_synthesizable_cores():
    result = clone_run("system", "--runs", "4")
    assert result.returncode == 0, result.stdout + result.stderr


def test_the_demo_top_works_on_its_serial_pins():
    result = clone_run("demo", "--runs", "2")
    assert result.returncode == 0, result.stdout + result.stderr


def test_the_demo_top_is_lint_clean():
    result = clone_run("lint")
    assert result.returncode == 0, result.stdout + result.stderr

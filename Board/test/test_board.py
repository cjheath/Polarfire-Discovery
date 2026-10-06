"""The Discovery Kit's board-level design and constraints.

The simulation takes a few seconds. These tests skip when Verilator is not installed.
Run only these with `pytest Board/test/test_board.py`.
"""

import pathlib
import shutil
import subprocess
import sys

import pytest

BOARD = pathlib.Path(__file__).resolve().parent.parent
DRIVER = BOARD / "test" / "run_board_tests.py"

pytestmark = [
    pytest.mark.hdl,
    pytest.mark.skipif(shutil.which("verilator") is None, reason="verilator is not installed"),
]


def run(*args):
    return subprocess.run([sys.executable, str(DRIVER), *args], capture_output=True, text=True, timeout=600)


def test_the_demo_top_works_on_its_pads():
    result = run("demo")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS" in result.stdout


def test_the_demo_top_lints_clean():
    result = run("lint")
    assert result.returncode == 0, result.stdout + result.stderr


def test_the_constraints_files_match_the_pin_map():
    result = run("pdc")
    assert result.returncode == 0, result.stdout + result.stderr


def test_adapters_refuse_pins_the_mss_owns():
    result = run("owned")
    assert result.returncode == 0, result.stdout + result.stderr

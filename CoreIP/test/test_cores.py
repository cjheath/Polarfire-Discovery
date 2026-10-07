"""These tests simulate the synthesizable cores in CoreIP/ with Verilator.

Each test builds and runs a simulation (20 to 90 seconds). The tests skip when
Verilator is not installed. You can run only these with
`pytest CoreIP/test/test_cores.py`.
"""

import pathlib
import shutil
import subprocess
import sys

import pytest

CORE = pathlib.Path(__file__).resolve().parent.parent
DRIVER = CORE / "test" / "run_core_tests.py"

pytestmark = [
    pytest.mark.hdl,
    pytest.mark.skipif(shutil.which("verilator") is None, reason="verilator is not installed"),
]


def run(*args):
    return subprocess.run([sys.executable, str(DRIVER), *args], capture_output=True, text=True, timeout=1200)


def test_fft_matches_the_python_model():
    result = run("fft")
    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS" in result.stdout


def test_fir_matches_the_behavioural_model():
    result = run("fir", "--cycles", "500000")
    assert result.returncode == 0, result.stdout + result.stderr


def test_uart_matches_the_behavioural_model():
    result = run("uart", "--cycles", "300000")
    assert result.returncode == 0, result.stdout + result.stderr


def test_cores_are_lint_clean():
    result = run("lint")
    assert result.returncode == 0, result.stdout + result.stderr


@pytest.mark.parametrize("fault", ["fft", "fir", "uart"])
def test_each_test_fails_when_its_core_is_broken(fault):
    result = run(fault, "--mutate", fault, "--cycles", "200000")
    assert result.returncode != 0

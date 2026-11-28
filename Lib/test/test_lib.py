"""These tests simulate the portable blocks in Lib/rtl with Verilator.

The simulations take a few seconds each. These tests skip when Verilator is not installed.
Run only these with `pytest Lib/test/test_lib.py`.
"""

import pathlib
import shutil
import subprocess
import sys

import pytest

LIB = pathlib.Path(__file__).resolve().parent.parent
DRIVER = LIB / "test" / "run_lib_tests.py"

pytestmark = [
    pytest.mark.hdl,
    pytest.mark.skipif(shutil.which("verilator") is None, reason="verilator is not installed"),
]


def run(*args):
    return subprocess.run([sys.executable, str(DRIVER), *args], capture_output=True, text=True, timeout=600)


@pytest.mark.parametrize("test", ["sim", "eeprom", "apb", "headers", "hub", "block", "cdc"])
def test_the_simulation_passes(test):
    result = run(test)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "PASS" in result.stdout


def test_the_rtl_lints_clean():
    result = run("lint")
    assert result.returncode == 0, result.stdout + result.stderr


FAULTS = [("sim", "debounce"), ("sim", "dip"), ("sim", "led"), ("eeprom", "guard"), ("eeprom", "recheck"),
          ("eeprom", "page"), ("eeprom", "mode"), ("eeprom", "mux"), ("eeprom", "recovery"),
          ("apb", "overrun"), ("headers", "spi_pins"), ("headers", "pad_order"), ("headers", "mb_i2c"),
          ("hub", "hub_clear"), ("hub", "hub_readonly"), ("hub", "hub_oneshot")]


@pytest.mark.parametrize("test,fault", FAULTS)
def test_each_fault_is_detected(test, fault):
    result = run(test, "--mutate", fault)
    assert result.returncode != 0, f"a broken {fault} passed the {test} test"

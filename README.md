# py_an5165

An Ubuntu-native, from-scratch driver for Microchip's **AN5165** PolarFire SoC
DSP FIR Filter Demo — talks the same UART protocol as the original
Windows-only GUI, so you don't need a Windows VM just to exercise the
Discovery Kit's pre-loaded FIR+FFT bitstream.

The exact wire protocol, the numeric-format investigation, the implementation
plan, and everything verified so far are written up in
[`ReverseEngineering.txt`](ReverseEngineering.txt) — read that first if
you want the full derivation. This README only covers installing and running
what's here.

This pass implements the **protocol, DSP, and CLI** layers plus a full test
suite. There is no GUI yet (that's a follow-up, once the protocol layer has
been confirmed against real hardware).

## INSTALL

Requires Python 3 already installed (this was built and tested against
Python 3.11.2; anything 3.9+ should work). If Python 3 itself isn't
installed yet: `sudo apt-get install -y python3 python3-pip python3-venv`.

From this directory (`py_an5165/`):

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements.txt
```

`requirements.txt` pulls in `pyserial`, `numpy`, `scipy`, and `pytest`.

Use `python3 -m pip install ...` rather than a bare `pip install ...`. On
some systems `pip` on your `PATH` resolves to a *different* interpreter's
pip than the `python3` you're actually running (e.g. a system-wide pip
instead of the venv's) — that installs the dependencies somewhere `cli.py`
can't see them, so you'd see `pytest` pass (its script has the venv's
Python baked into its own shebang) while `python3 cli.py --mock` fails
with `ModuleNotFoundError: No module named 'numpy'`. `python3 -m pip`
always installs for whichever `python3` you just typed, so the two can't
drift apart.

If you ever do hit that mismatch, `which python3` should point inside
`.venv/bin/`; if it does but imports still fail, check
`python3 -m pip show numpy` to confirm what's actually installed for that
interpreter, then re-run the `python3 -m pip install -r requirements.txt`
above.

To run against real hardware later, your user account will also need
permission to open the serial device (usually `/dev/ttyACM0` or
`/dev/ttyUSB0` for the Discovery Kit's USB-UART bridge). On most Debian/Ubuntu
systems that means being in the `dialout` group:

```bash
sudo usermod -a -G dialout $USER
# then log out and back in (or `newgrp dialout`) for it to take effect
```

Remember to `source .venv/bin/activate` again in any new shell before running
anything below — everything assumes the venv is active.

## USAGE

### Run the test suite

```bash
pytest tests -v
```

15 tests, all hardware-free — `tests/test_protocol.py` exercises the wire
protocol against an in-process mock FPGA (`an5165/mock_fpga.py`), and
`tests/test_dsp.py` covers filter design, signal generation, quantization,
and the integer-exact reference model.

### CLI options (`cli.py`)

```
python cli.py [-h] [--mock] [--port PORT]
              [--filter {lowpass,highpass,bandpass,bandstop}]
              [--fs FS] [--low LOW] [--high HIGH]
              [--f1 F1] [--f2 F2] [--amplitude AMPLITUDE]
```

| Option | Default | Meaning |
|---|---|---|
| `--mock` | off | Run entirely against an in-process mock FPGA (`an5165.mock_fpga`) instead of a real serial port — no hardware needed. |
| `--port PORT` | — | Serial device to connect to, e.g. `/dev/ttyACM0`. **Required unless `--mock` is given.** Ignored if `--mock` is set. |
| `--filter {lowpass,highpass,bandpass,bandstop}` | `lowpass` | Filter type to design (mirrors the original GUI's Filter Settings tab). |
| `--fs FS` | `200e6` | Sampling frequency, Hz. |
| `--low LOW` | `10e6` | Low cutoff frequency, Hz (used by all filter types). |
| `--high HIGH` | `20e6` | High cutoff frequency, Hz (**required** for `bandpass`/`bandstop` — omitting it raises an error). |
| `--f1 F1` | `5e6` | First test-tone frequency, Hz, for the generated input signal. |
| `--f2 F2` | `50e6` | Second test-tone frequency, Hz, for the generated input signal. |
| `--amplitude AMPLITUDE` | `0.25` | Test-signal amplitude as a fraction of full scale (0–1). Keep this comfortably below 1.0 to avoid `int16` overflow during quantization (see the numeric-format notes in `ReverseEngineering.txt`). |

The filter is always 63 taps (`an5165.protocol.N_COEFFS`) and the test signal
is always 1024 samples (`an5165.protocol.N_SAMPLES`) — those two counts are
fixed by the wire protocol itself, not configurable.

### Verify the mock version (no hardware needed)

```bash
python cli.py --mock
```

This designs a filter, generates a test signal, quantizes both, runs them
through an in-process mock FPGA over a real Linux pty, and asserts the result
matches `an5165.dsp.reference_fir_fft()` **exactly**. A successful run prints:

```
OK (mock): FIR and FFT match the software reference model (fft_scale_exp=N)
filter=lowpass taps=63 fir_out[:5]=[...] fft_re[:5]=[...] fft_im[:5]=[...]
```

Try other filter kinds to exercise all four code paths:

```bash
python cli.py --mock --filter highpass --low 15e6
python cli.py --mock --filter bandpass --low 5e6 --high 30e6
python cli.py --mock --filter bandstop --low 5e6 --high 30e6
```

A non-zero exit code (1) and a `MISMATCH: ...` message on stderr means the
mock's response diverged from the reference model — that would indicate a
bug in `protocol.py`, `dsp.py`, or `mock_fpga.py` itself, since in mock mode
both sides of the comparison run in this same process.

### Run against real hardware

Once the Discovery Kit is flashed with the AN5165 bitstream and connected
over USB (see `../` and the AN5165 application note for the board/programming
side of this), find its serial device — typically:

```bash
ls /dev/ttyACM* /dev/ttyUSB* 2>/dev/null
```

Then drop `--mock` and pass `--port` instead:

```bash
python cli.py --port /dev/ttyACM0
python cli.py --port /dev/ttyACM0 --filter bandpass --low 5e6 --high 30e6 --f1 8e6 --f2 40e6
```

Without `--mock`, the CLI does not compare against the software reference
model (there's nothing to compare against outside a real chip) — it just
prints `Run complete.` followed by the first five values of `fir_out`,
`fft_re`, and `fft_im`.

**Before trusting real-hardware numbers**, read the "TWO OPEN ASSUMPTIONS"
section of `ReverseEngineering.txt`: the exact 63-coefficient-to-127-tap
mapping and which 256 of the 1024 FIR samples feed the FFT are both
unconfirmed against actual hardware. If real output looks structurally
plausible (e.g. a lowpass filter visibly attenuates the higher of the two
test tones) but doesn't bit-match `reference_fir_fft()`, that's expected
until those two assumptions are calibrated against a real capture.

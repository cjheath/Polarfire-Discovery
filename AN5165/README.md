# The AN5165 demo: driver and gateware

An Ubuntu-native, from-scratch driver for Microchip's **AN5165** PolarFire SoC
DSP FIR Filter Demo — talks the same UART protocol as the original
Windows-only GUI, so you don't need a Windows VM just to exercise the
Discovery Kit's pre-loaded FIR+FFT bitstream.

There are two ways to drive it: a headless `cli.py` (protocol/DSP layer,
built and verified first) and a `gui.py` windowed application (PySide6 +
pyqtgraph) that mirrors the structure and workflow of the original demo GUI
— Filter Setting / Filter Input / Filter Output / Text Viewer tabs, a
Connect/Start workflow, a status bar — without copying Microchip's exact
icons or branding.

**Where things are**

| Folder | What it holds |
|---|---|
| `driver/` | the Python driver: `cli.py`, `gui.py`, the `an5165` package, `probes/` and the tests |
| `HDL/` | a clean-room SystemVerilog rewrite of the demo's gateware, with its tests |
| `DemoHardware.md` | what the demo's hardware does and how to write a replacement for it |
| `ReverseEngineering.txt` | how I worked it out (a local progress file; git ignores it) |

**Shortcuts:** `make help` in this folder lists every test, simulation and board command.
The commands below run in `driver/` unless they say otherwise.

## INSTALL

Requires Python 3 already installed (this was built and tested against
Python 3.11.2; anything 3.9+ should work). If Python 3 itself isn't
installed yet: `sudo apt-get install -y python3 python3-pip python3-venv`.

From the repository's top folder:

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements.txt
```

`requirements.txt` pulls in `pyserial`, `numpy`, `scipy`, `pytest` for the
CLI/tests, plus `PySide6`, `pyqtgraph`, and `pytest-qt` for the GUI.

**GUI-only system dependency:** PySide6 (Qt) needs a handful of system
shared libraries beyond what `pip` installs, which on Debian/Ubuntu means:

```bash
sudo apt-get install -y libglib2.0-0 libgl1 libegl1 libxkbcommon0 libdbus-1-3
```

Without these, `import PySide6` itself fails with something like
`ImportError: libglib-2.0.so.0: cannot open shared object file`. This also
affects the test suite as a whole once `pytest-qt` is installed: pytest-qt
tries to import a Qt binding as soon as pytest starts (before it even knows
which tests you asked for), so a missing library there will crash the
*entire* `pytest` run, not just the GUI tests. If you need to run the
non-GUI tests before installing these libraries, disable the plugin
explicitly: `pytest -p no:pytest-qt AN5165/driver/tests/test_protocol.py AN5165/driver/tests/test_dsp.py`.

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
make -C AN5165 test          # or: pytest AN5165/driver/tests -v
```

All of them are hardware-free (and display-free — none of them open a real
window) — `driver/tests/test_protocol.py` exercises the wire protocol against an
in-process mock FPGA (`an5165/mock_fpga.py`), `driver/tests/test_dsp.py` covers
filter design, signal generation, quantization, and the integer-exact
reference model, `driver/tests/test_reference_model.py` checks that model against vectors
captured from the board, and `driver/tests/test_gui_worker.py` covers the GUI's background
worker (`an5165/gui/worker.py`) using `pytest-qt`'s `qtbot` fixture.

If you're on a machine with no display at all (like this project's own dev
sandbox), run the whole suite under Qt's offscreen platform plugin so
`test_gui_worker.py` doesn't need a real one:

```bash
QT_QPA_PLATFORM=offscreen pytest AN5165/driver/tests -v
```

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
| `--amplitude AMPLITUDE` | `0.25` | Test-signal amplitude as a fraction of full scale (0–1). Keep this comfortably below 1.0 to avoid `int16` overflow during quantization (see the numeric-format notes). |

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
OK (mock): FIR (from sample 173) and FFT match the software reference model (fft_scale_exp=N)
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
over USB (see the AN5165 application note for the board/programming
side of this), find its serial device — typically:

```bash
ls /dev/ttyACM* /dev/ttyUSB* 2>/dev/null
```

Then drop `--mock` and pass `--port` instead:

```bash
python cli.py --port /dev/ttyACM0
python cli.py --port /dev/ttyACM0 --filter bandpass --low 5e6 --high 30e6 --f1 8e6 --f2 40e6
```

The CLI checks the hardware result against the same reference model. It
compares the FIR output from sample 173 on, because the FIR keeps its delay
line between runs and the earlier samples depend on whatever the board ran
last. It compares the FFT against the `fir_out` the board returned. Both
comparisons are bit-exact. A mismatch prints a `MISMATCH (hardware): ...`
message on stderr and exits with code 1.

## Running the GUI

```bash
python3 gui.py
```

This opens a window with a top bar (port selector, **Sampling clock**,
**Connect**, **Start**) and four tabs, mirroring the original demo GUI's layout without copying its
icons/branding:

1. **Filter Setting** — choose a filter type and cutoff(s), click
   **Generate Filter**; the Filter Response and Filter Coefficients plots
   update immediately (this is a local design-time preview — nothing is
   sent to hardware yet).
2. **Filter Input** — choose two test-tone
   frequencies and an amplitude, click **Generate Signal**; the time-domain
   signal and its local FFT preview update immediately (also local, no
   hardware involved yet).
3. **Filter Output** — stays empty until you actually run against a
   link (see workflow below); then shows the returned FIR output and its
   FFT magnitude against frequency in Hz, from 0 to half the sampling clock.
   The hardware returns its FFT bins rotated by one; the plot puts them back
   in order.
4. **Text Viewer** — a 4-column table of raw values (coefficients, input
   samples, output samples, output FFT magnitude), populated after a run.

The **Sampling clock** box in the top bar is the only clock setting. Filter
and signal design use it, and every plot drawn against frequency (the filter
response, the input spectrum and the output spectrum) uses it for its Hz axis.
If you change it after generating a filter or signal, the existing data stays
as it is and the axes are redrawn at the new clock; press **Generate** again to
design for the new clock. The default is `dsp.DEFAULT_SAMPLING_HZ` (200 MHz),
the same as the CLI's `--fs`. The board's real clock is not confirmed
(see `DemoHardware.md` section 2).

**Workflow**, same order as the original GUI:

1. Pick a port in the top-left dropdown — either a real device (e.g.
   `/dev/ttyACM0`, auto-listed if connected) or **"Mock (no hardware)"** to
   run entirely against the same in-process mock FPGA the CLI's `--mock`
   uses, with no board required. You can also type a port manually (the
   dropdown is editable) if yours isn't auto-detected. The syntax for a
   port discovered using libusb is "ftdi://0x1514:0x2008/4"
2. Click **Connect**. The status bar at the bottom updates from
   `None | None | Disconnected` to `<port> | 115200 | Connected` (or shows
   an error dialog if the connection failed). Click it again (now labeled
   **Disconnect**) to close the link.
3. Go to **Filter Setting** and click **Generate Filter**;
4. Go to **Filter Input** and click **Generate Signal**. Both must be done
   at least once before starting a run.
5. Click **Start**. This sends the currently-generated coefficients and
   signal over the link and populates the **Filter Output** and
   **Text Viewer** tabs when the result comes back. `Start` is disabled
   while a run is in flight and while disconnected.

All serial I/O runs on a background thread (`an5165/gui/worker.py`) so the
window never freezes while waiting on the link; errors surface as a dialog
and in the status bar rather than crashing the app.

### Running the GUI with no display at all

If you're testing on a headless machine (no X server / Wayland at all,
like this project's own dev sandbox), Qt's offscreen platform plugin lets
the app run without a real display -- useful for smoke-testing that it
still starts up and completes a mock run, though obviously you won't see
anything:

```bash
QT_QPA_PLATFORM=offscreen python3 gui.py
```

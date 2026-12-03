# The AN5165 demo: the Python host app

This folder contains the Python host app for Microchip's [AN5165](../Acronyms.md#an5165) PolarFire [SoC](../Acronyms.md#soc) [DSP](../Acronyms.md#dsp) [FIR](../Acronyms.md#fir) Filter Demo.
The gateware that it talks to, and the hardware specification, are in `../AN5165.hdl/`. The driver speaks the same [UART](../Acronyms.md#uart) protocol as Microchip's Windows-only [GUI](../Acronyms.md#gui), so you
do not need a Windows virtual machine to exercise the pre-loaded FIR and [FFT](../Acronyms.md#fft) bitstream of the
Discovery Kit.

The driver offers two ways to run the demo. The headless `cli.py` runs one filter and checks the
result, and the windowed `gui.py` (PySide6 and pyqtgraph) follows the structure and workflow of the
original demo GUI: a Filter Setting tab, a Filter Input tab, a Filter Output tab and a Text Viewer
tab, a Connect and Start workflow, and a status bar. It does not copy Microchip's icons or branding.

| Folder | What it holds |
|---|---|
| `driver/` | the Python driver: `cli.py`, `gui.py`, the `an5165` package, `probes/` and the tests |
| `ReverseEngineering.txt` | a progress log of how the hardware was worked out (a local file that git ignores) |

`make help` in this folder lists every test, simulation and board command. The commands below run in
`driver/` unless they say otherwise.

## Install

The driver needs Python 3.10 or later. The tests pass under Python 3.14 (macOS) and under Python
3.10.12 (Ubuntu 22.04), and the GUI runs against the demo board's real hardware. On Ubuntu 22.04 the stock `python3` is 3.10, and `python3 -m venv` fails until you add its module:
`sudo apt install python3.10-venv` (`python3-venv` does the same). Other Debian or Ubuntu releases need
`sudo apt-get install -y python3 python3-pip python3-venv`.

From the top folder of the repository, three commands create the environment and install the
packages:

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install -r requirements.txt
```

The file `requirements.txt` lists `pyserial`, `pyftdi`, `numpy`, `scipy` and `pytest` for the [CLI](../Acronyms.md#cli) and
the tests, and `PySide6`, `pyqtgraph` and `pytest-qt` for the GUI. Run `source .venv/bin/activate`
again in every new shell before you run anything below, because every command assumes that the
environment is active.

PySide6 (Qt) needs a handful of system libraries beyond what `pip` installs. On Debian or Ubuntu they
come from one command:

```bash
sudo apt-get install -y libglib2.0-0 libgl1 libegl1 libxkbcommon0 libdbus-1-3
```

Without them, `import PySide6` fails with an error such as `ImportError: libglib-2.0.so.0: cannot
open shared object file`. The whole `pytest` run fails too, once `pytest-qt` is installed, because
`pytest-qt` imports a Qt binding as soon as pytest starts. Until you install the libraries, you can
run the non-GUI tests by disabling the plugin:
`pytest -p no:pytest-qt AN5165.py/driver/tests/test_protocol.py AN5165.py/driver/tests/test_dsp.py`.

Use `python3 -m pip install ...` rather than a bare `pip install ...`. On some systems the `pip` on
your `PATH` belongs to a different interpreter than the `python3` you run, and it installs the
packages where `cli.py` cannot see them. The symptom is that `pytest` passes (its script carries the
interpreter of the environment) while `python3 cli.py --mock` fails with `ModuleNotFoundError: No
module named 'numpy'`. The command `python3 -m pip` always installs for the `python3` you just
typed. If you meet this mismatch, `which python3` should point inside `.venv/bin/`, and `python3 -m
pip show numpy` shows what is installed for that interpreter.

To run against the real board, your account needs permission to open the serial device (usually
`/dev/ttyACM0` or `/dev/ttyUSB0` for the USB-UART bridge of the Discovery Kit). On most Debian or
Ubuntu systems that means membership of the `dialout` group:

```bash
sudo usermod -a -G dialout $USER
# then log out and back in (or `newgrp dialout`) for it to take effect
```

On macOS, no driver binds to the bridge (it appears as Microchip's "Embedded FlashPro5", [USB](../Acronyms.md#usb) ID
`0x1514:0x2008`), so you reach it through libusb with a pyftdi URL, as the section on real hardware
shows.

## Use

### Run the test suite

```bash
make -C AN5165.py test          # or: pytest AN5165.py/driver/tests -v
```

None of the tests needs the board or a display. The test `driver/tests/test_protocol.py` exercises
the wire protocol against an in-process mock [FPGA](../Acronyms.md#fpga) (`an5165/mock_fpga.py`), and `driver/tests/test_dsp.py`
covers filter design, signal generation, quantization and the integer-exact reference model. The test
`driver/tests/test_reference_model.py` checks that model against vectors captured from the board, and
`driver/tests/test_gui_worker.py` covers the background worker of the GUI (`an5165/gui/worker.py`)
with the `qtbot` fixture of `pytest-qt`.

A machine without any display runs the whole suite under the offscreen platform plugin of Qt, so that
`test_gui_worker.py` does not need a real display:

```bash
QT_QPA_PLATFORM=offscreen pytest AN5165.py/driver/tests -v
```

### The command line (`cli.py`)

```
python cli.py [-h] [--mock] [--port PORT]
              [--filter {lowpass,highpass,bandpass,bandstop}]
              [--window {rectangle,hamming,blackman}]
              [--fs FS] [--low LOW] [--high HIGH]
              [--f1 F1] [--f2 F2] [--amplitude AMPLITUDE]
```

| Option | Default | Meaning |
|---|---|---|
| `--mock` | off | Runs against an in-process mock FPGA (`an5165.mock_fpga`) instead of a real serial port, so no hardware is needed. |
| `--port PORT` | — | Names the serial device, for example `/dev/ttyACM0`. It is **required unless you give `--mock`**, and `--mock` overrides it. |
| `--filter {lowpass,highpass,bandpass,bandstop}` | `lowpass` | Chooses the filter type to design (as in the Filter Settings tab of the original GUI). |
| `--window {rectangle,hamming,blackman}` | `rectangle` | Chooses the window of the filter design. The rectangle has the narrowest transition and the weakest stopband (the default 10 to 20 MHz bandpass lets a 5 MHz tone through 30 dB down). Hamming and Blackman widen the transition and deepen the stopband (58 and 78 dB down at 5 MHz). The Filter Window box of the GUI offers the same three. |
| `--fs FS` | `200e6` | Sets the sampling frequency in Hz. |
| `--low LOW` | `10e6` | Sets the low cutoff frequency in Hz, which every filter type uses. |
| `--high HIGH` | `20e6` | Sets the high cutoff frequency in Hz. `bandpass` and `bandstop` **require it** and raise an error without it. |
| `--f1 F1` | `5e6` | Sets the frequency in Hz of the first test tone in the generated input signal. |
| `--f2 F2` | `50e6` | Sets the frequency in Hz of the second test tone. |
| `--amplitude AMPLITUDE` | `0.25` | Sets the test-signal amplitude as a fraction of full scale (0 to 1). Keep it well below 1.0 to avoid `int16` overflow during quantization. |

The wire protocol fixes two counts, so you cannot configure them. A run sends 64 filter coefficients
(`an5165.protocol.N_COEFFS`, the unique half of the 127-tap symmetric filter) and 1024 samples
(`an5165.protocol.N_SAMPLES`).

### Verify the mock version

```bash
python cli.py --mock
```

The command designs a filter, generates a test signal, quantizes both, and runs them through an
in-process mock FPGA over a real Linux pty. It then asserts that the result matches
`an5165.dsp.reference_fir_fft()` **exactly**. A successful run prints:

```
OK (mock): FIR (from sample 173) and FFT match the software reference model (fft_scale_exp=N)
filter=lowpass taps=64 fir_out[:5]=[...] fft_re[:5]=[...] fft_im[:5]=[...]
```

These three commands exercise the other three filter types:

```bash
python cli.py --mock --filter highpass --low 15e6
python cli.py --mock --filter bandpass --low 5e6 --high 30e6
python cli.py --mock --filter bandstop --low 5e6 --high 30e6
```

A non-zero exit code (1) with a `MISMATCH: ...` message on stderr means that the response of the mock
diverged from the reference model. In mock mode both sides of the comparison run in the same process,
so the cause is a bug in `protocol.py`, `dsp.py` or `mock_fpga.py` itself.

### Run against the real board

The board must carry the AN5165 bitstream and connect to your computer over USB (the AN5165
application note describes the programming). The board answers the connect byte only once after each
reset, so press the user switch (the pin T19 button, which resets the fabric) or power-cycle the
board before each session.

On Linux, the serial device is typically one of:

```bash
ls /dev/ttyACM* /dev/ttyUSB* 2>/dev/null
```

Drop `--mock` and pass `--port` instead:

```bash
python cli.py --port /dev/ttyACM0
python cli.py --port /dev/ttyACM0 --filter bandpass --low 5e6 --high 30e6 --f1 8e6 --f2 40e6
```

On macOS, pass the pyftdi URL of the bridge. Interface 4 carries the demo's UART, and interface 3 is
a separate factory test console:

```bash
python cli.py --port ftdi://0x1514:0x2008/4
```

The CLI checks the hardware result against the same reference model. It compares the FIR output from
sample 173 on, because the FIR keeps its delay line between runs, so the earlier samples depend on
whatever the board ran last. It compares the FFT against the `fir_out` that the board returned. Both
comparisons are bit-exact. A mismatch prints a `MISMATCH (hardware): ...` message on stderr and exits
with code 1.

## The GUI

```bash
python3 gui.py
```

The window has a top bar (port selector, **Sampling clock**, **Connect** and **Start**) and four
tabs that follow the layout of the original demo GUI:

1. The **Filter Setting** tab chooses a filter type and cutoff frequencies. The **Generate Filter**
   button updates the Filter Response and Filter Coefficients plots at once. This is a local
   design-time preview, and nothing goes to the hardware.
2. The **Filter Input** tab chooses two test-tone frequencies and an amplitude. The **Generate Signal**
   button updates the time-domain signal and its local FFT preview at once, also without the hardware.
3. The **Filter Output** tab stays empty until you run against a link (see the workflow below). Then
   it shows the returned FIR output and its FFT against frequency in Hz, from 0 to half the sampling
   clock, with the input drawn in grey behind the output. The time plot uses one amplitude axis for
   both, and the spectrum is in dB below full scale for both (a fixed -120 to 0 dB axis), so the
   attenuation of the filter shows as the gap between the curves, and a line above the plot gives the
   peak of the input, the peak of the output and their ratio in dB. The hardware returns its FFT
   bins rotated by one, and the plot puts them back in order. It also scales the FFT down by a power
   of two that it does not return, and the tab recovers that power from the output samples with the
   bit-exact model, so the levels are absolute.
4. The **Text Viewer** tab is a table with four columns of raw values (coefficients, input samples,
   output samples and output FFT magnitude), and it fills after a run.

The **Sampling clock** box in the top bar is the only clock setting. Filter and signal design use it,
and every plot against frequency (the filter response, the input spectrum and the output spectrum)
uses it for its Hz axis. If you change it after you generate a filter or signal, the existing data
stays as it is and the axes redraw at the new clock. **Start** designs the filter and the signal again
from the settings on screen, so a run always uses the clock and settings that you see. The default is `dsp.DEFAULT_SAMPLING_HZ` (200 MHz), the same as `--fs` in the CLI. The
real clock of the board is unconfirmed (see `../AN5165.hdl/DemoHardware.md` section 2).

The workflow follows the order of the original GUI:

1. Pick a port in the dropdown at the top left. The dropdown lists each real device it detects (for
   example `/dev/ttyACM0`) and **"Mock (no hardware)"**, which runs against the same in-process mock
   FPGA as `--mock`. The dropdown is editable, so you can type a port that it does not detect, such
   as the libusb URL `ftdi://0x1514:0x2008/4`.
2. Click **Connect**. The status bar at the bottom changes from `None | None | Disconnected` to
   `<port> | 115200 | Connected`, or an error dialog appears if the connection fails. The button then
   reads **Disconnect**, and a second click closes the link.
3. Go to **Filter Setting** and choose a filter. **Generate Filter** previews it, which is optional.
4. Go to **Filter Input** and choose the tones. **Generate Signal** previews them, which is optional.
5. Click **Start**. The button designs the filter and the signal from the current settings, sends them over the link, and the
   **Filter Output** and **Text Viewer** tabs fill when the result comes back. **Start** is disabled
   while a run is in flight and while the GUI is disconnected.

All serial I/O runs on a background thread (`an5165/gui/worker.py`), so the window never freezes
while it waits on the link, and an error appears as a dialog and in the status bar instead of
crashing the app.

### The GUI without a display

On a headless machine (no X server or Wayland), the offscreen platform plugin of Qt lets the app run
without a real display. That is useful for a smoke test that the app starts and completes a mock run,
although you see nothing:

```bash
QT_QPA_PLATFORM=offscreen python3 gui.py
```

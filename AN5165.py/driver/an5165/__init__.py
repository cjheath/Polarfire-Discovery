"""Ubuntu-native driver for Microchip's AN5165 PolarFire SoC DSP FIR Filter Demo.

This driver speaks the same UART protocol as the original Windows-only GUI,
which AN5165.py/ReverseEngineering.txt derives from UART_IF.v.

Importing this package puts CoreIP/model on the import path, so
`import corefft` (the bit-exact model of the CoreFFT block) works wherever
you run from.
"""

import pathlib
import sys

_MODEL = pathlib.Path(__file__).resolve().parents[3] / "CoreIP" / "model"
if str(_MODEL) not in sys.path:
    sys.path.insert(0, str(_MODEL))

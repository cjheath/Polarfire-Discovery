"""Ubuntu-native driver for Microchip's AN5165 PolarFire SoC DSP FIR Filter Demo.

Talks the same UART protocol as the original Windows-only GUI, reverse-engineered
from UART_IF.v (see ../../ReverseEngineering.txt for the full derivation).

The bit-exact model of the CoreFFT block lives in CoreIP/model (corefft.py). Importing this
package puts that folder on the import path, so `import corefft` works wherever you run from.
"""

import pathlib
import sys

_MODEL = pathlib.Path(__file__).resolve().parents[3] / "CoreIP" / "model"
if str(_MODEL) not in sys.path:
    sys.path.insert(0, str(_MODEL))

#!/usr/bin/env python3
"""GUI entry point for the AN5165 driver.

    python3 gui.py

The GUI follows the layout and workflow of the original Windows-only demo
GUI, as an5165/gui/__init__.py describes. AN5165.py/README.md has the setup and
usage instructions.
"""

from __future__ import annotations

import sys

from PySide6.QtWidgets import QApplication

from an5165.gui.main_window import MainWindow


def main() -> int:
    app = QApplication(sys.argv)
    window = MainWindow()
    window.resize(1100, 750)
    window.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())

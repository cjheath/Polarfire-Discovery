"""Plot helpers shared by the tabs."""

from __future__ import annotations

import numpy as np
import pyqtgraph as pg


def show_curve(plot: pg.PlotWidget, x: np.ndarray, y: np.ndarray, **style) -> None:
    """Replace the curve on plot and fit both axes to it, even if you zoomed or panned the view earlier."""
    show_curves(plot, [(x, y, style)])


def show_curves(plot: pg.PlotWidget, curves, y_range: tuple[float, float] | None = None) -> None:
    """Replace the curves on plot, each an (x, y, style) triple, and fit the x axis to them.

    The y axis fits the curves too, or takes y_range if you give one, so that several runs show on one scale.
    """
    plot.clear()
    for x, y, style in curves:
        plot.plot(x, y, **style)
    plot.enableAutoRange()
    if y_range is not None:
        plot.setYRange(*y_range, padding=0)

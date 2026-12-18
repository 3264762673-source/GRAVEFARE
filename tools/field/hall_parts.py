"""Shared ceramic collars, window arches and local filament cages."""

from math import pi, cos, sin
import numpy as np
import hall_form as f
from hall_form import X, Y, Z, V


def rim(m, center, axis, width, radius, color, n=14, ends=True):
    origin = V(center)
    r = axis * width * 0.5
    m.band(origin - r, origin + r, radius, color, n, ends=ends)


def collar(m, center, axis, r, color=f.COPPER, n=12, glaze=False):
    o = V(center)
    for t in [-1, 1]:
        rim(m, o + axis * (0.27 * t * r), axis, 0.15 * r, r * 1.25, f.BRASS, n)
    rim(m, o, axis, 0.46 * r, r * 1.16, f.MILK if glaze else color, n, False)


def lamp(m, pos, r=0.17, c=f.LAMP, n=8):
    o = V(pos)
    rim(m, o, Y, 2.5 * r, r, c, n, False)
    for s in [-1, 1]:
        rim(m, o + Y * (s * r * 1.25), Y, 0.46 * r, 1.24 * r, f.HEMATITE, n)
        rim(m, o + Y * (s * r * 1.48), Y, 0.2 * r, 1.04 * r, f.BRASS, n)
    rim(m, o, Y, 0.16 * r, 1.05 * r, f.GRATE, n, False)
    for sign in [-1, 1]:
        m.box(
            o + sign * X * (r * 0.62) + Z * r,
            (r * 0.128, r * 2.5, r * 0.125),
            f.COAL,
            ends=False,
        )


def arched_window(m, base, width, height, c=f.FIRE, iron=f.IRON, n=12):
    """Inlaid furnace door. The bars stand away from the hot wall."""
    r = width * 0.5
    o = V(base)
    peak = o + Y * (height - r)
    m.face(
        [o - r * X, o + r * X]
        + [peak + r * (cos(t) * X + sin(t) * Y) for t in np.linspace(0, pi, n + 1)],
        c,
    )
    m.arch(peak + Z * 0.09, r, 0.13, 0.2, iron, n)
    m.arch(peak + Z * 0.16, r + 0.095, 0.06, 0.07, f.BRASS, n)
    for side in [-1, 1]:
        m.box(
            o + side * X * r + Y * (height - r) * 0.5 + Z * 0.09,
            (0.13, height - r, 0.21),
            iron,
        )
        m.box(
            o + side * X * (r + 0.095) + Y * (height - r) * 0.5 + Z * 0.16,
            (0.055, height - r, 0.065),
            f.COPPER,
        )
    for y in [0, height - r]:
        m.box(o + Y * y + Z * 0.13, (width, 0.095, 0.075), f.GRATE)
    for xx in np.linspace(-0.72, 0.72, 7):
        h = height - r + r * np.sqrt(1 - xx * xx)
        m.box(o + X * xx * r + Y * h * 0.5 + Z * 0.16, (0.058, h, 0.085), f.COAL)
    m.box(o + Y * ((height - r) * 0.53) + Z * 0.11, (width, 0.055, 0.06), iron)

"""Rebuild the four outer rows of the Dead Letter Yard.

    python3 -B tools/field/freight_city.py
    python3 -B tools/field/freight_city.py --check

The original 478 survey owns the street setbacks, occupied shifts, chimney
marks and break for the transfer lift. Dressings are separate from its random
stream. The night station reads these finishes in ironhouse.gdshader.
"""

from __future__ import annotations

import argparse
from math import atan2, cos, hypot, pi, sin
from pathlib import Path
from random import Random
import struct
from typing import NamedTuple

if __package__:
    from .line_fittings import Mesh, cross, sub, unit
    from .span_car import dot
    from .yard_crate import normal
else:
    from line_fittings import Mesh, cross, sub, unit
    from span_car import dot
    from yard_crate import normal


OUTPUT = Path(__file__).resolve().parents[2] / "game/greyline/yard/FreightCity.tres"
STEEL, COPPER, STONE, PATINA = 0, 1, 2, 3
PANE, SODIUM, ICE, BEACON = 7, 10, 11, 12
STREETS = (
    ((0, 0, -68), 0),
    ((-40, 0, 16), pi / 2),
    ((40, 0, 16), -pi / 2),
    ((0, 0, 87), pi),
)

# The track, every side entrance, all roof routes, plus clearance for
# dialogue and combat cameras. No cap or side facing this volume is culled.
EYE_MIN = (-38, -2, -65)
EYE_MAX = (38, 14, 84)


class Factory(NamedTuple):
    street: int
    number: int
    x: float
    y: float
    z: float
    width: float
    lamps: tuple
    stack: float


def layout():
    rng = Random(478)
    for index in range(len(STREETS)):
        for i in range(-4, 5):
            x = 15.8 * i + rng.uniform(-1.15, 1.15)
            if index == 0 and i == 0:
                continue
            y = rng.uniform(10.4, 18.8) + (0 if i % 3 else 6)
            width = rng.uniform(9, 14.5)
            z = rng.uniform(-6, -1)
            lamps = []
            for row in range(3):
                if y - 1.68 - 2.15 * row >= 5.2:
                    lamps.append(tuple(j for j in range(7) if rng.random() <= 0.52))
            stack = rng.uniform(6, 13.5) if i % 3 else 0
            yield Factory(index, i, x, y, z, width, tuple(lamps), stack)


class Works(Mesh):
    """The city is one opaque batch. Omit faces on the far sides of the
    chimneys, sheds and roofs, using the full viewing volume in world space.
    """

    def face(self, points, enamel, occlusion=0.0):
        a, b, c = [self.world(p) for p in points[:3]]
        n = unit(cross(sub(b, a), sub(c, a)))
        support = tuple(hi if axis > 0 else lo for axis, lo, hi in zip(n, EYE_MIN, EYE_MAX))
        if dot(sub(support, a), n) < -0.001:
            return
        super().face(points, enamel, 0.0)

    def pane(self, x, y, z, w, h, paint, side=0):
        """Face the yard, or wrap a return on the exposed end wall.
        The four corner UVs encode the old shader's recessed glass mask.
        """
        pts = []
        for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            a, b = u * w * 0.5, v * h * 0.5
            pts.append((x if side else x + a, y + b, z - side * a))
        before = len(self.points)
        self.face(pts, paint)
        if paint in (SODIUM, ICE) and len(self.points) > before:
            self.attributes[-32:] = struct.pack("<8f", paint, 2, paint + 0.25, 2, paint + 0.25, 3, paint, 3)

    def beam(self, a, b, z, width, depth, coat):
        x, y = a
        u, v = b
        self.plate(
            (x + u) * 0.5,
            (y + v) * 0.5,
            z,
            hypot(u - x, v - y),
            width,
            depth,
            coat,
            turn=atan2(v - y, u - x),
        )

    def ribbon(self, a, b, z, width, coat):
        """Thin raised trims are subpixel in depth even at the yard edge."""
        x, y = a
        u, v = b
        k = width * 0.5 / hypot(u - x, v - y)
        dx, dy = (v - y) * k, (x - u) * k
        self.face(
            [(x + dx, y + dy, z), (u + dx, v + dy, z), (u - dx, v - dy, z), (x - dx, y - dy, z)], coat
        )

    def stack(self, x, z, levels, count=8):
        angles = [-2 * pi * (i + 0.5) / count for i in range(count)]
        previous = None
        for y, r, coat in levels:
            ring = [(x + cos(t) * r, y, z + sin(t) * r) for t in angles]
            if previous:
                self.band(previous, ring, coat)
            previous = ring
        self.face(previous, PANE)


def chimney(m, lot):
    x, y, z, w = lot.x, lot.y, lot.z, lot.width
    if lot.stack:
        h = y + 1.67
        k = lot.stack
        hot = ICE if lot.street in (1, 3) else SODIUM
        m.stack(
            x - w * 0.23,
            z - 4.27,
            (
                (h, 1.40, STEEL),
                (h + 1.01, 1.31, PATINA),
                (h + k * 0.64, 1.064, STEEL),
                (h + k * 0.70, 1.27, COPPER),
                (h + k * 0.715, 0.952, STEEL),
                (h + k * 0.81, 0.952, hot),
                (h + k * 0.89, 1.302, PATINA),
                (h + k, 0.854, STEEL),
            ),
        )
    if lot.number % 4 == 0:
        m.stack(
            x,
            z - 4,
            (
                (y + 2, 2.9, STEEL),
                (y + 5, 2.1, STEEL),
                (y + 8, 2.1, PATINA),
                (y + 8.7, 2.3, COPPER),
                (y + 13, 0.186, STEEL),
                (y + 15, 0.077, BEACON),
            ),
        )


def glazing(m, lot):
    """The hot windows stay at their original locations. An overhanging
    concrete head and the end returns frame them from oblique approaches.
    """
    x, y, z, w = lot.x, lot.y, lot.z, lot.width
    for row, lamps in enumerate(lot.lamps):
        h = y - 1.68 - row * 2.15
        m.pane(x, h, z + 0.052, w * 0.675, 1.27, PANE)
        for j in lamps:
            metal = SODIUM if lot.number % 3 or j % 2 else ICE
            m.pane(x + (j - 3) * 0.089 * w, h, z + 0.091, w * 0.052, 0.94, metal)
        m.pane(x, h - 0.78, z + 0.142, w * 0.73, 0.22, STEEL)
    for side in (-1, 1):
        u = x + side * w * 0.5
        m.pane(u + side * 0.045, y - 3.795, z - 3.37, 4.58, 5.59, STEEL, side)
        for n in range(3):
            h = y - 1.65 - 2.14 * n
            m.pane(u + side * 0.062, h, z - 3.37, 4.23, 1.28, PANE, side)
            if (n + side * lot.number + lot.street) % 4 == 0:
                m.pane(u + side * 0.084, h, z - 3.41, 1.28, 0.87, ICE if lot.number % 2 else SODIUM, side)
        m.plate(u, y * 0.5, z - 6.24, 0.52, y + 0.5, 0.73, STEEL)
        m.pane(u + side * 0.13, y - 3.79, z - 2.13, 0.26, 5.8, COPPER, side)


def clerestory(m, lot):
    """Sawtooth ridges, a tall curved fanlight or a smaller stepped roof.
    Each profile reads at the scale of the wire bridges over the yard.
    """
    x, y, z, w = lot.x, lot.y, lot.z, lot.width
    kind = (lot.number + lot.street) % 3
    m.plate(x, y + 1.08, z - 4, w * 0.64, 2.19, 5.2, PATINA)
    m.plate(x, y + 2.12, z - 4, w * 0.736, 0.32, 5.59, STEEL)
    m.pane(x, y + 1.14, z - 1.36, w * 0.56, 1.14, PANE)
    if kind == 0:
        # A sloping north light with an opaque end plate at each return.
        for i in (-1, 0, 1):
            a = x + i * w * 0.204
            left = (a - w * 0.094, y + 2.27)
            peak = (a + w * 0.076, y + 3.83)
            m.beam(left, peak, z - 2.31, 0.217, 2.08, STEEL)
            m.face(
                [(left[0], left[1], z - 1.34), (peak[0], left[1], z - 1.34), (peak[0], peak[1], z - 1.34)],
                PATINA,
            )
            m.pane(peak[0], y + 2.98, z - 2.32, 2.02, 1.49, PANE, 1)
    elif kind == 1:
        # Vent crown over a night shift house. The first and last chords
        # rest on the parapet; the others follow a shallow ellipse.
        previous = None
        for i in range(7):
            angle = pi * (1 - i / 6)
            top = (x + w * 0.292 * cos(angle), y + 2.21 + 2.1 * sin(angle), z - 1.21)
            base = (top[0], y + 2.15, z - 1.21)
            lip = (top[0] + 0.145 * cos(angle), top[1] + 0.145 * sin(angle), z - 1.123)
            foot = (top[0] - 0.145 * cos(angle), top[1] - 0.145 * sin(angle), z - 1.123)
            if previous:
                a, b, c, d = previous
                m.face([a, base, top, b], STEEL)
                m.face([c, d, foot, lip], COPPER)
            previous = (base, top, lip, foot)
        m.pane(x, y + 2.89, z - 1.16, w * 0.274, 0.78, PANE)
    else:
        # Twin vertical vent shafts with wide zinc lips.
        for sign in (-1, 1):
            sx = x + sign * w * 0.268
            m.plate(sx, y + 1.85, z - 1.93, w * 0.131, 3.66, 1.47, STEEL)
            m.plate(sx, y + 3.61, z - 1.93, w * 0.164, 0.43, 1.78, PATINA)


def mill(m, lot):
    x, y, z, w = lot.x, lot.y, lot.z, lot.width
    m.plate(x, y * 0.5, z - 3.6, w, y, 7.2, STONE if lot.number % 2 == 0 else STEEL)
    m.plate(x, y - 0.12, z - 3.6, w + 0.6, 0.38, 7.8, COPPER)
    for side in (-1, 1):
        u = x + side * w * 0.386
        m.plate(u, y * 0.5, z, w * 0.09, y + 0.53, 0.8, STEEL)
        m.plate(u, y + 0.89, z, w * 0.057, 2.15, 0.64, COPPER)
        m.pane(u, y - 0.56, z + 0.465, w * 0.13, 0.42, PATINA)
    glazing(m, lot)
    clerestory(m, lot)
    chimney(m, lot)
    # Dark parcel shutters and service ledges below the sorting windows.
    # Lower factories already end against the yard's retaining wall.
    if y > 14:
        top = y - 7.48
        m.plate(x, top, z + 0.32, w * 0.659, 0.55, 1.16, PATINA)
        for side in (-1, 1):
            u = x + side * w * 0.154
            m.pane(u, top - 3.45, z + 0.078, 0.272 * w, 6.31, PANE)
            m.pane(u, top - 1.07, z + 0.128, 0.236 * w, 0.46, STEEL)
            m.pane(u, top - 1.85, z + 0.128, 0.236 * w, 0.46, STEEL)
            m.pane(u, top - 2.63, z + 0.128, 0.236 * w, 0.46, STEEL)
            m.ribbon(
                (u - side * w * 0.086, top - 0.16),
                (u + side * w * 0.06, top - 2.6),
                z + 0.188,
                0.29,
                PATINA,
            )


def exchange(m, lot):
    """Taller exchange houses sit on the second line. Stagger the ridges
    under the three existing aerials without filling the gaps between them.
    """
    if lot.number % 3 == 1:
        return
    x, y, z, w = lot.x + 2.1, lot.y, lot.z - 16, lot.width
    m.plate(x, y * 0.36, z, w * 1.22, y * 2, 10, STEEL)
    m.plate(x, y * 1.265, z, w, 5, 6, PATINA)
    m.plate(x, y * 1.36, z + 0.185, w * 1.29, 0.41, 10.28, STEEL)
    for j in range(3):
        m.plate(x - 3.9 + 2 * j, y * 1.44, z, 0.53, 8 * (1 + j * 0.18), 0.53, STEEL)
    for sign in (-1, 1):
        m.plate(x + sign * w * 0.409, y * 1.03, z + 5, 0.64, y * 0.66, 0.7, PATINA)
        m.pane(x + sign * w * 0.224, y * 1.193, z + 5.073, w * 0.294, 1.14, PANE)
    if lot.number % 2 == 0:
        m.plate(x, y * 1.235, z + 5.09, w * 0.88, 0.23, 0.79, COPPER)
        for j in (-1, 1):
            m.pane(x + j * w * 0.254, y * 1.18, z + 5.146, w * 0.111, 0.62, SODIUM if j > 0 else ICE)


def carrier(m, street):
    """An elevated mail conveyor supported at each casting joint."""
    # Two return runs terminate just inside the lip of the southern crossbar.
    start, stop = {1: (-70.025, 71.5), 2: (-71.5, 70.025)}.get(street, (-71.5, 71.5))
    for y in (8.13, 8.97):
        m.plate((start + stop) * 0.5, y, 0.77, stop - start, 0.51, 0.41, STEEL)
    for x in range(-63, 64, 7):
        m.pane(x, 8.59, 1.05, 0.34, 1.75, COPPER)
        if x % 14 == 0:
            m.pane(x, 4.22, 0.85, 0.69, 8.44, STEEL)
            for sign in (-1, 1):
                m.ribbon((x + sign * 0.164, 6.3), (x + sign * 2.41, 8.11), 0.79, 0.32, PATINA)


def build():
    m = Works()
    sites = list(layout())
    for i, (at, turn) in enumerate(STREETS):
        m.mount(at, turn)
        for lot in sites:
            if lot.street == i:
                mill(m, lot)
                exchange(m, lot)
        carrier(m, i)
    return m


def audit(m):
    sites = list(layout())
    if len(sites) != 35 or any(lot.street == 0 and lot.number == 0 for lot in sites):
        raise ValueError("The transfer lift needs its original gap")
    lit = sum(len(row) for lot in sites for row in lot.lamps)
    if lit != 371 or sum(bool(lot.stack) for lot in sites) != 24:
        raise ValueError("Night shift layout changed")
    if len(m.indices) > 11628 * 3 or len(m.points) > 23116:
        raise ValueError("The city exceeded the original vertex or triangle count")
    # Compare to the old exterior extent, before the 1 mm storage margin.
    limits = ((-71.5, 71.5), (-15.01676, 39.2277), (-94.90657, 113.19663))
    for (a, b), axis in zip(limits, zip(*m.points)):
        if abs(min(axis) - a) > 0.001 or abs(max(axis) - b) > 0.001:
            raise ValueError("Changed freight district bounds")
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    grades = list(struct.iter_unpack("<ff", m.attributes))
    for i in range(0, len(m.indices), 3):
        ids = m.indices[i : i + 3]
        points = [m.points[j] for j in ids]
        if not any(max(axis) < a or min(axis) > b for axis, a, b in zip(zip(*points), EYE_MIN, EYE_MAX)):
            raise ValueError(f"Geometry inside the yard at {points}")
        a, b, c = points
        n = unit(cross(sub(c, a), sub(b, a)))
        for j in ids:
            if dot(n, normals[j]) < 0.999:
                raise ValueError(f"Inverted surface at {points}")
            if int(grades[j][0]) != int(grades[ids[0]][0]):
                raise ValueError("Material mismatch across a face")
    for zone, v in grades:
        if v and (zone not in (SODIUM, SODIUM + 0.25, ICE, ICE + 0.25) or v not in (2, 3)):
            raise ValueError(f"Incorrect glass recess coordinates {zone}, {v}")
    panes = sum(v > 0 for _, v in grades) // 4
    if not lit < panes <= lit + 70:
        raise ValueError("Unexpected number of glowing windows")
    return panes


def bake(check):
    m = build()
    panes = audit(m)
    data = m.text().encode("ascii")
    if len(data) > 956405:
        raise ValueError("The station exceeded the previous download budget")
    if check:
        if OUTPUT.read_bytes() != data:
            raise ValueError(f"Rebuild {OUTPUT.name} with {Path(__file__).name}")
    else:
        OUTPUT.write_bytes(data)
    print(
        f"{OUTPUT.name}: {len(m.indices) // 3} triangles, {len(m.points)} vertices, {panes} panes, {len(data)} bytes"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check", action="store_true", help="Compare to the checked-in city without writing"
    )
    bake(parser.parse_args().check)

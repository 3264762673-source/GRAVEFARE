"""Rebuild the existing sorting office and its four runs of wall lights.

    python3 -B tools/field/yard_lights.py
    python3 -B tools/field/yard_lights.py --check

Use the coordinates and the single opaque surface of NightStation.
The ten live lights, their posts and the glass haze are independent.
Both ramp entrances and the gantry floor stay on the original survey.
"""

from __future__ import annotations

import argparse
from math import atan2, cos, hypot, pi, sin
from pathlib import Path
import struct

if __package__:
    from .freight_city import COPPER, PANE, PATINA, SODIUM, STEEL, STONE
    from .line_fittings import Mesh, cross, sub, unit
    from .span_car import dot
    from .yard_crate import normal
else:
    from freight_city import COPPER, PANE, PATINA, SODIUM, STEEL, STONE
    from line_fittings import Mesh, cross, sub, unit
    from span_car import dot
    from yard_crate import normal


OUTPUT = Path(__file__).resolve().parents[2] / "game/greyline/yard/SortingOffice.tres"
ELECTRIC, HONEY = 8, 9
FLOODS = (
    (-4, 74),
    (10, 58),
    (-4, 40),
    (15, 30),
    (18, 8),
    (6, -14),
    (-6, -32),
    (26, -18),
    (-24, 20),
    (26, 44),
)
LINES = (
    ((-29.974, 0, 0), pi / 2, (32, 18, 4, -12, -30, -44, -58, -72)),
    ((29.974, 0, 0), -pi / 2, (-33, -18, 0, 14, 26, 40, 53, 68)),
    ((0, 0, -43.973), 0, (-27, -21, -14, -8, 8, 14, 24, 29)),
    ((0, 0, 79.974), pi, (-28, -18, -8, 8, 18, 28)),
)


class Office(Mesh):
    """Opaque UV finish numbers shared with the distant factories."""

    def face(self, points, enamel, occlusion=0):
        super().face(points, enamel, 0.0)

    def glass(self, points, coat):
        self.face(points, coat)
        # Four corners drive the existing hood, dirt and leaded glass mask.
        self.attributes[-32:] = struct.pack("<8f", coat, 2, coat + 0.25, 2, coat + 0.25, 3, coat, 3)

    def tab(self, x, y, z, w, h, coat, lit=False):
        corners = [
            (x + u * w, y + v * h, z) for u, v in ((-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5))
        ]
        (self.glass if lit else self.face)(corners, coat)

    def roll(self, x, y, z, w, h, d, coat, chamfer):
        """Match the rolled front and rear lips of the original shed."""

        def rim(depth, inset):
            a, b = w / 2 - inset, h / 2 - inset
            f = min(a * 0.45, b * 0.45, chamfer * 1.15)
            outer = (
                (-a + f, -b),
                (a - f, -b),
                (a, -b + f),
                (a, b - f),
                (a - f, b),
                (-a + f, b),
                (-a, b - f),
                (-a, -b + f),
            )
            return [(x + u, y + v, z + depth) for u, v in outer]

        bevel = min(0.44 * d, 0.32 * w, 0.32 * h, chamfer)
        back, front = rim(-d / 2 + bevel, 0), rim(d / 2 - bevel, 0)
        self.band(back, front, coat)
        b, f = rim(-d / 2, bevel), rim(d / 2, bevel)
        self.band(b, back, coat)
        self.band(front, f, coat)
        self.face(b[::-1], coat)
        self.face(f, coat)


def office(m):
    """Keep every corner against the existing SortingIron fittings."""
    for z, turn in ((56.36, 0), (31.64, pi)):
        m.mount((-10, 0, z), turn)
        m.roll(0, 4.62, 0, 12.63, 0.53, 0.72, STEEL, 0.085)
        m.plate(0, 4.81, 0.345, 12.63, 0.138, 0.08, COPPER)
        m.roll(0, 3.81, 0, 4.97, 0.77, 0.48, PATINA, 0.044)
        m.plate(0, 3.59, 0.274, 3.72, 0.096, 0.119, HONEY)
        for side in (-1, 1):
            x = side * 2.37
            m.roll(x, 1.74, 0, 0.46, 3.52, 0.26, STONE, 0.046)
            m.roll(x, 0.43, 0, 0.64, 0.86, 0.42, STEEL, 0.045)
            m.plate(x, 2.15, 0.134, 0.12, 2.22, 0.08, COPPER)
            for j in range(3):
                m.plate(x, 0.29 + j * 0.135, 0.227, 0.49, 0.078, 0.045, COPPER, turn=side * 0.18)
            m.plate(side * 3.86, 2.6, 0, 2.09, 2.2, 0.118, STEEL)
            for j in range(8):
                m.tab(side * 3.86, 1.7 + j * 0.25, 0.073, 1.82, 0.101, SODIUM if j % 3 == 1 else PANE)
            for y in (0.42, 1.22, 3.92):
                m.plate(side * 3.78, y, 0.01, 2.45, 0.126, 0.22, COPPER)
            m.plate(side * 4.88, 2.25, 0, 0.375, 4.5, 0.35, PATINA)
            m.plate(side * 4.88, 4.3, 0, 0.635, 0.56, 0.58, COPPER)
            m.plate(side * 4.88, 3.9, 0, 0.35, 0.116, 0.55, ELECTRIC)
    m.mount((-4.621, 0, 44), pi / 2)
    m.plate(0, 4.41, 0, 24.41, 0.38, 0.46, STEEL)
    m.plate(0, 4.32, 0.24, 24.38, 0.11, 0.06, COPPER)
    m.plate(0, 0.25, 0, 23.98, 0.31, 0.27, STEEL)
    for x in (-11, -7.03, -1.93, 1.93, 7.03, 11):
        m.plate(x, 2.14, 0, 0.34, 4.3, 0.196, PATINA)
        m.plate(x, 0.48, 0, 0.56, 0.89, 0.34, STEEL)
        m.plate(x, 3.84, 0, 0.51, 0.42, 0.35, COPPER)
        m.plate(x, 3.67, 0.14, 0.55, 0.082, 0.22, HONEY)
    for x in (-4.5, 4.5):
        m.plate(x, 3.28, 0, 4.28, 0.48, 0.42, STEEL)
        m.plate(x, 3.19, 0.19, 3.32, 0.083, 0.141, ELECTRIC)
        m.plate(x, 1.06, 0, 3.3, 0.11, 0.34, COPPER)


def lift(m):
    """The lift deck lamps and angle braces keep the same clear aisle."""
    m.mount((0, 0, 0))
    for j in range(5):
        z = -46.2 - 2.98 * j
        m.plate(0, 6.51, z, 9.16, 0.42, 0.69, COPPER)
        for side in (-1, 1):
            m.plate(side * 3.45, 6.17, z, 1.66, 0.38, 0.38, PATINA)
            m.plate(side * 3.45, 5.977, z, 1.32, 0.19, 0.27, HONEY)
            dx, dy = side * (4.42 - 6.5), 6.72 - 4.3
            m.plate(side * 5.46, 5.51, z, hypot(dx, dy), 0.43, 0.61, PATINA, turn=atan2(dy, dx))
            m.plate(side * 6.39, 2.25, z, 0.23, 4.59, 0.69, COPPER)
            m.plate(side * 6.29, 2.86, z, 0.15, 1.57, 0.43, ELECTRIC)


def spine(m, x, y, top, half, z, bottom, lip, coat, edge):
    """Open back against solid masonry. Both ends terminate inside castings."""
    points = (
        (-half, bottom),
        (-half, z - lip),
        (lip - half, z),
        (half - lip, z),
        (half, z - lip),
        (half, bottom),
    )
    for i, ((u, a), (v, b)) in enumerate(zip(points, points[1:])):
        m.face(
            [(x + u, y, a), (x + v, y, b), (x + v, top, b), (x + u, top, a)], edge if i in (1, 3) else coat
        )


def shoe(m, x):
    """A wide two-step conduit cover with a slotted front and two keys."""

    def rail(h, w, z):
        return [
            (x - w, h, -0.036),
            (x - w, h, z - 0.089),
            (x - w + 0.095, h, z),
            (x + w - 0.095, h, z),
            (x + w, h, z - 0.089),
            (x + w, h, -0.036),
        ]

    previous = rail(0.002, 0.625, 0.224)
    for y, w, z, metal in (
        (0.819, 0.588, 0.224, STEEL),
        (0.92, 0.523, 0.164, STONE),
    ):
        plate = rail(y, w, z)
        for i in range(len(plate) - 1):
            m.face((previous[i], previous[i + 1], plate[i + 1], plate[i]), metal)
        previous = plate
    m.face(previous, STEEL)
    m.tab(x, 0.118, 0.232, 1.017, 0.076, COPPER)
    m.tab(x, 0.51, 0.231, 0.79, 0.43, PATINA)
    for i in range(-1, 2):
        m.tab(x + i * 0.188, 0.51, 0.24, 0.096, 0.279, STEEL)
    for side in (-1, 1):
        m.tab(x + side * 0.444, 0.51, 0.235, 0.073, 0.085, COPPER)


def lens(m, x):
    """A warm glazed three-cell tube recessed in a narrow steel trough."""
    m.plate(x, 4.33, 0.218, 0.399, 1.795, 0.053, PANE, rear=False)
    for s in (-1, 1):
        m.tab(x + s * 0.148, 4.33, 0.254, 0.026, 1.613, STONE)
        m.tab(x, 4.33 + s * 0.818, 0.257, 0.325, 0.071, COPPER)
    for i in (-1, 0, 1):
        m.tab(x, 4.33 + i * 0.531, 0.254, 0.224, 0.478, SODIUM, True)
    for side in (-1, 1):
        m.tab(x, 4.33 + side * 0.2655, 0.262, 0.344, 0.046, STEEL)


def crown(m, x, behind):
    """Short copper finial over a weathered bracket on the original coping."""
    if behind:
        m.plate(x, 5.8, -0.045, 1.23, 0.42, 0.162, COPPER)
    else:
        m.plate(x, 5.8, 0.116, 1.23, 0.42, 0.524, COPPER)
        m.tab(x, 5.8, 0.385, 0.902, 0.136, PATINA)

    def course(y, w, d):
        return [(x - w, y, d), (x + w, y, d), (x + w, y, -d), (x - w, y, -d)]

    shoulder = course(5.969, 0.36, 0.305)
    lip = course(7.035, 0.36, 0.305)
    cap = course(7.225, 0.375, 0.32)
    m.band(shoulder, lip, STEEL)
    m.band(lip, cap, COPPER)
    m.face(cap, COPPER)
    m.tab(x, 6.544, 0.312, 0.49, 0.821, PATINA)


def column(m, x, behind):
    """At two south windows the back plate belongs behind the shutters,
    including the thin glass plane. End the smaller lamps below the curved
    spring of the arch, so no piece of a bulb shines through the spandrel.
    """
    if behind:
        m.tab(x, 2.853, 0.012, 1.02, 5.696, STONE)
        m.tab(x, 2.839, 0.023, 0.53, 5.666, PATINA)
        for i in (-1, 0, 1):
            m.tab(x, 3.17 + i * 0.352, 0.037, 0.224, 0.301, SODIUM, True)
    else:
        spine(m, x, 0.745, 5.709, 0.51, 0.12, -0.039, 0.062, STONE, STEEL)
        spine(m, x, 0.816, 5.694, 0.265, 0.21, 0.106, 0.047, PATINA, STEEL)
        shoe(m, x)
        for side in (-1, 1):
            m.tab(x + side * 0.161, 2.157, 0.217, 0.047, 2.62, COPPER)
        m.tab(x, 2.157, 0.216, 0.136, 2.62, PANE)
        for y in (1.285, 2.806):
            m.tab(x, y, 0.225, 0.487, 0.133, STEEL)
            m.tab(x, y, 0.234, 0.433, 0.057, COPPER)
        lens(m, x)
    crown(m, x, behind)


def cut(y, w, d, e):
    return [
        (a, y, b)
        for a, b in (
            (-w + e, d),
            (w - e, d),
            (w, d - e),
            (w, e - d),
            (w - e, -d),
            (e - w, -d),
            (-w, e - d),
            (-w, d - e),
        )
    ]


def flood(m):
    """Slip a chamfered pedestal and caged reflector around the live post.
    The original head remains completely inside the reflector.
    """
    toe = cut(0.003, 0.155, 0.155, 0.059)
    for y, w, coat in (
        (0.125, 0.155, STEEL),
        (0.168, 0.153, COPPER),
        (0.762, 0.132, PATINA),
        (0.811, 0.15, STONE),
        (0.92, 0.15, COPPER),
    ):
        rim = cut(y, w, w, 0.049)
        m.band(toe, rim, coat)
        toe = rim
    m.face(toe, STEEL)
    # A pressed keyway carries the seam of the actual post down the foot.
    for turn in range(4):
        side, face = (0, 1, 0, -1)[turn], (1, 0, -1, 0)[turn]

        def strap(bottom, top, lo, hi, w, coat):
            corners = ((-w, bottom, lo), (w, bottom, lo), (w, top, hi), (-w, top, hi))
            m.face([(u * face + d * side, y, d * face - u * side) for u, y, d in corners], coat)

        strap(0.203, 0.714, 0.153, 0.135, 0.056, STEEL)
        strap(0.241, 0.683, 0.154, 0.139, 0.016, STONE)
        strap(0.827, 0.901, 0.155, 0.155, 0.047, PANE)
    heel = cut(4.74, 0.329, 0.27, 0.068)
    m.face(heel[::-1], STEEL)
    bottom = cut(4.847, 0.44, 0.327, 0.071)
    m.band(heel, bottom, COPPER)
    top = cut(5.229, 0.454, 0.351, 0.073)
    for i in range(8):
        points = [bottom[i - 1], bottom[i], top[i], top[i - 1]]
        if i % 2:
            m.glass(points, ELECTRIC)
        else:
            m.face(points, STEEL)
    brim = cut(5.271, 0.515, 0.435, 0.068)
    m.band(top, brim, STEEL)
    lid = cut(5.3685, 0.406, 0.282, 0.052)
    m.band(brim, lid, COPPER)
    m.face(lid, PATINA)
    for sign in (-1, 1):
        for side in (-1, 1):
            x = side * 0.269
            m.face(
                [
                    (x + sign * u, y, sign * z)
                    for u, y, z in (
                        (-0.023, 4.84, 0.333),
                        (0.023, 4.84, 0.333),
                        (0.023, 5.251, 0.362),
                        (-0.023, 5.251, 0.362),
                    )
                ],
                STEEL,
            )


def make():
    m = Office()
    office(m)
    for x, z in FLOODS:
        m.mount((x, 0, z))
        start = len(m.points)
        flood(m)
        for a, y, b in m.points[start:]:
            if y < 1.0:
                if max(abs(a - x), abs(b - z)) > 0.1551 or y > 0.921:
                    raise ValueError("Flood base enters track")
            elif not (4.74 <= y <= 5.369 and abs(a - x) <= 0.5151 and abs(b - z) <= 0.4351):
                raise ValueError("Reflector outside original hood")
    for index, (where, turn, places) in enumerate(LINES):
        m.mount(where, turn)
        for x in places:
            start = len(m.points)
            screened = index == 3 and abs(x) == 8
            column(m, x, screened)
            for a, y, b in m.points[start:]:
                u = (a - where[0]) * cos(turn) - (b - where[2]) * sin(turn)
                depth = (a - where[0]) * sin(turn) + (b - where[2]) * cos(turn)
                if abs(u - x) > 0.6251 or y < 0 or y > 7.226 or depth > 0.3851 or depth < -0.321:
                    raise ValueError("Masonry limit")
                if y < 5.54 and depth > (0.041 if screened else 0.271):
                    raise ValueError("Fixture in glazing or travel lane")
        for y in (5.42, 5.76):
            # Butt the short rails against the inside of the long ones.
            m.plate(-18 * sin(turn), y, 0, 124 if index < 2 else 59.768, 0.18, 0.18, STEEL)
    lift(m)
    return m


def audit(m):
    coats = list(struct.iter_unpack("<ff", m.attributes))
    if sum((u, v) == (10, 2) for u, v in coats) != 90 or sum((u, v) == (8, 2) for u, v in coats) != 40:
        raise ValueError("Missing panes")
    normals = [normal(k) for k in struct.iter_unpack("<HH4x", m.bases)]
    for i in range(0, len(m.indices), 3):
        ids = m.indices[i : i + 3]
        a, b, c = [m.points[j] for j in ids]
        n = unit(cross(sub(c, a), sub(b, a)))
        if min(dot(n, normals[j]) for j in ids) < 0.9999:
            raise ValueError(f"Folded panel at {a}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    model = make()
    audit(model)
    raw = model.text().encode("ascii")
    count = len(model.indices) // 3
    if count > 8600 or len(raw) > 710000:
        raise ValueError(f"Night station budget: {count} triangles, {len(raw)} bytes")
    if not OUTPUT.exists() or OUTPUT.read_bytes() != raw:
        if args.check:
            raise ValueError("Rebuild SortingOffice.tres")
        OUTPUT.write_bytes(raw)
    print(f"YARD_LIGHTS_BAKE_RESULT columns=30 floods=10 triangles={count} bytes={len(raw)} failures=0")


if __name__ == "__main__":
    main()

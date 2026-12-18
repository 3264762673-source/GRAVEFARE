"""One cutaway dehumidifier for the wax archives, in lower well metres.

    python3 -B tools/field/dry_wall.py
    python3 -B tools/field/dry_wall.py --check

Both distances occupy the same three pockets between the original uprights.
The wall, gate, landing, light markers and all gameplay stay on the base map.
"""

from __future__ import annotations

import argparse
from math import pi
import struct

if __package__:
    from .line_fittings import packet
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
    from .yard_crate import normal
else:
    from line_fittings import packet
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit
    from yard_crate import normal


BAYS = ((1.89, 3.15), (3.67, 6.56), (7.08, 9.44))


def coaming(m: Coach, x, y, w, h, near):
    """One continuous deep rebate, with no back faces behind the masonry."""
    layers = [
        (0, 0, IRON, 0.42),
        (0.008, 0.02, IRON, 0.84),
        (0.025, 0.032, BRONZE, 1.09),
        (0.102, 0.032, TEAL, 0.96),
        (0.123, 0.008, IRON, 0.50),
    ]
    if near:
        layers[3:4] = [
            (0.046, 0.032, BRONZE, 0.95),
            (0.055, 0.028, IRON, 0.65),
            (0.093, 0.028, TEAL, 0.87),
            (0.102, 0.032, GLAZE, 0.98),
            (0.112, 0.032, IRON, 0.92),
        ]
    prev = []
    shade = 0
    for inset, z, paint, ao in layers:
        a, b = w / 2 - inset, h / 2 - inset
        r = 0.162 - inset * 0.61
        points = [
            (x + u, y + v, z)
            for u, v in (
                (-a + r, -b),
                (a - r, -b),
                (a, -b + r),
                (a, b - r),
                (a - r, b),
                (-a + r, b),
                (-a, b - r),
                (-a, -b + r),
            )
        ]
        if prev:
            m.band(prev, points, paint, shade, ao)
        prev, shade = points, ao
    m.face(prev, INK, 0.47)
    if near:
        for s in (-1, 1):
            for t in (-1, 1):
                m.stud(x + s * (w / 2 - 0.111), y + t * (h / 2 - 0.111), 0.026, 0.033, BRONZE)


def reed(m: Coach, x, y, w, h, near):
    """A pressed half-round ceramic pipe set into the wall at both ends."""
    profile = [
        (-0.5, 0.007, IRON, 0.53),
        (-0.44, 0.021, BRONZE, 0.9),
        (-0.31, 0.029, GLAZE, 1.08),
        (0.28, 0.029, GLAZE, 0.93),
        (0.44, 0.021, TEAL, 0.75),
        (0.5, 0.007, IRON, 0.51),
    ]
    for (a, az, _, s), (b, bz, coat, t) in zip(profile, profile[1:]):
        lo, hi = y - h / 2, y + h / 2
        m.face(
            [(x + w * a, lo, az), (x + w * b, lo, bz), (x + w * b, hi, bz), (x + w * a, hi, az)],
            coat,
            (s, t, t, s),
        )
    for sign in (-1, 1):
        yy = y + sign * (h / 2 - 0.046)
        m.plate(x, yy, 0.023, w + 0.035, 0.096, 0.032, BRONZE, 0.008 if near else 0, rim=GILT, rear=False)
        if near:
            m.plate(x, yy, 0.04, w - 0.016, 0.043, 0.014, IRON, 0.005, rim=SALT, rear=False)


def trap(m: Coach, near: bool):
    """Wax seal and a scarred copper inspection port between glazed drains."""
    x, y = -2.52, -3.66
    coaming(m, x, y, 1.19, 2.426, near)
    for s in (-1, 1):
        for t in (-1, 0, 1):
            reed(m, x + t * 0.19, y + s * 0.767, 0.129, 0.546, near)
    if near:
        m.mould(x, y, 0.022, 0.884, 0.956, 0.016, 0.168, 0.012, TEAL, rim=BRONZE)
        for sx in (-1, 1):
            for sy in (-1, 1):
                m.plug(x + sx * 0.327, y + sy * 0.359, 0.021, 0.048, SALT, notch=False)
    else:
        m.plate(x, y, 0.015, 0.884, 0.956, 0.015, TEAL, 0.008, 0.128, rim=BRONZE, rear=False)
    sections = [
        (0.375, 0.019, INK, 0.44),
        (0.352, 0.041, BRONZE, 1.09),
        (0.273, 0.041, IRON, 0.91),
        (0.245, 0.026, INK, 0.58),
        (0.211, 0.033, OXBLOOD, 1.0),
    ]
    if near:
        sections[1:2] = [
            (0.373, 0.031, INK, 0.71),
            (0.35, 0.039, BRONZE, 0.99),
            (0.32, 0.041, GILT, 1.07),
            (0.31, 0.041, BRONZE, 0.88),
        ]
        sections[6:6] = [(0.257, 0.036, SALT, 0.96)]
    m.spin(x, y, sections, 28 if near else 14)
    # The humidity inspector's die is a droplet. A relief seal has no
    # chevrons or glowing arrows that compete with the lift directions.
    outline = [
        (0.0, 0.169),
        (-0.109, 0.016),
        (-0.123, -0.042),
        (-0.107, -0.094),
        (-0.061, -0.138),
        (0, -0.151),
        (0.061, -0.138),
        (0.107, -0.094),
        (0.123, -0.042),
        (0.109, 0.016),
    ]

    def mark(scale, depth):
        return [(x + u * scale, y + v * scale, depth) for u, v in outline]

    root, lip, well = mark(1, 0.031), mark(0.86, 0.046), mark(0.63, 0.046)
    m.band(root, lip, BRONZE, 0.51, 1.04)
    m.band(lip, well, GILT, 1.04, 0.93)
    m.face(well, BRONZE, 0.89)
    if near:
        m.trace(
            [(x - 0.056, y - 0.04), (x - 0.045, y - 0.066), (x - 0.018, y - 0.079)],
            0.047,
            0.017,
            0.006,
            BRONZE,
            IVORY,
            rear=False,
        )
    if near:
        for s in (-1, 1):
            m.plate(
                x + s * 0.344, y, 0.033, 0.154, 0.136, 0.024, IRON, 0.008, 0.023, rim=BRONZE, rear=False
            )
            m.stud(x + s * 0.345, y, 0.025, 0.038, BRONZE, 8)
            m.stud(x, y + s * 0.291, 0.038, 0.019, SALT)
            for t in (-1, 1):
                m.stud(x + s * 0.209, y + t * 0.201, 0.038, 0.019, SALT)


def slat(m: Coach, x, y, w, h, near):
    """Rolled lip and descending upper plane. Each tip folds into the case."""
    if near:
        profile = [
            (-0.49, 0.007, INK, 0.42),
            (-0.45, 0.025, IRON, 0.63),
            (-0.36, 0.033, BRONZE, 0.94),
            (-0.25, 0.032, GLAZE, 1.04),
            (0.36, 0.016, GLAZE, 0.85),
            (0.47, 0.008, IRON, 0.55),
        ]
    else:
        profile = [(-0.49, 0.007, INK, 0.49), (-0.31, 0.033, BRONZE, 0.96), (0.47, 0.008, GLAZE, 0.69)]
    side = []
    previous = 0.0
    for dy, z, paint, ao in profile:
        row = [(x + s * w / 2, y + h * dy, z) for s in (-1, 1)]
        if side:
            m.face([side[0], side[1], row[1], row[0]], paint, (previous, previous, ao, ao))
        side, previous = row, ao


def dryer(m: Coach, near: bool):
    """Horizontal extraction louvres above a shared copper weir."""
    x, y = -5.115, -3.53
    coaming(m, x, y, 2.718, 2.09, near)
    for i in range(8):
        slat(m, x, y + 0.106 + (i - 3.5) * 0.19, 2.04, 0.19, near)
    for s in (-1, 1):
        reed(m, x + s * 1.106, y + 0.108, 0.179, 1.555, near)
    for off in (-0.986, 0, 0.986):
        m.plate(
            x + off,
            y + 0.108,
            0.025,
            0.084,
            1.609,
            0.036,
            IRON,
            0.01 if near else 0,
            rim=BRONZE,
            rear=False,
        )
        for sy in (-1, 1):
            if near:
                m.stud(x + off, y + 0.108 + sy * 0.725, 0.034, 0.024, SALT)
    if near:
        m.mould(x, y - 0.786, 0.034, 2.335, 0.186, 0.028, 0.062, 0.014, BRONZE, rim=GILT)
        m.plate(x, y - 0.774, 0.035, 2.158, 0.068, 0.012, IRON, 0.008, 0.021, rim=SALT, rear=False)
    else:
        m.plate(x, y - 0.786, 0.021, 2.335, 0.186, 0.028, BRONZE, 0.014, rim=GILT, rear=False)
    for sign in (-1, 1):
        xx = x + sign * 0.755
        m.spin(
            xx,
            y - 0.784,
            [
                (0.117, 0.022, INK, 0.46),
                (0.106, 0.045, IRON, 0.96),
                (0.076, 0.048, BRONZE, 1.07),
                (0.061, 0.042, IVORY, 0.79),
            ],
            12 if near else 8,
        )


def intake(m: Coach, near: bool):
    """Service-side return filter under the sloping stair."""
    x, y = -8.26, -3.81
    coaming(m, x, y, 2.206, 1.77, near)
    for i in range(13):
        xx = x + (i - 6) * 0.144
        m.plate(
            xx,
            y,
            0.017,
            0.098,
            1.37,
            0.021,
            GLAZE if i % 3 else IRON,
            0.013 if near else 0,
            rim=GLAZE,
            rear=False,
        )
    for sign in (-1, 1):
        yy = y + sign * 0.649
        m.plate(x, yy, 0.023, 1.909, 0.152, 0.032, BRONZE, 0.013 if near else 0, rim=GILT, rear=False)
        if near:
            for u in (-0.838, -0.288, 0.288, 0.838):
                m.stud(x + u, yy, 0.029, 0.033, IRON, 8)
        m.plate(
            x + sign * 0.404,
            y,
            0.032,
            0.108,
            1.219,
            0.021,
            IRON,
            0.011 if near else 0,
            rim=SALT,
            rear=False,
        )
    m.plate(x, y, 0.035, 1.82, 0.083, 0.018, GLAZE, 0.012 if near else 0, rim=BRONZE, rear=False)


def build(near: bool) -> Coach:
    m = Coach()
    m.mount((-10, 0, 0), pi / 2)
    for builder in (trap, dryer, intake):
        builder(m, near)
    return m


def inspect(m: Coach):
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    counts = [0, 0, 0]
    for j in range(0, len(m.indices), 3):
        tri = m.indices[j : j + 3]
        a, b, c = [m.points[k] for k in tri]
        n = unit(cross(sub(c, a), sub(b, a)))
        for k in tri:
            if sum(v * w for v, w in zip(normals[k], n)) < 0.2:
                raise ValueError(f"Reversed winding at {m.points[k]}")
            x, y, _ = m.points[k]
            if not (-10 <= x <= -9.948 and -4.94 <= y <= -2.18):
                raise ValueError(f"Past the wall, floor or lintel at {m.points[k]}")
        for i, (lo, hi) in enumerate(BAYS):
            if all(lo <= p[2] <= hi for p in (a, b, c)):
                counts[i] += 1
                break
        else:
            raise ValueError(f"Across a guide, door or landing near {a}")
    if min(counts) <= 0:
        raise ValueError(f"Missing bay in {counts}")
    return sum(counts)


def pack():
    full, preview = build(True), build(False)
    counts = [inspect(full), inspect(preview)]
    if counts[0] > 4200 or counts[1] > 1400:
        raise ValueError(f"Archive wall budget exceeded: {counts}")
    n = len(full.points)
    full.points.extend(preview.points)
    full.bases += preview.bases
    full.attributes += preview.attributes
    lod = packet(struct.pack(f"<{len(preview.indices)}H", *(i + n for i in preview.indices)))
    text = full.text().replace(
        '"primitive": 3', f'"lods": [0.021, PackedByteArray("{lod}")],\n"primitive": 3'
    )
    return text.encode("ascii"), counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    body, counts = pack()
    target = ROOT / "DryWall.tres"
    if not target.exists() or target.read_bytes() != body:
        if args.check:
            raise SystemExit("Rebuild DryWall.tres")
        target.write_bytes(body)
    print(f"DRY_WALL_BAKE_RESULT triangles={counts} bytes={len(body)} failures=0")


if __name__ == "__main__":
    main()

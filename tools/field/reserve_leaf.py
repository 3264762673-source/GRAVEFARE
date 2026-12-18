"""Bake the sliding shutter in the lower registry, in original Leaf metres.

    python3 -B tools/field/reserve_leaf.py
    python3 -B tools/field/reserve_leaf.py --check

Use on Machines/SideDoor/Leaf with the shared coach enamel. The closure,
its action and its box collider are owned by the original level. At rest
the top is flush with the lintel. Fully sunk, it clears the floor by 10 cm.
"""

from __future__ import annotations

import argparse
from math import atan2, cos, pi, sin
import re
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


HALF = (0.15, 1.75, 1.5)


def loop(inset, at):
    x, y = HALF[2] - inset, HALF[1] - inset
    return [(-x, -y, at), (x, -y, at), (x, y, at), (-x, y, at)]


def channel(m, grade):
    """Step down from a full-depth metal edge to the red pressed skin."""
    layers = [
        (0, 0.119, IRON, 0.81),
        (0.036, 0.15, SALT, 1.09),
        (0.137, 0.15, IRON, 0.91),
        (0.161, 0.038, INK, 0.51),
    ]
    if grade:
        layers[2:3] = [
            (0.068, 0.15, IRON, 0.93),
            (0.091, 0.135, BRONZE, 0.86),
            (0.128, 0.135, GILT, 1.05),
            (0.154, 0.107, IRON, 0.73),
        ]
    previous = []
    shade = 0
    for inset, at, paint, ao in layers:
        row = loop(inset, at)
        if previous:
            m.band(previous, row, paint, shade, ao)
        previous, shade = row, ao
    m.face(previous, OXBLOOD, (0.72, 0.74, 0.99, 0.96))


def pressings(m, grade):
    """Embossed and riveted crimson infill at both sides of the cylinder."""
    if grade < 2:
        return
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * 0.654, sy * 0.788
            m.plate(x, y, 0.046, 1.254, 1.529, 0.024, OXBLOOD, 0.014, 0.115, rim=IRON, rear=False)
            m.plate(x, y, 0.059, 1.17, 1.447, 0.011, OXBLOOD, 0.009, 0.094, rim=BRONZE, rear=False)
            m.stud(sx * 1.155, sy * 0.26, 0.064, 0.039, SALT)
            m.stud(sx * 0.274, sy * 1.377, 0.064, 0.039, SALT)
        m.plate(0, sx * 1.337, 0.072, 0.313, 0.466, 0.058, IRON, 0.021, 0.054, rim=BRONZE, rear=False)
        for j in range(-1, 2):
            m.louvre(0, sx * 1.337 + j * 0.11, 0.099, 0.204, 0.083, 0.028)


def brace(m, sx, sy, grade):
    """Boxed diagonals run beneath the central clamp and into cast shoes."""
    angle = atan2(sy * 1.282, sx * 1.074)
    c, s = cos(angle), sin(angle)
    if not grade:
        m.plate(c * 0.955, s * 0.955, 0.076, 1.486, 0.228, 0.092, GLAZE, turn=angle, rear=False)
        return
    m.plate(
        c * 0.983, s * 0.983, 0.072, 1.287, 0.267, 0.078, IRON, 0.032, turn=angle, rim=GLAZE, rear=False
    )
    if grade == 2:
        m.plate(
            c * 1.001,
            s * 1.001,
            0.111,
            1.188,
            0.109,
            0.019,
            TEAL,
            0.012,
            turn=angle,
            rim=BRONZE,
            rear=False,
        )
        for offset in (-0.099, 0.099):
            m.plate(
                c * 0.978 - s * offset,
                s * 0.978 + c * offset,
                0.104,
                1.152,
                0.036,
                0.026,
                BRONZE,
                0.008,
                turn=angle,
                rim=GILT,
                rear=False,
            )
        m.plate(
            c * 0.921,
            s * 0.921,
            0.112,
            0.131,
            0.318,
            0.032,
            IRON,
            0.014,
            0.026,
            turn=angle,
            rim=SALT,
            rear=False,
        )
        m.stud(c * 0.921, s * 0.921, 0.127, 0.03, BRONZE)
    x, y = sx * 1.074, sy * 1.282
    if grade == 2:
        m.mould(x, y, 0.123, 0.404, 0.463, 0.073, 0.097, 0.033, TEAL, rim=BRONZE)
        m.spin(
            x, y, [(0.117, 0.119, INK, 0.49), (0.102, 0.136, IRON, 1.05), (0.079, 0.134, GILT, 0.95)], 12
        )
        m.plate(x, y, 0.136, 0.098, 0.023, 0.008, INK, turn=angle, rear=False)
    else:
        m.plate(x, y, 0.083, 0.404, 0.463, 0.103, BRONZE, 0.042, 0.084, rim=IRON, rear=False)


def register(m, grade):
    """A flush brass index, with three cylinder flutes cast into the boss."""
    if not grade:
        m.spin(0, 0, [(0.5, 0.083, IRON, 0.67), (0.411, 0.135, BRONZE, 0.94)], 8)
        return
    sections = [
        (0.514, 0.036, INK, 0.45),
        (0.5, 0.121, IRON, 0.87),
        (0.436, 0.132, GILT, 1.11),
        (0.302, 0.132, GILT, 0.94),
        (0.258, 0.095, INK, 0.61),
        (0.227, 0.108, GLAZE, 0.84),
    ]
    if grade == 2:
        sections[1:2] = [
            (0.514, 0.089, INK, 0.74),
            (0.507, 0.115, IRON, 0.84),
            (0.495, 0.124, SALT, 1.06),
            (0.457, 0.124, IRON, 0.96),
        ]
        sections[6:7] = [
            (0.394, 0.135, IVORY, 0.97),
            (0.32, 0.135, IRON, 0.92),
            (0.302, 0.132, GILT, 1.08),
        ]
    m.spin(0, 0, sections, 28 if grade == 2 else 14)
    if grade == 2:
        for i in range(8):
            a = i * pi / 4
            m.stud(0.357 * cos(a), 0.357 * sin(a), 0.126, 0.034, SALT, 8)
    for i in (-1, 0, 1):
        height = 0.31 if not i else 0.211
        m.plate(
            i * 0.11,
            0,
            0.119,
            0.069,
            height,
            0.035,
            IVORY,
            0.013 if grade == 2 else 0,
            rim=GILT,
            rear=False,
        )


def reverse(m, grade):
    """The reverse keeps the recessed seam clear when viewed from storage."""
    if grade:
        for side in (-1, 1):
            m.plate(0, side * 0.857, 0.079, 2.586, 0.224, 0.103, IRON, 0.039, rim=BRONZE, rear=False)
            if grade == 2:
                for x in (-1.072, 1.072):
                    m.stud(x, side * 0.857, 0.117, 0.045, GLAZE, 8)
    m.plate(0, 0, 0.064, 0.32, 3.084, 0.065, TEAL, 0.023 if grade else 0, rim=GLAZE, rear=False)


def check_shell(m, indices):
    """Every edge on the closure must have a reversed mate at export precision."""
    edges = set()
    for j in range(0, len(indices), 3):
        points = [struct.pack("<3f", *m.points[k]) for k in indices[j : j + 3]]
        for a, b in zip(points, points[1:] + points[:1]):
            if (a, b) in edges:
                raise ValueError("Duplicate edge on shutter shell")
            edges.add((a, b))
    if not all((b, a) in edges for a, b in edges):
        raise ValueError("Gap in shutter shell")


def build(grade):
    m = Coach()
    m.mount((0, 0, 0), pi / 2)
    m.band(loop(0, -0.119), loop(0, 0.119), IRON, 0.62, 0.79)
    channel(m, grade)
    front = len(m.indices)
    pressings(m, grade)
    for sx in (-1, 1):
        for sy in (-1, 1):
            brace(m, sx, sy, grade)
    register(m, grade)
    m.mount((0, 0, 0), -pi / 2)
    back = len(m.indices)
    channel(m, grade)
    check_shell(m, m.indices[:front] + m.indices[back:])
    reverse(m, grade)
    return m


def inspect(m):
    tolerance = 0.000001
    for values, radius in zip(zip(*m.points), HALF):
        if abs(max(values) - radius) > tolerance or abs(min(values) + radius) > tolerance:
            raise ValueError(f"Mismatch with inherited profile at {radius}")
    normals = [normal(n) for n in struct.iter_unpack("<HH4x", m.bases)]
    for i in range(0, len(m.indices), 3):
        tri = m.indices[i : i + 3]
        a, b, c = [m.points[k] for k in tri]
        n = unit(cross(sub(c, a), sub(b, a)))
        if min(sum(q * r for q, r in zip(n, normals[k])) for k in tri) < 0.2:
            raise ValueError(f"Winding at {a}")
    return len(m.indices) // 3


def pack():
    meshes = [build(grade) for grade in (2, 1, 0)]
    counts = [inspect(m) for m in meshes]
    if any(n > cap for n, cap in zip(counts, (3700, 800, 160))):
        raise ValueError(f"Over shutter budget: {counts}")
    full = meshes[0]
    lods = []
    for other, threshold in zip(meshes[1:], (0.024, 0.065)):
        n = len(full.points)
        full.points.extend(other.points)
        full.bases += other.bases
        full.attributes += other.attributes
        data = packet(struct.pack(f"<{len(other.indices)}H", *(i + n for i in other.indices)))
        lods.append(f'{threshold}, PackedByteArray("{data}")')
    text = full.text().replace('"primitive": 3', '"lods": [' + ", ".join(lods) + '],\n"primitive": 3')
    text = re.sub(r"AABB\([^)]+\)", "AABB(-0.15, -1.75, -1.5, 0.3, 3.5, 3)", text, count=1)
    return text.encode("ascii"), counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    body, counts = pack()
    path = ROOT / "ReserveLeaf.tres"
    if not path.exists() or path.read_bytes() != body:
        if args.check:
            raise SystemExit(f"Rebuild {path.name}")
        path.write_bytes(body)
    print(f"RESERVE_LEAF_BAKE_RESULT triangles={counts} bytes={len(body)} failures=0")


if __name__ == "__main__":
    main()

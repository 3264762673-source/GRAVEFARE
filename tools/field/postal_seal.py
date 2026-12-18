"""Bake the two mail-yard switch insignia as one reusable surface.

Use python3 -B tools/field/postal_seal.py [--check]. Coordinates on the sign
are relative to its original centre. Its three mounting pieces remain in
cabinet space. Channel 8 still follows the live switch in postmark.gd.
"""

from __future__ import annotations

import argparse
from math import atan2, cos, hypot, pi, sin
from pathlib import Path
import struct

if __package__:
    from .mail_coach import Foundry, cross, sub, unit
else:
    from mail_coach import Foundry, cross, sub, unit

TARGET = Path(__file__).resolve().parents[2] / "game/greyline/yard/Postmark.tres"
DARK, MOUNT, BRASS, ENAMEL, LEAF, LIP, WAX, STEEL, GLASS, CORD, HONEY = range(11)
CENTRE = 2.268


def tray(m):
    """Cold-rolled enamel case, returned bronze rim and recessed dark field."""
    m.mount((0, CENTRE, 0))
    m.turn(
        0,
        0,
        0,
        ENAMEL,
        [
            (-0.286, 0.434, 0.74),
            (-0.279, 0.463, 1.03),
            (-0.251, 0.488, 1.12),
            (-0.218, 0.493, 0.9),
            (-0.116, 0.493, 0.84),
            (-0.086, 0.481, 1.18),
            (-0.073, 0.459, 1.05),
            (-0.073, 0.396, 0.68),
            (-0.075, 0.314, 0.61),
        ],
        32,
    )
    m.turn(
        0,
        0,
        0,
        BRASS,
        [
            (-0.085, 0.448, 0.45),
            (-0.056, 0.463, 0.92),
            (-0.033, 0.462, 1.02),
            (-0.012, 0.451, 1.15),
            (0.002, 0.435, 1.2),
            (0.005, 0.412, 0.91),
            (-0.001, 0.396, 1.1),
            (-0.019, 0.385, 0.73),
            (-0.026, 0.374, 0.86),
            (-0.027, 0.355, 0.92),
            (-0.063, 0.346, 0.56),
        ],
        32,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        DARK,
        [(-0.073, 0.352, 0.46), (-0.051, 0.358, 0.69), (-0.045, 0.335, 1.07), (-0.044, 0.288, 0.9)],
        28,
    )
    m.turn(
        0,
        0,
        0,
        LIP,
        [
            (-0.041, 0.354, 0.6),
            (-0.029, 0.36, 1.19),
            (-0.024, 0.353, 1.16),
            (-0.028, 0.347, 0.83),
            (-0.047, 0.342, 0.54),
        ],
        28,
        closed=False,
    )
    # Raised ferrules with inset steel heads, between the letter's four corners.
    for i in range(8):
        a = i * pi / 4
        x = 0.423 * cos(a)
        y = 0.423 * sin(a)
        m.turn(x, y, 0, DARK, [(0.0005, 0.022, 0.54), (0.008, 0.019, 0.79), (0.009, 0.014, 0.62)], 8)
        m.stud(x, y, 0.0085, 0.014, STEEL, 6)
    m.mount((0, CENTRE, -0.286), pi)
    disk = [(0.434 * cos(k * pi / 16), 0.434 * sin(k * pi / 16), 0) for k in range(32)]
    m.face(disk, ENAMEL, 0.76)


def fold(m, vertices, coat):
    """Draw one hinged panel, including its return and exposed bevel."""
    n = len(vertices)
    centre = [sum(v) / n for v in zip(*vertices)]

    def layer(gain, offset):
        return [
            (x + (centre[0] - x) * gain, y + (centre[1] - y) * gain, z + (centre[2] - z) * gain + offset)
            for x, y, z in vertices
        ]

    top = layer(0.061, 0)
    edge = layer(0, -0.004)
    m.band(layer(0, -0.014), edge, BRASS, 0.42, 0.78)
    m.band(edge, top, LIP, 0.88, 1.17)
    m.face(top, coat, 0.96)


def envelope(m):
    """The overlapping planes are real folds, readable from the side."""
    m.mount((0, CENTRE, 0))
    m.pad(0, 0, -0.021, 0.576, 0.404, 0.062, DARK, 0.039, 0.012, 3, 2)
    m.pad(0, 0, 0.013, 0.551, 0.375, 0.022, BRASS, 0.027, 0.009, 3, 2)
    fold(m, [(-0.237, -0.151, 0.033), (-0.018, -0.018, 0.039), (-0.237, 0.144, 0.032)], LEAF)
    fold(m, [(0.237, 0.144, 0.032), (0.018, -0.018, 0.039), (0.237, -0.151, 0.033)], LEAF)
    fold(m, [(-0.231, -0.151, 0.032), (0.231, -0.151, 0.032), (0, -0.011, 0.044)], HONEY)
    fold(m, [(-0.238, 0.15, 0.038), (0, -0.057, 0.054), (0.238, 0.15, 0.038)], LEAF)
    # Tube ends are separated by a metal corner piece rather than touching.
    for s in (-1, 1):
        m.plate(0, 0.168 * s, 0.027, 0.467, 0.019, 0.012, GLASS, 0.003, 0.007, rim=LIP, rear=False)
        m.plate(0.255 * s, 0, 0.027, 0.019, 0.291, 0.012, GLASS, 0.003, 0.007, rim=LIP, rear=False)
        for k in (-1, 1):
            m.stud(0.251 * s, 0.162 * k, 0.023, 0.015, LIP)
        a = s * atan2(0.206, 0.24)
        m.plate(
            0.14 * s, 0.065, 0.047, 0.267, 0.036, 0.021, DARK, 0.004, 0.008, turn=a, rim=BRASS, rear=False
        )
        m.plate(
            0.14 * s, 0.065, 0.058, 0.253, 0.024, 0.012, GLASS, 0.003, 0.006, turn=a, rim=LIP, rear=False
        )


def seal(m):
    """A lobed pour with a sunken die, two tabs and a raised numeral."""
    y = -0.055
    for sign in (-1, 1):
        m.plate(
            0.046 * sign,
            -0.124,
            0.048,
            0.043,
            0.079,
            0.02,
            CORD,
            0.005,
            0.007,
            turn=0.364 * sign,
            rim=WAX,
        )
    profile = [
        (0.041, 0.052, 0.49),
        (0.054, 0.068, 0.7),
        (0.063, 0.074, 0.93),
        (0.074, 0.073, 1.11),
        (0.082, 0.065, 1.08),
        (0.083, 0.059, 0.98),
        (0.078, 0.055, 0.73),
        (0.075, 0.051, 0.61),
        (0.075, 0.044, 0.84),
    ]
    prev = []
    for j, (z, r, shade) in enumerate(profile):
        left = profile[max(j - 1, 0)]
        right = profile[min(j + 1, len(profile) - 1)]
        radial = right[0] - left[0]
        depth = left[1] - right[1]
        ring = []
        for k in range(24):
            a = k * pi / 12
            curl = (
                0.061 * sin(5 * a + 0.31) + 0.044 * sin(9 * a - 1.2) + 0.034 * sin(3 * a + 1.0)
            ) * min(1, max(0, (7 - j) / 3))
            x = cos(a)
            v = sin(a)
            radius = r * (1 + curl)
            ring.append(
                m.smooth((radius * x, y + radius * v, z), (radial * x, radial * v, depth), WAX, shade)
            )
        if prev:
            m.join(prev, ring)
        prev = ring
    m.cap(prev)
    m.trace(
        [(-0.025, y + 0.021), (0.019, y + 0.021), (-0.014, y - 0.028)],
        0.083,
        0.013,
        0.017,
        WAX,
        LIP,
        rear=False,
    )
    m.plate(0.005, y + 0.001, 0.083, 0.039, 0.009, 0.018, WAX, 0.002, 0.002, rim=LIP, rear=False)


def collar(m):
    """Cover only the short exposed neck. Keep both cabinet rails untouched."""
    m.plate(0, 1.641, -0.205, 0.13, 0.303, 0.157, ENAMEL, 0.01, 0.016, rim=BRASS)
    m.pad(0, 1.639, -0.125, 0.069, 0.227, 0.022, DARK, 0.023, 0.007, 2, 2, centre=0.72)
    for x in (-0.049, 0.049):
        m.plate(x, 1.638, -0.124, 0.012, 0.225, 0.013, BRASS, 0.003, 0.004, rim=LIP, rear=False)
    for y in (1.576, 1.702):
        m.stud(0, y, -0.115, 0.016, STEEL)
    for y in (1.515, 1.763):
        m.plate(0, y, -0.193, 0.161, 0.044, 0.174, BRASS, 0.008, 0.011, rim=LIP)
        m.plate(0, y, -0.106, 0.108, 0.017, 0.008, ENAMEL, 0.003, 0.005, rear=False)


def model():
    m = Foundry()
    m.plate(0, 1.84, -0.215, 0.11, 1.418, 0.132, MOUNT)
    for x in (-0.316, 0.316):
        m.plate(x, 0.847, 0.27, 0.076, 0.931, 0.062, MOUNT)
    collar(m)
    tray(m)
    envelope(m)
    seal(m)
    return m


def normal(pair):
    x, y = (v / 32767.5 - 1 for v in pair)
    z = 1 - abs(x) - abs(y)
    if z < 0:
        x, y = ((1 - abs(y)) * (1 if x >= 0 else -1), (1 - abs(x)) * (1 if y >= 0 else -1))
    return unit((x, y, z))


def verify(m):
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    surfaces = list(struct.iter_unpack("<ff", m.attributes))
    for index, (x, y, z) in enumerate(m.points):
        zone, ao = surfaces[index]
        if not DARK <= zone <= HONEY or not 0.25 <= ao <= 1.201:
            raise ValueError(f"Incorrect finish at {index}")
        if zone == MOUNT:
            continue
        if zone != GLASS and abs(x) <= 0.081 and 1.488 < y < 1.793 and -0.284 < z < -0.101:
            continue
        if hypot(x, y - CENTRE) > 0.494 or not -0.28651 <= z <= 0.103:
            raise ValueError(f"Outside the inherited stamp at {(x, y, z)}")
        if zone == GLASS and (not 2.085 <= y <= 2.451 or abs(x) > 0.272):
            raise ValueError("Signal overrun")
    for i in range(0, len(m.indices), 3):
        a, b, c = m.indices[i : i + 3]
        face = unit(cross(sub(m.points[c], m.points[a]), sub(m.points[b], m.points[a])))
        for k in (a, b, c):
            dot = sum(u * v for u, v in zip(face, normals[k]))
            if dot <= 0.05 or surfaces[a][0] != surfaces[k][0]:
                raise ValueError(f"Invalid rolled edge {i // 3} at {m.points[k]} dot={dot}")


def bake(check):
    m = model()
    verify(m)
    raw = m.text().encode("ascii")
    faces = len(m.indices) // 3
    if faces > 3900 or len(raw) > 200000:
        raise ValueError(f"Mobile budget exceeded: {faces} faces and {len(raw)} bytes")
    if check:
        if raw != TARGET.read_bytes():
            raise SystemExit("Postmark.tres does not match the casting")
    else:
        TARGET.write_bytes(raw)
    print(f"POSTAL_SEAL_BAKE_RESULT triangles={faces} bytes={len(raw)} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    bake(parser.parse_args().check)

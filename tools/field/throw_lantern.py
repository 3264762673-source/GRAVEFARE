"""Bake the four replacement parts of the route switch in chapters 3, 4 and 5.

Run from the root with python3 -B tools/field/throw_lantern.py [--check].
Each part replaces a mesh on an existing node. Only the optical element
uses the original lever's local, script-controlled material.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin
import struct

if __package__:
    from .mail_coach import (
        BRONZE,
        GILT,
        HIDE,
        INK,
        IRON,
        IVORY,
        RED,
        ROOT,
        SALT,
        TEAL,
        Foundry,
        cross,
        sub,
        unit,
    )
else:
    from mail_coach import (
        BRONZE,
        GILT,
        HIDE,
        INK,
        IRON,
        IVORY,
        RED,
        ROOT,
        SALT,
        TEAL,
        Foundry,
        cross,
        sub,
        unit,
    )


def lantern(m: Foundry):
    """Four windows between the keeper ears. The sole sits on the cabinet."""
    m.mount((0, 0.58, -0.2), tilt=-pi / 2)
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (-0.082, 0.084, 0.36),
            (-0.074, 0.084, 0.82),
            (-0.07, 0.081, 1.08),
            (-0.067, 0.069, 0.88),
            (-0.056, 0.067, 0.63),
        ],
        16,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (-0.065, 0.066, 0.53),
            (-0.061, 0.078, 0.88),
            (-0.058, 0.081, 1.14),
            (-0.049, 0.081, 0.92),
            (-0.046, 0.078, 1.16),
            (-0.043, 0.06, 0.6),
        ],
        16,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (0.044, 0.061, 0.58),
            (0.046, 0.082, 0.7),
            (0.05, 0.085, 0.86),
            (0.057, 0.085, 1.06),
            (0.061, 0.079, 1.19),
            (0.063, 0.065, 0.83),
        ],
        16,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        TEAL,
        [
            (0.058, 0.074, 0.48),
            (0.065, 0.072, 0.8),
            (0.075, 0.055, 1.14),
            (0.079, 0.036, 1.02),
            (0.0795, 0.017, 0.8),
        ],
        16,
    )
    m.turn(
        0,
        0,
        0,
        GILT,
        [(0.076, 0.026, 0.62), (0.081, 0.025, 0.94), (0.086, 0.019, 1.2), (0.087, 0.01, 1.03)],
        8,
    )
    m.plate(0, 0, 0.087, 0.029, 0.004, 0.001, INK, turn=0.43, rear=False)
    for side in range(4):
        a = side * 90
        for z in (-0.053, 0.053):
            r = 0.08 if z < 0 else 0.084
            m.arc(0, 0, z, r, r, a - 32, a + 32, 0.008, 0.008, GILT, IVORY, steps=4, rear=False)
        k = (a + 45) * pi / 180
        m.plate(
            0.081 * cos(k), 0.081 * sin(k), 0, 0.012, 0.015, 0.106, GILT, 0.002, 0.003, turn=k, rim=IVORY
        )


def hub() -> Foundry:
    """Cast fork, central axle and the stationary glass guard share one batch."""
    m = Foundry()
    lantern(m)
    m.mount((0, 0, 0.02))
    m.turn(
        0,
        0,
        0,
        IRON,
        [(-0.105, 0.066, 0.41), (-0.061, 0.073, 0.8), (0.061, 0.073, 0.8), (0.105, 0.066, 0.41)],
        12,
        across=True,
        closed=False,
    )
    for s in (-1, 1):
        m.mount((0, 0, 0))
        x = s * 0.119
        m.pad(x, 0, -0.023, 0.084, 0.267, 0.073, TEAL, 0.035, 0.01, 2, 2)
        for sign in (-1, 1):
            m.stud(x, 0.106 * sign, 0.013, 0.015, GILT)
        m.mount((0, 0, 0.02), yaw=s * pi / 2)
        m.turn(
            0,
            0,
            0,
            BRONZE,
            [
                (0.072, 0.077, 0.55),
                (0.078, 0.09, 0.97),
                (0.084, 0.091, 1.12),
                (0.09, 0.084, 0.91),
                (0.11, 0.083, 0.7),
            ],
            12,
            closed=False,
        )
        m.turn(
            0,
            0,
            0,
            TEAL,
            [
                (0.094, 0.079, 0.55),
                (0.103, 0.092, 0.93),
                (0.137, 0.091, 0.94),
                (0.145, 0.086, 1.16),
                (0.15, 0.076, 0.92),
                (0.15, 0.053, 0.62),
            ],
            12,
        )
        m.turn(
            0,
            0,
            0,
            GILT,
            [(0.146, 0.061, 0.55), (0.154, 0.06, 0.87), (0.158, 0.053, 1.15), (0.159, 0.041, 0.9)],
            12,
        )
        m.turn(
            0,
            0,
            0,
            IRON,
            [(0.156, 0.035, 0.52), (0.169, 0.034, 0.92), (0.174, 0.028, 1.12)],
            6,
            phase=pi / 6,
        )
    return m


def rod() -> Foundry:
    """A turned steel shaft with a flared bronze heel and twin witness marks."""
    m = Foundry()
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (-0.219, 0.042, 0.41),
            (-0.189, 0.049, 0.73),
            (-0.161, 0.049, 0.93),
            (-0.149, 0.044, 1.13),
            (-0.135, 0.038, 0.92),
            (0.151, 0.031, 0.97),
            (0.168, 0.036, 1.11),
            (0.185, 0.04, 0.78),
            (0.23, 0.041, 0.59),
        ],
        12,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (-0.204, 0.045, 0.6),
            (-0.191, 0.054, 0.87),
            (-0.185, 0.056, 1.08),
            (-0.166, 0.056, 0.9),
            (-0.161, 0.053, 1.16),
            (-0.157, 0.044, 0.64),
        ],
        12,
        closed=False,
    )
    for z in (-0.118, 0.134):
        r = 0.042 if z < 0 else 0.036
        m.turn(
            0,
            0,
            z,
            GILT,
            [(-0.009, r - 0.006, 0.6), (-0.006, r, 0.94), (0.005, r, 1.13), (0.009, r - 0.006, 0.61)],
            12,
            closed=False,
        )
    m.turn(
        0,
        0,
        0,
        TEAL,
        [
            (0.174, 0.034, 0.6),
            (0.183, 0.044, 1.12),
            (0.189, 0.045, 0.91),
            (0.216, 0.046, 0.81),
            (0.227, 0.043, 0.61),
            (0.245, 0.038, 0.41),
        ],
        12,
        closed=False,
    )
    return m


def grip() -> Foundry:
    """A red enamel coupling between two leather sleeves with rolled end caps."""
    m = Foundry()
    m.turn(
        0,
        0,
        0,
        RED,
        [
            (-0.049, 0.047, 0.55),
            (-0.04, 0.057, 1.11),
            (-0.034, 0.058, 0.93),
            (0.034, 0.058, 0.93),
            (0.04, 0.057, 1.11),
            (0.049, 0.047, 0.55),
        ],
        12,
        across=True,
        closed=False,
    )
    m.turn(0, 0, 0, GILT, [(0.051, 0.025, 0.52), (0.06, 0.023, 1.04), (0.063, 0.019, 1.14)], 8)
    m.plate(0, 0, 0.063, 0.023, 0.005, 0.001, INK, turn=0.32, rear=False)
    for sign in (-1, 1):
        m.mount((0, 0, 0), sign * pi / 2)
        profile = [(0.044, 0.041, 0.59), (0.059, 0.046, 0.8)]
        for i in range(4):
            z = 0.061 + 0.019 * i
            profile.extend([(z, 0.047, 0.96), (z + 0.012, 0.047, 0.9), (z + 0.015, 0.043, 0.59)])
        profile.append((0.143, 0.05, 0.76))
        m.turn(0, 0, 0, HIDE, profile, 10, closed=False)
        m.turn(
            0,
            0,
            0,
            GILT,
            [
                (0.036, 0.052, 0.62),
                (0.041, 0.056, 1.17),
                (0.051, 0.056, 0.91),
                (0.055, 0.051, 1.13),
                (0.057, 0.043, 0.67),
            ],
            12,
            closed=False,
        )
        m.turn(
            0,
            0,
            0,
            BRONZE,
            [
                (0.131, 0.041, 0.62),
                (0.137, 0.053, 0.9),
                (0.141, 0.056, 1.14),
                (0.154, 0.056, 0.96),
                (0.161, 0.052, 1.11),
                (0.164, 0.044, 0.81),
                (0.164, 0.026, 0.67),
            ],
            12,
        )
        m.turn(0, 0, 0, SALT, [(0.161, 0.026, 0.51), (0.167, 0.024, 0.97), (0.17, 0.02, 1.11)], 8)
    return m


def glass() -> Foundry:
    """Pressed optical glass. Continuous curves catch the original point light."""
    m = Foundry()
    m.mount((0, 0, 0), tilt=-pi / 2)
    profile = [
        (-0.05, 0.063, 0.7),
        (-0.042, 0.067, 0.89),
        (-0.034, 0.071, 1.08),
        (-0.029, 0.068, 0.87),
        (-0.021, 0.071, 1.04),
        (0, 0.074, 1.1),
        (0.021, 0.071, 1.04),
        (0.029, 0.068, 0.87),
        (0.034, 0.071, 1.08),
        (0.042, 0.067, 0.89),
        (0.05, 0.063, 0.7),
    ]
    m.turn(0, 0, 0, TEAL, profile, 20, closed=False)
    return m


def normal(pair):
    x, y = (v / 32767.5 - 1 for v in pair)
    z = 1 - abs(x) - abs(y)
    if z < 0:
        x, y = ((1 - abs(y)) * (1 if x >= 0 else -1), (1 - abs(x)) * (1 if y >= 0 else -1))
    return unit((x, y, z))


def verify(name, m):
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    finishes = list(struct.iter_unpack("<ff", m.attributes))
    for index, (x, y, z) in enumerate(m.points):
        finish, ao = finishes[index]
        if not INK <= finish <= IVORY or not 0.25 <= ao <= 1.201:
            raise ValueError(f"{name}: unlit or invalid surface")
        if name == "Glass":
            ok = hypot(x, z) < 0.075 and abs(y) < 0.051
        elif name == "Hub" and y > 0.45:
            ok = hypot(x, z + 0.2) < 0.091 and 0.497 < y < 0.669
        elif name == "Hub":
            ok = abs(x) < 0.176 and abs(y) < 0.135 and -0.074 < z < 0.113
        elif name == "Rod":
            ok = hypot(x, y) < 0.057 and 0.05 < z + 0.27 < 0.516
        else:
            ok = abs(x) <= 0.17 and hypot(y, z) < 0.069
        if not ok:
            raise ValueError(f"{name}: outside its seat at {(x, y, z)}")
    for i in range(0, len(m.indices), 3):
        a, b, c = m.indices[i : i + 3]
        face = unit(cross(sub(m.points[c], m.points[a]), sub(m.points[b], m.points[a])))
        for j in (a, b, c):
            dot = sum(v * w for v, w in zip(face, normals[j]))
            if dot <= 0.05 or finishes[j][0] != finishes[a][0]:
                raise ValueError(f"{name}: invalid fillet on {i // 3}, dot={dot}")


def bake(check=False):
    count, size = 0, 0
    pending = []
    for name, make in (("Hub", hub), ("Rod", rod), ("Grip", grip), ("Glass", glass)):
        m = make()
        verify(name, m)
        path = ROOT / f"Throw{name}.tres"
        raw = m.text().encode("ascii")
        count += len(m.indices) // 3
        size += len(raw)
        print(f"{path.name} vertices={len(m.points)} triangles={len(m.indices) // 3}")
        if not path.exists() or path.read_bytes() != raw:
            pending.append((path, raw))
    if count > 4400 or size > 230000:
        raise ValueError(f"Route switch exceeds the mobile budget: {count} triangles, {size} bytes")
    for path, raw in pending:
        if check:
            raise SystemExit(f"{path.name} is stale. Run throw_lantern.py")
        path.write_bytes(raw)
    print(f"THROW_LANTERN_BAKE_RESULT triangles={count} bytes={size} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    bake(parser.parse_args().check)

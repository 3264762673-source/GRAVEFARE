"""The two brake-air intakes behind the east shutters in First Light.

    python3 -B tools/field/draft_room.py
    python3 -B tools/field/draft_room.py --preview
    python3 -B tools/field/draft_room.py --attach
    python3 -B tools/field/draft_room.py --check

Each casing occupies the old wall thickness. Air ducts and the rotor
are cut into the back of the room, leaving the original walkable volume
clear. All three straps move with the panel on the original lift.
"""

from __future__ import annotations

import argparse
import difflib
from math import cos, pi, sin, sqrt
from pathlib import Path
import re
import struct

if __package__:
    from .line_fittings import packet
    from .reserve_leaf import check_shell
    from .span_car import BRONZE, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
    from .yard_crate import normal
else:
    from line_fittings import packet
    from reserve_leaf import check_shell
    from span_car import BRONZE, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit
    from yard_crate import normal


PROJECT = Path(__file__).resolve().parents[2]
BASE = PROJECT / "game/d54/m5_dawn/D54Dawn.tscn"
SCENE = PROJECT / "game/greyline/dawn/FieldDawn.tscn"
SIZES = {
    "East": (0.4, 4.2, 5.0),
    "North": (4.4, 4.2, 0.4),
    "South": (4.4, 4.2, 0.4),
    "Roof": (4.4, 0.4, 5.8),
    "Shutter": (3.8, 3.4, 0.3),
    "Floor": (6.1, 0.4, 5.0),
    "Runner": (4.0, 3.6, 1.9),
}


def rect(x, y, w, h, z):
    return [(x + i * w / 2, y + j * h / 2, z) for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))]


def backing(m, x, y, width, height, bed, grade):
    """A closed casting with a shallow recess. The shadow line and the edge
    of the slot survive simplification, sealing the corners at every distance.
    """
    previous = rect(x, y, width, height, -0.2)
    m.face(previous[::-1], IRON, 0.65)
    for inset, z, paint, ao in (
        (0, 0.2, IRON, 0.85),
        (0.093, 0.2, IRON, 0.97),
        (0.124, 0.17, BRONZE if grade else IRON, 0.68),
        (0.124, bed, INK, 0.48),
    ):
        nxt = rect(x, y, width - 2 * inset, height - 2 * inset, z)
        m.band(previous, nxt, paint, 0.68, ao)
        previous = nxt
    m.face(previous, INK, 0.53)
    check_shell(m, m.indices)


def skin(m, x, y, width, height, front, back, coat, grade, clip=0.0, rim=IRON, ao=0.89):
    """A chamfer on the silhouette, a crease inside, a flat middle distance."""
    if grade == 0:
        m.face(rect(x, y, width, height, front), coat, ao)
        return
    depth = front - back
    bevel = min(0.026, min(width, height) * 0.22, depth * 0.43) if grade == 2 else 0.0
    m.plate(
        x,
        y,
        (front + back) * 0.5,
        width,
        height,
        depth,
        coat,
        bevel,
        clip if grade == 2 else 0.0,
        rim=rim,
        rear=False,
        ao=ao,
    )


def kick(m, x, width, bed, grade):
    """Cast curb, a drained seam and three scuffed toe plates."""
    skin(m, x, 0.283, width, 0.30, 0.177, bed, IRON, grade, rim=SALT, ao=0.74)
    skin(m, x, 0.818, width, 0.726, 0.162, bed, TEAL, grade, rim=BRONZE, ao=0.81)
    if not grade:
        return
    skin(m, x, 1.226, width, 0.064, 0.184, bed, BRONZE, grade, rim=GLAZE)
    pitch = width / 3
    for i in (-1, 0, 1):
        cx = x + pitch * i
        skin(m, cx, 0.814, pitch - 0.049, 0.625, 0.184, 0.157, IRON, grade, 0.064, ao=0.81)
        if grade == 2:
            for side in (-1, 1):
                m.stud(cx + side * (pitch * 0.5 - 0.108), 0.809, 0.181, 0.026, BRONZE)


def impeller(m, x, y, grade):
    """Seven dished vanes sit behind three guard wires. A varying setback on
    both sides of a vane gives the edge its narrow highlight in a dark room.
    """
    if not grade:
        m.spin(
            x,
            y,
            [
                (0.998, -0.117, INK, 0.71),
                (0.975, 0.18, IRON, 0.93),
                (0.815, 0.18, BRONZE, 0.95),
                (0.79, -0.036, INK, 0.72),
            ],
            12,
        )
        return
    profile = [
        (1.005, -0.142, INK, 0.47),
        (1.005, 0.122, TEAL, 0.8),
        (0.961, 0.172, SALT, 0.97),
        (0.848, 0.172, IRON, 0.97),
        (0.81, 0.126, BRONZE, 0.83),
        (0.81, -0.147, TEAL, 0.53),
    ]
    if grade == 2:
        profile[3:3] = [
            (0.934, 0.171, BRONZE, 1.05),
            (0.922, 0.155, IRON, 0.73),
            (0.908, 0.174, TEAL, 0.84),
            (0.873, 0.174, TEAL, 0.93),
        ]
        profile[-1:-1] = [(0.797, 0.097, SALT, 0.88), (0.801, 0.036, IRON, 0.61)]
    count = 28 if grade == 2 else 14
    m.spin(x, y, profile, count, cap=False)
    for i in range(7):
        angle = 2 * pi * i / 7

        def vane(r, phase, z):
            return (x + r * cos(angle + phase), y + r * sin(angle + phase), z)

        a = vane(0.131, -0.315, -0.013)
        b = vane(0.771, -0.092, -0.099)
        c = vane(0.758, 0.462, -0.015)
        d = vane(0.133, 0.259, 0.027)
        m.face([a, b, c], GLAZE, (0.62, 0.74, 0.96))
        m.face([a, c, d], SALT, (0.68, 1.01, 0.78))
        if grade == 2:
            e = vane(0.768, 0.514, -0.045)
            f = vane(0.139, 0.305, 0.013)
            m.face([d, c, e], BRONZE, 1.08)
            m.face([d, e, f], IRON, 0.76)
            m.stud(x + 0.947 * cos(angle), y + 0.947 * sin(angle), 0.165, 0.035, BRONZE)
    m.spin(
        x,
        y,
        [
            (0.186, -0.153, INK, 0.53),
            (0.186, 0.027, IRON, 0.78),
            (0.147, 0.062, BRONZE, 1.05),
            (0.091, 0.062, TEAL, 0.84),
            (0.081, 0.088, GLAZE, 0.97),
        ],
        count // 2,
    )
    for dy in (-0.39, 0.0, 0.39):
        length = 2 * sqrt(0.824**2 - dy * dy)
        skin(m, x, y + dy, length, 0.038, 0.142, 0.094, IRON, grade, rim=SALT)


def east(grade):
    m = Coach()
    m.mount((0, -2.1, 0), -pi / 2)
    bed = -0.151
    backing(m, 0, 2.1, 5.0, 4.2, bed, grade)
    kick(m, 0, 4.706, bed, grade)
    # The throat is offset from both the spawn axis and the execution.
    x, y = -1.132, 2.418
    impeller(m, x, y, grade)
    skin(m, 1.125, 2.416, 2.316, 2.239, 0.115, bed, IRON, grade, 0.181, ao=0.81)
    skin(m, 1.127, 2.068, 2.154, 1.366, 0.155, 0.11, TEAL, grade, 0.103, rim=GLAZE)
    if grade:
        skin(m, 1.127, 3.126, 1.866, 0.594, 0.136, 0.105, INK, grade, 0.064)
        for i in range(4):
            m.louvre(1.127, 2.939 + i * 0.127, 0.134, 1.716, 0.102, 0.057)
        for side in (-1, 1):
            skin(m, 1.127 + side * 0.921, 2.068, 0.083, 1.261, 0.18, 0.149, BRONZE, grade)
        if grade == 2:
            for side in (-1, 1):
                for k in (-1, 1):
                    u, v = x + side * 0.921, y + k * 0.911
                    skin(m, u, v, 0.312, 0.332, 0.143, bed, IRON, grade, 0.055, rim=TEAL)
                    m.stud(u, v, 0.141, 0.057, GLAZE, 8)
            m.plate(1.14, 2.16, 0.164, 0.54, 0.24, 0.027, BRONZE, 0.012, 0.03, rear=False)
            for i in range(3):
                m.plate(
                    1.02 + i * 0.116, 2.162, 0.185, 0.051, 0.132, 0.02, IVORY, 0.006, turn=-0.31, rear=False
                )
    skin(m, 0, 3.739, 4.707, 0.327, 0.196, bed, IRON, grade, rim=BRONZE)
    return m


def header(m, x, y, grade, coat):
    """Horizontal copper header on two packed flanges and two hanger shoes."""
    steps = 10 if grade == 2 else 6
    rays = [(cos(2 * pi * i / steps), sin(2 * pi * i / steps)) for i in range(steps)]
    stations = [(-1.743, 0.118, INK, 0.41)]
    for dx in (-1.558, 0.7):
        stations.extend(
            [
                (dx - 0.109, 0.118, coat, 0.9),
                (dx - 0.078, 0.152, BRONZE, 1.02),
                (dx + 0.078, 0.152, IRON, 0.89),
                (dx + 0.109, 0.118, GLAZE, 0.78),
            ]
        )
        if grade == 2:
            skin(m, x + dx, y, 0.28, 0.453, 0.014, -0.056, IRON, grade, 0.037, rim=BRONZE)
    stations.append((1.743, 0.118, coat, 0.93))
    for a, b in zip(stations, stations[1:]):
        slope, radial, _ = unit((a[1] - b[1], b[0] - a[0], 0))
        rings = [
            [((x + dx, y + r * c, 0.043 + r * s), (slope, radial * c, radial * s), ao) for c, s in rays]
            for dx, r, _, ao in (a, b)
        ]
        m.strip(*rings, b[2])


def sidewall(grade, north):
    m = Coach()
    m.mount((0, -2.1, 0), 0 if north else pi)
    bed = -0.054
    backing(m, 0, 2.1, 4.4, 4.2, bed, grade)
    x = -0.166 if north else 0.166
    kick(m, x, 3.809, bed, grade)
    skin(m, x, 1.996, 3.809, 1.446, 0.13, bed, IRON, grade, 0.08)
    for i in (-1, 0, 1):
        cx = x + i * 1.24
        coat = TEAL if ((i == 0) == north) else IRON
        skin(m, cx, 1.996, 1.211, 1.327, 0.172, 0.126, coat, grade, 0.098, rim=BRONZE)
        if grade == 2:
            for sy in (-1, 1):
                for sx in (-1, 1):
                    m.stud(cx + sx * 0.507, 1.996 + sy * 0.568, 0.17, 0.036, SALT)
    if grade:
        header(m, x, 3.08, grade, BRONZE if north else TEAL)
        for s in (-1, 1):
            skin(m, x + s * 1.793, 3.08, 0.174, 0.581, 0.187, bed, IRON, grade, 0.043, rim=GLAZE)
            skin(m, x, 3.08 + s * 0.316, 3.793, 0.059, 0.129, bed, SALT, grade)
    else:
        skin(m, x, 3.08, 3.61, 0.256, 0.162, bed, BRONZE if north else TEAL, grade)
    skin(m, x, 3.716, 3.809, 0.523, 0.184, bed, IRON, grade, rim=TEAL, ao=0.71)
    return m


def roof(grade):
    m = Coach()
    m.mount((0, 0, 0), tilt=pi / 2)
    bed = 0.006
    # Roll the eave under the head of each wall. The inherited boxes
    # overlap by 40 cm at this joint, including the outward-facing roof.
    front = rect(0, 0, 3.44, 4.84, -0.2)
    m.face(front[::-1], IRON, 0.58)
    for inset, z, paint, shade in (
        (0.0, -0.121, IRON, 0.81),
        (0.038, 0.168, IRON, 0.77),
        (0.079, 0.2, SALT, 0.96),
        (0.129, 0.2, IRON, 0.82),
        (0.189, 0.162, BRONZE, 0.82),
        (0.189, bed, INK, 0.43),
    ):
        nxt = rect(0, 0, 4.4 - 2 * inset, 5.8 - 2 * inset, z)
        m.band(front, nxt, paint, 0.68, shade)
        front = nxt
    m.face(front, INK, 0.57)
    check_shell(m, m.indices)
    for i in (-1, 0, 1):
        skin(m, -0.14 + i * 1.484, 0, 0.236, 5.344, 0.187, bed, IRON, grade, rim=BRONZE)
    for s in (-1, 1):
        for k in (-1, 1):
            x, y = -0.14 + k * 0.742, s * 1.768
            skin(m, x, y, 1.165, 0.573, 0.105, bed, TEAL, grade, 0.105, rim=IRON)
            if grade:
                skin(m, x, y, 1.028, 0.192, 0.139, 0.1, BRONZE, grade, 0.051, rim=SALT)
                skin(m, x, y, 0.811, 0.078, 0.16, 0.134, 11, grade, 0.02, rim=IVORY)
            else:
                skin(m, x, y, 0.79, 0.07, 0.139, bed, 11, grade)
    return m


def floor(grade):
    """Stamped tread plates with two outboard drains. The first ten
    centimetres sit below the original yard, clear of its paving.
    """
    m = Coach()
    m.mount((0, 0, 0), tilt=-pi / 2)
    rim = rect(0, 0, 5.84, 4.74, -0.2)
    m.face(rim[::-1], INK, 0.47)
    for inset, z, paint in ((0, -0.153, IRON), (0, 0.174, INK), (0.122, 0.181, IRON)):
        nxt = rect(0, 0, 6.1 - 2 * inset, 5 - 2 * inset, z)
        m.band(rim, nxt, paint, 0.53, 0.74)
        rim = nxt
    m.face(rim, INK, 0.58)
    check_shell(m, m.indices)
    for i in range(4):
        cx = -2.127 + 1.457 * i
        for j in (-1, 0, 1):
            skin(
                m,
                cx,
                j * 1.29,
                1.433,
                1.268,
                0.2,
                0.176,
                IRON,
                grade,
                rim=GLAZE,
                ao=0.81 if (j + i) % 2 else 0.89,
            )
    for s in (-1, 1):
        skin(m, 0.041, s * 1.965, 5.81, 0.044, 0.198, 0.17, BRONZE, grade)
        skin(m, 0.041, s * 2.269, 5.81, 0.238, 0.195, 0.17, TEAL, grade)
        if grade == 2:
            for j in range(18):
                m.face(rect(-0.8 + j * 0.204, s * 2.066, 0.088, 0.13, 0.198), IRON, 0.73)
    return m


def runner(grade):
    """Static guides either side of the lift, 52 mm off the moving panel.
    Coordinates are relative to (0,1.8,0.5) in the turned gate frame.
    """
    m = Coach()
    for s in (-1, 1):
        m.mount((s * 2, 0, 0), -s * pi / 2)
        skin(m, 0, 0, 1.9, 3.6, 0.007, 0, IRON, 1, ao=0.73)
        for z in (-0.786, -0.246):
            skin(m, s * z, 0, 0.155, 3.566, 0.048, 0.005, TEAL, grade, rim=BRONZE)
        skin(m, s * 0.343, 0, 0.897, 3.266, 0.022, 0.003, TEAL, grade)
        if grade == 2:
            for dy in (-1, 1):
                skin(m, s * 0.345, dy * 1.374, 0.821, 0.119, 0.044, 0.019, BRONZE, 1)
    m.mount((0, 1.8, 0), tilt=pi / 2)
    for z in (-0.824, 0.829):
        skin(m, 0, z, 3.918, 0.184, 0.047, 0, IRON, grade, rim=GLAZE)
    return m


def edging(m, grade):
    ring = rect(0, 0, 3.8, 3.4, 0.113)
    for inset, z, finish, shade in (
        (0.032, 0.15, SALT, 1.02),
        (0.119, 0.15, IRON, 0.88),
        (0.151, 0.118, BRONZE, 0.86),
        (0.151, 0.037, INK, 0.59),
    ):
        nxt = rect(0, 0, 3.8 - 2 * inset, 3.4 - 2 * inset, z)
        m.band(ring, nxt, finish, 0.74, shade)
        ring = nxt
    m.face(ring, OXBLOOD if not grade else INK, (0.66, 0.68, 0.88, 0.86))


def strap(m, grade, outer):
    """Two banks of pressings tied to three sliding straps at the old heights."""
    if grade:
        for s in (-1, 1):
            skin(m, s * 0.784, 0, 1.479, 3.056, 0.071, 0.03, OXBLOOD, grade, 0.105, rim=IRON)
            skin(m, s * 1.646, 0, 0.168, 3.061, 0.116, 0.029, IRON, grade, rim=BRONZE)
            if grade == 2:
                for i in range(4):
                    cx = s * (0.332 + i * 0.294)
                    skin(m, cx, 0, 0.111, 2.937, 0.094, 0.067, OXBLOOD, grade, rim=BRONZE, ao=0.82)
    for i in (-1, 0, 1):
        y = i * 0.9
        skin(m, 0, y, 3.349, 0.164, 0.129, 0.031, IRON, grade, rim=BRONZE)
        if grade == 2:
            skin(m, 0, y, 2.694, 0.081, 0.139, 0.124, OXBLOOD, grade)
            for s in (-1, 1):
                m.stud(s * 1.468, y, 0.125, 0.034, GLAZE)
    skin(m, 0, 0, 0.24, 3.043, 0.113, 0.032, IRON, grade, rim=SALT)
    if grade and outer:
        for s in (-1, 1):
            skin(m, s * 1.646, -0.003, 0.133, 0.781, 0.136, 0.112, BRONZE, grade)
            if grade == 2:
                for j in (-1, 1):
                    y = j * 1.331
                    x = s * 1.159
                    m.plate(x, y, 0.098, 0.699, 0.209, 0.068, IRON, 0.023, 0.039, rim=BRONZE, rear=False)
                    for k in (-1, 0, 1):
                        m.plate(x + k * 0.158, y, 0.138, 0.067, 0.155, 0.018, IVORY, turn=-0.38, rear=False)
        m.spin(
            0,
            0,
            [
                (0.306, 0.031, INK, 0.72),
                (0.301, 0.108, IRON, 0.85),
                (0.237, 0.14, BRONZE, 1.04),
                (0.19, 0.14, IRON, 0.89),
                (0.128, 0.144, GLAZE, 0.95),
            ],
            16 if grade == 2 else 8,
        )


def shutter(grade):
    m = Coach()
    m.band(rect(0, 0, 3.8, 3.4, -0.113), rect(0, 0, 3.8, 3.4, 0.113), IRON, 0.71, 0.82)
    edging(m, grade)
    m.mount((0, 0, 0), pi)
    edging(m, grade)
    check_shell(m, m.indices)
    # The gate is turned ninety degrees in Dawn. Negative panel Z faces
    # the courtyard and positive panel Z faces the machine room.
    strap(m, grade, True)
    m.mount((0, 0, 0))
    strap(m, grade, False)
    return m


def build(name, grade):
    if name == "Runner":
        return runner(grade)
    if name == "Floor":
        return floor(grade)
    if name == "Shutter":
        return shutter(grade)
    if name == "Roof":
        return roof(grade)
    if name == "East":
        return east(grade)
    return sidewall(grade, name == "North")


def inspect(key, m):
    for axis, length in zip(zip(*m.points), SIZES[key]):
        if abs(min(axis) + length / 2) > 1e-6 or abs(max(axis) - length / 2) > 1e-6:
            raise ValueError(f"{key} does not fit the inherited casing")
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    seen = set()
    for i in range(0, len(m.indices), 3):
        tri = m.indices[i : i + 3]
        a, b, c = [m.points[k] for k in tri]
        if key == "Runner":
            # The lift travels through all heights. Separate the whole
            # triangle from its swept X/Z rectangle by at least 50 mm.
            x, _, depth = zip(a, b, c)
            z = [v + 0.5 for v in depth]
            if min(x) < 1.95 and max(x) > -1.95 and min(z) < 0.20 and max(z) > -0.20:
                raise ValueError(f"Guide overlaps the travelling shutter at {a}")
        n = unit(cross(sub(c, a), sub(b, a)))
        if min(dot(n, normals[k]) for k in tri) < 0.19:
            raise ValueError(f"{key} bad winding at {a}")
        sample = tuple(sorted(struct.pack("<3f", *m.points[k]) for k in tri))
        if sample in seen:
            raise ValueError(f"{key} duplicate triangle at {a}")
        seen.add(sample)
    return len(seen)


def pack(key):
    levels = [build(key, grade) for grade in (2, 1, 0)]
    counts = [inspect(key, m) for m in levels]
    model = levels[0]
    lods = []
    for second, cutoff in zip(levels[1:], (0.029, 0.071)):
        n = len(model.points)
        model.points.extend(second.points)
        model.attributes += second.attributes
        model.bases += second.bases
        indices = struct.pack(f"<{len(second.indices)}H", *(n + i for i in second.indices))
        lods.append(f'{cutoff}, PackedByteArray("{packet(indices)}")')
    text = model.text().replace('"primitive": 3', '"lods": [' + ", ".join(lods) + '],\n"primitive": 3')
    size = SIZES[key]
    bounds = ", ".join(f"{v:.6f}" for v in [-x / 2 for x in size] + list(size))
    text = re.sub(r"AABB\([^)]+\)", f"AABB({bounds})", text, count=1)
    return text.encode("ascii"), counts


def bake(check):
    files = {}
    total = [0, 0, 0]
    for key in SIZES:
        body, counts = pack(key)
        total = [a + b for a, b in zip(total, counts)]
        files[ROOT / f"Draft{key}.tres"] = body
        print(key, counts, len(body))
    size = sum(map(len, files.values()))
    if size > 760000 or any(a > b for a, b in zip(total, (6500, 2050, 540))):
        raise ValueError(f"Draft budget exceeded {total}, {size} bytes")
    for path, body in files.items():
        if not path.exists() or path.read_bytes() != body:
            if check:
                raise SystemExit(f"Rebuild {path.name}")
            path.write_bytes(body)
    print(f"DRAFT_ROOM_BAKE_RESULT triangles={total} bytes={size} failures=0")


def targets():
    """Match only mesh overrides. Read inherited indices and verify the
    physical limits from the generated map before writing to the field.
    """
    source = BASE.read_text()
    for gate, suffix in (("GateE", "-6"), ("GateSE", "14")):
        for parent, names in (
            (f"Gates/{gate}/Shutter", {"Panel": "Shutter", "Slat_8": "", "Slat_17": "", "Slat_26": ""}),
            (
                "Gates",
                {
                    f"AlcoveWallN_{suffix}": "North",
                    f"AlcoveWallS_{suffix}": "South",
                    f"AlcoveWallE_{suffix}": "East",
                    f"AlcoveRoof_{suffix}": "Roof",
                },
            ),
            ("Generated/Navigation/Geometry/Ground", {f"AlcoveFloor_{suffix}": "Floor"}),
        ):
            pattern = r'^\[node name="([^"]+)" [^\n]*parent="' + parent + r'" [^\n]*\]'
            hits = set()
            for index, match in enumerate(re.finditer(pattern, source, re.M)):
                name = match[1]
                if name not in names:
                    continue
                if 'type="MeshInstance3D"' not in match[0]:
                    raise ValueError(f"Expected original surface {name}")
                hits.add(name)
                key = names[name]
                if key:
                    block = source[match.end() :].split("\n\n", 1)[0]
                    kind = "BoxMesh"
                    if key != "Roof":
                        body = parent + ("/Body" if key == "Shutter" else "/" + name + "/Collision")
                        block = source.split(f'parent="{body}" ', 1)[-1].split("\n\n", 1)[0]
                        kind = "BoxShape3D"
                    resource = re.search(r'(?:mesh|shape) = SubResource\("([^"]+)"\)', block)
                    if not resource:
                        raise ValueError(f"Missing shape for {name}")
                    item = source.split(f'[sub_resource type="{kind}" id="{resource[1]}"]', 1)
                    dims = re.search(r"size = Vector3\(([^)]+)\)", item[-1].split("\n\n", 1)[0])
                    if len(item) != 2 or not dims:
                        raise ValueError(f"Missing dimensions for {name}")
                    values = [float(v) for v in dims[1].split(",")]
                    if any(abs(a - b) > 1e-5 for a, b in zip(SIZES[key], values)):
                        raise ValueError(f"Changed dimensions for {name} at {values}")
                yield parent, name, index, key
            if set(names) != hits:
                raise ValueError(f"Changed gate source at {parent}")


def mount(original):
    material = re.search(r'path="res://assets/client/greyline/fittings/Livery.tres" id="([^"]+)"', original)
    if not material:
        raise ValueError("The shared Livery material must already be present")
    ids = {key: f"{i}_draft_{key.lower()}" for i, key in enumerate(SIZES, 71)}
    resources = []
    for key, rid in ids.items():
        path = f"res://assets/client/greyline/fittings/Draft{key}.tres"
        line = f'[ext_resource type="ArrayMesh" path="{path}" id="{rid}"]'
        if line in original:
            continue
        if f'path="{path}"' in original or f'id="{rid}"' in original:
            raise ValueError(f"Conflicting resource {key}")
        resources.append(line)
    updated = original
    if resources:
        start = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", updated, re.M))[-1].end()
        updated = updated[:start] + "\n".join(resources) + "\n" + updated[start:]
    blocks = []
    for parent, name, index, key in targets():
        head = f'[node name="{name}" parent="{parent}"'
        group = ' groups=["field_ceiling"]' if key == "Roof" else ""
        body = f'{head} index="{index}"{group}]\n'
        if key:
            body += f'material_override = ExtResource("{material[1]}")\nmesh = ExtResource("{ids[key]}")\n'
        else:
            body += "visible = false\n"
        if body in updated:
            continue
        if head in updated:
            raise ValueError(f"Override already present at {parent}/{name}")
        blocks.append(body)
    for gate in ("GateE", "GateSE"):
        head = f'[node name="DraftRunner" type="MeshInstance3D" parent="Gates/{gate}"'
        body = (
            head + ' groups=["scene_surface"]]\n'
            "position = Vector3(0, 1.8, 0.5)\n"
            f'mesh = ExtResource("{ids["Runner"]}")\n'
            f'material_override = ExtResource("{material[1]}")\n'
            "cast_shadow = 0\ngi_mode = 0\n"
            "visibility_range_end = 12.0\nvisibility_range_end_margin = 0.7\n"
        )
        if body in updated:
            continue
        if head in updated:
            raise ValueError(f"Marker name already in use at Gates/{gate}")
        blocks.append(body)
    if blocks:
        start = updated.index('[node name="AshGround" parent="Backdrop"')
        updated = updated[:start] + "\n".join(blocks) + "\n" + updated[start:]
    return updated


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    flags = parser.add_mutually_exclusive_group()
    for key in ("check", "attach", "preview"):
        flags.add_argument("--" + key, action="store_true")
    args = parser.parse_args()
    verify = args.check or args.attach or args.preview
    bake(verify)
    if not verify:
        return
    before = SCENE.read_text()
    after = mount(before)
    if mount(after) != after:
        raise ValueError("Rebinding must leave both intakes unchanged")
    if before != after:
        if args.preview:
            print("".join(difflib.unified_diff(before.splitlines(True), after.splitlines(True))))
        elif args.attach:
            if SCENE.read_text() != before:
                raise ValueError("The field changed while preparing the overrides")
            SCENE.write_text(after)
        else:
            raise SystemExit("Apply the gate overrides with --attach")
    print("DRAFT_ROOM_ATTACH_RESULT rooms=2 surfaces=12 guides=2 hidden_straps=6 failures=0")


if __name__ == "__main__":
    main()

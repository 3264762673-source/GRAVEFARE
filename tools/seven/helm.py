"""Author Seven's signal casque and chest clock in the HD rig's bind pose.

Run with Python + NumPy from the project. Then run the bundled Godot binary
with --headless --path . --script res://tools/seven/helm_pack.gd. The rigid head
and chest ornaments and the optional skinned collar each occupy one indexed,
opaque surface. The stage needs no runtime mesh generator.
"""

from __future__ import annotations

from dataclasses import dataclass
import json
from math import cos, pi, radians as rad, sin, tau
from pathlib import Path
import struct

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "assets/models"
SOURCE = BASE / "V2-MARINE-HD/V2-MARINE-HD--33a2ae8d/V2-MARINE-HD--33a2ae8d.glb"
STAGE = ROOT / "tmp/seven/helm/data"


@dataclass(frozen=True)
class Paint:
    rgb: str
    metal: float
    rough: float
    signal: float = 0.0
    polish: float = 0.0


INK = Paint("0c1722", 0.28, 0.51)
GASKET = Paint("121a24", 0.18, 0.62)
BLUE = Paint("1c2938", 0.42, 0.46, 0, 0.25)
PORCELAIN = Paint("344d61", 0.38, 0.40, 0, 0.46)
MAIL = Paint("456072", 0.42, 0.43, 0, 0.38)
RIM = Paint("8293a1", 0.44, 0.36, 0, 0.61)
RED = Paint("803f37", 0.32, 0.44, 0, 0.52)
BRONZE = Paint("875232", 0.52, 0.46, 0, 0.31)
COPPER = Paint("d49752", 0.49, 0.39, 0, 0.43)
GOLD = Paint("ffdb9e", 0.44, 0.33, 0, 0.52)
AMBER = Paint("ffb049", 0.13, 0.29, 0.64)
GLASS = Paint("123b53", 0.29, 0.23, 0.21, 0.28)
AQUA = Paint("30bdce", 0.07, 0.30, 0.75)
LIGHT = Paint("77e8f4", 0.04, 0.24, 1.0)
PEARL = Paint("c1fcff", 0.05, 0.21, 1.12)
X = np.array([1.0, 0.0, 0.0])
Y = np.array([0.0, 1.0, 0.0])
Z = np.array([0.0, 0.0, 1.0])


def unit(p):
    v = np.asarray(p, dtype=float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def source_skin():
    data = SOURCE.read_bytes()
    end = 20 + struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:end])
    skin = doc["skins"][0]
    joints = [doc["nodes"][i]["name"] for i in skin["joints"]]

    def read(index):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        dtype = np.dtype(
            {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]]
        )
        dims = {"VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
        stride = view.get("byteStride", dims * dtype.itemsize)
        start = end + 8 + view.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.ndarray(
            (a["count"], dims), dtype, data, start, (stride, dtype.itemsize)
        )

    return joints, read, skin, doc["meshes"][0]["primitives"][0]["attributes"]


def rest(bone):
    """Bind coordinates in centimetres. The actual inverse binds include scale."""
    joints, read, skin, _ = source_skin()
    matrices = read(skin["inverseBindMatrices"])
    matrix = matrices[joints.index(bone)].reshape(4, 4).T
    return matrix @ np.diag([0.01, 0.01, 0.01, 1.0])


def collar_weights(vertices):
    """Transfer the deforming lip of the shoulder yoke, distinct from the rigid badge."""
    joints, read, _, attributes = source_skin()
    positions = read(attributes["POSITION"]) * 100.0
    x, y, z = positions.T
    # Exclude the adjacent helmet, shoulder shells and backpack.
    region = (
        (y > 140.0)
        & (y < 162.0)
        & (abs(x) < 21.0)
        & (z > 4.0)
        & ((abs(x) > 13.0) | (z > 26.0))
    )
    points = positions[region]
    bones = read(attributes["JOINTS_0"])[region]
    weights = read(attributes["WEIGHTS_0"])[region]
    source = np.zeros((len(points), len(joints)))
    np.add.at(source, (np.arange(len(points))[:, None], bones), weights)
    # Blend on the surface, independently of triangle UV seams. The four
    # strongest influences are renormalized, as in the original skin.
    delta = vertices[:, None, :] - points
    kernel = np.exp(-np.sum(delta * delta, axis=2) / 4.0)
    blend = kernel @ source
    top = np.argsort(-blend, axis=1, kind="stable")[:, :4]
    selected = np.take_along_axis(blend, top, axis=1)
    selected /= selected.sum(axis=1, keepdims=True)
    if not np.isfinite(selected).all() or not np.allclose(selected.sum(axis=1), 1.0):
        raise ValueError("bad collar weights")
    return top.astype("<u4"), selected.astype("<f4")


class Fitting:
    def __init__(self):
        self.parts = []
        self.count = 0

    def add(self, vertices, faces, paint, toward):
        """Shade smoothly within each sheet. Preserve hard breaks at the bevels."""
        p = np.asarray(vertices, dtype=float).reshape(-1, 3)
        f = np.array(faces, dtype=np.int32).reshape(-1, 3)
        triangles = p[f]
        normals = np.cross(
            triangles[:, 1] - triangles[:, 0], triangles[:, 2] - triangles[:, 0]
        )
        if (np.linalg.norm(normals, axis=1) < 1e-7).any():
            raise ValueError("degenerate face")
        # A closed band can face different directions around the circumference.
        # The first facet's outer normal therefore orients the complete band.
        if toward is not None and normals[0] @ toward < 0:
            f = f[:, ::-1]
            normals = -normals
        vn = np.zeros_like(p)
        for i in range(3):
            np.add.at(vn, f[:, i], normals)
        vn = unit(vn)
        if not np.isfinite(vn).all():
            raise ValueError("unresolved normals")
        self.parts.append((p, vn, f + self.count, paint))
        self.count += len(p)

    def grid(self, rows, paint, toward=None, closed=False):
        points = np.asarray(rows)
        m, n, _ = points.shape
        cells = np.arange(m * n, dtype=np.int32).reshape(m, n)[:-1]
        a = cells if closed else cells[:, :-1]
        b = np.roll(cells, -1, axis=1) if closed else cells[:, 1:]
        self.add(
            points, np.stack([a, b, a + n, b, b + n, a + n], axis=-1), paint, toward
        )

    def fill(self, ring, paint, toward):
        a = np.arange(len(ring))
        f = np.stack([a, np.roll(a, -1), np.full_like(a, len(a))], axis=-1)
        self.add([*ring, np.mean(ring, axis=0)], f, paint, toward)

    def plate(self, outline, normal, lift, face, bevel, side=INK, shrink=0.86):
        v = np.asarray(outline)
        c = v.mean(axis=0)
        n = unit(normal)
        edge = v + n * (lift * 0.61)
        cap = c + (v - c) * shrink + n * lift
        guide = unit((v[0] + v[1]) * 0.5 - c)
        self.grid([v, edge], side, guide, True)
        self.grid([edge, cap], bevel, guide + n, True)
        self.fill(cap, face, n)

    def turn(self, center, axis, profile, sides=24, start=0.0, stop=tau, up=Y):
        """Revolve a series of radial cuts. Positive height points out from the plate."""
        n = unit(axis)
        x = unit(np.cross(up, n))
        y = unit(np.cross(n, x))
        closed = abs(stop - start - tau) < 1e-6
        a = np.linspace(
            start, stop, sides if closed else sides + 1, endpoint=not closed
        )
        directions = np.outer(np.cos(a), x) + np.outer(np.sin(a), y)
        origin = np.asarray(center)
        r, h, _ = profile[0]
        prev = origin + r * directions + h * n
        for radius, height, paint in profile[1:]:
            now = origin + radius * directions + height * n
            if radius == 0:
                # The final seat is flat, a triangle fan avoids stacked centre rings.
                if not closed or h != height:
                    raise ValueError("bad cap")
                self.fill(prev, paint, n)
            else:
                self.grid(
                    [prev, now],
                    paint,
                    (r - radius) * n + (height - h) * directions[0],
                    closed,
                )
            prev, r, h = now, radius, height

    def bead(self, p, axis, radius, paint=COPPER, sides=8):
        self.turn(
            p,
            axis,
            [
                (radius, -radius * 0.32, None),
                (radius, 0.16 * radius, INK),
                (0.68 * radius, 0.51 * radius, paint),
                (0, 0.51 * radius, paint),
            ],
            sides,
        )

    def strip(self, points, outward, width, thick, face, bevel=None, ends=True):
        """Sweep a low chamfered rail over a curved supporting plate."""
        path = np.asarray(points, dtype=float)
        t = unit(np.gradient(path, axis=0))
        w = unit(np.cross(outward, t))
        n = unit(np.cross(t, w))
        width = np.broadcast_to(width, (len(path),))[:, None]
        thick = np.broadcast_to(thick, (len(path),))[:, None]
        edge, crown = 0.5 * width * w, thick * n
        cross = [
            -edge,
            -edge + crown * 0.70,
            -edge * 0.80 + crown,
            edge * 0.80 + crown,
            edge + crown * 0.70,
            edge,
        ]
        inks = [INK, bevel or face, face, bevel or face, INK]
        guide = [-w[0], n[0] - w[0], n[0], n[0] + w[0], w[0]]
        for i, paint in enumerate(inks):
            self.grid([path + cross[i], path + cross[i + 1]], paint, guide[i])
        if ends:
            for i in [0, -1]:
                self.fill(
                    [path[i] + v[i] for v in cross],
                    bevel or face,
                    (-t[0] if i == 0 else t[-1]),
                )

    def save(self, bone, name, bind=None):
        if bind is None:
            bind = rest(bone) if bone else np.diag([0.01, 0.01, 0.01, 1.0])
        vertices, normals, faces, inks = zip(*self.parts)
        p = np.concatenate(vertices) @ bind[:3, :3].T + bind[:3, 3]
        n = unit(np.concatenate(normals) @ np.linalg.inv(bind[:3, :3]))
        # Godot considers clockwise triangles front-facing.
        ix = np.concatenate(faces)[:, ::-1]
        colors = np.concatenate(
            [
                np.tile([*bytes.fromhex(paint.rgb), 255], (len(v), 1))
                for v, paint in zip(vertices, inks)
            ]
        )
        uv = np.concatenate(
            [
                np.tile([paint.metal, paint.rough], (len(v), 1))
                for v, paint in zip(vertices, inks)
            ]
        )
        uv2 = np.concatenate(
            [
                np.tile([paint.signal, paint.polish], (len(v), 1))
                for v, paint in zip(vertices, inks)
            ]
        )
        if not np.isfinite(p).all() or not np.isfinite(n).all() or len(p) > 65535:
            raise ValueError("invalid vertex buffer")
        STAGE.mkdir(parents=True, exist_ok=True)
        with (STAGE / (name + ".bin")).open("wb") as out:
            out.write(struct.pack("<II", len(p), ix.size))
            for block in (p, n, uv, uv2):
                out.write(block.astype("<f4").tobytes())
            out.write(colors.astype("u1").tobytes())
            out.write(ix.astype("<u4").tobytes())
            if not bone:
                for block in collar_weights(np.concatenate(vertices)):
                    out.write(block.tobytes())
        print(name, "vertices", len(p), "triangles", len(ix), "panels", len(self.parts))


def dome(a, b, lift=0.0):
    """Press the split crown around the original skinned shell in bind space."""
    base = 156.42 + 3.05 * abs(sin(a)) - 0.76 * (1 - cos(a))
    ca, sa = cos(a), sin(a)
    cb, sb = cos(b), sin(b)
    point = np.array(
        [
            12.48 * sa * cb**0.90,
            base + (169.7 - base) * sb,
            11.6 + 15.15 * ca * cb**0.91 - 1.18 * sb,
        ]
    )
    outward = unit([sa * cb, sb, ca * cb])
    return point + lift * outward


def crown(m):
    angles = np.linspace(-pi, pi, 40, endpoint=False)
    levels = np.radians([-12, 0, 10, 20, 30, 40, 50, 60, 70, 80, 86])
    shell = [[dome(a, b) for a in angles] for b in levels]
    m.grid(shell, INK, -Z, True)
    m.fill(shell[-1], INK, Y)
    # Leave dark, narrow drainage channels between independently rolled plates.
    for sign in [-1, 1]:
        for start, stop, start_b, end_b, side, coating in [
            (1, 38, 8, 86, 6, PORCELAIN),
            (39, 78, 7, 79, 6, BLUE),
            (79, 121, 10, 79, 6, PORCELAIN),
            (122, 179, 2, 85, 7, BLUE),
        ]:

            def panel(u, v, raise_by):
                b = rad(start_b + v * (end_b - start_b))
                # The front seam sweeps back towards the ear cup.
                shift = 12 * sin(2 * b) * sin(rad(start + u * (stop - start)))
                a = sign * rad(start + u * (stop - start) + shift)
                return dome(a, b, raise_by)

            # Put the extra curvature on the camera-facing panels. A separate
            # rolled edge catches the window even when the crown turns away.
            front = start < 79
            corners = np.linspace(0, 1, 11 if front else side + 1)
            levels = np.linspace(0, 1, 14 if front else 9)
            border = [(i, 0) for i in corners[:-1]] + [(1, j) for j in levels[:-1]]
            border += [(i, 1) for i in corners[:0:-1]] + [(0, j) for j in levels[:0:-1]]
            rows = [[panel(i, j, 0.42) for i in corners] for j in levels]
            m.grid(rows, coating, unit([sign * sin(rad(start)), 0.22, cos(rad(start))]))
            lip = [panel(i, j, 0.42) for i, j in border]
            rim = [
                panel(i * 1.015 - 0.0075, j * 1.018 - 0.009, -0.08) for i, j in border
            ]
            if front:
                roll = [
                    panel(i * 1.012 - 0.006, j * 1.014 - 0.007, 0.30)
                    for i, j in border
                ]
                m.grid([rim, roll], BLUE, -Y, True)
                m.grid([roll, lip], MAIL, -Y, True)
            else:
                m.grid([rim, lip], MAIL, -Y, True)
        # A stepped brow sheds rain onto the little channels above the ears.
        # The narrow return is left in bare nickel after rolling the sheet.
        for start, stop, step in [(7, 38, 12), (40, 69, 9)]:
            sweep = sign * np.radians(np.linspace(start, stop, step))
            profile = [(9.3, 0.26), (10.4, 0.76), (12.1, 0.80), (13.8, 0.41)]
            rows = [[dome(a, rad(b), depth) for a in sweep] for b, depth in profile]
            outward = unit([sin(sweep[0]), 0.19, cos(sweep[0])])
            for j, paint in enumerate([INK, RIM, BLUE]):
                m.grid(rows[j:j + 2], paint, outward)
            for end, direction in [(0, -1), (-1, 1)]:
                along = sign * direction * np.array([cos(sweep[end]), 0, -sin(sweep[end])])
                m.fill([row[end] for row in rows], BLUE, along)
        # Trailing inlay marks, grouped in a seven-beat code, tapering toward the crown.
        for i in range(3):
            a0 = 44 + 8.9 * i
            pts = [
                dome(sign * rad(a0 + 2.3 * j), rad(13 + 5.6 * j), 0.47)
                for j in range(4)
            ]
            vec = unit([sign * 0.91, 0.38, 0.26])
            m.strip(
                pts, vec, [0.70, 0.72, 0.51, 0.19], 0.12, COPPER if i == 0 else BRONZE
            )
        # The high rear view preserves the signal at a distance.
        for i in range(2):
            a0 = 136 + i * 11
            pts = [
                dome(sign * rad(a0 + 2 * j), rad(12 + j * 9), 0.48) for j in range(5)
            ]
            m.strip(
                pts,
                [sign * 0.45, 0.3, -0.87],
                [0.76, 0.88, 0.70, 0.41, 0.15],
                0.18,
                RED if i == 0 else COPPER,
            )
        for a in (124, 146, 169):
            q = [
                dome(sign * rad(a - 4), rad(5), 0.52),
                dome(sign * rad(a + 4), rad(5), 0.52),
            ]
            m.strip(q, [sin(sign * rad(a)), 0.09, cos(rad(a))], 0.46, 0.15, AMBER)
        # Lock stitches in the side seams.
        for b in [16, 28, 41, 55]:
            beta = rad(b)
            a = sign * rad(34 + 6.7 * sin(2 * beta))
            n = unit([sin(a) * cos(beta), sin(beta), cos(a) * cos(beta)])
            m.bead(dome(a, beta, 0.46), n, 0.235, RIM, 6)
    # One dark spine, two chamfers and a deep red enamel centre strip.
    points = [dome(0, rad(i), 0.12) for i in range(7, 90, 8)] + [
        dome(pi, rad(i), 0.12) for i in range(85, -1, -8)
    ]
    directions = [unit([0, sin(rad(i)), cos(rad(i))]) for i in range(7, 90, 8)]
    directions += [unit([0, sin(rad(i)), -cos(rad(i))]) for i in range(85, -1, -8)]
    m.strip(
        points, directions, np.linspace(2.86, 1.68, len(points)), 0.74, BRONZE, COPPER
    )
    m.strip(
        np.array(points) + 0.73 * np.array(directions),
        directions,
        np.linspace(1.82, 1.0, len(points)),
        0.21,
        RED,
        GOLD,
    )
    for i in [1, 2, 3, 6, 8, 10, 12, 14, 16]:
        m.bead(points[i] + 0.95 * directions[i], directions[i], 0.185, GOLD, 6)


def visor(m, s):
    """Continuous rolled gasket, full recessed glass and split light guide."""

    def section(t, y=0.0, depth=0.0):
        a = rad(t)
        line = 156.18 + 3.73 * sin(a) - 0.42 * (1.0 - cos(a))
        return np.array(
            [s * (13.18 + depth) * sin(a), line + y, 11.62 + (16.0 + depth) * cos(a)]
        )

    def trace(start, stop, bottom, top, paint, depth, steps):
        ts = np.linspace(start, stop, steps + 1)
        guide = [s * sin(rad(start)), 0.0, cos(rad(start))]
        m.grid(
            [
                [
                    section(t, y, depth)
                    for t, y in zip(ts, np.interp(ts, [start, stop], ys))
                ]
                for ys in [bottom, top]
            ],
            paint,
            guide,
        )

    angles = np.linspace(0, 81, 29)
    # The bottom edge turns under the mask. The outward-facing relief casts a thin dark line.
    profile = [
        (-2.65, -1.4, None),
        (-2.56, -0.23, BLUE),
        (-2.28, 0.05, MAIL),
        (-1.98, 0.18, BLUE),
        (1.02, 0.18, INK),
        (1.28, 0.44, BRONZE),
        (1.86, 0.44, COPPER),
        (2.04, 0.20, GOLD),
        (2.10, -1.90, BLUE),
    ]
    for (a, d, _), (b, e, kind) in zip(profile, profile[1:]):
        m.grid(
            [[section(t, y, z) for t in angles] for y, z in [(a, d), (b, e)]],
            kind,
            [0, d - e, b - a],
        )
    # Glass facets change apparent width rather than scaling the entire light.
    trace(2, 64, (-1.73, -1.18), (0.92, 0.90), GLASS, 0.255, 28)
    trace(4, 60, (-1.36, -0.93), (0.78, 0.74), AQUA, 0.318, 26)
    trace(6, 55, (-1.10, -0.72), (0.59, 0.35), LIGHT, 0.366, 23)
    trace(10, 37, (0.12, 0.20), (0.45, 0.31), PEARL, 0.390, 14)
    trace(3, 28, (-1.80, -1.54), (-1.64, -1.36), RIM, 0.342, 6)
    for i in range(3):
        a = 61.5 + i * 4.8
        w = 2.4
        glint = LIGHT if i == 0 else AQUA
        trace(
            a, a + w, (-0.92 + i * 0.21, -0.88 + i * 0.21), (0.70, 0.70), glint, 0.29, 1
        )
    # Amber corner screws and termination chamfers.
    for angle in (58, 72):
        n = unit([s * sin(rad(angle)), 0, cos(rad(angle))])
        p = section(angle, 1.59, 0.45)
        m.bead(p, n, 0.19, BRONZE, 6)
    p = [section(81, y, z) for y, z, _ in profile]
    m.fill(p, BLUE, [s * 0.3, 0, -1])


def receiver(m, s):
    n = X * s
    p = np.array([s * 12.55, 157.65, 10.35])
    m.turn(
        p,
        n,
        [
            (5.15, -2.0, None),
            (5.15, 0.15, BLUE),
            (4.75, 0.57, RIM),
            (4.68, 0.94, INK),
            (4.35, 1.36, BRONZE),
            (4.05, 1.36, COPPER),
            (3.92, 1.05, BRONZE),
            (3.39, 1.05, GASKET),
            (3.22, 1.58, BLUE),
            (2.91, 1.78, MAIL),
            (2.40, 1.78, PORCELAIN),
            (2.25, 1.55, INK),
            (1.60, 1.55, RED),
            (1.36, 1.95, BRONZE),
            (1.14, 2.09, GOLD),
            (0.82, 2.09, COPPER),
            (0.74, 1.87, GLASS),
            (0, 1.87, AQUA),
        ],
        28,
    )
    for i in range(12):
        theta = i * tau / 12
        v = unit([0, cos(theta), sin(theta)])
        if i % 3 == 0:
            m.bead(p + v * 3.64 + n * 1.21, n, 0.34, COPPER)
        else:
            m.bead(p + v * 3.66 + n * 1.12, n, 0.18, RIM, 6)
    for i in range(3):
        a = (i + 0.14) * tau / 3
        m.turn(p, n, [(2.91, 1.801, None), (2.70, 1.801, COPPER)], 7, a, a + 1.37)
    for i in range(3):
        z = 9.27 + i * 0.78
        m.strip([[s * 14.14, 155.92, z], [s * 14.14, 156.52, z]], n, 0.30, 0.12, BRONZE)


def mask(m):
    # A creased central nose shield is angled towards both stage key lights.
    for s in [-1, 1]:
        panels = [
            [
                (0, 154.2, 28.08),
                (1.55, 154.48, 27.74),
                (5.35, 155.27, 26.52),
                (9.95, 156.68, 23.36),
                (12.03, 156.71, 18.46),
                (12.1, 155.95, 12.5),
            ],
            [
                (0, 152.4, 28.24),
                (1.60, 152.5, 28.00),
                (5.02, 153.25, 26.84),
                (9.30, 154.5, 23.84),
                (11.73, 155.20, 18.88),
                (11.89, 154.31, 12.5),
            ],
            [
                (0, 149.07, 27.18),
                (1.55, 149.16, 26.94),
                (4.68, 149.82, 25.62),
                (8.90, 150.38, 22.72),
                (10.94, 151.09, 18.53),
                (11.02, 151.55, 12.5),
            ],
            [
                (0, 146.85, 24.04),
                (1.21, 146.89, 23.80),
                (3.75, 147.23, 22.81),
                (7.60, 147.6, 20.18),
                (9.90, 148.0, 17.83),
                (10.36, 148.31, 12.5),
            ],
        ]
        panels = np.asarray(panels) * [s, 1, 1]
        for i, kind in enumerate([PORCELAIN, BLUE, PORCELAIN, RED, BLUE]):
            m.grid(panels[:, i : i + 2, :], kind, [s * 0.42, 0.04, 1])
        m.grid(
            [panels[0], np.array([v - [0, -0.65, 2.58] for v in panels[0]])], BLUE, Y
        )
        m.strip(panels[0, :5], [s * 0.46, 0.02, 0.93], 0.37, 0.18, MAIL)
        m.strip(panels[2, :5], [s * 0.46, -0.22, 0.84], 0.48, 0.18, GASKET)
        # Slotted vents.
        for j in range(3):
            a = 0.90 - j * 0.38
            m.strip(
                [
                    [s * 1.95, 150.66 + 2.52 * a, 27.24 + 0.76 * a],
                    [s * 4.67, 151.22 + 2.52 * a, 26.14 + 0.76 * a],
                ],
                [s * 0.33, -0.21, 0.96],
                0.47,
                0.16,
                INK,
                BRONZE,
            )
        n = unit([s * 0.72, -0.21, 0.68])
        p = np.array([s * 7.01, 152.20, 24.73])
        m.turn(
            p,
            n,
            [
                (2.46, -1.22, None),
                (2.46, 0.24, INK),
                (2.23, 0.53, MAIL),
                (1.83, 0.53, BLUE),
                (1.67, 0.68, BRONZE),
                (1.48, 0.68, COPPER),
                (1.28, 0.48, GASKET),
                (0, 0.48, INK),
            ],
            16,
        )
        up = unit(np.cross(n, np.cross(Y, n)))
        side = unit(np.cross(Y, n))
        for k in [-1, 0, 1]:
            center = p + 0.52 * n + 0.62 * up * k
            m.strip([center - side * 1.13, center + side * 1.13], n, 0.20, 0.14, MAIL)
    m.strip(panels[:, 0] + Z * 0.03, Z, 0.61, 0.31, BRONZE, COPPER)
    m.plate(
        [
            (0, 153.93, 27.93),
            (2.09, 158.5, 27.83),
            (0, 160.68, 27.22),
            (-2.09, 158.5, 27.83),
        ],
        Z,
        0.87,
        BLUE,
        COPPER,
        BRONZE,
        0.76,
    )
    m.plate(
        [
            (0, 155.94, 28.77),
            (1.10, 158.33, 28.71),
            (0, 159.31, 28.60),
            (-1.1, 158.33, 28.71),
        ],
        Z,
        0.33,
        RED,
        GOLD,
        INK,
        0.77,
    )
    m.bead([0, 158.06, 29.05], Z, 0.41, AMBER, 8)


def casque():
    m = Fitting()
    crown(m)
    for s in [-1, 1]:
        visor(m, s)
        receiver(m, s)
    mask(m)
    m.save("Head", "Head")


def breast(x, y, lift=0.0):
    # The pectoral surface projects forward by up to 2.1 cm at full shoulder
    # extension. Roll the outer shield clear while keeping the old clock seat.
    flare = max(0.0, abs(x) - 9.65) * 0.235 * min(1.0, max(0.28, (145.0 - y) / 8.5))
    return np.array([x, y, 32.72 - 0.29 * (y - 135) - 0.023 * x * x + lift + flare])


def clock(m):
    n = unit([0, 0.29, 1.0])
    up = unit(np.cross(n, X))
    hub = breast(0, 135)
    # The existing stylised bell and needle sit inside this fine brass rehaut.
    m.turn(
        hub,
        n,
        [
            (6.80, -2.4, None),
            (6.80, 0.14, INK),
            (6.53, 0.50, MAIL),
            (6.18, 0.50, BLUE),
            (6.11, 0.67, COPPER),
            (5.91, 0.67, BRONZE),
            (5.80, 0.36, INK),
        ],
        40,
    )
    m.turn(
        hub,
        n,
        [
            (4.98, 0.87, None),
            (4.98, 1.43, BLUE),
            (4.77, 1.43, COPPER),
            (4.65, 1.32, BRONZE),
            (4.17, 1.32, BLUE),
            (4.09, 1.40, BRONZE),
            (3.98, 1.40, COPPER),
            (3.88, 1.31, INK),
            (0, 1.31, GASKET),
        ],
        40,
    )
    for i in range(36):
        a = i * tau / 36.0
        side = X * cos(a) + up * sin(a)
        size = 0.38 if i % 3 else 0.68
        pts = [hub + side * v + n * 1.38 for v in [4.73, 4.73 - size]]
        if i % 9:
            m.strip(pts, n, 0.12 if i % 3 else 0.24, 0.12, RIM if i % 3 else GOLD)
        if i % 9 == 0:
            m.bead(hub + n * 1.45 + side * 4.35, n, 0.26, AMBER, 8)
    for s in [-1, 1]:
        m.turn(
            hub,
            n,
            [(3.68, 1.35, None), (3.40, 1.35, BRONZE)],
            12,
            -1.10 + (pi if s == -1 else 0),
            1.10 + (pi if s == -1 else 0),
        )
    m.turn(
        hub,
        n,
        [
            (1.93, 1.46, None),
            (1.93, 2.63, INK),
            (1.78, 2.85, BRONZE),
            (1.49, 2.95, GOLD),
            (1.25, 2.95, COPPER),
            (1.14, 2.76, GLASS),
        ],
        24,
    )
    for i in range(8):
        a = (i + 0.5) * tau / 8.0
        m.bead(hub + n * 2.99 + (X * cos(a) + up * sin(a)) * 1.52, n, 0.105, BRONZE, 6)


def wings(m, s):
    # The three original straight gilded rails keep their visual hierarchy.
    # New lapped pinions extend under them to the rolled tips.
    n = unit([0.36 * s, 0.29, 1.0])
    for k in range(3):
        root = 4.8 - 0.22 * k
        end = 14.8 - 2 * k
        y0 = 136.5 - 2.7 * k
        y1 = 140.8 - 3.52 * k
        angle = (y1 - y0) / (end - root)

        def pinion(x, y, lift=0.0):
            return breast(s * x, y0 + (x - root) * angle + y, lift)

        outline = [
            pinion(root - 0.5, -1.56),
            pinion(end + 0.24, -1.56),
            pinion(end + 3.7, 0.64),
            pinion(end + 3.72, 1.65),
            pinion(end + 1.23, 1.60),
            pinion(root - 0.5, 1.51),
        ]
        m.plate(outline, n, 0.65, BLUE, MAIL, INK, 0.92)
        # Alternating warm metal cuts over the dark support.
        cap = [
            pinion(end - 0.46, -0.78, 0.53),
            pinion(end + 0.12, -0.89, 0.53),
            pinion(end + 2.92, 0.66, 0.48),
            pinion(end + 2.98, 1.20, 0.44),
            pinion(end - 0.46, 1.19, 0.58),
        ]
        m.plate(
            cap,
            n,
            0.65,
            COPPER if k == 0 else BRONZE,
            GOLD if k == 0 else COPPER,
            INK,
            0.81,
        )
        m.strip(
            [
                pinion(root + 1.60, 1.35, 0.42),
                pinion((root + end) * 0.5, 1.35, 0.52),
                pinion(end, 1.35, 0.58),
                pinion(end + 3.38, 1.34, 0.50),
            ],
            n,
            [0.18, 0.20, 0.30, 0.17],
            0.14,
            RIM if k == 0 else BRONZE,
        )
        for t in (0, 1):
            p = pinion(end - 0.10 - t * 0.72, 0.05, 1.54)
            m.bead(p, n, 0.16, GOLD if t == 0 else BRONZE, 6)


def escutcheon(m, s):
    """A rolled, shield-shaped plate fits under the original wing roots."""
    rows = []
    lower = [
        (0, 125.25),
        (3.4, 125.56),
        (7.8, 125.89),
        (11.83, 126.44),
        (15.24, 127.46),
        (17.91, 129.1),
        (19.76, 131.57),
        (20.9, 134.41),
        (21.12, 138.26),
    ]
    upper = [
        (0, 142.66),
        (3.4, 142.68),
        (7.8, 142.78),
        (11.83, 143.06),
        (15.24, 143.45),
        (17.91, 143.85),
        (19.76, 144.14),
        (20.9, 143.98),
        (21.12, 142.64),
    ]
    for v in np.linspace(0, 1, 8):
        rows.append(
            [
                breast(s * x, (1 - v) * y + v * w, 0.035 * max(x - 11, 0) ** 1.37)
                for (x, y), (_, w) in zip(lower, upper)
            ]
        )
    m.grid(rows, BLUE, Z)
    edge = rows[0] + [r[-1] for r in rows[1:-1]] + rows[-1][::-1]
    normals = unit([[0.046 * x, 0.29, 1.0] for x, _, _ in edge])
    foundation = np.array(edge) - normals * 0.72
    m.grid([edge, foundation], BLUE, -Y)
    m.grid([foundation, foundation - normals * 5.2], GASKET, -Y)
    m.strip(foundation, normals, 0.62, 0.16, BRONZE)
    m.strip(edge, normals, 0.93, 0.47, PORCELAIN, RIM)
    inner = np.array(edge)
    inner[:6] += 0.76 * Y - 0.18 * Z
    m.strip(inner[:6], normals[:6], 0.22, 0.28, BRONZE)

    # Stamped side panels under the three wing tips.
    def cheek(x, y, z):
        return breast(x * s, y, 0.035 * max(x - 11, 0) ** 1.37 + z)

    n = unit([s * 0.69, 0.29, 1.0])
    outline = [
        cheek(x, y, -0.14)
        for x, y in [
            (6.73, 127.18),
            (11.8, 127.52),
            (14.86, 128.58),
            (17.35, 130.06),
            (19.07, 132.47),
            (20.12, 135.55),
            (20.15, 141.47),
            (18.93, 138.97),
            (15.96, 135.9),
            (13.18, 133.74),
            (10.92, 131.88),
            (6.73, 130.25),
        ]
    ]
    m.plate(outline, n, 0.56, RED, BRONZE, GASKET, 0.92)
    # Chamfer following the wing's trailing edge.
    m.strip(
        [
            cheek(x, y, 0.48)
            for x, y in [
                (7.1, 129.96),
                (11.3, 131.49),
                (14.4, 133.77),
                (17.86, 136.62),
                (19.68, 139.33),
            ]
        ],
        n,
        [0.61, 0.86, 0.91, 0.82, 0.26],
        0.21,
        BLUE,
        MAIL,
    )
    for x, y in [(7.86, 128.42), (14.63, 129.75), (18.78, 135.21)]:
        m.bead(cheek(x, y, 0.47), unit([s * x * 0.046, 0.29, 1.0]), 0.35, COPPER)
    for i in range(3):
        x = 10.48 + 1.69 * i
        y = 128.34 + 0.38 * i
        left = cheek(x, y, 0.47)
        right = cheek(x - 0.98, y + 1.76 + 0.46 * i, 0.47)
        m.strip([left, right], n, 0.87, 0.24, INK, MAIL)
    for i in range(2):
        x = 15.78 + i * 1.12
        y = 131.78 + 1.34 * i
        m.strip(
            [cheek(x - 0.59, y + 0.55, 0.50), cheek(x + 0.50, y - 0.24, 0.50)],
            n,
            0.54,
            0.18,
            COPPER,
        )
    for x, y in ((4.26, 126.8), (18.98, 131.34), (19.38, 142.69), (16.68, 128.92)):
        m.bead(cheek(x, y, 0.045), unit([s * x * 0.046, 0.29, 1.0]), 0.30, RIM)


def cuirass():
    m = Fitting()
    for s in [-1, 1]:
        wings(m, s)
        escutcheon(m, s)
    clock(m)
    m.save("Spine01", "Chest")


def gorget(m, s):
    """Padded collar. The inner radius leaves the original head articulation clear."""
    profile = [
        (0, 146.32, 31.64, 0),
        (3.72, 146.61, 31.48, 6),
        (7.11, 147.27, 30.92, 19),
        (10.04, 148.51, 29.40, 31),
        (12.57, 150.00, 27.63, 42),
        (14.55, 151.55, 25.60, 53),
        (16.12, 153.31, 23.16, 60),
        (17.40, 154.98, 20.48, 68),
        (18.36, 156.83, 17.31, 76),
        (18.13, 157.64, 14.33, 84),
        (17.22, 157.79, 12.45, 89),
    ]
    line = np.array([(x * s, y, z) for x, y, z, _ in profile])
    n = np.array([(s * sin(rad(a)), 0.0, cos(rad(a))) for _, _, _, a in profile])
    # Inward roll over the original skinned edge.
    shape = [
        (-2.44, -2.54, None),
        (-2.03, -0.45, INK),
        (-1.63, 0.12, BLUE),
        (-1.33, 0.37, RIM),
        (-0.90, 0.37, BLUE),
        (-0.64, 0.53, BRONZE),
        (-0.46, 0.53, COPPER),
        (-0.40, 0.42, BRONZE),
        (0.94, 0.42, PORCELAIN),
        (1.30, 0.24, MAIL),
        (1.52, -0.20, RIM),
        (1.58, -1.12, BLUE),
        (1.40, -1.64, MAIL),
        (0.67, -2.20, BLUE),
    ]
    for (a, d, _), (b, e, kind) in zip(shape, shape[1:]):
        m.grid([line + Y * a + n * d, line + Y * b + n * e], kind, [0, d - e, b - a])
    m.fill([line[-1] + y * Y + n[-1] * z for y, z, _ in shape], INK, -Z)
    for i in (1, 2, 4, 6, 8):
        m.bead(line[i] + 0.45 * n[i] + 0.27 * Y, n[i], 0.27, BRONZE, 8)
    m.strip(line[4:7] + 0.45 * n[4:7] + Y * 0.32, n[4:7], [0.30, 0.43, 0.30], 0.12, INK)
    for j in range(3):
        t = (j + 0.42) / 3
        delta = 0.09
        edge = np.array(
            [line[4] * (1 - u) + line[5] * u for u in [t - delta, t + delta]]
        )
        normal = n[4] * (1 - t) + n[5] * t
        m.strip(edge + 0.57 * normal + Y * 0.32, normal, 0.21, 0.06, AMBER)


def clasp(m):
    # The staggered bell code also appears on the signal glass at either temple.
    outline = [
        (-2.62, 147.74, 31.7),
        (2.62, 147.74, 31.7),
        (2.15, 145.11, 31.80),
        (1.25, 144.61, 31.71),
        (-1.25, 144.61, 31.71),
        (-2.15, 145.11, 31.80),
    ]
    m.plate(outline, Z, 0.66, BLUE, BRONZE, INK, 0.86)
    for i in range(3):
        w = 1.54 if i == 0 else 1.24 - 0.26 * i
        y = 146.97 - i * 0.66
        m.strip(
            [[-w, y, 32.44], [w, y, 32.44]], Z, 0.32, 0.14, COPPER if i == 0 else BRONZE
        )


def collar():
    m = Fitting()
    for s in [-1, 1]:
        gorget(m, s)
    clasp(m)
    m.save(None, "Gorget")


if __name__ == "__main__":
    casque()
    cuirass()
    collar()

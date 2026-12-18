"""Bake No. 7's limb fittings over the existing skinned performer.

Run this script with the Godot 4.7 executable as argument after project import.
Requires Python 3.10+ and NumPy. Working files go in tmp/seven/harness/bake.
Dimensions are in centimetres. There are no runtime build dependencies.
"""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "tmp/seven/harness/bake"
# sRGB pigment and finish roughness. Only a light has zero roughness.
INK = ("101a28", 0.74)
SEAL = ("1c2938", 0.58)
STEEL = ("344d61", 0.47)
POLISHED = ("7593a5", 0.34)
RED = ("803f37", 0.40)
OXIDE = ("784126", 0.56)
BRASS = ("d39a55", 0.31)
GOLD = ("ffdf98", 0.29)
IVORY = ("efe2bf", 0.40)
SIGNAL = ("77e8f4", 0.00)


def bridge(pack: bool, *, hand: bool = False) -> None:
    OUT.mkdir(exist_ok=True, parents=True)
    home = OUT / "home"
    home.mkdir(exist_ok=True)
    cmd = [
        sys.argv[1],
        "--headless",
        "--path",
        str(ROOT),
        "--audio-driver",
        "Dummy",
        "--script",
        "res://tools/seven/harness_bake.gd",
        "--",
    ]
    if pack:
        cmd.append("hand" if hand else "pack")
    run = subprocess.run(
        cmd,
        cwd=ROOT,
        env={**os.environ, "CHECK_OUT": str(OUT), "HOME": str(home)},
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    marker = "HARNESS_PACK_RESULT" if pack else "HARNESS_SAMPLE_RESULT"
    if hand:
        marker = "HAND_BAKE_RESULT"
    if (
        run.returncode
        or "ERROR:" in run.stdout
        or marker not in run.stdout
        or "saved=false" in run.stdout
    ):
        raise RuntimeError(run.stdout)
    print(next(line for line in run.stdout.splitlines() if marker in line))


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def cross2(a, b):
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


def offset(loop, radius):
    """Miter an ordered convex rim inward."""
    edge = unit(np.roll(loop, -1, axis=0) - loop)
    side = np.column_stack((-edge[:, 1], edge[:, 0]))
    bisect = side + np.roll(side, 1, axis=0)
    return loop + radius * bisect / (side * bisect).sum(axis=1, keepdims=True)


def box(x, y, w, h, cut=0.0):
    a, b = w / 2, h / 2
    if not cut:
        return [(x - a, y - b), (x + a, y - b), (x + a, y + b), (x - a, y + b)]
    assert cut < min(a, b)
    return [
        (x + u, y + v)
        for u, v in [
            (-a + cut, -b),
            (a - cut, -b),
            (a, -b + cut),
            (a, b - cut),
            (a - cut, b),
            (-a + cut, b),
            (-a, b - cut),
            (-a, -b + cut),
        ]
    ]


def wheel(x, y, r, sides):
    angle = np.arange(sides) * (np.pi * 2 / sides)
    return np.array([x, y]) + r * np.column_stack((np.cos(angle), np.sin(angle)))


def facet(a, b, width):
    n = unit(np.asarray(b) - a)[::-1] * [-width / 2, width / 2]
    return [a - n, b - n, b + n, a + n]


class Body:
    """Indexed, deformable reference surface with dense influence vectors."""

    def __init__(self):
        with (OUT / "performer.bin").open("rb") as src:
            n, count = map(int, np.fromfile(src, "<i4", 2))
            self.vertices = (
                np.fromfile(src, "<f4", n * 3).astype(float).reshape(n, 3) * 100
            )
            joints = np.fromfile(src, "<i4", n * 4).reshape(n, 4)
            weights = np.fromfile(src, "<f4", n * 4).reshape(n, 4)
            self.faces = np.fromfile(src, "<i4", count).reshape(-1, 3)
            self.influences = np.zeros((n, joints.max() + 1))
            np.add.at(self.influences, (np.arange(n)[:, None], joints), weights)
        self.parts = []

    def write(self):
        write_mesh(self.parts, OUT / "fittings.bin")


def write_mesh(parts, path, scale=0.01):
    pos, norm, paint, uv, joints, weights, faces = [
        np.concatenate(col) for col in zip(*parts)
    ]
    assert np.isfinite(pos).all() and np.isfinite(norm).all()
    assert (weights >= 0).all() and np.allclose(weights.sum(axis=1), 1.0)
    with path.open("wb") as dst:
        np.asarray([len(pos), faces.size], "<i4").tofile(dst)
        for arr in [pos * scale, norm, paint, uv, joints, weights, faces]:
            arr.astype("<i4" if arr.dtype.kind == "i" else "<f4").tofile(dst)


class Casing:
    """Draft a family of fitted reliefs in one local tangent plane."""

    def __init__(self, body, name, origin, across, up, out):
        self.body = body
        self.name = name
        self.origin = np.array(origin)
        self.frame = unit(np.array([across, up, out]))
        assert np.allclose(self.frame @ self.frame.T, np.eye(3))
        self.points = []
        self.index = []
        self.colors = []

    def _row(self, xy, z, mat):
        n = len(self.points)
        self.points.extend(np.column_stack((xy, np.broadcast_to(z, len(xy)))))
        self.colors.extend(
            [(*[c / 255 for c in bytes.fromhex(mat[0])], mat[1])] * len(xy)
        )
        return np.arange(n, n + len(xy))

    def _bridge(self, a, b):
        nxt = np.roll(a, -1)
        self.index.extend(np.column_stack((a, nxt, b)))
        self.index.extend(np.column_stack((b, nxt, np.roll(b, -1))))

    def _thin_cap(self, loop, top, step):
        """Bridge narrow strips across their width instead of making long slivers."""
        edges = unit(np.roll(loop, -1, axis=0) - loop)
        if np.ptp(loop @ edges.T, axis=0).min() > step * 1.24:
            return False
        triangles = []
        while len(loop) > 3:
            before = np.roll(loop, 1, axis=0)
            after = np.roll(loop, -1, axis=0)
            areas = cross2(loop - before, after - loop)
            total = cross2(loop, after).sum()
            valid = (areas > 1e-7) & (areas < total - 1e-7)
            if not valid.any():
                return False
            corner = np.argmin(
                np.where(valid, np.linalg.norm(after - before, axis=1), np.inf)
            )
            triangles.append(top[[corner - 1, corner, (corner + 1) % len(loop)]])
            top = np.delete(top, corner)
            loop = np.delete(loop, corner, axis=0)
        self.index.extend(triangles)
        self.index.append(top)
        return True

    def relief(
        self,
        shape,
        z,
        paint,
        *,
        foot=-0.35,
        lip=0.14,
        edge=None,
        wall=INK,
        step=2.5,
        hollow=0,
        lining=None,
    ):
        """Bevel a convex plate or annular bezel. Subdivide for the underlying skin."""
        xy = np.array(shape, float)
        if cross2(xy, np.roll(xy, -1, axis=0)).sum() < 0:
            xy = xy[::-1]
        counts = np.ceil(
            np.linalg.norm(np.roll(xy, -1, axis=0) - xy, axis=1) / step
        ).astype(int)

        def outline(inset):
            rim = offset(xy, inset) if inset else xy
            if counts.max() == 1:
                return rim
            return np.concatenate(
                [
                    np.linspace(a, b, n, endpoint=False)
                    for a, b, n in zip(rim, np.roll(rim, -1, axis=0), counts)
                ]
            )

        outer = outline(0)
        bevel = outline(lip)
        if lining:
            inside = self._row(outer, foot, lining)
            tip = self._row([outer.mean(axis=0)], foot, lining)
            self.index.extend(
                np.column_stack(
                    (inside, np.roll(inside, 1), np.full(len(inside), tip[0]))
                )
            )
        # Keep hard creases between the gasket, chamfer and enamel.
        self._bridge(self._row(outer, foot, wall), self._row(outer, z - lip, wall))
        self._bridge(
            self._row(outer, z - lip, edge or paint), self._row(bevel, z, edge or paint)
        )
        top = self._row(bevel, z, paint)
        if hollow:
            inner = outline(hollow)
            assert hollow > lip * 2
            inner_lip = outline(hollow - lip)
            self._bridge(top, self._row(inner_lip, z, paint))
            self._bridge(
                self._row(inner_lip, z, edge or paint),
                self._row(inner, z - lip, edge or paint),
            )
            self._bridge(self._row(inner, z - lip, wall), self._row(inner, foot, wall))
            return
        if self._thin_cap(bevel, top, step):
            return
        center = bevel.mean(axis=0)
        rings = int(np.ceil(np.linalg.norm(bevel - center, axis=1).max() / step))
        for i in range(1, rings):
            subdivision = self._row(bevel + (center - bevel) * (i / rings), z, paint)
            self._bridge(top, subdivision)
            top = subdivision
        tip = self._row([center], z, paint)
        self.index.extend(
            np.column_stack((top, np.roll(top, -1), np.full(len(top), tip[0])))
        )

    def _fit(self, xy):
        """Ray cast outwardmost shell and transfer its barycentric skin weights."""
        local = (self.body.vertices - self.origin) @ self.frame.T
        corners = local[self.body.faces]
        keep = (corners[:, :, 2].max(axis=1) > -14) & (corners[:, :, 2].min(axis=1) < 8)
        keep &= (corners[:, :, :2].max(axis=1) >= xy.min(axis=0)).all(axis=1)
        keep &= (corners[:, :, :2].min(axis=1) <= xy.max(axis=0)).all(axis=1)
        faces = self.body.faces[keep]
        a, b, c = local[faces].transpose(1, 0, 2)
        ab, ac = b[:, :2] - a[:, :2], c[:, :2] - a[:, :2]
        area = cross2(ab, ac)
        area[np.abs(area) < 1e-9] = np.nan
        samples = []
        for start in range(0, len(xy), 128):
            p = xy[start : start + 128]
            ray = p[:, None, :] - a[None, :, :2]
            v = cross2(ray, ac) / area
            w = cross2(ab, ray) / area
            u = 1 - v - w
            hit = (u >= -1e-7) & (v >= -1e-7) & (w >= -1e-7)
            z = np.where(hit, u * a[:, 2] + v * b[:, 2] + w * c[:, 2], -np.inf)
            distance = z.max(axis=1)
            if distance.min() < -12 or distance.max() > 8:
                raise ValueError(
                    f"{self.name} outside shell {p[(distance < -12) | (distance > 8)][:5]}"
                )
            choice = z.argmax(axis=1)
            chosen = np.arange(len(p)), choice
            factors = np.maximum(0, np.column_stack((u[chosen], v[chosen], w[chosen])))
            weights = np.einsum(
                "ik,ikj->ij", factors, self.body.influences[faces[choice]]
            )
            samples.append(np.column_stack((distance, weights)))
        return np.concatenate(samples)

    def _place(self, points):
        return self.origin + points @ self.frame

    def finish(self):
        points = np.asarray(self.points)
        xy, lookup = np.unique(points[:, :2], axis=0, return_inverse=True)
        samples = self._fit(xy)[lookup.reshape(-1)]
        points[:, 2] += samples[:, 0]
        weights = samples[:, 1:]
        joints = np.argsort(-weights, axis=1, kind="stable")[:, :4]
        weights = np.take_along_axis(weights, joints, axis=1)
        weights /= weights.sum(axis=1, keepdims=True)
        pos = self._place(points)
        index = np.asarray(self.index)
        if np.linalg.det(self.frame) < 0:
            index = index[:, ::-1]
        a, b, c = pos[index].transpose(1, 0, 2)
        face_norm = unit(np.cross(b - a, c - a))
        normal = np.zeros_like(pos)
        for i in range(3):
            np.add.at(normal, index[:, i], face_norm)
        normal = unit(normal)
        # Godot's visible face winds clockwise.
        index = index[:, ::-1] + sum(len(part[0]) for part in self.body.parts)
        print(
            f"{self.name}: {len(index)} triangles, {len(xy)} anchors, depth {samples[:, 0].min():.1f}..{samples[:, 0].max():.1f}"
        )
        self.body.parts.append(
            (pos, normal, np.array(self.colors), points[:, :2], joints, weights, index)
        )


def shoulder(body, side):
    # In the bind pose, the top of the arm turns outwards when it drops.
    p = Casing(
        body,
        f"shoulder {side}",
        (38.5 * side, 158, 10.3),
        (0.47 * 0.22, 0.89 * 0.22 * side, -side * (0.47**2 + 0.89**2)),
        (-0.89 * side, 0.47, 0),
        (0.47 * side, 0.89, 0.22),
    )
    plate = p.relief
    # Split yoke and two riveted tabs over the leather shoulder.
    for k in [-1, 1]:
        tab = [
            (k * x, y)
            for x, y in [
                (5.0, 2.8),
                (10.25, 2.15),
                (10.9, 1.22),
                (10.4, -1.15),
                (5.5, -3.3),
            ]
        ]
        plate(tab, 1.02, SEAL, edge=BRASS)
        plate(
            wheel(8.85 * k, 0.31, 0.82, 10),
            1.62,
            BRASS,
            edge=GOLD,
            wall=OXIDE,
            foot=0.75,
            lip=0.18,
        )
        plate(wheel(8.85 * k, 0.31, 0.31, 6), 1.68, INK, foot=1.45, lip=0.055)
        plate(
            facet((6.5 * k, -4.5), (9.3 * k, -3.45), 0.61),
            0.62,
            BRASS,
            edge=GOLD,
            lip=0.12,
        )
        plate(
            facet((5.95 * k, -5.95), (8.3 * k, -5.05), 0.35),
            0.45,
            OXIDE,
            edge=BRASS,
            lip=0.075,
        )
    # A cased service dial with a long bottom keeper.
    plate(
        [(-3.3, -4.6), (3.3, -4.6), (2.7, -8.8), (0, -11.35), (-2.7, -8.8)],
        1.0,
        SEAL,
        edge=BRASS,
    )
    plate([(0, -10.3), (-1.8, -7.91), (1.8, -7.91)], 1.26, BRASS, edge=GOLD, foot=0.7)
    plate(box(0, 7.6, 4.8, 3.55, 0.76), 1.05, SEAL, edge=BRASS)
    plate(
        box(0, 8.31, 2.98, 0.72, 0.2), 1.43, SIGNAL, edge=POLISHED, foot=0.83, lip=0.13
    )
    plate(wheel(0, 0, 7.64, 32), 1.48, SEAL, edge=STEEL, step=2.2, lip=0.32)
    plate(
        wheel(0, 0, 7.09, 32),
        2.02,
        BRASS,
        edge=GOLD,
        wall=OXIDE,
        foot=1.18,
        lip=0.2,
        hollow=0.93,
    )
    plate(
        wheel(0, 0, 5.83, 24),
        1.84,
        RED if side > 0 else STEEL,
        edge=OXIDE,
        foot=1.14,
        lip=0.32,
    )
    # Raised numeral. Same direction viewed from either side of the body.
    plate(
        [(-3.51, 3.38), (3.31, 3.38), (3.31, 1.82), (-3.51, 1.82)],
        2.29,
        IVORY,
        edge=GOLD,
        wall=OXIDE,
        foot=1.44,
        lip=0.14,
    )
    plate(
        [(1.14, 1.86), (3.3, 1.86), (-0.21, -4.4), (-2.35, -4.4)],
        2.27,
        IVORY,
        edge=GOLD,
        wall=OXIDE,
        foot=1.44,
        lip=0.15,
    )
    plate(
        [(-2.9, -1.16), (2.25, -1.16), (2.67, -0.33), (-2.48, -0.33)],
        2.59,
        BRASS,
        edge=GOLD,
        wall=OXIDE,
        foot=1.6,
        lip=0.11,
    )
    p.finish()


def bracer(body, side):
    # Offset the receiver around the forearm to clear the shoulder at the ear.
    roll = np.radians(25) if side > 0 else 0.0
    c, s = np.cos(roll), np.sin(roll)
    p = Casing(
        body,
        f"bracer {side}",
        (61.6 * side, 136.4 + 8.25 * c, 7.8 - 8.25 * s),
        (0, -s, -c),
        (-side, 0.1 * c, -0.1 * s),
        (0.1 * side, c, -s),
    )
    plate = p.relief
    # Two joint bands at the cuff with ventilated side rails.
    plate(box(0, -6.83, 10.10, 1.2, 0.28), 0.69, SEAL, edge=BRASS, lip=0.18, step=1.55)
    plate(
        facet((-4.5, -6.91), (4.5, -6.91), 0.28),
        0.88,
        BRASS,
        foot=0.36,
        lip=0.06,
        step=1.65,
    )
    for k in [-1, 1]:
        outer = [
            (k * x, y)
            for x, y in [
                (3.22, -5.5),
                (4.09, -4.98),
                (5.25, 3.44),
                (4.52, 5.03),
                (3.22, 5.25),
            ]
        ]
        plate(outer, 0.84, STEEL, edge=POLISHED, lip=0.19)
        plate(
            facet((k * 3.72, -2.37), (k * 4.42, 4.03), 0.21),
            1.05,
            BRASS,
            edge=GOLD,
            foot=0.62,
            lip=0.055,
        )
    # The left glove carries the evac call receiver, with three lit levels.
    if side > 0:
        plate(box(0, -0.04, 5.95, 10.78, 0.97), 1.24, SEAL, edge=BRASS, lip=0.24)
        plate(
            box(0, 1.14, 4.94, 6.57, 0.76),
            1.69,
            STEEL,
            edge=POLISHED,
            foot=0.95,
            lip=0.21,
        )
        plate(box(0, 1.12, 3.44, 5.21, 0.33), 1.88, INK, edge=OXIDE, foot=1.27, lip=0.1)
        for k in range(3):
            h = 1.3 if k == 2 else 1.06
            plate(
                box(0, 2.54 - k * 1.43, 2.58, h, 0.18),
                2.0,
                SIGNAL if k == 0 else POLISHED,
                foot=1.61,
                lip=0.11,
            )
        plate(
            wheel(0, -3.47, 1.18, 12),
            1.57,
            BRASS,
            edge=GOLD,
            wall=OXIDE,
            foot=0.79,
            lip=0.16,
        )
        plate(wheel(0, -3.47, 0.75, 12), 1.87, RED, edge=OXIDE, foot=1.04, lip=0.11)
    else:
        for k in range(3):
            high = 5.24 - 3.62 * k
            outer = [
                (-2.89, high),
                (-2.48, high - 2.60),
                (0, high - 3.52),
                (2.48, high - 2.60),
                (2.89, high),
            ]
            plate(outer, 1.01, STEEL if k != 1 else RED, edge=BRASS, lip=0.25)
            plate(
                facet((-1.8, high - 1.06), (1.8, high - 1.06), 0.61),
                1.15,
                INK,
                edge=OXIDE,
                foot=0.75,
                lip=0.11,
            )
    p.finish()


class Knuckle(Casing):
    def _fit(self, xy):
        samples = np.zeros((len(xy), self.body.influences.shape[1] + 1))
        samples[:, 12 if self.origin[0] > 0 else 16] = 1
        return samples


class Finger(Knuckle):
    """Cylindrical pattern over a bent finger, in the hand's rigid end region."""

    def __init__(self, body, side, z, radii):
        super().__init__(
            body,
            f"finger {z} ({side})",
            (79.5 * side, 134, z),
            (0, 0, 1),
            (side, 0, 0),
            (0, 1, 0),
        )
        self.radii = radii

    def _place(self, points):
        # Local Y is the bend angle scaled to one centimetre per ten degrees.
        u, travel, h = points.T
        theta = np.radians(10 * travel)
        r = h + np.interp(travel, [3, 5, 9, 12, 15, 18], self.radii)
        # Round over the tip into a narrow, padded contact patch.
        toe = np.clip((travel - 16.0) / 2.23, 0, 1) ** 2
        r += toe * (-0.61 * h - 0.64)
        theta += np.radians(6 * toe)
        bent = np.column_stack((u, r * np.sin(theta), r * np.cos(theta)))
        return self.origin + bent @ self.frame


def glove(body, side):
    palm = Casing(
        body,
        f"glove {side}",
        (76.35 * side, 140.65, 8.1),
        (0, 0, -1),
        (-side, 0.025, 0),
        (0.025 * side, 1, 0),
    )
    outline = [
        (-4.88, 2.46),
        (-3.94, 3.36),
        (3.77, 3.36),
        (4.68, 2.45),
        (4.68, -2.64),
        (1.6, -4.67),
        (-1.67, -4.67),
        (-4.88, -2.64),
    ]
    palm.relief(outline, 0.82, SEAL, edge=BRASS, lip=0.22)
    for k in [-1, 0, 1]:
        x = 2.78 * k
        low = -3.76 if k == 0 else -2.62
        outer = [
            (x - 1.18, 2.43),
            (x + 1.18, 2.43),
            (x + 1.13, low + 0.95),
            (x, low),
            (x - 1.13, low + 0.95),
        ]
        palm.relief(
            outer,
            1.24,
            STEEL if k else RED,
            edge=POLISHED if k else BRASS,
            foot=0.51,
            lip=0.18,
        )
        palm.relief(
            box(x, 1.58, 1.43, 0.32), 1.39, INK, edge=OXIDE, foot=1.07, lip=0.07
        )
    palm.finish()

    thumb = Casing(
        body,
        f"thumb {side}",
        (76.5 * side, 134.8, 16.42),
        (side, 0, 0),
        (0, 1, 0),
        (0, 0, 1),
    )
    thumb.relief(box(-1.76, 0.32, 3.01, 3.2, 0.56), 0.66, STEEL, edge=BRASS, lip=0.18)
    thumb.relief(box(1.75, -0.53, 3.19, 2.14, 0.51), 0.57, SEAL, edge=STEEL, lip=0.21)
    thumb.relief(box(0.03, 3.66, 6.77, 1.45, 0.43), 0.68, SEAL, edge=BRASS, lip=0.14)
    thumb.finish()

    for k, (x, z) in [(1, (85.24, 14.49)), (-1, (84.28, 2.24))]:
        pivot = Knuckle(
            body,
            f"knuckle {side}",
            (x * side, 134.21, z),
            (side, 0, 0),
            (0, 1, 0),
            (0, 0, k),
        )
        pivot.relief(wheel(0, 0, 0.91, 10), 0.24, SEAL, edge=BRASS, lip=0.14)
        pivot.relief(
            wheel(0, 0, 0.50, 6), 0.43, STEEL, edge=POLISHED, foot=0.14, lip=0.12
        )
        pivot.finish()

    # Group the two narrow centre ridges of the old glove under one middle cap.
    for z, width, radii in [
        (3.55, 2.62, [5.45, 5.35, 5.55, 5.30, 4.93, 4.40]),
        (6.38, 2.63, [6.08, 6.34, 6.33, 6.10, 5.74, 5.20]),
        (9.66, 3.61, [6.62, 7.31, 7.01, 6.88, 6.48, 5.55]),
        (13.07, 2.85, [6.71, 6.57, 6.38, 6.32, 5.91, 5.41]),
    ]:
        finger = Finger(body, side, z, radii)
        for k, (start, end) in enumerate([(2.68, 7.42), (7.78, 11.94), (12.24, 18.23)]):
            finger.relief(
                box(0, (start + end) / 2, width, end - start, 0.48),
                0.44,
                STEEL if k == 0 else SEAL,
                edge=BRASS if k == 0 else POLISHED,
                wall=INK,
                lining=SEAL,
                foot=-2.76 if k == 2 else -1.59,
                lip=0.23,
                step=1.75,
            )
        finger.relief(
            box(0, 6.26, width - 0.91, 0.41), 0.56, INK, edge=OXIDE, foot=0.21, lip=0.08
        )
        finger.finish()


def greaves(body, side):
    knee = Casing(
        body,
        f"knee {side}",
        (23.1 * side, 57.66, 25.9),
        (side, 0, 0),
        (0, 1, 0),
        (0, 0, 1),
    )
    guard = [
        (-5.54, 2.57),
        (-3.97, 4.77),
        (3.97, 4.77),
        (5.54, 2.57),
        (5.21, -2.08),
        (1.93, -5.23),
        (-1.93, -5.23),
        (-5.21, -2.08),
    ]
    knee.relief(guard, 1.16, STEEL, edge=BRASS, lip=0.23, hollow=1.01, step=1.75)
    knee.relief(
        [(0, 3.15), (1.77, 1.19), (0, -3.49), (-1.77, 1.19)],
        0.74,
        SEAL,
        edge=BRASS,
        lip=0.25,
    )
    knee.relief(wheel(0, 1.15, 0.62, 8), 0.97, BRASS, edge=GOLD, foot=0.35, lip=0.14)
    knee.finish()

    # A tapered steel crest inside the split copper runners.
    shin = Casing(
        body,
        f"shin {side}",
        (23.51 * side, 35.46, 20.78),
        (side, 0, 0),
        (0, 1, 0),
        (0, 0, 1),
    )
    for k in [-1, 1]:
        crown = [
            (k * x, y)
            for x, y in [
                (1.09, 10.39),
                (3.26, 8.65),
                (2.23, -2.02),
                (1.5, -8.18),
                (0.75, -10.39),
            ]
        ]
        shin.relief(crown, 0.88, STEEL, edge=BRASS, lip=0.18, step=3.7)
        shin.relief(
            facet((k * 3.69, 6.01), (k * 3.28, 1.27), 0.53),
            0.59,
            OXIDE,
            edge=BRASS,
            lip=0.13,
        )
    shin.relief(box(0, -0.6, 0.86, 14.2), 0.46, SEAL, edge=OXIDE, lip=0.14, step=4.6)
    shin.finish()

    # Knee and ankle pivots sit on the existing round side bosses.
    for name, (x, y, z, r) in [
        ("ankle", (42.72, 17.49, -0.78, 4.52)),
        ("pivot", (33.06, 58.21, 7.72, 2.75)),
    ]:
        pivot = Casing(
            body,
            f"{name} {side}",
            (x * side, y, z),
            (0, 0, -1),
            (0, 1, 0),
            (side, 0, 0),
        )
        pivot.relief(wheel(0, 0, r, 16), 0.78, STEEL, edge=BRASS, lip=0.24)
        pivot.relief(
            wheel(0, 0, r * 0.68, 12), 1.21, SEAL, edge=POLISHED, foot=0.44, lip=0.18
        )
        pivot.relief(
            wheel(0, 0, r * 0.38, 6), 1.45, OXIDE, edge=BRASS, foot=0.91, lip=0.16
        )
        pivot.relief(
            facet((-0.18 * r, -0.09 * r), (0.18 * r, 0.09 * r), 0.38),
            1.56,
            INK,
            foot=1.14,
            lip=0.06,
        )
        pivot.finish()

    boot = Casing(
        body,
        f"boot {side}",
        (33.77 * side, 13.14, 28.62),
        (side, 0, 0),
        (0, 0.39, -1),
        (0, 1, 0.39),
    )
    boot.relief(
        box(0.44, 0.0, 13.89, 5.45, 1.16), 0.68, SEAL, edge=STEEL, lip=0.41, step=2.51
    )
    boot.relief(
        facet((-4.65, -0.86), (5.74, -0.86), 0.69),
        0.91,
        STEEL,
        edge=POLISHED,
        foot=0.37,
        lip=0.14,
    )
    for k in [-1, 1]:
        boot.relief(
            wheel(0.44 + k * 5.23, 0.96, 0.59, 8),
            0.94,
            OXIDE,
            edge=BRASS,
            foot=0.44,
            lip=0.12,
        )
    boot.finish()


def hems(body, side):
    seam = Casing(
        body, f"hem {side}", (35 * side, 145, 24.5), (side, 0, 0), (0, 1, 0), (0, 0, 1)
    )
    rivets = [(-8.1, 1.23), (-3.31, -2.71), (1.03, 0.29), (8.73, -3.08), (12.09, 0.17)]
    for a, b in zip(rivets, rivets[1:]):
        seam.relief(facet(a, b, 1.11), 0.58, STEEL, edge=BRASS, lip=0.17, step=2.02)
    for i, (x, y) in enumerate(rivets):
        radius = 1.09 if i in (1, 3) else 0.88
        seam.relief(wheel(x, y, radius, 8), 0.94, SEAL, edge=POLISHED, lip=0.16)
        seam.relief(
            wheel(x, y, 0.52, 6), 1.25, BRASS, edge=GOLD, wall=OXIDE, foot=0.8, lip=0.15
        )
    seam.finish()

    arc = Casing(
        body,
        f"rim {side}",
        (50.7 * side, 149, 6.6),
        (0, 0, -1),
        (-0.8 * side, 0.6, 0),
        (0.6 * side, 0.8, 0),
    )
    for k in [-1, 1]:
        arc.relief(
            facet((0, 0), (k * (12.57 if k < 0 else 11.89), 0.40), 1.11),
            0.58,
            STEEL,
            edge=BRASS,
            lip=0.17,
            step=2.25,
        )
        arc.relief(wheel(k * 6.69, 0.21, 0.77, 8), 0.96, SEAL, edge=POLISHED, lip=0.16)
        arc.relief(
            wheel(k * 6.69, 0.21, 0.42, 6),
            1.18,
            BRASS,
            edge=GOLD,
            wall=OXIDE,
            foot=0.72,
            lip=0.12,
        )
    arc.relief(box(0, 0, 4.18, 2.11, 0.48), 0.87, SEAL, edge=BRASS, lip=0.17)
    arc.relief(
        box(0, 0, 2.26, 0.66, 0.19),
        1.26,
        BRASS,
        edge=GOLD,
        wall=OXIDE,
        foot=0.56,
        lip=0.12,
    )
    arc.relief(wheel(11.94, 0.39, 0.88, 8), 0.94, SEAL, edge=POLISHED, lip=0.16)
    arc.relief(
        wheel(11.94, 0.39, 0.52, 6),
        1.25,
        BRASS,
        edge=GOLD,
        wall=OXIDE,
        foot=0.8,
        lip=0.15,
    )
    arc.finish()

    # Leave the receiver arm free to fold against the shoulder at the ear.
    if side > 0:
        return
    # The free arm has a coupling across its front seam.
    seam = Casing(
        body,
        f"clasp {side}",
        (61.05 * side, 136.4, 16.25),
        (side, 0, 0),
        (0, 1, 0),
        (0, 0, 1),
    )
    seam.relief(box(0, 0, 11.75, 4.05, 0.73), 0.58, SEAL, edge=STEEL, lip=0.19, step=3)
    for k in [-1, 1]:
        seam.relief(
            box(k * 4.66, 0, 1.18, 5.96, 0.42), 0.93, STEEL, edge=BRASS, lip=0.16
        )
    for x in [-2.22, 0, 2.22]:
        seam.relief(
            facet((x - 0.6, -1.29), (x + 0.6, 1.29), 1.1),
            0.89,
            INK,
            edge=OXIDE,
            foot=0.37,
            lip=0.14,
        )
    seam.finish()


def assemble():
    body = Body()
    for side in [1, -1]:
        shoulder(body, side)
        bracer(body, side)
        glove(body, side)
        greaves(body, side)
        hems(body, side)
    body.write()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Pass the Godot binary path after importing the project")
    bridge(False)
    assemble()
    bridge(True)

"""Bake Seven's compressor housings, grille, leather straps and inlet cuffs.

Run with Python and NumPy at the project root. spanwatch.py calls bake()
during a full rebuild. For these castings alone run this script, then run
tools/seven/spanwatch_pack.gd with the user argument harness. The published
standing and reaching meshes retain one shared-material draw each.

The authoring frame is in millimetres relative to the pennant's top pin.
Keep the space below the vent clear for the cloth during running turns.
"""

from __future__ import annotations

import argparse
import math
from pathlib import Path

import numpy as np

if __package__:
    from . import helm
    from .harness import write_mesh
else:
    import helm
    from harness import write_mesh

# The 170 cm bind body is 220 cm on stage. The original cloth pin is here
# in bind-space metres, before Spine01's animation and the actor's transform.
PIN = np.array([0.0, 1.46, -0.364])
MM = 22000 / 17
BIND_CHANNELS = ("Spine02", "Spine01", "LeftShoulder", "RightShoulder")
DEST = helm.ROOT / "tmp/seven/span/data/Bellows.bin"

# Harness/hammered expects the sRGB tint and surface roughness in COLOR.
DARK = ("191e27", 0.63)
SEAL = ("10171b", 0.73)
CARBON = ("282531", 0.53)
SHELL = ("204e47", 0.46)
OIL = ("113435", 0.56)
GREEN = ("31564b", 0.45)
BRASS = ("af8963", 0.41)
EDGE = ("e2c28b", 0.33)
STEEL = ("6e706f", 0.40)
NICKEL = ("a6a698", 0.37)
COPPER = ("96664b", 0.42)
RED = ("87442e", 0.44)
BONE = ("dbd3b1", 0.38)

HIDE = ("724631", 0.64)
THREAD = ("c8a16e", 0.52)
BURNT = ("4a3026", 0.70)


class Case:
    """One surface and one rig for the two castings."""

    def __init__(self):
        self.points = []
        self.indices = []
        self.inlet_vertices = []
        self.normals = []
        self.colors = []
        self.uv = []
        self.mount((0, 0, 0))

    def mount(self, origin, yaw=0.0, tilt=0.0, scale=(1.0, 1.0, 1.0)):
        c, s = math.cos(yaw), math.sin(yaw)
        u, v = math.cos(tilt), math.sin(tilt)
        self.frame = np.array(((c, 0, -s), (s * v, u, c * v), (s * u, -v, c * u)))
        self.origin = np.array(origin)
        self.scale = scale

    def world(self, vector):
        return self.origin + vector @ self.frame

    def smooth(self, point, normal, finish, ao):
        p = self.world(np.asarray(point) * self.scale)
        n = (np.asarray(normal) / self.scale) @ self.frame
        n /= np.linalg.norm(n)
        self.points.append(p)
        self.normals.append(n)
        rgb, rough = finish
        # Use continuous mottling in bind space. Chipped lips catch copper,
        # hammered corners break up the reflection, and wells hold oxide.
        x, y, z = p
        grain = (
            0.4 * math.sin(0.055 * x + 0.073 * y + 0.042 * z)
            + 0.29 * math.cos(0.258 * z - 0.065 * y)
            + 0.31 * math.sin(0.19 * (x - y) + 0.12 * z)
        )
        color = np.array(list(bytes.fromhex(rgb)), float)
        if finish in (SHELL, OIL, GREEN):
            rub = min(1.0, max(0.0, (grain - 0.32) * 1.12 + (ao - 1.0) * 1.6))
            color = color * (1 - rub) + np.array([144, 94, 61]) * rub
        if finish in (BRASS, STEEL, NICKEL):
            rub = min(0.74, max(0.0, (grain - 0.16) * 1.25))
            color = color * (1 - rub) + np.array([193, 113, 68]) * rub
        shadow = 0.96 + 0.15 * grain
        tint = np.clip(color * ao * shadow / 255, 0, 1)
        self.colors.append([*tint, rough + 0.052 * grain])

        self.uv.append([(p[0] * 0.67 + p[2]) * 0.07727, (p[1] + p[2] * 0.22) * 0.07727])
        return len(self.points) - 1

    def join(self, a, b):
        for i in range(len(a)):
            self.indices.extend((a[i - 1], b[i], a[i], a[i - 1], b[i - 1], b[i]))

    def seal(self, right, left):
        # Short spans between matching rows avoid a diagonal across the full
        # height of the plate under the moving shoulder.
        for i in range(1, len(right)):
            self.indices.extend(
                (left[i - 1], left[i], right[i], left[i - 1], right[i], right[i - 1])
            )

    def tablet(self, x, y, w, h, r, section, steps=1):
        """A rounded plate with an inset profile. Each ring is a separate finish."""
        last = []
        mids = math.ceil((h - 2 * r) * self.scale[1] / 44)
        for z, load, tilt, coat, ao in section:
            # Keep the corners concentric as the mould turns onto the rim.
            radius = r - load
            assert radius > 0
            outline = []
            for up in (-1, 1):
                if up == 1:
                    for i in range(1, mids):
                        outline.append((w / 2 - load, (i / mids - 0.5) * (h - 2 * r), 1.0, 0.0))
                for idx in range(steps + 1):
                    a = (idx / steps - (1 if up < 0 else 0)) * math.pi * 0.5
                    co, si = math.cos(a), math.sin(a)
                    outline.append(
                        (w / 2 - r + radius * co, up * (h / 2 - r) + radius * si, co, si)
                    )
            halves = []
            for sign in (1, -1):
                row = [
                    self.smooth(
                        (x + sign * u, y + v, z),
                        (sign * a * math.cos(tilt), b * math.cos(tilt), math.sin(tilt)),
                        coat,
                        ao,
                    )
                    for u, v, a, b in outline
                ]
                halves.append(row)
            ring = halves[0] + halves[1][::-1]
            if last:
                self.join(last, ring)
            last = ring
        self.seal(*halves)

    def glint(self, x, y, z, w, h, coat, angle=0.0):
        c, s = math.cos(angle), math.sin(angle)
        pts = []
        for dx, dy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            pts.append(
                self.smooth(
                    (x + 0.5 * (dx * w * c - dy * h * s), y + 0.5 * (dx * w * s + dy * h * c), z),
                    (0.0, 0.0, 1.0),
                    coat,
                    0.92 + 0.08 * dy,
                )
            )
        self.indices.extend(pts[i] for i in (0, 2, 1, 0, 3, 2))

    def collar(self, x, y, profile, sides=16, closed=False):
        last = []
        for k, (z, r, coat, ao) in enumerate(profile):
            before, after = profile[max(0, k - 1)], profile[min(len(profile) - 1, k + 1)]
            u, v = after[0] - before[0], before[1] - after[1]
            if closed and k == len(profile) - 1:
                u, v = 0.0, 1.0
            ring = []
            for i in range(sides):
                a = i * math.tau / sides
                c, s = math.cos(a), math.sin(a)
                ring.append(self.smooth((x + c * r, y + s * r, z), (c * u, s * u, v), coat, ao))
            if last:
                self.join(last, ring)
            last = ring
        if closed:
            for j in range(1, len(last) - 1):
                self.indices.extend((last[0], last[j + 1], last[j]))

    def stud(self, x, y, z, r):
        self.collar(x, y, [(z - 1, r, COPPER, 0.61), (z + 1.4, r * 0.64, EDGE, 1.01)], 6, True)

    def louvre(self, x, y, z, w, h, angle):
        c, s = math.cos(angle), math.sin(angle)
        last = []
        for depth, inset, coat, ao in (
            (-2, 0, OIL, 0.46),
            (3, 1.6, STEEL, 1.12),
            (5, 3.8, GREEN, 1.0),
        ):
            ring = []
            for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                u, v = i * (w / 2 - inset), j * (h / 2 - inset)
                nx, ny = i * 0.4, j * 0.9
                nz = 0.1 if depth < 0 else (0.74 if depth == 3 else 4.5)
                ring.append(
                    self.smooth(
                        (x + u * c - v * s, y + u * s + v * c, z + depth),
                        (nx * c - ny * s, nx * s + ny * c, nz),
                        coat,
                        ao,
                    )
                )
            if last:
                self.join(last, ring)
            last = ring
        self.indices.extend(last[i] for i in (0, 2, 1, 0, 3, 2))


def inlet_mount(m, side):
    m.mount((207 if side > 0 else -204.5, 304.8, 191), tilt=-math.pi / 2 + 0.103)


def inlet(m, side):
    """Crimped liners retain the lips of the existing open cylinders."""
    inlet_mount(m, side)
    # The flared shoulder, two bands and the inner sleeve share their edges.
    m.collar(
        0,
        0,
        [
            (-75, 61, SEAL, 0.49),
            (-67, 68, COPPER, 0.87),
            (-60, 72, BRASS, 1.18),
            (-56, 71, OIL, 0.84),
            (-30, 70, NICKEL, 1.09),
            (-23, 68, DARK, 0.74),
            (-14, 68, OIL, 0.89),
            (-9, 70, BRASS, 1.07),
            (4, 69, BRASS, 1.14),
            (5, 56, COPPER, 0.98),
            (2, 43, DARK, 0.76),
            (-21, 43, SEAL, 0.42),
        ],
        14,
    )


def strap(m, side):
    """A stitched keeper wraps around the intake below the rolled edge."""
    x = 206 if side > 0 else -204
    m.mount((x, 193, 181), tilt=-math.pi / 2 + 0.103)
    m.collar(
        0,
        0,
        [
            (-24, 84, DARK, 0.56),
            (-20, 102, BURNT, 0.92),
            (-15, 104, HIDE, 1.06),
            (14, 102, HIDE, 1.02),
            (18, 100, BURNT, 1.09),
            (20, 86, DARK, 0.53),
        ],
        16,
    )
    for i in range(-8, 9):
        if abs(i) <= 1:
            continue
        a = i * 0.185
        r = 104.5
        m.mount(
            (
                x + side * r * math.cos(a),
                182.2 - r * 0.101 * math.sin(a),
                180 + r * 0.995 * math.sin(a),
            ),
            side * (math.pi / 2 - a),
        )
        m.glint(0, 0, 0, 11, 3.5, THREAD, -0.08 * side)
    m.mount((x + side * 100.2, 193, 181), side * math.pi / 2, -0.016)
    m.tablet(
        0,
        0,
        43,
        48,
        8,
        [
            (-8, 0, 0, DARK, 0.38),
            (3, 0, 0.2, CARBON, 0.92),
            (7, 4.1, 1.57, COPPER, 1.06),
        ],
    )
    m.glint(0, 0, 7.6, 14, 38, OIL, 0.103 * side)
    for k in (-1, 1):
        m.stud(-k * 1.3, k * 12, 8.4, 4.5)


def ventilator(m, side):
    """Recessed vent clear of the flag pole and the loose cloth."""
    m.mount((271 * side, 55, 84), 2.418 * side, scale=(0.85, 0.60, 1.0))
    m.tablet(
        0,
        0,
        110,
        226,
        22,
        [
            (-42, 0, 0, DARK, 0.44),
            (3, 0, 0.25, CARBON, 0.88),
            (9, 7, 1.56, SHELL, 1.04),
        ],
    )
    m.tablet(
        0,
        4,
        89,
        172,
        13,
        [
            (8.5, 0, 0.1, COPPER, 0.64),
            (13, 4.1, 1.51, BRASS, 1.07),
            (10, 9.0, 1.57, SEAL, 0.46),
        ],
    )
    for i in (-1, 0, 1):
        m.louvre(0, 4 + 50 * i, 11, 69, 29, 0.0)
    for k in (-1, 1):
        m.stud(0, k * 94, 9.5, 5.8)


def inspection_cover(m, side):
    """Long inspection grille with a slotted lock and three narrow inlays."""
    m.mount((328.5 * side, 4, 156), side * math.pi / 2, -0.007, (0.79, 0.806, 1.0))
    m.tablet(
        0,
        0,
        111,
        347,
        26,
        [
            (-46, 0, 0, DARK, 0.47),
            (-1, 0, 0.26, CARBON, 0.78),
            (4, 7, 1.11, COPPER, 0.83),
            (7, 10, 1.48, BRASS, 1.13),
            (7, 13, 1.72, BRASS, 0.92),
            (4, 15, 1.57, SHELL, 0.91),
        ],
        2,
    )
    m.tablet(
        0,
        10,
        69,
        204,
        12,
        [(3, 0, 0, OIL, 0.71), (6, 2, 1.1, SHELL, 1.07), (7, 5, 1.57, SEAL, 0.52)],
    )
    for i in range(5):
        m.louvre(0, 77 - i * 29, 7.1, 54, 16, -side * 0.167)
    for edge in (-1, 1):
        for y in (-128, 128):
            m.stud(31 * edge, y, 5.0, 5.8)
        for y in (-60, 0, 60):
            m.glint(36 * edge, y, 7.6, 3.7, 58, COPPER)
    m.glint(0, 123, 5.6, 42, 23, DARK)
    for i in (-1, 0, 1):
        m.glint(i * 11, 123, 6.5, 6.8, 15, BONE if i else BRASS, -side * 0.22)
    m.collar(
        0,
        -119,
        [
            (3, 23, DARK, 0.65),
            (7, 23, CARBON, 0.8),
            (11, 19, BRASS, 1.14),
            (11, 15, COPPER, 0.89),
            (12, 12, RED, 1.1),
        ],
        9,
        True,
    )
    m.glint(0, -119, 13.1, 14, 4, EDGE, 0.28 * side)


def weights_for(points, inlet_vertices):
    """Sample the imported suit's shell and blend its four moving anchors."""
    names, read, _, attrs = helm.source_skin()
    channels = [names.index(name) for name in BIND_CHANNELS]
    source = (read(attrs["POSITION"]) - PIN) * MM
    keep = (
        (np.abs(source[:, 0]) > 85)
        & (np.abs(source[:, 0]) < 393)
        & (source[:, 2] < 310)
        & (source[:, 1] > -510)
    )
    # Shared UV seam vertices must not increase the weight of one edge.
    xyz, idx = np.unique(np.round(source[keep], 4), axis=0, return_index=True)
    bones = read(attrs["JOINTS_0"])[keep][idx]
    raw = read(attrs["WEIGHTS_0"])[keep][idx]
    influence = np.zeros((len(idx), len(names)))
    np.add.at(influence, (np.arange(len(idx))[:, None], bones), raw)
    # Keep one set of four joints along each shell. Even a small neck
    # contribution moves the original tube walls as Seven turns his head.
    head = names.index("Head")
    weights = influence[:, channels + [head]]
    result = []
    for start in range(0, len(points), 128):
        p = points[start : start + 128]
        distance_sq = np.sum((p[:, None] - xyz[None]) ** 2, axis=2)
        result.append(np.exp(-distance_sq / (2 * 29.0**2)) @ weights)
    factors = np.concatenate(result)
    # The imported tube only has one ring at each end. Averaging over the
    # full short cylinder lets the tube poke through during a head turn.
    # First match angular neighbours on both rings, then interpolate axially.
    cups = np.zeros(len(points), dtype=bool)
    cups[inlet_vertices] = True
    locator = Case()
    for side in (-1, 1):
        inlet_mount(locator, side)
        ring = (xyz - locator.origin) @ locator.frame.T
        radius = np.linalg.norm(ring[:, :2], axis=1)
        near = cups & (np.sign(points[:, 0]) == side)
        local = (points[near] - locator.origin) @ locator.frame.T
        blend = np.clip(1 + local[:, 2:3] / 73, 0, 1)
        factors[near] = 0.0
        for z, mix in [(0, blend), (-73, 1 - blend)]:
            wall = (np.abs(ring[:, 2] - z) < 11) & (radius > 54) & (radius < 64)
            if wall.sum() < 8:
                raise ValueError("Missing original inlet ring in the bind mesh")
            distances = local[:, None, :2] - ring[None, wall, :2]
            kernel = np.exp(-np.sum(distances**2, axis=2) / (2 * 16.0**2))
            kernel /= kernel.sum(axis=1, keepdims=True)
            factors[near] += mix * (kernel @ weights[wall])
    order = np.tile(channels, (len(points), 1))
    order[cups, 0] = head
    factors[~cups, 1] += factors[~cups, 4]
    factors[cups, 1] += factors[cups, 0]
    factors[cups, 0] = factors[cups, 4]
    factors = factors[:, :4]
    factors /= factors.sum(axis=1, keepdims=True)
    if not np.isfinite(factors).all():
        raise ValueError("Missing backplate skin weights")
    return order, factors


def make():
    m = Case()
    for side in (1, -1):
        start = len(m.points)
        inlet(m, side)
        m.inlet_vertices.extend(range(start, len(m.points)))
        ventilator(m, side)
        inspection_cover(m, side)
        strap(m, side)

    return m


def bake(target: Path = DEST):
    m = make()
    p = np.array(m.points)
    n = np.array(m.normals)
    t = np.array(m.indices).reshape(-1, 3)
    a, b, c = p[t].transpose(1, 0, 2)
    q = np.cross(c - a, b - a)
    areas = np.linalg.norm(q, axis=1)
    edges = np.linalg.norm(p[t] - np.roll(p[t], 1, axis=1), axis=2)
    if areas.min() < 0.20 or edges.max() > 90:
        raise ValueError("Collapsed bevel or overlong span")
    dots = np.sum((q / areas[:, None])[:, None] * n[t], axis=2)
    # Harness has 13,343 existing triangles and a total cap of 16,000.
    if np.min(dots) < 0.24 or len(t) > 2657:
        raise ValueError("Inverted bevel or excessive part count")
    if (
        np.max(abs(p[:, 0])) > 346
        or np.min(abs(p[:, 0])) < 99
        or np.min(abs(p[p[:, 1] < 110, 0])) < 196
        or p[:, 2].min() < 46
        or p[:, 1].min() < -139
        or p[:, 1].max() > 316
    ):
        raise ValueError("Outside the shoulder and standard envelope")
    joints, weights = weights_for(p, m.inlet_vertices)
    target.parent.mkdir(parents=True, exist_ok=True)
    parts = [(p / MM + PIN, n, np.array(m.colors), np.array(m.uv), joints, weights, t)]
    write_mesh(parts, target, scale=1)
    print(f"BELLOWS_BAKE_RESULT vertices={len(p)} triangles={len(t)} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEST)
    bake(parser.parse_args().output)

"""Offline fabrication of Grey Line's cast-iron plant.

Python 3.13, NumPy and embreex 4.4.0.post1. Run hall_foundry.py to make
the intermediate files, then run hall_pack.gd with the project Godot.
Colours are sRGB. UV2 stores ambient visibility and the surface code.
"""

from math import sin, cos, pi, sqrt
from pathlib import Path
from functools import lru_cache
import struct

import numpy as np

X, Y, Z = np.eye(3)
ORIGIN = np.zeros(3)
V = np.asarray
TAU = pi * 2
BAKE = Path("tmp/answer/hall/bake")
IRON = "4c5359"
HEMATITE = "714c40"
SLATE = "37444e"
WORN = "6c7170"
COAL = "1c242d"
GRATE = "252f39"
RUST = "965338"
COPPER = "bd6e44:1"
BRASS = "c79961:1"
GILT = "e5b176:1"
ENAMEL = "287486:2"
TEAL = "20556a:2"
OXIDE = "39646e"
MILK = "ddd2b5:2"
LAMP = "ffce73:3"
FIRE = "ff7f20:4"
SKY = "99b7ce:5"
SIGNAL = "81edff:6"
AQUA = "5da8bb:7"
BLUE = "5396b3:8"
LOCK = "c64923:9"
FLOOD = "ffd297:10"
SOOT = "0e151c"
RIM = "eab273:1"
STONE = "756a61:11"
RUBBER = "292b34"


def norm(v):
    return v / np.sqrt(np.dot(v, v))


def frame(d):
    w = norm(d)
    u = norm(np.cross(Y if abs(w[1]) < 0.95 else Z, w))
    return u, np.cross(w, u), w


def rot(t):
    return np.array([[cos(t), 0, sin(t)], [0, 1, 0], [-sin(t), 0, cos(t)]])


@lru_cache(None)
def paint(name):
    rgb, _, code = name.partition(":")
    return tuple(int(rgb[i : i + 2], 16) / 255 for i in (0, 2, 4)) + (float(code or 0),)


class Surface:
    """A surface is an independently editable and cullable mesh batch."""

    def __init__(self, name):
        self.name = name
        self.data = []
        self.index = []
        self.origin = ORIGIN
        self.basis = np.eye(3)

    def at(self, xyz=ORIGIN, basis=None):
        self.origin = V(xyz)
        self.basis = np.eye(3) if basis is None else basis

    def face(self, p, c, normals=None, axis=None, uv=None):
        ps = np.array(p) @ self.basis.T + self.origin
        normal = np.cross(ps[1] - ps[0], ps[2] - ps[0])
        if np.dot(normal, normal) < 1e-15:
            return
        if axis is not None and np.dot(normal, self.basis @ axis) < 0:
            ps = ps[::-1]
            if normals is not None:
                normals = normals[::-1]
            if uv is not None:
                uv = uv[::-1]
            normal = -normal
        if normals is None:
            normal = norm(normal)
            normals = [normal] * len(ps)
        else:
            normals = np.asarray(normals) @ self.basis.T
        if uv is None:
            d = np.argmax(np.abs(normal))
            uv = ps[:, [(d + 1) % 3, (d + 2) % 3]]
        value = paint(c)
        base = len(self.data)
        for point, n, u in zip(ps, normals, uv):
            self.data.append((*point, *n, *value, *u))
        for i in range(2, len(ps)):
            self.index.append((base, base + i, base + i - 1))

    def box(self, center, size, c, basis=None, ends=True):
        axes = np.diag(size) if basis is None else np.diag(size) @ basis.T
        mid = V(center)
        for i in range(3 if ends else 2):
            n, a, b = axes[i] * 0.5, axes[(i + 1) % 3] * 0.5, axes[(i + 2) % 3] * 0.5
            for sign in [-1, 1]:
                pos = mid + sign * n
                edge = a * sign
                self.face(
                    (pos - edge - b, pos + edge - b, pos + edge + b, pos - edge + b), c
                )

    def beam(self, start, end, width, depth, c, ends=True):
        a, b = V(start), V(end)
        d = b - a
        self.box(
            (a + b) * 0.5,
            (width, depth, np.linalg.norm(d)),
            c,
            np.array(frame(d)).T,
            ends,
        )

    def band(self, start, end, r, c, n=12, r2=None, ends=True, arc=None):
        a, b = V(start), V(end)
        u, v, w = frame(b - a)
        length = np.linalg.norm(b - a)
        if r2 is None:
            r2 = r
        angles = np.linspace(*(arc or (0.0, TAU)), n + 1)
        unit = np.outer(np.cos(angles), u) + np.outer(np.sin(angles), v)
        p = a + unit * r
        q = b + unit * r2
        normal = (unit + (r - r2) / length * w) / sqrt(1 + ((r - r2) / length) ** 2)
        for j in range(n):
            k = j + 1
            x, y = angles[j] * r, angles[k] * r
            self.face(
                (p[j], p[k], q[k], q[j]),
                c,
                (normal[j], normal[k], normal[k], normal[j]),
                uv=((x, 0), (y, 0), (y, length), (x, length)),
            )
        if ends:
            self.face(p[n - 1 :: -1], c)
            self.face(q[:n], c)

    def conduit(self, path, radius, c, n=10, fillet=0.35, slices=5):
        """Join straight lengths with tangent bends. Rings share their normals at every elbow."""
        path = np.asarray(path, dtype=float)
        points = [path[0]]
        for a, b, d in zip(path, path[1:], path[2:]):
            u, v = norm(a - b), norm(d - b)
            r = min(fillet, np.linalg.norm(a - b) * 0.49, np.linalg.norm(d - b) * 0.49)
            for t in np.linspace(0.0, 1.0, slices + 1):
                points.append(b + (1 - t) ** 2 * r * u + t**2 * r * v)
        points.append(path[-1])
        u, v, _ = frame(points[1] - points[0])
        angles = np.arange(n + 1) / n * TAU
        length = 0
        prev = pn = None
        for i, pt in enumerate(points):
            direction = (
                norm(points[min(i + 1, len(points) - 1)] - pt)
                if i + 1 < len(points)
                else norm(pt - points[i - 1])
            )
            if 0 < i < len(points) - 1:
                direction = norm(norm(pt - points[i - 1]) + direction)
            v = norm(np.cross(direction, u))
            u = np.cross(v, direction)
            normals = np.outer(np.cos(angles), u) + np.outer(np.sin(angles), v)
            ring = pt + normals * radius
            if i:
                last = length
                length += np.linalg.norm(pt - points[i - 1])
                for j in range(n):
                    k = j + 1
                    x, y = angles[j] * radius, angles[k] * radius
                    self.face(
                        (prev[j], prev[k], ring[k], ring[j]),
                        c,
                        (pn[j], pn[k], normals[k], normals[j]),
                        uv=((x, last), (y, last), (y, length), (x, length)),
                    )
            prev, pn = ring, normals

    def arch(self, center, radius, width, depth, c, n=18, sweep=(0, pi), height=None):
        """Extruded curved lintel or ring in local XY."""
        height = radius if height is None else height
        rad = width * 0.5
        angles = np.linspace(*sweep, n + 1)
        dirs = np.stack((np.cos(angles), np.sin(angles), np.zeros(n + 1)), axis=1)
        outer = dirs * V((radius + rad, height + rad, 0)) + center
        inner = dirs * V((radius - rad, height - rad, 0)) + center
        f = Z * depth * 0.5
        for j in range(n):
            k = j + 1
            a, b, d, e = outer[j], outer[k], inner[k], inner[j]
            self.face((a + f, b + f, d + f, e + f), c)
            self.face((e - f, d - f, b - f, a - f), c)
            self.face((a - f, b - f, b + f, a + f), c)
            self.face((e + f, d + f, d - f, e - f), c)

    def fastener(self, center, d, r=0.055, c=BRASS, n=6):
        self.band(
            V(center) - d * 0.005, V(center) + d * r * 0.52, r, c, n, r * 0.85, False
        )
        u, v, w = frame(d)
        self.face(
            [
                V(center) + w * r * 0.52 + (u * cos(t) + v * sin(t)) * r * 0.85
                for t in np.arange(n) * TAU / n
            ],
            c,
        )

    def bake(self, rays=12):
        a = np.array(self.data, dtype="<f4")
        assert len(a) > 0 and np.isfinite(a).all()
        # Merge all identical corners without crossing hard seams.
        a, idx = np.unique(a.round(6), axis=0, return_inverse=True)
        tri = idx.reshape(-1)[self.index].astype("<i4")
        xyz = np.ascontiguousarray(a[:, :3])
        ns = np.ascontiguousarray(a[:, 3:6])
        vis = visibility(xyz, ns, tri, rays) if rays else np.ones(len(a))
        paint = np.column_stack((a[:, 6:9], np.ones(len(a)))).astype("<f4")
        meta = np.column_stack((vis, a[:, 9])).astype("<f4")
        with (BAKE / (self.name + ".hall")).open("wb") as output:
            output.write(struct.pack("<ii", len(a), tri.size))
            for field in (xyz, ns, paint, a[:, 10:12], meta, tri):
                output.write(field.tobytes())
        print(self.name, len(a), "vertices", len(tri), "triangles", flush=True)
        return len(tri)


def visibility(xyz, ns, tri, rays):
    """Near-field occlusion at the actual seams, integrated on a cosine-weighted hemisphere."""
    from embreex import mesh_construction, rtcore_scene

    scene = rtcore_scene.EmbreeScene()
    _mesh = mesh_construction.TriangleMesh(scene=scene, vertices=xyz, indices=tri)
    rng = np.random.default_rng(1564)
    u = np.cross(ns, np.where((np.abs(ns[:, 1]) < 0.94)[:, None], Y, Z))
    u /= np.linalg.norm(u, axis=1, keepdims=True)
    v = np.cross(ns, u)
    origins = xyz + ns * 0.012
    offsets = rng.random(len(ns))
    acc = np.zeros(len(ns))
    for i in range(rays):
        r = sqrt((i + 0.5) / rays)
        angle = TAU * (offsets + i * 0.6180339887)
        direction = (
            ns * sqrt(1 - r * r)
            + u * (r * np.cos(angle))[:, None]
            + v * (r * np.sin(angle))[:, None]
        )
        dist = scene.run(
            origins, np.ascontiguousarray(direction, dtype=np.float32), query="DISTANCE"
        )
        acc += np.exp(-np.clip(dist, 0, 2) * 2.45)
    return np.clip(1 - acc / rays, 0, 1)

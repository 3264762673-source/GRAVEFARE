"""Check the receiver against Seven's left shoulder at recorded story samples.

Read the post-import Godot streams saved by harness_check.gd -- contacts.
Only proper triangle crossings count. Shared edges and surface contact are fine.
"""

import struct
import sys
from pathlib import Path

import numpy as np


def integer(file):
    return struct.unpack("<I", file.read(4))[0]


class Skin:
    def __init__(self, file):
        count, indices = integer(file), integer(file)
        self.rest = np.fromfile(file, "<f4", count * 3).reshape(-1, 3)
        self.bones = np.fromfile(file, "<i4", count * 4).reshape(-1, 4)
        self.weights = np.fromfile(file, "<f4", count * 4).reshape(-1, 4)
        self.faces = np.fromfile(file, "<i4", indices).reshape(-1, 3)

    def select(self, lower, upper, height):
        """Left arm is extended to positive X in the authored bind pose."""
        x, y, _ = self.rest.T
        mask = (x > lower) & (x < upper) & (y > height)
        faces = self.faces[mask[self.faces].all(axis=1)]
        if not len(faces):
            raise ValueError("No triangles in expected left-arm region")
        ids, lookup = np.unique(faces.ravel(), return_inverse=True)
        vertices = np.column_stack((self.rest[ids], np.ones(len(ids))))
        bones, weights = self.bones[ids], self.weights[ids]

        def triangles(pose):
            live = np.einsum("ik,ikpq,ip->iq", weights, pose[bones], vertices)
            return live[lookup.reshape(-1, 3)]

        return triangles


def crosses(a, b):
    """Vectorized segment-triangle intersection for all three edges of a."""
    direction = np.roll(a, -1, axis=1) - a
    edge1 = (b[:, 1] - b[:, 0])[:, None, :]
    edge2 = (b[:, 2] - b[:, 0])[:, None, :]

    def dot(x, y):
        return np.sum(x * y, axis=-1)

    p = np.cross(direction, edge2)
    determinant = dot(p, edge1)
    determinant[np.abs(determinant) < 1e-12] = np.nan
    v = a - b[:, 0:1]
    u = dot(v, p) / determinant
    q = np.cross(v, edge1)
    w = dot(direction, q) / determinant
    t = dot(edge2, q) / determinant
    eps = 1e-5
    return ((u > eps) & (w > eps) & (u + w < 1 - eps) & (t > eps) & (t < 1 - eps)).any(
        axis=1
    )


def intersections(a, b):
    # Cull by part, then by triangle bounds before testing both edge sets.
    low, high = a.min(axis=1), a.max(axis=1)
    lo, hi = b.min(axis=1), b.max(axis=1)
    keep_a = ((low <= hi.max(axis=0)) & (high >= lo.min(axis=0))).all(axis=1)
    keep_b = ((lo <= high.max(axis=0)) & (hi >= low.min(axis=0))).all(axis=1)
    if not keep_a.any() or not keep_b.any():
        return 0
    candidates = np.ones((keep_a.sum(), keep_b.sum()), bool)
    for axis in range(3):
        candidates &= low[keep_a, axis, None] <= hi[keep_b, axis]
        candidates &= high[keep_a, axis, None] >= lo[keep_b, axis]
    i, j = np.nonzero(candidates)
    if not len(i):
        return 0
    x, y = a[keep_a][i], b[keep_b][j]
    return int((crosses(x, y) | crosses(y, x)).sum())


def run(file):
    expected, joints = integer(file), integer(file)
    body, harness = Skin(file), Skin(file)
    shoulder = body.select(0.20, 0.537, 1.40)
    trim = harness.select(0.20, 0.54, 1.38)
    bracer = harness.select(0.54, 0.72, 1.29)
    errors = 0
    labels = set()
    for _ in range(expected):
        label = file.read(integer(file)).decode()
        if label in labels:
            raise ValueError(f"Duplicate pose {label}")
        labels.add(label)
        pose = np.fromfile(file, "<f4", joints * 12).reshape(joints, 4, 3)
        if not np.isfinite(pose).all():
            raise ValueError(f"Nonfinite pose {label}")
        arm = bracer(pose)
        base = intersections(arm, shoulder(pose))
        added = intersections(arm, trim(pose))
        if base or added:
            print(f"HARNESS_CROSSING {label} body={base} trim={added}")
            errors += 1
    if not labels or file.read(1):
        raise ValueError("Incomplete gesture sweep")
    print(f"HARNESS_CONTACT_RESULT poses={len(labels)} failures={errors}")
    return 1 if errors else 0


if __name__ == "__main__":
    with Path(sys.argv[1]).open("rb") as stream:
        raise SystemExit(run(stream))

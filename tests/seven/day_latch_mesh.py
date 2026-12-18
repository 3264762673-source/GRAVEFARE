"""Check the Foundry door at the same precision as the mesh packer."""

from collections import Counter
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools/field"))
import hall_foundry as hall


def triangles(builder):
    part = hall.Surface("Latch")
    builder(part)
    assert np.array_equal(part.origin, hall.f.ORIGIN) and np.array_equal(part.basis, np.eye(3))
    data = np.asarray(part.data, dtype="<f4").round(6)
    assert data.shape[1] == 12 and np.isfinite(data).all()
    t = data[np.asarray(part.index)].astype(float)
    p, normals, codes = t[:, :, :3], t[:, :, 3:6], t[:, :, 9]
    assert np.all(np.ptp(codes, axis=1) == 0)
    cross = np.cross(p[:, 2] - p[:, 0], p[:, 1] - p[:, 0])
    area = np.linalg.norm(cross, axis=1) * 0.5
    assert area.min() > 1e-6 and np.allclose(np.linalg.norm(normals, axis=2), 1.0)
    assert np.all(np.sum(cross[:, None] * normals, axis=2) > 1.60 * area[:, None])
    return p, normals[:, 0], codes[:, 0], area


def borders(points):
    # Fuse positions across the UV and hard normal seams. Two faces with
    # the same directed edge can indicate a folded or inverted strip.
    vertices, index = np.unique(points.reshape(-1, 3), axis=0, return_inverse=True)
    directed = Counter()
    for a, b, c in index.reshape(-1, 3):
        directed.update([(a, b), (b, c), (c, a)])
    assert max(directed.values()) == 1
    return [(vertices[a], vertices[b]) for a, b in directed if (b, a) not in directed]


def check():
    p, normals, codes, area = triangles(hall.gate)
    assert len(p) == 4712 and set(codes) == {0, 1, 2, 6, 9}
    np.testing.assert_allclose(p.min(axis=(0, 1)), [-1.192, -1.5925, 0.1425], atol=1e-6)
    np.testing.assert_allclose(p.max(axis=(0, 1)), [1.192, 1.5925, 0.399], atol=1e-6)
    slopes = (abs(normals[:, 2]) > 0.08) & (abs(normals[:, 2]) < 0.98)
    assert slopes.sum() > 1800
    front = normals[:, 2] > 0.99
    arc = area[(codes == 9) & front].sum()
    lens = area[(codes == 6) & front].sum()
    assert np.isclose(arc, 0.10566, atol=1e-5) and np.isclose(lens, 0.00555, atol=1e-5)
    assert not borders(triangles(hall._gate_crest)[0])
    # The original fastener helper leaves six hidden edges per bolt.
    # Only the embedded flange, keeper and plate bolt seats can be open.
    ends = borders(p)
    assert all(a[2] == b[2] for a, b in ends)
    seats = Counter(round(float(a[2]), 3) for a, b in ends)
    assert seats == {0.324: 12 * 6, 0.376: 2 * 6, 0.243: 14 * 6}
    print("front areas", round(arc, 6), round(lens, 6), "inclined", slopes.sum())
    print(f"LATCH_MESH_RESULT triangles={len(p)} buried_edges={len(ends)} failures=0")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run with assertions enabled.")
    check()

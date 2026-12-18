"""Bake nine closed, untextured shell pieces in the original pool's local frames.

Run with NumPy and trimesh. OBJ positions are metres. U carries pigmentation
and V carries distance along the broken edge, reversed for Godot's import.
Every face stays in a single surface, with flat normals for moving highlights.
"""

from pathlib import Path

import numpy as np
import trimesh

OUT = Path(__file__).resolve().parents[2] / "assets/client/field_shards"

# Tip, ridge, shoulder and back around a cross-section in XZ.
KEEL = np.array(
    [
        (1.0, -0.23, 0.73),
        (0.68, 0.38, 0.44),
        (0.19, 0.57, 0.36),
        (0.0, 1.0, 0.95),
        (-0.25, 0.57, 0.44),
        (-1.0, -0.06, 0.77),
        (-0.45, -0.76, 0.12),
        (0.46, -0.81, 0.14),
    ]
)
FLAKE = KEEL[[0, 3, 5, 6, 7]]


def bake(name, path, extent, section=KEEL):
    """Loft along Y. Keep the original pivot and leave room for the pooled proxy."""
    rows, faces, pigments = [], [], []
    n = len(section)
    for i, (x, y, z, w, d, brightness) in enumerate(path):
        # A chipped edge is uneven on the first ring only. Its neighbour
        # remains distinct, so the seam survives centimetre-scale meshes.
        for j, (u, v, shade) in enumerate(section):
            chip = (0.07 if i == 0 else 0.02) * np.sin(3.7 * j + i)
            rows.append([x + w * u, y + chip, z + d * v])
            pigments.append([shade * brightness, i / (len(path) - 1)])
        if i:
            for j in range(n):
                a = (i - 1) * n + j
                b = (i - 1) * n + (j + 1) % n
                faces.extend(((a, a + n, b), (b, a + n, b + n)))
    for ring in [0, len(path) - 1]:
        center = len(rows)
        rows.append(np.mean(rows[n * ring : n * (ring + 1)], axis=0))
        pigments.append([0.96, 0.0] if not ring else [0.69, 1.0])
        for j in range(n):
            a, b = ring * n + j, ring * n + (j + 1) % n
            faces.append((center, b, a) if ring else (center, a, b))
    points = np.array(rows)
    points -= (points.max(axis=0) + points.min(axis=0)) / 2
    points *= extent / np.ptp(points, axis=0)
    mesh = trimesh.Trimesh(points, faces, process=False)
    assert mesh.is_volume and len(mesh.faces) <= 112
    assert mesh.area_faces.min() > 1e-7 and np.isfinite(mesh.face_normals).all()
    lines = ["# Clocktower shell", "o " + name, "s off"]
    lines += ["v %.7f %.7f %.7f" % tuple(row) for row in points]
    lines += ["vt %.5f %.5f" % (u, 1.0 - v) for u, v in pigments]
    lines += ["vn %.7f %.7f %.7f" % tuple(row) for row in mesh.face_normals]
    for index, face in enumerate(mesh.faces, 1):
        refs = [f"{k + 1}/{k + 1}/{index}" for k in face]
        lines.append("f " + " ".join(refs))
    (OUT / f"{name}.obj").write_text("\n".join(lines) + "\n")
    print(name, len(faces), mesh.extents)
    return len(faces)


def build():
    OUT.mkdir(parents=True, exist_ok=True)
    # Sections are centre X,Y,Z, half-width, depth, pigment.
    count = bake(
        "carapace",
        [
            (0.20, -1.0, 0.08, 0.37, 0.37, 0.65),
            (0.01, -0.69, 0.18, 0.72, 0.53, 0.47),
            (-0.08, -0.22, 0.21, 0.93, 0.66, 0.69),
            (0.07, -0.11, 0.09, 0.77, 0.63, 0.51),
            (0.04, 0.43, -0.03, 1.02, 0.87, 0.95),
            (-0.17, 0.66, -0.09, 0.49, 0.65, 0.71),
            (-0.47, 0.96, -0.38, 0.06, 0.07, 1.0),
        ],
        (0.409, 0.435, 0.225),
    )
    count += bake(
        "talon",
        [
            (0.27, -1.0, 0.02, 0.47, 0.72, 0.40),
            (0.24, -0.71, 0.08, 0.73, 0.93, 0.62),
            (0.06, -0.20, 0.11, 0.59, 0.75, 0.70),
            (-0.14, -0.04, 0.06, 0.75, 0.77, 0.95),
            (-0.21, 0.37, 0.0, 0.41, 0.44, 0.59),
            (-0.16, 0.71, -0.21, 0.21, 0.23, 0.89),
            (0.12, 1.03, -0.49, 0.028, 0.028, 1.0),
        ],
        (0.126, 0.58, 0.127),
    )
    count += bake(
        "spur",
        [
            (-0.26, -1.0, 0.03, 0.23, 0.24, 0.39),
            (-0.14, -0.79, 0.06, 0.74, 0.82, 0.83),
            (0.09, -0.25, 0.20, 0.51, 0.62, 0.44),
            (0.31, -0.02, 0.11, 0.84, 0.69, 0.90),
            (0.23, 0.37, -0.04, 0.46, 0.42, 0.61),
            (-0.01, 0.58, -0.21, 0.41, 0.47, 0.80),
            (-0.69, 1.0, -0.41, 0.033, 0.042, 1.0),
        ],
        (0.176, 0.71, 0.179),
    )
    chips = [
        (0.162, 0.091, 0.106),
        (0.118, 0.098, 0.128),
        (0.129, 0.14, 0.082),
        (0.125, 0.086, 0.069),
        (0.087, 0.11, 0.129),
        (0.092, 0.138, 0.075),
    ]
    for i, size in enumerate(chips):
        direction = (-1) ** i
        count += bake(
            f"scale_{i}",
            [
                (0.0, -1.0, 0, 0.63 - i * 0.064, 0.43, 0.63),
                (-0.07 * i, 0.05, 0.21, 1, 0.96, 0.88),
                (direction * 0.49, 1.0, -0.17, 0.08 + i * 0.054, 0.14, 1),
            ],
            size,
            FLAKE,
        )
    print("FIELD_SHARD_MESH_RESULT closed=9 triangles=", count)


if __name__ == "__main__":
    build()

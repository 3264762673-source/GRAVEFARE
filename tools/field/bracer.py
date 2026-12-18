"""Bake a single opaque, articulated elbow shell in the left forearm's coordinates.

The near end of the original mesh terminates at the elbow. The overlapping
socket closes the silhouette as the arm moves. Circumferential steps form a
bronze collar, four recessed vents and a live inlay. Pigment travels in U.
"""

from pathlib import Path
from math import cos, sin, pi
import numpy as np
import trimesh

DEST = Path(__file__).resolve().parents[2] / "assets/models/FieldGauntlet"
components = []
palette = []


def band(profile, material, angle=0, span=2 * pi, edges=20):
    """Closed axial profile; a partial sector has flat plates at both ends."""
    verts, faces = [], []
    wrap = span >= 2 * pi - 0.0001
    count = edges if wrap else edges + 1
    n = len(profile)
    for i in range(count):
        a = angle - span / 2 + i * span / edges
        for z, radius in profile:
            verts.append([-0.012 + cos(a) * radius * 1.04, sin(a) * radius, z])
    for i in range(edges):
        for j in range(n):
            left, right = i * n, ((i + 1) % count) * n
            k = (j + 1) % n
            faces.extend(
                [(left + j, right + j, right + k), (right + k, left + k, left + j)]
            )
    if not wrap:
        for i in range(1, n - 1):
            t = edges * n
            faces.extend([(0, i, i + 1), (t, t + i + 1, t + i)])
    shape = trimesh.Trimesh(vertices=verts, faces=faces, process=False)
    if shape.volume < 0:
        shape.invert()
    assert shape.is_watertight and shape.is_winding_consistent and shape.volume > 0
    components.append(shape)
    palette.extend([(material, (z + 0.36) * 2.4) for x, y, z in verts])


def plate(z0, z1, radius, paint, bevel=0.004, angle=0, span=2 * pi, edges=20):
    band(
        [
            (z0, 0.064),
            (z0, radius - bevel),
            (z0 + bevel, radius),
            (z1 - bevel, radius),
            (z1, radius - bevel),
            (z1, 0.064),
        ],
        paint,
        angle,
        span,
        edges,
    )


def build():
    # From the knuckle end back to the overlapping elbow socket.
    plate(-0.336, -0.309, 0.081, 0.14)
    plate(-0.313, -0.296, 0.082, 0.65)
    plate(-0.298, -0.202, 0.080, 0.27)
    plate(-0.210, -0.079, 0.085, 0.20)
    plate(-0.225, -0.209, 0.089, 0.62)
    plate(-0.086, -0.046, 0.088, 0.24)
    plate(-0.070, -0.056, 0.092, 0.61)
    band(
        [
            (-0.055, 0.012),
            (-0.055, 0.079),
            (-0.025, 0.087),
            (0.002, 0.080),
            (0.030, 0.061),
            (0.045, 0.033),
            (0.046, 0.012),
        ],
        0.12,
    )
    # Narrow longitudinal plates, wide centre ridge, dark breaks.
    for a in (0.08, 1.60, 3.12, 4.64):
        plate(-0.285, -0.233, 0.085, 0.38, 0.005, a, 1.24, 5)
        plate(-0.202, -0.097, 0.090, 0.38, 0.006, a, 1.32, 6)
        plate(-0.200, -0.100, 0.093, 0.55, 0.002, a + 0.62, 0.058, 2)
    # A recessed, asymmetrical three-bar signal on the top of the bracer.
    plate(-0.192, -0.103, 0.093, 0.07, 0.004, 1.24, 1.08, 6)
    for i in range(3):
        depth = -0.179 + 0.025 * i
        plate(depth, depth + 0.013, 0.095, 0.94, 0.002, 1.21, 0.78 - 0.14 * i, 5)
    for a in (0.27, 2.25):
        for i in range(4):
            depth = -0.183 + i * 0.021
            plate(depth, depth + 0.011, 0.092, 0.05, 0.001, a, 0.43, 3)
    # Close the central well with a low, worn iron cap.
    cap = trimesh.creation.cylinder(radius=0.026, height=0.009, sections=16)
    cap.apply_translation([-0.012, 0, 0.043])
    components.append(cap)
    palette.extend([(0.28, 0.98)] * len(cap.vertices))
    shape = trimesh.util.concatenate(components)
    assert np.isfinite(shape.vertices).all() and len(palette) == len(shape.vertices)
    assert len(shape.faces) < 4900
    # Separate normals at hard corners; keep the gentle curve across each arch.
    lines = ["# Belfry, left vambrace", "o Vambrace", "s 1"]
    for tag, values in [
        ("v", shape.vertices),
        ("vt", palette),
        ("vn", shape.vertex_normals),
    ]:
        lines.extend(tag + " " + " ".join(f"{x:.6f}" for x in pt) for pt in values)
    for face in shape.faces + 1:
        lines.append("f " + " ".join(f"{i}/{i}/{i}" for i in face))
    DEST.mkdir(parents=True, exist_ok=True)
    (DEST / "bracer.obj").write_text("\n".join(lines) + "\n", encoding="ascii")
    print(
        "FIELD_BRACER_RESULT surfaces=1 closed_parts=%d triangles=%d"
        % (len(components), len(shape.faces))
    )


if __name__ == "__main__":
    build()

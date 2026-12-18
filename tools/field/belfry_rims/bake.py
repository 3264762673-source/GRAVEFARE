"""Bake the four Belfry replacement meshes, all in metres around their original pivots.

World stone and local iron still use the inherited triplanar finishes.
Supply conventional UV and normal indices for the OBJ tangent generator.
"""

import argparse
from pathlib import Path

import numpy as np

if __package__:
    from .balcony import balcony_post, balcony_rail
    from .span import span_parapet, span_post
else:
    from balcony import balcony_post, balcony_rail
    from span import span_parapet, span_post


PARTS = {
    "BalconyRail": (balcony_rail, [0.18, 1.10, 3.0], 1),
    "BalconyPost": (balcony_post, [0.22, 1.20, 0.22], 3),
    "SpanParapet": (span_parapet, [10.50, 1.05, 0.40], 4),
    "SpanPost": (span_post, [0.60, 1.60, 0.60], 4),
}


def build(name, make, size, *, centre=(0.0, 0.0, 0.0)):
    triangles = np.round(np.asarray(make(), dtype=np.float64), 7)
    if triangles.shape[1:] != (3, 3) or not np.isfinite(triangles).all():
        raise ValueError(f"{name} needs finite triangles")
    points = triangles.reshape(-1, 3)
    half = np.array(size) / 2
    bounds = np.stack((points.min(0), points.max(0)))
    end = half.copy()
    if name == "SpanParapet":
        # The last 450 mm of the original rectangle coincides with the
        # post at the bridge entry. Keep a 150 mm overlap inside it.
        end[0] -= 0.45
    if not np.allclose(bounds, np.array([-half, end]) + centre, rtol=0.0, atol=1e-6):
        raise ValueError(f"{name} does not match its collider: {bounds}")
    a, b, c = triangles.transpose(1, 0, 2)
    normals = np.cross(b - a, c - a)
    lengths = np.linalg.norm(normals, axis=1)
    if lengths.min() < 1e-9:
        raise ValueError(f"{name} has a degenerate triangle")
    normals /= lengths[:, None]

    # Project onto the dominant plane. Keep the handedness of the other
    # two axes on the return faces. Godot imports the OBJ winding itself.
    dominant = np.argmax(np.abs(normals), axis=1)
    idx = np.arange(len(triangles))
    u = triangles[idx, :, (dominant + 1) % 3]
    v = triangles[idx, :, (dominant + 2) % 3]
    u *= np.sign(normals[idx, dominant])[:, None]
    uv = np.stack((u, v), axis=2).reshape(-1, 2)
    vertices, vi = np.unique(points, axis=0, return_inverse=True)
    chart, ti = np.unique(uv, axis=0, return_inverse=True)
    normal, ni = np.unique(normals.round(7), axis=0, return_inverse=True)
    lines = ["o " + name]
    lines.extend("v %.7f %.7f %.7f" % tuple(x) for x in vertices)
    lines.extend("vt %.7f %.7f" % tuple(x) for x in chart)
    lines.extend("vn %.7f %.7f %.7f" % tuple(x) for x in normal)
    faces = np.column_stack((vi.ravel(), ti.ravel(), np.repeat(ni, 3))) + 1
    for row in faces.reshape(-1, 3, 3):
        lines.append("f " + " ".join("%d/%d/%d" % tuple(x) for x in row))
    return len(triangles), "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path,
                        default=Path(__file__).resolve().parents[3] / "assets/models/BelfryRims")
    args = parser.parse_args()
    strings = {}
    placed = 0
    for name, (make, size, count) in PARTS.items():
        faces, strings[name] = build(name, make, size)
        print(name, faces, "triangles x", count)
        placed += faces * count
    if placed > 8000:
        raise ValueError(f"Check the assembled geometry cost ({placed} triangles)")
    args.out.mkdir(parents=True, exist_ok=True)
    for name, content in strings.items():
        (args.out / f"{name}.obj").write_text(content, encoding="ascii")
    print(f"RIMS_BAKE_RESULT meshes={len(strings)} placed={placed} failures=0")


if __name__ == "__main__":
    main()

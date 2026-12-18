"""Build the two field lesson carapaces in metres relative to the Spine01 socket.

Run from the project root using NumPy and trimesh. The U channel is a baked
pigment ramp. Each file has one surface, with no external textures or MTL.
"""

from pathlib import Path

import numpy as np
import trimesh

DEST = Path(__file__).resolve().parents[2] / "assets/models/FieldHeavy"


def loft(points, colors):
    """Close an arbitrary sequence of rings and check their orientation."""
    n, sides, _ = np.shape(points)
    verts = np.array(points).reshape(-1, 3)
    faces = []
    for i in range(n - 1):
        for j in range(sides):
            a, b = sides * i + j, sides * i + (j + 1) % sides
            faces.extend(((a, b, a + sides), (b, b + sides, a + sides)))
    last = (n - 1) * sides
    for j in range(1, sides - 1):
        faces.extend(((0, j + 1, j), (last, last + j, last + j + 1)))
    mesh = trimesh.Trimesh(verts, faces, process=False)
    if mesh.volume < 0:
        mesh.invert()
    assert mesh.is_volume and mesh.area_faces.min() > 1e-10
    return mesh, np.array(colors).ravel()


def plate(rings, side, sections=12, hardness=0.75):
    """A ridged valve with a folded lower lip and a raised dorsal edge."""
    a = np.arange(sections) * 2 * np.pi / sections
    cx, sz = np.cos(a), np.sin(a)
    points, colors = [], []
    for x, y, z, width, depth, slope, tone in rings:
        dx = np.sign(cx) * np.abs(cx) ** hardness
        dz = np.sign(sz) * np.abs(sz) ** hardness
        points.append(
            np.column_stack([side * (x + width * dx), y + slope * dx, z + depth * dz])
        )
        colors.append(
            tone * (0.82 + 0.18 * cx**2) if tone < 0.75 else tone + 0.034 * cx
        )
    return loft(points, colors)


def mantle():
    # Three overlapping scoops, tapering into the shoulder. The two highest
    # tips are set back to leave a full cutout around the head.
    for side in [-1, 1]:
        for i in range(3):
            x = 0.38 + 0.048 * i
            y = 0.055 + 0.158 * i
            z = 0.016 + 0.049 * i
            yield plate(
                [
                    (x - 0.09, y - 0.148, z - 0.11, 0.048, 0.066, 0.018, 0.11),
                    (x - 0.02, y - 0.085, z - 0.05, 0.193, 0.193, 0.073, 0.36),
                    (x, y - 0.028, z, 0.264, 0.266, 0.095, 0.58),
                    (x, y + 0.008, z, 0.256, 0.259, 0.099, 0.61),
                    (x, y + 0.041, z, 0.225, 0.233, 0.084, 0.27),
                    (x - 0.028, y + 0.144, z + 0.05, 0.158, 0.123, 0.08, 0.16),
                    (x - 0.07, y + 0.18, z + 0.065, 0.079, 0.067, 0.03, 0.08),
                ],
                side,
            )
        for i in range(2):
            x = 0.39 + 0.15 * i
            y = 0.38 - 0.06 * i
            z = 0.11 + 0.09 * i
            yield plate(
                [
                    (x, y - 0.106, z - 0.01, 0.096, 0.108, 0.012, 0.11),
                    (x + 0.044, y + 0.081, z, 0.12, 0.13, 0.03, 0.32),
                    (x + 0.063, y + 0.119, z + 0.009, 0.098, 0.118, 0.026, 0.57),
                    (x + 0.088, y + 0.149, z + 0.016, 0.084, 0.093, 0.012, 0.27),
                    (x + 0.145, y + 0.251, z + 0.085, 0.06, 0.061, 0.01, 0.47),
                    (x + 0.196, y + 0.344, z + 0.158, 0.009, 0.016, 0, 0.65),
                ],
                side,
                8,
            )
        # Down-pointing flukes flow into the existing dark chest.
        yield plate(
            [
                (0.074, -0.185, -0.228, 0.008, 0.009, 0, 0.62),
                (0.155, -0.075, -0.216, 0.052, 0.074, 0.031, 0.51),
                (0.207, 0.025, -0.192, 0.082, 0.093, 0.041, 0.31),
                (0.303, 0.182, -0.121, 0.126, 0.12, 0.01, 0.14),
                (0.372, 0.22, -0.061, 0.065, 0.059, 0, 0.09),
            ],
            side,
            8,
        )


def belly():
    for side in [-1, 1]:
        # Amber alveoli beneath the ribs, in a shallow crescent.
        for x, y, z, w, h, d in [
            (0.264, -0.063, -0.187, 0.138, 0.199, 0.133),
            (0.309, 0.002, 0.087, 0.147, 0.258, 0.209),
            (0.228, 0.071, 0.341, 0.154, 0.184, 0.158),
        ]:
            yield plate(
                [
                    (
                        x,
                        y + h * np.sin(t),
                        z,
                        w * np.cos(t),
                        d * np.cos(t),
                        0,
                        0.838 + 0.053 * np.sin(t),
                    )
                    for t in np.linspace(-1.49, 1.49, 7)
                ],
                side,
                10,
                1.0,
            )
        for i in range(4):
            rings, colors = [], []
            height = 0.175 - i * 0.136
            breadth = [0.83, 1.0, 1.0, 0.825][i]
            for t in np.linspace(0.0, 1.0, 14):
                a = -0.065 + 2.58 * t + 0.03 * i
                arc = np.sin(np.pi * t)
                radial = np.array([np.sin(a), 0.0, np.cos(a)])
                mid = np.array(
                    [
                        0.425 * breadth * np.sin(a),
                        height + 0.057 * np.cos(a) - 0.046 * t * t,
                        0.119 + 0.426 * breadth * np.cos(a),
                    ]
                )
                section = np.arange(8) * np.pi / 4
                thick = 0.006 + 0.052 * arc**0.65
                ring = mid + thick * (
                    np.outer(np.cos(section), radial)
                    + np.outer(np.sin(section), [0, 0.85, 0])
                )
                ring[:, 0] *= side
                rings.append(ring)
                colors.append(
                    0.045 + 0.21 * np.maximum(np.cos(section), 0.0) ** 2 + 0.28 * t**4
                )
            yield loft(rings, colors)


def write(name, parts):
    total = 0
    out = ["# Field carapace, in metres. U carries pigment."]
    offset = 1
    for mesh, pigment in parts:
        assert len(mesh.vertices) == len(pigment)
        out.extend("v %.6f %.6f %.6f" % tuple(v) for v in mesh.vertices)
        out.extend("vt %.5f 0.5" % u for u in pigment)
        out.extend("vn %.6f %.6f %.6f" % tuple(n) for n in mesh.vertex_normals)
        for face in mesh.faces + offset:
            out.append("f " + " ".join(f"{i}/{i}/{i}" for i in face))
        offset += len(mesh.vertices)
        total += len(mesh.faces)
    path = DEST / (name + ".obj")
    path.write_text("\n".join(out) + "\n")
    check = trimesh.load_mesh(path, process=False)
    assert len(check.faces) == total and np.isfinite(check.vertex_normals).all()
    print(name, total, "triangles", check.bounds.round(3).tolist())


if __name__ == "__main__":
    DEST.mkdir(parents=True, exist_ok=True)
    write("heavy_mantle", mantle())
    write("heavy_ribcage", belly())

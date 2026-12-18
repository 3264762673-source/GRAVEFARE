"""Rebuild the induction's two single-surface, articulated heavy shells.

Run with NumPy and trimesh, then import the resulting OBJ files in Godot.
Coordinates are metres in the existing torso mounts. U is pigment, V is
the inverse bend weight because the Godot OBJ importer flips the V axis.
"""

from pathlib import Path

import numpy as np
import trimesh

from heavy_shells import belly, loft, plate


OUT = Path(__file__).resolve().parents[2] / "assets/client/dusk_creatures"


def hook(centres, side, sides):
    """Taper a hooked horn perpendicularly to its curved centreline."""
    path = np.array(centres)
    a = np.arange(sides) * 2 * np.pi / sides
    dx = np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.72
    dz = np.sin(a)
    rings, colors = [], []
    for i, (x, y, z, width, depth, pigment) in enumerate(path):
        along = path[min(i + 1, len(path) - 1), :3] - path[max(i - 1, 0), :3]
        along /= np.linalg.norm(along)
        across = np.cross(along, [0.0, 0.0, 1.0])
        across /= np.linalg.norm(across)
        normal = np.cross(across, along)
        ring = [x, y, z] + np.outer(dx * width, across) + np.outer(dz * depth, normal)
        ring[:, 0] *= side
        rings.append(ring)
        colors.append(pigment * (0.78 + 0.22 * dx**2))
    return loft(rings, colors)


def collar():
    # Low, angular scutes and a wide arch distinguish this silhouette from
    # the tall, straight teeth of the lighter hunter, even without pigment.
    for side in [-1, 1]:
        for tier in [0, 1]:
            x, y, z = 0.39 + 0.07 * tier, 0.07 + 0.18 * tier, 0.04 * tier
            yield (
                plate(
                    [
                        (x - 0.09, y - 0.14, z - 0.10, 0.075, 0.09, 0.023, 0.10),
                        (x - 0.04, y - 0.09, z - 0.05, 0.173, 0.19, 0.061, 0.24),
                        (x + 0.03, y - 0.04, z, 0.294, 0.233, 0.095, 0.50),
                        (x + 0.06, y + 0.02, z, 0.293, 0.252, 0.109, 0.65),
                        (x + 0.04, y + 0.05, z, 0.266, 0.234, 0.106, 0.31),
                        (x - 0.03, y + 0.12, z + 0.05, 0.181, 0.162, 0.082, 0.15),
                        (x - 0.07, y + 0.17, z + 0.06, 0.074, 0.082, 0.031, 0.06),
                    ],
                    side,
                    hardness=0.43,
                ),
                0.26 + tier * 0.22,
            )
        # Hooked upper prong curls forward. The counter-prong points down,
        # leaving a small triangular gap above the lower shoulder blade.
        yield (
            hook(
                [
                    (0.35, 0.24, 0.10, 0.09, 0.12, 0.09),
                    (0.49, 0.32, 0.14, 0.16, 0.18, 0.15),
                    (0.61, 0.39, 0.14, 0.17, 0.19, 0.31),
                    (0.71, 0.46, 0.12, 0.14, 0.15, 0.55),
                    (0.75, 0.50, 0.08, 0.13, 0.13, 0.24),
                    (0.80, 0.55, 0.00, 0.10, 0.10, 0.41),
                    (0.83, 0.58, -0.11, 0.068, 0.07, 0.54),
                    (0.85, 0.59, -0.25, 0.038, 0.043, 0.60),
                    (0.84, 0.55, -0.41, 0.004, 0.005, 0.69),
                ],
                side,
                10,
            ),
            1.0,
        )
        yield (
            hook(
                [
                    (0.46, 0.17, 0.00, 0.09, 0.10, 0.08),
                    (0.58, 0.20, -0.03, 0.11, 0.12, 0.20),
                    (0.70, 0.19, -0.09, 0.11, 0.11, 0.42),
                    (0.74, 0.17, -0.14, 0.083, 0.084, 0.29),
                    (0.81, 0.12, -0.22, 0.052, 0.053, 0.58),
                    (0.87, 0.04, -0.29, 0.006, 0.006, 0.68),
                ],
                side,
                8,
            ),
            0.7,
        )
        # Chest flukes and a second, shorter pair of raised neck ridges.
        yield (
            plate(
                [
                    (0.093, -0.19, -0.28, 0.008, 0.009, 0.0, 0.65),
                    (0.162, -0.07, -0.25, 0.045, 0.062, 0.03, 0.49),
                    (0.203, 0.03, -0.21, 0.075, 0.092, 0.04, 0.34),
                    (0.302, 0.18, -0.13, 0.132, 0.10, 0.01, 0.09),
                    (0.346, 0.20, -0.08, 0.065, 0.053, 0.0, 0.17),
                ],
                side,
                8,
            ),
            0.0,
        )
        yield (
            plate(
                [
                    (0.35, 0.22, 0.04, 0.07, 0.08, 0.00, 0.15),
                    (0.39, 0.38, 0.10, 0.10, 0.17, 0.01, 0.19),
                    (0.41, 0.44, 0.11, 0.09, 0.12, 0.01, 0.48),
                    (0.44, 0.51, 0.08, 0.055, 0.09, 0.0, 0.28),
                    (0.49, 0.64, -0.04, 0.005, 0.006, 0.0, 0.62),
                ],
                side,
                8,
            ),
            0.75,
        )


def ribs():
    # Retain the original amber sacs. The bones now wrap outside them
    # instead of disappearing into the skin as the belly expands.
    for mesh, pigment in belly():
        if pigment.min() > 0.72:
            yield (mesh, pigment), 0.0
    section = np.arange(8) * np.pi / 4.0
    for side in [-1, 1]:
        for i, breadth in enumerate([0.86, 1.0, 1.0, 0.86]):
            rings, colors, bend = [], [], []
            y = 0.183 - i * 0.135
            for t in np.linspace(0.0, 1.0, 14):
                a = 0.025 + (2.72 - 0.07 * abs(1.5 - i)) * t
                radial = np.array([np.sin(a), 0.0, np.cos(a)])
                mid = np.array(
                    [
                        0.47 * breadth * np.sin(a),
                        y + 0.037 * np.cos(a) - 0.052 * t**2,
                        0.088 + 0.495 * breadth * np.cos(a),
                    ]
                )
                thick = 0.005 + 0.044 * np.sin(np.pi * t) ** 0.58
                ring = mid + thick * (
                    np.outer(np.cos(section), radial)
                    + np.outer(np.sin(section), [0, 0.8, 0])
                )
                ring[:, 0] *= side
                rings.append(ring)
                colors.append(0.058 + 0.225 * np.maximum(np.cos(section), 0)**2 + 0.33 * t**4)
                bend.extend([t] * len(section))
            yield loft(rings, colors), bend


def write(name, parts, budget):
    lines = ["# Original belfry shell in metres. UV stores pigment and inverse hinge weight."]
    offset = 1
    total = 0
    for (mesh, pigment), bend in parts:
        assert mesh.is_volume and np.isfinite(mesh.vertex_normals).all()
        uv = np.column_stack([pigment, 1.0 - np.broadcast_to(bend, pigment.shape)])
        assert len(uv) == len(mesh.vertices) and uv.min() >= 0 and uv.max() <= 1
        lines.extend("v %.6f %.6f %.6f" % tuple(v) for v in mesh.vertices)
        lines.extend("vt %.5f %.5f" % tuple(v) for v in uv)
        lines.extend("vn %.6f %.6f %.6f" % tuple(n) for n in mesh.vertex_normals)
        for face in mesh.faces + offset:
            lines.append("f " + " ".join(f"{i}/{i}/{i}" for i in face))
        total += len(mesh.faces)
        offset += len(mesh.vertices)
    assert total <= budget
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / (name + ".obj")
    path.write_text("\n".join(lines) + "\n", encoding="ascii")
    check = trimesh.load_mesh(path, process=False)
    assert len(check.faces) == total and check.is_volume
    print(name, total, "triangles", check.bounds.round(3).tolist())


if __name__ == "__main__":
    write("arch_mantle", collar(), 1504)
    write("arched_ribs", ribs(), 2576)

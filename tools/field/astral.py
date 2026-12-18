"""Bake four opaque view-model surfaces for the lesson's celestial astrolabe.

The pigment selector is stored in U and the inlay sweep coordinate in V.
Every band and facet is closed and checked before exporting a flat-normal OBJ.
"""

from math import pi, sin, cos, tau
from pathlib import Path
import numpy as np
import trimesh

DEST = Path(__file__).resolve().parents[2] / "assets/models/FieldAstral"
INK, BLUE, SILK, BRONZE, GOLD, LIGHT, ICE = 0.06, 0.22, 0.38, 0.54, 0.69, 0.83, 0.96
parts = []


def add(mesh, colour):
    if mesh.volume < 0:
        mesh.invert()
    assert mesh.is_volume and np.isfinite(mesh.vertices).all()
    parts.append((mesh, colour))


def hull(points, colour):
    add(trimesh.convex.convex_hull(np.asarray(points)), colour)


def crystal(p, size, colour):
    gem = trimesh.creation.icosphere(subdivisions=0)
    gem.apply_scale(size)
    add(gem.apply_translation(p), colour)


def facet(p, q, size, colour, taper=1.0, roll=0.0):
    along = np.subtract(q, p)
    n = along / np.linalg.norm(along)
    up = [0, 0, 1] if abs(n[2]) < 0.94 else [0, 1, 0]
    side = trimesh.unitize(np.cross(up, n))
    cross = np.cross(n, side)
    u = side * cos(roll) + cross * sin(roll)
    v = cross * cos(roll) - side * sin(roll)
    x, y = np.array(size) * 0.5
    bevel = min(x, y) * 0.43
    shape = [(x - bevel, y), (x, y - bevel), (x, bevel - y), (x - bevel, -y)]
    shape += [(-a, b) for a, b in reversed(shape)]
    hull(
        [
            center + k * (u * a + v * b)
            for center, k in [(p, 1), (q, taper)]
            for a, b in shape
        ],
        colour,
    )


def ring(center, radius, width, depth, colour, start=0, span=tau, steps=24):
    wrap = span == tau
    vertices, faces = [], []
    n = 4
    for i in range(steps + int(not wrap)):
        angle = start + span * i / steps
        ray = np.array([cos(angle), sin(angle), 0])
        for r, z in [
            (radius - width / 2, -depth / 2),
            (radius + width / 2, -depth / 2),
            (radius + width / 2, depth / 2),
            (radius - width / 2, depth / 2),
        ]:
            vertices.append(center + r * ray + np.array([0, 0, z]))
    for i in range(steps):
        left = i * n
        right = ((i + 1) % steps if wrap else i + 1) * n
        for j in range(n):
            a, b = left + j, left + (j + 1) % n
            c, d = right + j, right + (j + 1) % n
            faces.extend([(a, b, d), (a, d, c)])
    if not wrap:
        k = steps * n
        faces.extend([(0, 2, 1), (0, 3, 2), (k, k + 1, k + 2), (k, k + 2, k + 3)])
    add(trimesh.Trimesh(vertices, faces, process=False), colour)


def export(name):
    lines = ["# Field astrolabe", "o " + name, "s off"]
    n = 0
    for mesh, colour in parts:
        for tri, normal in zip(mesh.triangles, mesh.face_normals, strict=True):
            for point in tri:
                lines.append("v %.6f %.6f %.6f" % tuple(point))
                sweep = 0.28 - 0.68 * point[2] + 0.5 * point[1]
                lines.append("vt %.3f %.6f" % (colour, sweep))
            lines.append("vn %.5f %.5f %.5f" % tuple(normal))
            lines.append(
                "f " + " ".join(f"{i}/{i}/{n + 1}" for i in range(n * 3 + 1, n * 3 + 4))
            )
            n += 1
    DEST.mkdir(parents=True, exist_ok=True)
    (DEST / (name + ".obj")).write_text("\n".join(lines) + "\n", encoding="ascii")
    print(name, n, "triangles", len(parts), "pieces")
    parts.clear()
    return n


def reliquary():
    # Folded blue panels, bands and a tapering double lancet.
    facet((0, 0.046, 0.212), (0, 0.063, -0.294), (0.065, 0.094), INK, 1.2)
    facet((0, 0.02, 0.0), (0, -0.086, 0.021), (0.04, 0.047), INK, 0.86)
    facet((0, 0.061, 0.135), (0, 0.068, -0.245), (0.092, 0.092), BLUE, 1.06)
    for z in [0.111, 0.018, -0.151, -0.242]:
        facet((0, 0.063, z), (0, 0.063, z - 0.013), (0.102, 0.111), BRONZE)
        facet((0, 0.063, z), (0, 0.063, z - 0.004), (0.104, 0.114), GOLD)
    # A raised seam and paired diamond cuts are visible even when the arm is still.
    for s in [-1, 1]:
        facet(
            (s * 0.029, 0.105, 0.137), (s * 0.028, 0.112, -0.25), (0.018, 0.016), SILK
        )
        facet(
            (s * 0.039, 0.098, 0.133), (s * 0.04, 0.104, -0.245), (0.005, 0.008), GOLD
        )
        facet(
            (s * 0.015, 0.11, 0.135), (s * 0.007, 0.115, -0.136), (0.006, 0.003), BRONZE
        )
        for i in range(3):
            z = 0.088 - i * 0.024
            facet(
                (s * 0.008, 0.112, z),
                (s * 0.023, 0.111, z - 0.012),
                (0.009, 0.004),
                GOLD,
            )
        # The crown cradles the rotating sky without occluding its open centre.
        facet(
            (s * 0.038, 0.08, -0.087),
            (s * 0.063, 0.154, -0.118),
            (0.031, 0.018),
            BLUE,
            0.66,
        )
        facet(
            (s * 0.048, 0.092, -0.084),
            (s * 0.064, 0.17, -0.112),
            (0.012, 0.008),
            GOLD,
            0.53,
        )
        crystal([s * 0.062, 0.153, -0.11], [0.006, 0.009, 0.007], LIGHT)
        # Splayed forward prongs and a suspended inner light.
        facet(
            (s * 0.027, 0.074, -0.21),
            (s * 0.039, 0.085, -0.645),
            (0.043, 0.076),
            BLUE,
            0.66,
        )
        facet(
            (s * 0.03, 0.112, -0.238),
            (s * 0.044, 0.115, -0.646),
            (0.017, 0.014),
            SILK,
            0.68,
        )
        facet(
            (s * 0.015, 0.107, -0.236),
            (s * 0.028, 0.097, -0.65),
            (0.009, 0.011),
            LIGHT,
            0.64,
        )
        facet(
            (s * 0.04, 0.086, -0.63),
            (s * 0.025, 0.082, -0.785),
            (0.037, 0.072),
            BRONZE,
            0.07,
        )
    for i, z in enumerate([-0.268, -0.394, -0.523, -0.628]):
        radius = 0.062 - 0.003 * i
        center = (0, 0.081, z)
        ring(center, radius, 0.008, 0.017, BRONZE, steps=12)
        ring((0, 0.081, z + 0.01), radius, 0.006, 0.006, GOLD, steps=12)
        ring((0, 0.081, z + 0.014), radius - 0.009, 0.006, 0.006, LIGHT, steps=12)
    crystal([0, 0.084, -0.509], [0.022, 0.036, 0.302], ICE)
    return export("Reliquary")


def orrery():
    origin = (0, 0, 0)
    ring(origin, 0.051, 0.014, 0.017, BLUE, steps=32)
    ring((0, 0, 0.008), 0.0575, 0.0034, 0.007, GOLD, steps=32)
    ring((0, 0, 0.009), 0.0447, 0.0032, 0.006, BRONZE, steps=32)
    ring((0, 0, 0.011), 0.042, 0.0019, 0.003, LIGHT, steps=32)
    for i in range(4):
        start = i * pi / 2
        ring((0, 0, 0.009), 0.051, 0.0046, 0.003, BRONZE, start + 0.2, 1.17, 7)
        ring((0, 0, 0.011), 0.051, 0.0033, 0.002, GOLD, start + 0.48, 0.6, 4)
        ray = np.array([cos(start), sin(start), 0])
        crown = np.array([0, 0, 0.012])
        facet(crown + ray * 0.059, crown + ray * 0.030, (0.009, 0.006), GOLD, 0.1)
        crystal(crown + ray * 0.05 + [0, 0, 0.005], [0.005, 0.005, 0.005], LIGHT)
    return export("Orrery")


def star():
    # A diamond within a second off-axis orbit.
    crystal([0, 0, 0], [0.016, 0.029, 0.015], ICE)
    ring((0, 0, 0), 0.031, 0.0028, 0.004, GOLD, steps=16)
    for s in [-1, 1]:
        crystal([s * 0.030, 0, 0], [0.005, 0.005, 0.005], LIGHT)
    return export("Sapphire")


def cell():
    facet((0, 0.045, 0), (0, -0.068, 0), (0.072, 0.068), BLUE, 0.78)
    for y in [0.01, -0.044, -0.065]:
        facet(
            (0, y, 0),
            (0, y - 0.009, 0),
            (0.069, 0.07),
            BRONZE if y != -0.044 else LIGHT,
        )
    crystal([0, -0.018, 0.033], [0.009, 0.021, 0.009], LIGHT)
    return export("Casket")


if __name__ == "__main__":
    total = reliquary() + orrery() + star() + cell()
    assert total < 6200
    print(f"FIELD_ASTRAL_BAKE surfaces=4 triangles={total}")

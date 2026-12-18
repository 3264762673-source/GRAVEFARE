"""Build the Belfry lift in metres, one opaque surface for both drives and deck.

UV.x encodes the rigid group and finish on each solid. The moving cable ends
use a different group from the fixed fairleads. The shader consumes the live
mover transform, so opening the lift does not require another collision proxy.
"""

from math import atan2, cos, pi, sin
from pathlib import Path

import numpy as np
import trimesh

DEST = Path(__file__).resolve().parents[2] / "assets/client/field_hoist"
IRON, BRASS, GOLD, EMBER, SEAL, STEEL = range(6)
BASE, DRUM, CABLE, SPAN = range(4)
PARTS = []
CENTRE = 2.30
RADIUS = 0.45


def solid(mesh, group, colour):
    assert mesh.is_volume and mesh.area_faces.min() > 1e-9
    PARTS.append((mesh, 8 * group + colour))


def box(pos, size, group, colour, turn=0.0):
    shape = trimesh.creation.box(extents=size)
    if turn:
        shape.apply_transform(trimesh.transformations.rotation_matrix(turn, [0, 1, 0]))
    solid(shape.apply_translation(pos), group, colour)


def rim(x, y, z, radius, height, group, colour, steps=16, axle=False):
    shape = trimesh.creation.cylinder(radius=radius, height=height, sections=steps)
    axis = [0, 1, 0] if axle else [1, 0, 0]
    shape.apply_transform(trimesh.transformations.rotation_matrix(pi / 2, axis))
    solid(shape.apply_translation((x, y, z)), group, colour)


def segment(a, b, y, width, height, group, colour):
    a, b = np.array(a), np.array(b)
    x, z = (a + b) / 2
    dx, dz = b - a
    box(
        (x, y, z),
        (np.linalg.norm(b - a) + 0.004, height, width),
        group,
        colour,
        atan2(-dz, dx),
    )


def arc(x, y, radius, start, end, steps, width, height, group, colour):
    # A closed, faceted section with no internal faces or coincident rims.
    vertices, faces = [], []
    for j in range(steps + 1):
        theta = start + (end - start) * j / steps
        for delta, dy in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
            r = radius + delta * width / 2
            vertices.append((x + r * sin(theta), y + dy * height / 2, -r * cos(theta)))
        if j == 0:
            continue
        for k in range(4):
            p = (j - 1) * 4 + k
            q = (j - 1) * 4 + (k + 1) % 4
            faces.extend([(p, q, q + 4), (q + 4, p + 4, p)])
    n = 4 * steps
    faces.extend([(0, 2, 1), (0, 3, 2), (n, n + 1, n + 2), (n, n + 2, n + 3)])
    shape = trimesh.Trimesh(vertices=vertices, faces=faces, process=False)
    if shape.volume < 0:
        shape.invert()
    solid(shape, group, colour)


def winch(sign):
    x = sign * CENTRE
    # Socketed beams bridge both stone parapets, leaving the deck independent.
    box((x, -0.18, 0), (0.32, 0.35, 6.05), BASE, IRON)
    for side in (-1, 1):
        box((x + 0.145 * side, -0.045, 0), (0.05, 0.125, 5.92), BASE, BRASS)
        box((x, 0.027, side * 2.70), (0.51, 0.16, 0.55), BASE, BRASS)
        box((x, 0.137, side * 2.70), (0.255, 0.09, 0.29), BASE, GOLD)
        for n in range(3):
            box((x, 0.018, side * (1.86 + 0.17 * n)), (0.216, 0.045, 0.09), BASE, EMBER)
    rim(x, 0.057, 0, 0.60, 0.186, BASE, IRON)
    rim(x, 0.18, 0, 0.55, 0.082, DRUM, BRASS)
    rim(x, 0.40, 0, RADIUS, 0.375, DRUM, STEEL)
    rim(x, 0.64, 0, 0.564, 0.156, DRUM, BRASS, 24)
    rim(x, 0.724, 0, 0.423, 0.034, DRUM, IRON, 20)
    rim(x, 0.761, 0, 0.177, 0.11, DRUM, GOLD, 8)
    rim(x, 0.834, 0, 0.104, 0.044, BASE, STEEL, 6)
    # Interrupted enamel ring, with a single long pointer to show the rotation.
    for k in range(10):
        angle = k * pi / 5
        dx, dz = sin(angle), -cos(angle)
        box(
            (x + 0.60 * dx, 0.639, 0.60 * dz),
            (0.134, 0.126, 0.118),
            DRUM,
            GOLD if k % 2 == 0 else STEEL,
            -angle,
        )
    for k in range(3):
        a = k * 2 * pi / 3
        arc(x, 0.758, 0.345, a + 0.19, a + 1.89, 6, 0.094, 0.041, DRUM, EMBER)
        segment(
            (x, 0),
            (x + 0.49 * sin(a), -0.49 * cos(a)),
            0.762,
            0.075,
            0.047,
            DRUM,
            SEAL if k == 0 else GOLD,
        )
    for side in (-1, 1):
        # One cable leaves each tangent of the capstan and passes over a
        # horizontal fairlead. Its lower ring stays fastened to the deck lug.
        z = side * 1.54
        guide = x + side * sign * RADIUS
        box((x, 0.05, z), (1.13, 0.21, 0.26), BASE, IRON)
        box((guide, 0.138, z), (0.37, 0.33, 0.32), BASE, BRASS)
        rim(guide, 0.317, z, 0.139, 0.325, BASE, GOLD, 10, axle=True)
        box((guide, 0.45, z / 2), (0.076, 0.085, abs(z)), BASE, STEEL)
        attach_z = z + 0.139 * side
        cleat = 1.64 * sign
        box((1.525 * sign, -0.115, attach_z), (0.50, 0.16, 0.195), SPAN, GOLD)
        box((cleat, -0.054, attach_z), (0.183, 0.12, 0.155), SPAN, STEEL)
        # Rings remain horizontal when the endpoints separate. The end caps
        # terminate inside the fairlead and lug even with the deck tilted.
        shape = trimesh.creation.cylinder(radius=0.049, height=1, sections=6)
        shape.apply_transform(
            trimesh.transformations.rotation_matrix(pi / 2, [1, 0, 0])
        )
        v = shape.vertices.copy()
        top = v[:, 1] > 0
        v[:, 0] += np.where(top, guide, cleat)
        v[:, 1] = np.where(top, 0.317, -0.071)
        v[:, 2] += attach_z
        shape.vertices = v
        solid(shape, CABLE, STEEL)


def deck():
    # Flat inlay on the exposed iron. The rear and front chevrons both point
    # north, in the same direction as the travelling ignition front.
    for sign in (-1, 1):
        x = sign * 0.973
        box((x, 0.006, 0), (0.069, 0.012, 5.96), SPAN, BRASS)
        for j in range(-4, 5):
            box((x * 0.921, 0.012, 0.63 * j), (0.194, 0.012, 0.089), SPAN, GOLD)
            box((x, 0.016, 0.63 * j + 0.21), (0.078, 0.018, 0.305), SPAN, EMBER)
        angle = pi / 2 * sign
        arc(
            0, 0.009, 0.692, angle - 1.236, angle + 1.236, 10, 0.143, 0.016, SPAN, BRASS
        )
        arc(0, 0.021, 0.653, angle - 1.200, angle + 1.200, 10, 0.06, 0.013, SPAN, EMBER)
        for z in (-1.98, -1.43, 1.48, 2.03):
            segment(
                (sign * 0.462, z + 0.16),
                (0, z - 0.16),
                0.012,
                0.108,
                0.018,
                SPAN,
                EMBER,
            )
        for side in (-1, 1):
            segment(
                (0, side * 0.529), (sign * 0.273, 0), 0.014, 0.082, 0.02, SPAN, GOLD
            )
            box(
                (sign * 0.69, 0.023, side * 0.986),
                (0.155, 0.025, 0.155),
                SPAN,
                BRASS,
                pi / 4,
            )
    box((0, 0.021, 0), (0.206, 0.026, 0.206), SPAN, SEAL, pi / 4)


def bake():
    mesh = trimesh.util.concatenate([m for m, _ in PARTS])
    assert mesh.is_volume and np.all(np.isfinite(mesh.vertices))
    assert len(mesh.faces) < 3400
    DEST.mkdir(exist_ok=True, parents=True)
    target = DEST / "capstans.obj"
    with target.open("w", encoding="ascii") as out:
        out.write("o Capstans\n")
        for p in mesh.vertices:
            out.write("v %.6f %.6f %.6f\n" % tuple(p))
        for i in range(32):
            out.write(f"vt {(i + 0.5) / 32:.6f} 0.5\n")
        for n in mesh.face_normals:
            out.write("vn %.6f %.6f %.6f\n" % tuple(n))
        face = 0
        for solid_mesh, key in PARTS:
            for _ in solid_mesh.faces:
                tri = mesh.faces[face]
                face += 1
                out.write(
                    "f " + " ".join(f"{i + 1}/{key + 1}/{face}" for i in tri) + "\n"
                )
    copy = trimesh.load_mesh(target, process=False)
    assert np.allclose(copy.bounds, mesh.bounds, atol=1e-6)
    assert copy.faces.shape == mesh.faces.shape
    print("FIELD_HOIST_MESH", len(copy.faces), copy.bounds.round(3).tolist())


if __name__ == "__main__":
    for side in (-1, 1):
        winch(side)
    deck()
    bake()

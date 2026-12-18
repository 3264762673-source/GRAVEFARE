"""Generate the disconnected and conducting variants of the Belfry copper dial.

Run with NumPy and trimesh installed. Local XY, face toward +Z. Units are metres.
"""

from pathlib import Path

import numpy as np
import trimesh

DEST = Path(__file__).resolve().parents[2] / "assets/models/FieldBrass"
# Radius and height of a turned brass section, in millimetres. The recessed
# conductor has a lip on both sides, with a separate step on the inner edge.
PROFILE = (
    np.array(
        [
            (494, 0),
            (499, 4),
            (500, 8),
            (500, 36),
            (498, 44),
            (489, 55),
            (482, 59),
            (430, 59),
            (424, 56),
            (419, 48),
            (415, 38),
            (370, 38),
            (367, 51),
            (362, 57),
            (357, 59),
            (330, 59),
            (323, 56),
            (313, 45),
            (310, 39),
            (310, 6),
            (316, 0),
        ]
    )
    * 0.001
)
STEPS = 96


def cap_faces():
    # Fan each shoulder from its own back edge, then bridge under the rail.
    outer, inner = np.flatnonzero(np.isclose(PROFILE[:, 1], 0.038))
    last = len(PROFILE) - 1
    faces = [(0, i, i + 1) for i in range(1, outer)]
    faces.extend(((0, outer, inner), (0, inner, last)))
    faces.extend((last, i, i + 1) for i in range(inner, last - 1))
    a, b, c = PROFILE[faces].transpose(1, 0, 2)
    assert np.all(np.linalg.det(np.stack((b - a, c - a), axis=1)) > 0)
    return faces


def fastener(angle):
    # A round seat transitions into a hex head with clipped corners. Pair
    # vertices across the corner so the tiny bevels catch a separate glint.
    seat = np.arange(12) * 30 - 15
    head = np.repeat(np.arange(6) * 60, 2) + np.tile([-5, 5], 6)
    rings = (
        (23, 58, seat),
        (24, 59.5, seat),
        (22, 61, seat),
        (18, 61, head),
        (18, 66.5, head),
        (15, 69, head),
        (8, 69, head),
        (6, 67.5, head),
        (6, 64, head),
    )
    points = [(0, 0, 58), (0, 0, 64)]
    faces = []
    for radius, z, degrees in rings:
        start = len(points)
        for i, theta in enumerate(np.deg2rad(degrees) + angle):
            points.append((radius * np.cos(theta), radius * np.sin(theta), z))
            a, b = start + i, start + (i + 1) % 12
            if start == 2:
                faces.append((0, b, a))
            else:
                faces.extend(((a - 12, b - 12, b), (a - 12, b, a)))
    faces.extend((1, start + i, start + (i + 1) % 12) for i in range(12))
    pin = trimesh.Trimesh(vertices=np.array(points) * 0.001, faces=faces, process=False)
    pin.apply_translation([0.455 * np.cos(angle), 0.455 * np.sin(angle), 0])
    return pin


def arc_steps(closed):
    return STEPS if closed else STEPS * 5 // 6


def build(closed):
    segments = arc_steps(closed)
    points = []
    faces = []
    width = len(PROFILE)
    for step in range(segments + (not closed)):
        angle = np.deg2rad(120 + 360 * step / STEPS)
        points.extend((r * np.cos(angle), r * np.sin(angle), z) for r, z in PROFILE)
    for step in range(segments):
        here = step * width
        there = (step + 1) * width % len(points)
        for i in range(width):
            j = (i + 1) % width
            faces.extend(
                ((here + i, there + i, there + j), (here + i, there + j, here + j))
            )
    if not closed:
        faces.extend(cap_faces())
        faces.extend(
            tuple(segments * width + i for i in reversed(tri)) for tri in cap_faces()
        )
    mesh = trimesh.Trimesh(vertices=points, faces=faces, process=False)
    parts = [mesh]
    for degrees in [0, 52.5, 127.5, 180, 225, 270, 315]:
        parts.append(fastener(np.deg2rad(degrees)))
    mesh = trimesh.util.concatenate(parts)
    assert mesh.is_volume and mesh.is_winding_consistent
    assert np.isclose(np.ptp(mesh.vertices[:, 0]), 1.0)
    assert np.allclose(mesh.bounds[:, 2], [0, 0.069])
    assert mesh.area_faces.min() > 1e-7
    assert np.linalg.norm(mesh.vertices[:, :2], axis=1).max() < 0.500001
    assert np.linalg.norm(mesh.vertices[:, :2], axis=1).min() > 0.309999
    return mesh


def corner_normals(mesh, closed):
    # Smooth highlights around the turn, preserving the hard break at each
    # change in slope. The cut faces and all fastener facets stay flat.
    normals = np.repeat(mesh.face_normals[:, None], 3, axis=1)
    count = arc_steps(closed) * len(PROFILE) * 2
    xy = mesh.triangles[:count, :, :2]
    radial = xy / np.linalg.norm(xy, axis=2, keepdims=True)
    slope = np.roll(PROFILE, -1, axis=0) - PROFILE
    slope /= np.linalg.norm(slope, axis=1, keepdims=True)
    dr, dz = np.tile(np.repeat(slope, 2, axis=0), (arc_steps(closed), 1)).T
    normals[:count, :, :2] = radial * dz[:, None, None]
    normals[:count, :, 2] = -dr[:, None]
    assert np.all((normals * mesh.face_normals[:, None]).sum(axis=2) > 0.999)
    unique, indices = np.unique(
        normals.reshape(-1, 3).round(7), axis=0, return_inverse=True
    )
    return unique, indices.reshape(-1, 3)


def write_mesh(closed):
    mesh = build(closed)
    normals, indices = corner_normals(mesh, closed)
    path = DEST / ("joined.obj" if closed else "split.obj")
    # One opaque surface for the entire prop.
    with path.open("w", encoding="ascii") as f:
        f.write("o CopperDial\n")
        for p in mesh.vertices:
            f.write("v %.7f %.7f %.7f\n" % tuple(p))
        for n in normals:
            f.write("vn %.7f %.7f %.7f\n" % tuple(n))
        for face, refs in zip(mesh.faces, indices):
            corners = (f"{v + 1}//{n + 1}" for v, n in zip(face, refs))
            f.write("f " + " ".join(corners) + "\n")
    restored = trimesh.load_mesh(path)
    restored.merge_vertices(merge_norm=True)
    assert restored.is_volume and np.isclose(restored.volume, mesh.volume)
    # Verify the disconnected gap and the front of both conductor faces.
    section = restored.triangles_center
    rail = np.abs(np.linalg.norm(section[:, :2], axis=1) - 0.392) < 0.019
    face = np.isclose(section[:, 2], 0.038)
    assert np.count_nonzero(rail & face) == 2 * arc_steps(closed)
    assert np.all(restored.face_normals[rail & face, 2] > 0.999)
    assert np.any(rail & face & (section[:, 1] > 0.365)) == closed
    print(path.name, len(mesh.faces), "triangles", restored.bounds.tolist())


if __name__ == "__main__":
    DEST.mkdir(exist_ok=True, parents=True)
    write_mesh(False)
    write_mesh(True)

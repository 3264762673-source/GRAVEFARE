"""Bake original brass trim in metres, one opaque surface per moving assembly."""

from pathlib import Path
from math import pi

import numpy as np
import trimesh

DEST = Path(__file__).resolve().parents[2] / "assets/models/FieldSanctum"
STEEL, BRONZE, WIRE, BLUE, SKY, LIGHT = range(6)
parts = []


def add(shape, pos, finish, angle=0.0):
    if angle != 0.0:
        shape.apply_transform(trimesh.transformations.rotation_matrix(angle, [0, 0, 1]))
    shape.apply_translation(pos)
    assert shape.is_volume
    parts.append((shape, finish))


def box(pos, size, finish, angle=0):
    add(trimesh.creation.box(extents=size), pos, finish, angle)


def ridge(a, b, z, width, depth, finish):
    a, b = np.array(a), np.array(b)
    m = (a + b) * 0.5
    box(
        (*m, z),
        (np.linalg.norm(b - a) + 0.007, width, depth),
        finish,
        np.arctan2(*(b - a)[::-1]),
    )


def lancet(x, bottom, spring, top, half_width, z):
    # Pair of pointed arches rising from the same spring line.
    for side in (-1, 1):
        start = (x + side * half_width, bottom)
        ridge(start, (start[0], spring), z, 0.058, 0.105, BRONZE)
        prev = np.array([start[0], spring])
        for i in range(1, 8):
            t = i / 7
            p = np.array(
                [x + side * half_width * (1 - t**2), spring + (top - spring) * t]
            )
            ridge(prev, p, z, 0.058, 0.105, BRONZE)
            prev = p
    for i in range(9):
        t = (i - 4) / 4.5
        height = spring - bottom + (top - spring) * (1 - abs(t)) ** 0.5
        col = [BLUE, SKY, BLUE, SKY, LIGHT][4 - abs(i - 4)]
        box(
            (x + t * half_width, bottom + height / 2, z - 0.02),
            (half_width / 4.5 * 0.88, height, 0.028),
            col,
        )
    for side in (-1, 1):
        ridge(
            (x + side * half_width, spring),
            (x, spring - 0.43),
            z + 0.005,
            0.04,
            0.06,
            STEEL,
        )
        ridge(
            (x + side * half_width, spring),
            (x, spring + 0.44),
            z + 0.005,
            0.04,
            0.06,
            STEEL,
        )
    box((x, spring, z + 0.028), (0.146, 0.146, 0.05), BRONZE, pi / 4)


def bake(name):
    mesh = trimesh.util.concatenate([m for m, _ in parts])
    assert mesh.is_volume and mesh.area_faces.min() > 1e-8
    dest = DEST / f"{name}.obj"
    with dest.open("w", encoding="ascii") as f:
        f.write(f"o {name}\n")
        for p in mesh.vertices:
            f.write("v %.6f %.6f %.6f\n" % tuple(p))
        for i in range(6):
            f.write(f"vt {(i + 0.5) / 6:.6f} 0.5\n")
        for n in mesh.face_normals:
            f.write("vn %.6f %.6f %.6f\n" % tuple(n))
        index = 0
        for m, finish in parts:
            for _ in m.faces:
                face = mesh.faces[index]
                index += 1
                f.write(
                    "f "
                    + " ".join(f"{i + 1}/{finish + 1}/{index}" for i in face)
                    + "\n"
                )
    loaded = trimesh.load_mesh(dest, process=False)
    assert np.allclose(mesh.bounds, loaded.bounds, atol=1e-6)
    assert loaded.faces.shape == mesh.faces.shape
    print(name, len(mesh.faces), mesh.bounds.round(3).tolist())
    parts.clear()


def sanctuary():
    # Local origin under the bell. Glass behind the swinging bronze body, above the exit.
    box((0, 4.56, -1.39), (5.5, 1.90, 0.08), STEEL)
    for x in [-1.93, -0.95, 0, 0.95, 1.93]:
        lancet(x, 3.68, 4.34, 5.40 - 0.14 * abs(x), 0.43, -1.314)
    for side in [-1, 1]:
        x = side * 3.1
        for y in [0.55, 3.45, 4.95, 5.23]:
            box((x, y, 0), (0.505, 0.112, 0.505), BRONZE)
        box((x, 2.03, 0.228), (0.195, 2.92, 0.045), STEEL)
        box((x, 2.05, 0.257), (0.027, 2.65, 0.025), BRONZE)
        box((x, 2.68, 0.27), (0.16, 0.16, 0.04), WIRE, pi / 4)
        # A swept brace projects in front of the bearing, clear of the bell.
        for i in range(7):

            def point(t):
                return side * (3.1 - 2.30 * t * t), 3.13 + 1.87 * (2 * t - t * t)

            a, b = point(i / 7), point((i + 1) / 7)
            ridge(a, b, 0.27, 0.143, 0.108, STEEL)
            ridge(a, b, 0.333, 0.039, 0.035, BRONZE)
        for j in range(3):
            box(
                (side * (0.96 + 0.25 * j), 5.10, 0.255),
                (0.128, 0.128, 0.053),
                WIRE,
                pi / 4,
            )
    for y in [4.91, 5.25]:
        box((0, y, 0.285), (6.66, 0.045, 0.05), BRONZE)
    bake("choir")


def altar():
    # Origin at the tilted screen plane. The central icon stays unobstructed.
    for side in [-1, 1]:
        x = side * 1.005
        box((x, 0, 0.073), (0.093, 1.2, 0.063), BRONZE)
        for y in [-0.55, 0.55]:
            box((x, y, 0.113), (0.125, 0.125, 0.044), STEEL, pi / 4)
        for j in range(3):
            xx = side * (0.64 + j * 0.104)
            h = 0.48 - j * 0.13
            box((xx, 0, 0.066), (0.041, h, 0.019), WIRE)
        box((0, side * 0.588, 0.065), (1.95, 0.038, 0.044), BRONZE)
    bake("altar")


def gate():
    # Local origin on the centre band of the moving leaf.
    for side in [-1, 1]:
        for y in [-1, 1]:
            ridge(
                (side * 1.28, y * 1.44),
                (side * 0.31, y * 0.31),
                0.20,
                0.11,
                0.068,
                STEEL,
            )
            ridge(
                (side * 1.28, y * 1.44),
                (side * 0.31, y * 0.31),
                0.239,
                0.027,
                0.02,
                BRONZE,
            )
            box((side * 0.78, y * 0.78, 0.243), (0.12, 0.12, 0.046), WIRE, pi / 4)
        box((side * 1.308, 0, 0.185), (0.129, 3.1, 0.047), BRONZE)
        for i in range(-2, 3):
            box((side * 1.308, i * 0.56, 0.221), (0.088, 0.088, 0.025), STEEL, pi / 4)
    add(
        trimesh.creation.cylinder(radius=0.63, height=0.088, sections=32),
        (0, 0, 0.227),
        STEEL,
    )
    for y in [-0.092, 0.092]:
        ridge((-0.19, y - 0.066), (0, y + 0.066), 0.281, 0.046, 0.017, WIRE)
        ridge((0, y + 0.066), (0.19, y - 0.066), 0.281, 0.046, 0.017, WIRE)
    bake("gate")


def span():
    for side in [-1, 1]:
        x = side * 1.38
        box((x, 0.919, 0), (0.24, 0.044, 5.98), BRONZE)
        box((x, 0.952, 0), (0.064, 0.027, 5.96), WIRE)
        box((side * 1.231, 0.604, 0), (0.065, 0.054, 5.98), BRONZE)
        for j in range(-3, 4):
            box((x, 0.49, 0.91 * j), (0.28, 0.92, 0.085), STEEL)
            box((x, 0.962, 0.91 * j), (0.153, 0.037, 0.109), BRONZE)
        box((side * 1.11, 0.009, 0), (0.066, 0.019, 5.98), WIRE)
    bake("span")
    for side in [-1, 1]:
        x = side * 1.8
        for j in [-1, 1]:
            z = j * 3.2
            box((x, 1.595, z), (0.64, 0.105, 0.643), STEEL)
            box((x, 1.661, z), (0.498, 0.051, 0.50), BRONZE)
            box((x, 1.29, z), (0.63, 0.109, 0.639), WIRE)
            box((x, 1.157, z), (0.63, 0.05, 0.625), BRONZE)
            box((x, 1.689, z), (0.27, 0.035, 0.27), WIRE)
            box((side * 1.11, 0.028, j * 4.05), (0.068, 0.016, 2.085), WIRE)
            for k in range(4):
                box(
                    (side * 1.24, 0.028, j * (3.21 + k * 0.24)),
                    (0.16, 0.016, 0.068),
                    BRONZE,
                )
    bake("banks")


if __name__ == "__main__":
    DEST.mkdir(exist_ok=True, parents=True)
    sanctuary()
    altar()
    gate()
    span()

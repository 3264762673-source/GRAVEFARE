"""Build two single-surface metal fittings in the HD actor's local bone frames.

Use centimetres in bind pose. The GLB's inverse binds carry the scale and the
non-axis-aligned rest orientation of each attachment. No weights or animation
are altered. UV.x encodes blue steel, brushed copper, gold or signal glass.
"""

import json
import struct
from math import cos, radians, sin
from pathlib import Path

import numpy as np
import trimesh

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "assets/models"
SOURCE = BASE / "V2-MARINE-HD/V2-MARINE-HD--33a2ae8d/V2-MARINE-HD--33a2ae8d.glb"
DEST = BASE / "FieldRegalia"
STEEL, OXIDE, GOLD, GLASS = 0.07, 0.35, 0.65, 0.96
parts = []


def get_bind(name):
    data = SOURCE.read_bytes()
    end = 20 + struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:end])
    rig = doc["skins"][0]
    slot = [doc["nodes"][j]["name"] for j in rig["joints"]].index(name)
    acc = doc["accessors"][rig["inverseBindMatrices"]]
    assert acc["componentType"] == 5126 and acc["type"] == "MAT4"
    view = doc["bufferViews"][acc["bufferView"]]
    start = end + 8 + acc.get("byteOffset", 0) + view.get("byteOffset", 0)
    start += slot * view.get("byteStride", 64)
    bind = np.frombuffer(data, dtype="<f4", offset=start, count=16).reshape(4, 4).T
    return bind @ np.diag([0.01, 0.01, 0.01, 1.0])


def add(mesh, paint):
    assert mesh.is_volume and np.isfinite(mesh.vertices).all()
    parts.append((mesh, paint))


def rail(p, q, width, depth, paint):
    # Keep the widest face parallel to the original plate.
    x = trimesh.unitize(np.subtract(q, p))
    y = trimesh.unitize(np.cross([0.0, 0.0, 1.0], x))
    frame = np.eye(4)
    frame[:3, :3] = np.stack([x, y, np.cross(x, y)], axis=1)
    frame[:3, 3] = np.add(p, q) * 0.5
    # Two sloped lips carry glints across the rails on the moving camera.
    length = np.linalg.norm(np.subtract(q, p)) * 0.5 + 0.09
    h, z = width * 0.5, depth * 0.5
    cut = 0.52 * min(h, z)
    profile = [
        (-h, -z),
        (h, -z),
        (h, z - cut),
        (h - cut, z),
        (-h + cut, z),
        (-h, z - cut),
    ]
    points = [(u, v, w) for u in (-length, length) for v, w in profile]
    add(trimesh.convex.convex_hull(np.array(points)).apply_transform(frame), paint)


def stud(p, radius, paint):
    add(
        trimesh.creation.icosphere(subdivisions=1, radius=radius).apply_translation(p),
        paint,
    )


def bake(bone, title):
    transform = get_bind(bone)
    lines = ["# Iron Oath", "o " + title, "s off"]
    count = 0
    for part, paint in parts:
        part.apply_transform(transform)
        # Split the normals only where the facet adjoins a different plane.
        for triangle, normal in zip(part.triangles, part.face_normals, strict=True):
            for point in triangle:
                lines.append("v %.6f %.6f %.6f" % tuple(point))
            lines.append("vt %.3f 0.5" % paint)
            lines.append("vn %.6f %.6f %.6f" % tuple(normal))
            lines.append(
                "f "
                + " ".join(
                    f"{3 * count + j}/{count + 1}/{count + 1}" for j in range(1, 4)
                )
            )
            count += 1
    assert 100 < count < 2600
    DEST.mkdir(parents=True, exist_ok=True)
    (DEST / (title + ".obj")).write_text("\n".join(lines) + "\n", encoding="ascii")
    print(f"{title} bone={bone} triangles={count} fittings={len(parts)}")
    parts.clear()


def visor():
    # The brow sweeps up from the nose toward the temples. The open break in
    # the light reveals which way the actor looks in three-quarter profile.
    for sign in (-1, 1):
        shape = [
            (0.1, 156.85, 25.3),
            (5.7, 157.83, 23.65),
            (9.15, 158.56, 18.3),
            (11.82, 158.85, 9.3),
        ]
        for i, (a, b) in enumerate(zip(shape, shape[1:])):
            x, y, z = a
            u, v, w = b
            x, u = sign * x, sign * u
            rail((x, y, z - 0.25), (u, v, w - 0.25), 3.45, 1.55, STEEL)
            if i < 2:
                rail(
                    (x + sign * (0.78 if i == 0 else 0.0), y, z + 0.78),
                    (u, v, w + 0.76),
                    1.45,
                    0.68,
                    GLASS,
                )
            rail((x, y + 1.33, z + 0.65), (u, v + 1.33, w + 0.65), 0.56, 0.64, GOLD)
        stud((11.4 * sign, 158.64, 14.3), 1.38, OXIDE)
        stud((12.36 * sign, 158.64, 14.3), 0.66, GOLD)
        rail((0, 157.1, 26.0), (1.25 * sign, 159.2, 25.7), 0.92, 0.88, OXIDE)
    rail((0, 159.2, 25.5), (0, 163.2, 23.5), 1.62, 1.15, OXIDE)
    rail((0, 163.2, 23.5), (0, 166.9, 19.7), 1.86, 1.25, GOLD)
    rail((0, 166.9, 19.7), (0, 168.6, 13.1), 1.75, 0.88, GOLD)
    bake("Head", "Lantern")


def heraldry():
    def surface(x, y, lift=0):
        return (x, y, 32.72 - 0.29 * (y - 135) - 0.023 * x * x + lift)

    # Broken clock ring around the bell needle. One long bar and two short
    # bars carry the same language as the sleeve and the objective markers.
    for sign in [-1, 1]:
        for row in range(3):
            p = surface(sign * (4.8 - row * 0.22), 136.5 - 2.7 * row)
            q = surface(sign * (14.8 - 2.0 * row), 140.8 - 3.52 * row)
            rail(p, q, 2.42, 2.1, STEEL)
            rail(
                np.add(p, [0, 0, 1.2]),
                np.add(q, [0, 0, 1.2]),
                1.08,
                0.72,
                GOLD if row == 0 else OXIDE,
            )
        for step in range(10):
            a, b = radians(17 + step * 14.6), radians(32 + step * 14.6)

            def arc(angle):
                return surface(
                    sign * 5.55 * sin(angle), 135.0 + 5.55 * cos(angle), 1.48
                )

            rail(arc(a), arc(b), 1.14, 1.1, GOLD)
        rail(surface(0, 138.9, 1.7), surface(sign * 2.68, 135, 1.7), 1.0, 1.3, OXIDE)
        rail(surface(0, 127.1, 1.7), surface(sign * 2.68, 135, 1.7), 1.0, 1.3, GOLD)
    hub = trimesh.creation.cylinder(radius=5.65, height=2.95, sections=24)
    hub.apply_transform(
        trimesh.transformations.rotation_matrix(radians(-16.2), [1, 0, 0])
    )
    add(hub.apply_translation(surface(0, 135, -0.28)), STEEL)
    rail(surface(0, 133.3, 1.88), surface(0, 141.9, 1.88), 1.34, 1.2, GOLD)
    stud(surface(0, 135, 2.4), 1.38, GLASS)
    bake("Spine01", "Belltower")


if __name__ == "__main__":
    visor()
    heraldry()
    print("FIELD_REGALIA_RESULT surfaces=2")

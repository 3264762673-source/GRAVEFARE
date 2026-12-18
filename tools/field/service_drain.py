"""Bake the drain grates for the rear yard of First Light.

Run python3 -B tools/field/service_drain.py, then --attach once.
Use --check to compare the assembly and the three indexed mesh levels.
"""
from __future__ import annotations

import argparse
import re
import struct
from pathlib import Path

if __package__:
    from .line_fittings import BRONZE, GLAZE, INK, IRON, ROOT, SALT, Mesh, packet
else:
    from line_fittings import BRONZE, GLAZE, INK, IRON, ROOT, SALT, Mesh, packet

SCENE = Path(__file__).resolve().parents[2] / "game/greyline/dawn/FieldDawn.tscn"
MODEL = ROOT / "ServiceGrate.tres"


def skin(m, x0, x1, y0, y1, z, finish, ao):
    m.face([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], finish, ao)


def grate(grade):
    """Louvres sit on two inlaid rails with a dark sump visible between them.
    Positive Z points up in the assembly. The highest bolt is under 32 mm.
    """
    m = Mesh()
    skin(m, -0.498, 0.498, -0.228, 0.228, 0.006, INK, 0.28)
    if not grade:
        for y in (-0.19, 0.19):
            skin(m, -0.496, 0.496, y - 0.030, y + 0.030, 0.018, BRONZE, 0.78)
        for i in range(5):
            x = (i - 2) * 0.19
            skin(m, x - 0.046, x + 0.046, -0.158, 0.158, 0.014, IRON, 0.66)
        return m

    # Fold the long edges down into the existing paving. There are no
    # backfaces or horizontal coplanar layers between neighbouring shoes.
    for side in (-1, 1):
        y = side * 0.187
        if grade == 2:
            m.plate(0, y, 0.012, 0.994, 0.072, 0.020, BRONZE, 0.008,
                    rim=IRON, rear=False, ao=0.91)
            for x in (-0.411, 0.411):
                m.stud(x, y, 0.0215, 0.014, SALT, sides=6)
            skin(m, -0.337, 0.337, y - 0.005, y + 0.005, 0.023, GLAZE, 0.77)
        else:
            skin(m, -0.497, 0.497, y - 0.036, y + 0.036, 0.021, BRONZE, 0.80)
        x = side * 0.468
        skin(m, x - 0.026, x + 0.026, -0.147, 0.147, 0.017, SALT, 0.69)

    for i in range(8):
        x = (i - 3.5) * 0.109
        # Each fin has a narrow worn ridge, a dark vertical fold and a
        # broader cold front. Slant them toward the collector.
        ridge = [(-0.037, 0.007, 0.35), (-0.031, 0.021, 0.77),
                 (-0.019, 0.024, 1.0), (0.026, 0.019, 0.76), (0.031, 0.007, 0.33)]
        paint = (GLAZE, SALT, IRON, INK)
        if grade == 1:
            ridge = [ridge[0], ridge[2], ridge[-1]]
            paint = (IRON, IRON)
        for j, finish in enumerate(paint):
            a, h, o = ridge[j]
            b, k, q = ridge[j + 1]
            m.face([(x + a - 0.021, -0.153, h), (x + b - 0.021, -0.153, k),
                    (x + b + 0.021, 0.153, k), (x + a + 0.021, 0.153, h)],
                   finish, [o * 0.85, q, q * 0.91, o])
    return m


def bake():
    levels = [grate(grade) for grade in (2, 1, 0)]
    tris = [len(m.indices) // 3 for m in levels]
    assert 200 >= tris[0] > tris[1] > tris[2] > 0
    for m in levels:
        assert all(abs(x) < 0.50 and abs(y) < 0.23 and 0 < z < 0.032 for x, y, z in m.points)
    base = levels[0]
    lods = []
    for cutoff, m in zip((0.024, 0.066), levels[1:]):
        offset = len(base.points)
        base.points.extend(m.points)
        base.bases += m.bases
        base.attributes += m.attributes
        data = struct.pack(f"<{len(m.indices)}H", *(v + offset for v in m.indices))
        lods.append(f'{cutoff}, PackedByteArray("{packet(data)}")')
    body = base.text().replace('"primitive": 3', '"lods": [' + ', '.join(lods) + '],\n"primitive": 3')
    return body.encode(), tris


def placement():
    rows = []
    for count, z in ((12, 22.54), (13, 29.34)):
        for i in range(count):
            rows.append((1, 0, 0, 8.88 + i, 0, 0, 1, 0, 0, -1, 0, z))
    for i in range(7):
        rows.append((0, 1, 0, 21.12, 0, 0, 1, 0, 1, 0, 0, 22.52 + i))
    return rows


def attach(scene):
    material = re.search(r'path="res://assets/client/greyline/fittings/Livery.tres" id="(\w+)"', scene)
    if not material:
        raise ValueError("Missing station livery")
    rows = placement()
    buffer = ", ".join(f"{n:.6g}" for row in rows for n in row)
    decl = ('[ext_resource type="ArrayMesh" path="res://assets/client/greyline/fittings/ServiceGrate.tres" '
            'id="82_service_grate"]\n\n')
    batch = ('[sub_resource type="MultiMesh" id="ServiceGrate"]\n'
             'transform_format = 1\n'
             f'instance_count = {len(rows)}\n'
             'mesh = ExtResource("82_service_grate")\n'
             f'buffer = PackedFloat32Array({buffer})\n\n')
    node = ('[node name="Grates" type="MultiMeshInstance3D" '
            'parent="Generated/Navigation/Geometry/Ground/ServiceYard" groups=["scene_surface_exempt"]]\n'
            'position = Vector3(-15, 0.2, -26)\n'
            'cast_shadow = 0\ngi_mode = 0\n'
            'visibility_range_end = 26.0\nvisibility_range_end_margin = 1.5\n'
            f'material_override = ExtResource("{material[1]}")\n'
            'multimesh = SubResource("ServiceGrate")\n\n')
    if "82_service_grate" in scene:
        if not all(scene.count(s) == 1 for s in (decl, batch, node)):
            raise ValueError("Different grate assembly already present")
        return scene
    i = scene.index("[sub_resource ")
    j = scene.index('[node name="MoatWallN"')
    return scene[:i] + decl + batch + scene[i:j] + node + scene[j:]


def main():
    cli = argparse.ArgumentParser()
    mode = cli.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = cli.parse_args()
    data, tris = bake()
    if args.check or args.attach:
        if MODEL.read_bytes() != data:
            raise SystemExit("Rebuild ServiceGrate.tres")
        old = SCENE.read_text()
        new = attach(old)
        if attach(new) != new:
            raise SystemExit("Unstable attachment")
        if new != old:
            if args.check:
                raise SystemExit("Missing service grates")
            SCENE.write_text(new)
    elif not MODEL.exists() or data != MODEL.read_bytes():
        MODEL.write_bytes(data)
    print(f"SERVICE_DRAIN_RESULT count={len(placement())} triangles={tris} bytes={len(data)} failures=0")


if __name__ == "__main__":
    main()

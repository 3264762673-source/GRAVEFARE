"""Bake the seven return columns between the east intake fan bays.

    python3 -B tools/field/draft_column.py
    python3 -B tools/field/draft_column.py --preview
    python3 -B tools/field/draft_column.py --attach
    python3 -B tools/field/draft_column.py --check

All seven stations use one static MultiMesh, leaving the active window
drive, original gate warning and the patina seeds on PowerHall untouched.
In column-local metres X runs along the wall and Z faces the platform.
"""

from __future__ import annotations

import argparse
import difflib
import re
import struct

if __package__:
    from .draft_guard import HALL, SCENE
    from .draft_room import skin
    from .line_fittings import packet
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
    from .yard_crate import normal
else:
    from draft_guard import HALL, SCENE
    from draft_room import skin
    from line_fittings import packet
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit
    from yard_crate import normal


ROWS = (-18, -11, -1, 4, 9, 19, 24)
CLAMPS = (1.181, 5.618, 8.265)
RID = "80_draft_column"
ASSET = ROOT / "DraftColumn.tres"


def flank(grade):
    """One half of the continuous folded casing. Its rolled copper ribs
    meet the bronze gussets below the old transom and its porcelain knob.
    """
    if grade == 2:
        return (
            (0.000, 0.256, INK, 0.57),
            (0.091, 0.256, INK, 0.76),
            (0.115, 0.293, TEAL, 0.93),
            (0.132, 0.293, GLAZE, 0.87),
            (0.135, 0.343, IRON, 0.59),
            (0.159, 0.385, BRONZE, 0.79),
            (0.195, 0.404, BRONZE, 1.03),
            (0.241, 0.404, BRONZE, 1.09),
            (0.272, 0.383, BRONZE, 0.93),
            (0.295, 0.336, IRON, 0.84),
            (0.296, 0.319, IRON, 0.63),
            (0.317, 0.319, TEAL, 0.98),
            (0.339, 0.280, IRON, 0.87),
            (0.339, -0.006, TEAL, 0.42),
        )
    if grade:
        return (
            (0.000, 0.256, INK, 0.56),
            (0.117, 0.256, INK, 0.76),
            (0.161, 0.395, IRON, 0.85),
            (0.267, 0.395, BRONZE, 1.00),
            (0.339, 0.267, IRON, 0.83),
            (0.339, -0.006, TEAL, 0.44),
        )
    return (
        (0.000, 0.376, INK, 0.62),
        (0.148, 0.376, INK, 0.79),
        (0.322, 0.376, BRONZE, 0.88),
        (0.322, -0.006, IRON, 0.61),
    )


def shaft(m, grade):
    row = flank(grade)
    for side in (-1, 1):
        for a, b in zip(row, row[1:]):
            points = [(side * u[0], y, u[1]) for u, y in ((a, 0.145), (b, 0.145), (b, 8.260), (a, 8.260))]
            if side < 0:
                points = [points[i] for i in (3, 2, 1, 0)]
            m.face(points, b[2], (a[3], b[3], b[3], a[3]))


def sill(m, grade):
    """A shoe carries both the post and the ends of the two vertical
    copper ribs. The cap covers the ends of the old strip stock.
    """
    if grade == 0:
        skin(m, 0, 0.162, 0.827, 0.324, 0.477, 0, IRON, 0)
        return
    m.plate(
        0,
        0.162,
        0.244,
        0.83,
        0.324,
        0.508,
        IRON,
        0.041 if grade == 2 else 0,
        0.039 if grade == 2 else 0,
        rim=TEAL,
        rear=False,
    )
    skin(m, 0, 0.226, 0.729, 0.049, 0.506, 0.487, BRONZE, 0)
    if grade == 2:
        skin(m, 0, 0.678, 0.224, 0.69, 0.303, 0.227, TEAL, grade, 0.074, rim=IRON)
        for i in (-1, 0, 1):
            skin(m, 0, 0.68 + 0.083 * i, 0.134, 0.037, 0.306, 0.29, INK, 0)


def keeper(m, y, grade):
    """The centre and crown use restrained green iron. On the lower one,
    an inset bronze nameplate and two glazed dogs catch the morning light.
    """
    low = y < 2
    m.plate(
        0,
        y,
        0.291,
        0.976,
        0.254,
        0.622,
        IRON,
        0.026 if grade else 0,
        0.024 if low and grade == 2 else 0,
        rim=BRONZE,
        rear=False,
    )
    if grade == 0:
        return
    skin(m, 0, y, 0.824, 0.111, 0.606, 0.587, TEAL, 0)
    if low:
        if grade == 2:
            m.plate(0, y, 0.608, 0.332, 0.166, 0.039, BRONZE, 0.014, 0.04, rim=GILT, rear=False)
            skin(m, 0, y, 0.219, 0.072, 0.63, 0.61, INK, 0)
            skin(m, 0, y, 0.152, 0.023, 0.633, 0.61, SALT, 0)
            for side in (-1, 1):
                m.stud(side * 0.322, y, 0.603, 0.049, GLAZE)
        else:
            skin(m, 0, y, 0.315, 0.147, 0.621, 0.605, BRONZE, 0)
    else:
        skin(m, 0, y, 0.273, 0.074, 0.61, 0.605, BRONZE, 0)


def build(grade):
    m = Coach()
    shaft(m, grade)
    sill(m, grade)
    for y in CLAMPS:
        keeper(m, y, grade)
    if grade == 2:
        skin(m, 0, 3.724, 0.713, 0.117, 0.437, 0.236, TEAL, 2, 0.035, rim=BRONZE)
        for s in (-1, 1):
            m.stud(s * 0.219, 3.724, 0.434, 0.039, SALT)
    elif grade:
        skin(m, 0, 3.724, 0.713, 0.117, 0.437, 0.236, TEAL, 0)
    return m


def check_stock():
    """Measure all original corners in each bay. Keep the old pillar
    cores in the masonry and every visible corner within the new cover.
    """
    raw = HALL.read_text().split('[sub_resource type="MultiMesh" id="PowerHall"]', 1)[1]
    fields = [float(v) for v in raw.split("buffer = PackedFloat32Array(", 1)[1].split(")", 1)[0].split(",")]
    if len(fields) != 430 * 16:
        raise ValueError("Changed PowerHall")
    for i, z in enumerate(ROWS):
        for part in range(6):
            j = (62 + 12 * i + part) * 16
            for k in range(8):
                p = [((k >> axis) & 1) - 0.5 for axis in range(3)] + [1.0]
                x, y, d = [sum(fields[j + 4 * r + c] * p[c] for c in range(4)) for r in range(3)]
                u = abs(d - z)
                h = 22 - x
                if part < 3:
                    if u > 0.292 or not 0.1 < y < 8.535:
                        raise ValueError(f"Post {i} moved")
                    if part == 0:
                        if h > 0.236:
                            raise ValueError(f"Post {i} core exposed")
                    else:
                        for grade in (2, 1, 0):
                            profile = flank(grade)
                            depth = min(
                                a[1] + (u - a[0]) * (b[1] - a[1]) / (b[0] - a[0])
                                for a, b in zip(profile, profile[1:])
                                if a[0] <= u <= b[0] and b[0] > a[0]
                            )
                            if h > depth - 0.006:
                                raise ValueError(f"Exposed rod at {i}/{grade}")
                elif not (u < 0.455 and abs(y - CLAMPS[part - 3]) < 0.081 and -0.02 < h < 0.576):
                    raise ValueError(f"Exposed keeper at {i}/{part}")


def check_mesh(m):
    for x, y, d in m.points:
        if abs(x) > 0.49 or not -0.001 <= y <= 8.4 or not -0.021 <= d < 0.638:
            raise ValueError("Column outside existing bay")
        if y < 1.5 and y > 0.01 and d > 0.53 and abs(y - 1.181) > 0.133:
            raise ValueError("Column extends beyond lower ironwork")
        for z in ROWS:
            if min(abs(z + x - 14), abs(z + x + 6)) < 4.5:
                raise ValueError("Door approach obstructed")
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    used = set()
    for i in range(0, len(m.indices), 3):
        tri = m.indices[i : i + 3]
        a, b, c = [m.points[k] for k in tri]
        n = unit(cross(sub(c, a), sub(b, a)))
        packed = tuple(sorted(struct.pack("<fff", *p) for p in (a, b, c)))
        if packed in used or min(dot(n, normals[k]) for k in tri) < 0.2:
            raise ValueError(f"Overlapping or reversed face at {a}")
        used.add(packed)
    return len(used)


def pack():
    levels = [build(g) for g in (2, 1, 0)]
    counts = [check_mesh(m) for m in levels]
    near = levels[0]
    lods = []
    for other, cost in zip(levels[1:], (0.025, 0.059)):
        n = len(near.points)
        near.points.extend(other.points)
        near.attributes += other.attributes
        near.bases += other.bases
        data = packet(struct.pack(f"<{len(other.indices)}H", *(i + n for i in other.indices)))
        lods.append(f'{cost}, PackedByteArray("{data}")')
    text = near.text().replace('"primitive": 3', '"lods": [' + ", ".join(lods) + '],\n"primitive": 3')
    return text.encode("ascii"), counts


def check_windows():
    """Use the real mesh bounds including the packed two-millimetre
    guard band. None of the nine animated window groups may be touched.
    """
    source = (ROOT / "PressureHouse.tscn").read_text()
    boxes = {}
    for path, rid in re.findall(
        r'path="res://assets/client/greyline/fittings/(Pressure\w+\.tres)" id="(\w+)"', source
    ):
        raw = (ROOT / path).read_text().split('"aabb": AABB(', 1)[1].split(")", 1)[0]
        boxes[rid] = [float(f) for f in raw.split(",")]
    gap = 999
    count = 0
    for entry in source.split('[sub_resource type="MultiMesh"')[1:]:
        name = entry.split('mesh = ExtResource("', 1)[1].split('"', 1)[0]
        box = boxes[name]
        poses = [float(k) for k in entry.split("PackedFloat32Array(", 1)[1].split(")", 1)[0].split(",")]
        for i in range(0, len(poses), 12):
            row = poses[i : i + 12]
            if row[2] != -1.0:
                continue
            low = row[11] + box[0] * row[8]
            high = low + box[3] * row[8]
            for z in ROWS:
                gap = min(gap, max(low - z - 0.49, z - 0.49 - high))
            count += 1
    if count != 11 or gap < 0.022:
        raise ValueError(f"Clearance to the {count} pressure returns is {gap}m")
    return round(gap * 1000, 2)


def bake(check):
    check_stock()
    clearance = check_windows()
    raw, counts = pack()
    totals = [n * len(ROWS) for n in counts]
    if len(raw) > 48000 or any(n > budget for n, budget in zip(totals, (2660, 770, 315))):
        raise ValueError(f"Column budget exceeded {totals}, {len(raw)} bytes")
    if not ASSET.is_file() or ASSET.read_bytes() != raw:
        if check:
            raise SystemExit("Rebuild DraftColumn.tres")
        ASSET.write_bytes(raw)
    print(
        f"DRAFT_COLUMN_BAKE_RESULT columns=7 triangles={totals} bytes={len(raw)} gap_mm={clearance} failures=0"
    )


def mount(original):
    mat = re.search(r'path="res://assets/client/greyline/fittings/Livery.tres" id="([^"]+)"', original)
    if not mat:
        raise ValueError("Shared Livery is missing")
    updated = original
    path = "res://assets/client/greyline/fittings/DraftColumn.tres"
    ext = f'[ext_resource type="ArrayMesh" path="{path}" id="{RID}"]\n'
    if ext not in updated:
        if f'id="{RID}"' in updated or f'path="{path}"' in updated:
            raise ValueError("Existing DraftColumn mesh declaration")
        start = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", updated, re.M))[-1].end()
        updated = updated[:start] + ext + updated[start:]
    transforms = ", ".join(f"0, 0, -1, 22, 0, 1, 0, 0, 1, 0, 0, {z}" for z in ROWS)
    batch = (
        '[sub_resource type="MultiMesh" id="DraftColumns"]\n'
        "transform_format = 1\n"
        f"instance_count = {len(ROWS)}\n"
        f'mesh = ExtResource("{RID}")\n'
        f"buffer = PackedFloat32Array({transforms})\n\n"
    )
    if batch not in updated:
        if 'id="DraftColumns"' in updated:
            raise ValueError("Existing column group declaration")
        start = updated.index("[sub_resource ")
        updated = updated[:start] + batch + updated[start:]
    piece = (
        '[node name="DraftColumns" type="MultiMeshInstance3D" parent="Gates" groups=["scene_surface"]]\n'
        'multimesh = SubResource("DraftColumns")\n'
        f'material_override = ExtResource("{mat[1]}")\n'
        "cast_shadow = 0\ngi_mode = 0\n\n"
    )
    if piece not in updated:
        if '[node name="DraftColumns"' in updated:
            raise ValueError("Existing column group attachment")
        start = updated.index('[node name="AshGround" parent="Backdrop"')
        updated = updated[:start] + piece + updated[start:]
    return updated


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    for flag in ("check", "preview", "attach"):
        mode.add_argument("--" + flag, action="store_true")
    args = parser.parse_args()
    verify = args.check or args.preview or args.attach
    bake(verify)
    if not verify:
        return
    original = SCENE.read_text()
    updated = mount(original)
    if mount(updated) != updated:
        raise ValueError("Rebinding the columns must have no effect")
    if original != updated:
        if args.preview:
            print("".join(difflib.unified_diff(original.splitlines(True), updated.splitlines(True))))
        elif args.attach:
            if SCENE.read_text() != original:
                raise ValueError("Field modified during assembly")
            SCENE.write_text(updated)
        else:
            raise SystemExit("Apply DraftColumns with --attach")
    print("DRAFT_COLUMN_ATTACH_RESULT groups=1 columns=7 failures=0")


if __name__ == "__main__":
    main()

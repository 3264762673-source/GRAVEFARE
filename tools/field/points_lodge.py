"""Refit the interlocking lodge by the second yard switch.

    python3 -B tools/field/points_lodge.py
    python3 -B tools/field/points_lodge.py --preview
    python3 -B tools/field/points_lodge.py --attach
    python3 -B tools/field/points_lodge.py --check

The lower shell keeps the map's world-mapped ashlar. Folded metalwork,
capped clerestories and the standing seams share the roof draw. All
dimensions are in metres. Each node keeps its own transform and box stop.
"""

from __future__ import annotations

import argparse
import difflib
from math import pi
import re
import struct

if __package__:
    from .draft_room import rect, skin
    from .line_fittings import packet
    from .reserve_leaf import check_shell
    from .span_car import BRONZE, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
    from .yard_crate import BASE, LAYOUTS, PREFIX, inherited, normal
else:
    from draft_room import rect, skin
    from line_fittings import packet
    from reserve_leaf import check_shell
    from span_car import BRONZE, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit
    from yard_crate import BASE, LAYOUTS, PREFIX, inherited, normal


LAYOUT = (*LAYOUTS[0][:2], "Cover", {"SignalBox": (3, 2.8, 4), "SignalBoxRoof": (3.4, 0.2, 4.4)})
MODELS = {"SignalBox": "PointsStone", "SignalBoxRoof": "PointsLodge"}


def outline(a, b, clip):
    return [
        (a - clip, b),
        (a, b - clip),
        (a, -b + clip),
        (a - clip, -b),
        (-a + clip, -b),
        (-a, -b + clip),
        (-a, b - clip),
        (-a + clip, b),
    ]


def courses(m, rows, clip):
    """Continuous overhang or masonry course with a splayed corner."""
    bottom = len(m.indices)
    previous = None
    exposure = 0
    for y, offset, finish, ao in rows:
        loop = [(x, y, z) for x, z in outline(1.5 + offset, 2 + offset, clip)]
        if previous:
            m.band(previous, loop, finish, exposure, ao)
        else:
            m.face(loop[::-1], finish, ao)
        previous = loop
        exposure = ao
    m.face(previous, finish, exposure)
    check_shell(m, m.indices[bottom:])


def stone():
    """Keep the existing ashlar. The suspended frames sit in a recessed
    ribbon between the apron and the bond beam below the gutter.
    """
    m = Coach()
    m.mount((0, -1.4, 0))
    ledges = (
        (0, 0),
        (0.174, 0),
        (0.215, -0.037),
        (1.116, -0.037),
        (1.144, -0.018),
        (1.238, -0.018),
        (1.279, -0.143),
        (2.382, -0.143),
        (2.434, -0.04),
        (2.676, -0.04),
        (2.719, -0.02),
        (2.8, -0.02),
    )
    courses(m, [(y, z, IRON, 1) for y, z in ledges], 0.055)
    return m


def cap(m, grade):
    m.mount((0, -2.9, 0))
    layers = [
        (2.80, 0.112, INK, 0.53),
        (2.832, 0.184, TEAL, 0.91),
        (2.943, 0.20, IRON, 0.93),
        (2.978, 0.177, BRONZE, 1.1),
        (2.978, 0.108, IRON, 0.83),
        (2.955, 0.084, TEAL, 0.85),
    ]
    if grade == 2:
        layers[2:2] = [
            (2.852, 0.184, SALT, 1.05),
            (2.853, 0.164, IRON, 0.66),
            (2.892, 0.164, INK, 0.62),
            (2.913, 0.20, BRONZE, 0.97),
        ]
    courses(m, layers, 0.103)
    if not grade:
        return
    # Raise the rolled zinc seam, leaving a channel under the drip edge.
    m.mount((0, -2.9, 0), 0, -pi / 2)
    for i in range(-3, 4):
        skin(m, i * 0.43, 0, 0.052, 4.046, 3, 2.94, IRON, grade, rim=SALT)


def surround(m, x, y, w, h, grade):
    """A continuous cast reveal around dark panes and broken louvres.
    Warm edges are passive bronze. There is no lit control on this wall.
    """
    if not grade:
        m.face(rect(x, y, w, h, -0.049), BRONZE, 0.84)
        m.face(rect(x, y, w - 0.156, h - 0.156, -0.039), GLAZE, (0.29, 0.29, 0.68, 0.58))
        return
    layers = [
        (0, -0.149, INK, 0.53),
        (0, -0.061, IRON, 0.91),
        (0.032, -0.034, SALT, 1.07),
        (0.083, -0.034, TEAL, 0.94),
        (0.108, -0.118, IRON, 0.72),
    ]
    if grade == 2:
        layers[3:4] = [
            (0.056, -0.034, TEAL, 0.99),
            (0.059, -0.044, IRON, 0.64),
            (0.073, -0.044, BRONZE, 1.07),
            (0.084, -0.027, BRONZE, 1.12),
        ]
    prev = None
    shade = 0
    for inset, z, coat, ao in layers:
        if grade == 2:
            corners = outline(w * 0.5 - inset, h * 0.5 - inset, 0.051)
            loop = [(x + u, y + v, z) for u, v in reversed(corners)]
        else:
            loop = rect(x, y, w - 2 * inset, h - 2 * inset, z)
        if prev:
            m.band(prev, loop, coat, shade, ao)
        prev = loop
        shade = ao
    m.face(prev, GLASS, 0.67)


def glass(m, x, y, w, h, grade, middle):
    surround(m, x, y, w, h, grade)
    a = (w - 0.232) * 0.5
    b = y - (h - 0.223) * 0.5
    if grade:
        # A two-piece folded screen catches the sky above the interlock.
        # Darken the lower edge at the seal and leave the top strip clear.
        for sign in (-1, 1):
            u = x + sign * (a + 0.008) * 0.5
            edge = (a - 0.017) * 0.5
            lx, rx = u - edge, u + edge
            lo, hi = b + 0.299 + 0.091 * (lx - x), b + 0.299 + 0.091 * (rx - x)
            rim = [(lx, lo, -0.099), (rx, hi, -0.099)]
            m.face([(lx, b, -0.112), (rx, b, -0.112), rim[1], rim[0]], GLAZE, (0.18, 0.18, 0.61, 0.57))
            m.face(
                [rim[0], rim[1], (rx, b + 0.541, -0.112), (lx, b + 0.541, -0.112)],
                GLAZE,
                (0.92, 1.05, 0.53, 0.55),
            )
            m.face(rect(u, b + 0.652, a - 0.017, 0.175, -0.11), SALT, (0.84, 0.83, 0.38, 0.34))
        skin(m, x, y + 0.163, w - 0.191, 0.042, -0.071, -0.122, BRONZE, grade, rim=GLAZE)
    skin(m, x, y, 0.045, h - 0.194, -0.032 if not grade else -0.061, -0.127, BRONZE, grade, rim=GLAZE)
    if grade == 2 and middle:
        for sign in (-1, 1):
            m.stud(x + sign * (w * 0.5 - 0.042), y - 0.242, -0.036, 0.019, SALT)
        skin(m, x, y - 0.354, 0.157, 0.084, -0.044, -0.124, INK, 2, 0.013, rim=BRONZE)


def vent(m, x, y, w, h, grade):
    surround(m, x, y, w, h, grade)
    for i in range(-2, 3):
        centre = y + i * 0.145
        if grade == 2:
            m.louvre(x, centre, -0.122, w - 0.215, 0.134, 0.063)
        elif grade:
            skin(m, x, centre, w - 0.227, 0.093, -0.059, -0.128, GLAZE, 0, ao=0.83)
        elif i % 2 == 0:
            skin(m, x, centre, w - 0.199, 0.106, -0.029, -0.127, GLAZE, 0, ao=0.82)


def column(m, grade):
    """Boxed corners connect the projecting lintel back to the stone sill."""
    levels = [(0.163, 0.257, -0.022, IRON, 0.57)]
    if grade:
        for y in (0.318, 1.204, 2.426, 2.605):
            coat = BRONZE if y == 1.204 else TEAL
            if grade == 2:
                levels.extend(
                    [
                        (y - 0.079, 0.257, -0.022, IRON, 0.89),
                        (y - 0.057, 0.303, -0.008, SALT, 1.09),
                        (y + 0.054, 0.303, -0.008, coat, 1.01),
                        (y + 0.079, 0.257, -0.022, IRON, 0.68),
                    ]
                )
            elif y in (0.318, 2.426):
                levels.extend(
                    [
                        (y - 0.113, 0.257, -0.022, IRON, 0.86),
                        (y, 0.301, -0.008, TEAL, 0.94),
                        (y + 0.113, 0.257, -0.022, BRONZE, 1.02),
                    ]
                )
    levels.append((2.726, 0.257, -0.022, IRON, 0.83))
    previous = None
    shade = 0
    for y, w, d, coat, ao in levels:
        edge = (
            (-w, -w),
            (-w, d - 0.038),
            (-w + 0.032, d),
            (-0.087, d),
            (d, -0.087),
            (d, -w + 0.032),
            (d - 0.038, -w),
        )
        row = [(x, y, z) for x, z in edge]
        if previous:
            # Outside the window band the two long returns, the sole and
            # the upper end are entirely inside the old course of stone.
            if previous[0][1] < 2.434 and y > 1.238:
                m.band(previous, row, coat, shade, ao)
            else:
                for i in range(2, len(row)):
                    m.face([previous[i - 1], previous[i], row[i], row[i - 1]], coat, (shade, shade, ao, ao))
        previous = row
        shade = ao


def panel(m, grade, span):
    """A sealed rodding chest above the stone plinth. Short ducts disappear
    into the sill, with no door seam or touch-shaped wheel facing the path.
    """
    if not grade:
        return
    if grade == 1:
        skin(m, 0, 0.637, span, 0.514, -0.014, -0.055, TEAL, grade)
        return
    m.mould(0, 0.641, -0.024, span, 0.526, 0.059, 0.058, 0.011, IRON, steps=1, roll=1, rim=BRONZE)
    for s in (-1, 1):
        u = s * span * 0.241
        skin(m, u, 0.642, span * 0.438, 0.401, -0.011, -0.041, TEAL, grade, 0.047, rim=IRON)
        for i in (-1, 0, 1):
            skin(m, u, 0.65 + 0.098 * i, span * 0.308, 0.046, -0.006, -0.02, INK, 0, ao=0.76)
    for s in (-1, 1):
        for v in (-1, 1):
            m.stud(s * (span * 0.5 - 0.097), 0.642 + v * 0.138, -0.015, 0.019, BRONZE)


def lodge(grade):
    m = Coach()
    cap(m, grade)
    for index, (x, z) in enumerate(((1.5, 2), (1.5, -2), (-1.5, -2), (-1.5, 2))):
        m.mount((x, -2.9, z), index * pi / 2)
        column(m, grade)
    for index, (origin, w) in enumerate(
        (((0, -2.9, 2), 3), ((1.5, -2.9, 0), 4), ((0, -2.9, -2), 3), ((-1.5, -2.9, 0), 4))
    ):
        m.mount(origin, index * pi / 2)
        if grade == 2:
            for sign in (-1, 1):
                u = sign * (w * 0.5 - 0.172)
                for y in (0.318, 1.204, 2.426, 2.605):
                    m.stud(u, y, -0.018, 0.026, SALT)
                for y in (0.744, 1.823):
                    skin(m, u, y, 0.05, 0.58 if y < 1 else 0.958, -0.012, -0.03, TEAL, grade, rim=BRONZE)
        skin(m, 0, 2.599, w - 0.422, 0.174, -0.009, -0.09, TEAL, grade, rim=IRON)
        skin(m, 0, 1.264, w - 0.518, 0.09, -0.008, -0.168, IRON, grade, rim=BRONZE)
        if grade:
            skin(m, 0, 2.567, w - 0.672, 0.038, -0.005, -0.027, BRONZE, 0)
        count = int(w) - 1
        step = (w - 0.66) / count
        for i in range(count):
            x = (i - (count - 1) * 0.5) * step
            if index == 0 or (index, i) in ((2, 1), (3, 2)):
                vent(m, x, 1.823, step - 0.045, 1.044, grade)
            else:
                glass(m, x, 1.823, step - 0.045, 1.044, grade, i == 1)
        if index in (0, 2):
            panel(m, grade, 1.728)
    return m


def inspect(m, roof, limit):
    count = len(m.indices) // 3
    if not 0 < count <= limit:
        raise ValueError(f"Triangle budget {count} vs {limit}")
    for x, y, z in m.points:
        altitude = y + (2.9 if roof else 1.4)
        cornice = 0.2 if altitude >= 2.8 - 0.00001 and roof else 0
        if not -0.00001 <= altitude <= 3.00001 or abs(x) > 1.50001 + cornice or abs(z) > 2.00001 + cornice:
            raise ValueError(f"Projecting into the lane at {(x, altitude, z)}")
    normals = [normal(k) for k in struct.iter_unpack("<HH4x", m.bases)]
    for i in range(0, len(m.indices), 3):
        ids = m.indices[i : i + 3]
        a, b, c = [m.points[j] for j in ids]
        n = unit(cross(sub(c, a), sub(b, a)))
        if min(dot(n, normals[j]) for j in ids) < 0.43:
            raise ValueError(f"Inverted fillet at {a}")
    if any(not 0 <= k <= GLASS for k, _ in struct.iter_unpack("<ff", m.attributes)):
        raise ValueError("No lamps or live handles on the unstaffed cabin")
    return count


def pack():
    """Reuse corners and normals between LODs, preserving all finish seams."""
    mesh = Coach()
    ids = {}
    counts = []
    lods = []
    for grade, cost, limit in ((2, 0, 4800), (1, 0.019, 1370), (0, 0.064, 310)):
        part = lodge(grade)
        counts.append(inspect(part, True, limit))
        level = []
        for i in part.indices:
            point = tuple(round(a, 7) for a in part.points[i])
            basis = bytes(part.bases[i * 8 : i * 8 + 8])
            uv = bytes(part.attributes[i * 8 : i * 8 + 8])
            key = (point, basis, uv)
            if key not in ids:
                ids[key] = len(mesh.points)
                mesh.points.append(point)
                mesh.bases.extend(basis)
                mesh.attributes.extend(uv)
            level.append(ids[key])
        if grade == 2:
            mesh.indices = level
        else:
            data = packet(struct.pack(f"<{len(level)}H", *level))
            lods.append(f'{cost}, PackedByteArray("{data}")')
    text = mesh.text().replace('"primitive": 3', '"lods": [' + ", ".join(lods) + '],\n"primitive": 3')
    return text, counts


def bake(check):
    base = stone()
    blocks = inspect(base, False, 190)
    top, counts = pack()
    data = {"PointsStone": base.text().encode("ascii"), "PointsLodge": top.encode("ascii")}
    size = sum(map(len, data.values()))
    if size > 450000:
        raise ValueError(f"Cabin exceeds storage budget: {size}")
    for key, raw in data.items():
        path = ROOT / (key + ".tres")
        if not path.exists() or path.read_bytes() != raw:
            if check:
                raise SystemExit(f"Rebuild {path.name}")
            path.write_bytes(raw)
    print(f"POINTS_LODGE_BAKE_RESULT stone={blocks} metal={counts} bytes={size} failures=0")


def mount(scene):
    source = (BASE / LAYOUT[1]).read_text()
    if f'path="{PREFIX}Livery.tres" id="throw_livery"' not in scene:
        raise ValueError("Existing yard livery missing")
    definitions = []
    blocks = []
    for index, name, branch, _ in inherited(LAYOUT):
        model = MODELS[name]
        key = "yard_" + model
        path = PREFIX + model + ".tres"
        line = f'[ext_resource type="ArrayMesh" path="{path}" id="{key}"]'
        if line not in scene:
            if f'id="{key}"' in scene or f'path="{path}"' in scene:
                raise ValueError(f"Unexpected binding for {model}")
            definitions.append(line)
        height = 1.4 if name == "SignalBox" else 2.9
        node = source.split(f'[node name="{name}" type="MeshInstance3D" parent="{branch}"', 1)[1].split(
            "\n\n", 1
        )[0]
        if f"transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 5.5, {height}, -7)" not in node:
            raise ValueError("Lodge moved since survey")
        header = f'[node name="{name}" parent="{branch}"'
        block = header + f' index="{index}"]\n'
        if name == "SignalBoxRoof":
            block += 'material_override = ExtResource("throw_livery")\n'
        block += f'mesh = ExtResource("{key}")\n'
        if block not in scene:
            if header in scene:
                raise ValueError(f"Existing override for {name}")
            blocks.append(block)
    if definitions:
        end = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", scene, re.M))[-1].end()
        scene = scene[:end] + "\n".join(definitions) + "\n" + scene[end:]
    if blocks:
        parent = "Generated/Navigation/Geometry/Cover"
        last = list(re.finditer(r'^\[node [^\n]*parent="' + parent + r'" [^\n]*\]', scene, re.M))[-1]
        end = scene.index("\n\n", last.end()) + 2
        scene = scene[:end] + "\n".join(blocks) + "\n" + scene[end:]
    return scene


def attach(preview, write):
    field = BASE / LAYOUT[0]
    before = field.read_text()
    after = mount(before)
    if after != mount(after):
        raise ValueError("Lodge mount is not idempotent")
    if before != after:
        if preview:
            print(
                "".join(
                    difflib.unified_diff(
                        before.splitlines(True), after.splitlines(True), field.name, field.name
                    )
                )
            )
        elif write:
            if field.read_text() != before:
                raise ValueError("FieldRailyard changed while reading")
            field.write_text(after)
        else:
            raise SystemExit("Lodge missing from FieldRailyard")
    print(f"POINTS_LODGE_MOUNT_RESULT nodes=2 changes={int(before != after)} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    for flag in ("preview", "attach", "check"):
        mode.add_argument("--" + flag, action="store_true")
    args = parser.parse_args()
    bake(any((args.check, args.preview, args.attach)))
    if args.check or args.preview or args.attach:
        attach(args.preview, args.attach)

"""Rebuild the four Dead Letter Yard dispatch gates.

    python3 -B tools/field/yard_port.py
    python3 -B tools/field/yard_port.py --preview
    python3 -B tools/field/yard_port.py --attach
    python3 -B tools/field/yard_port.py --check

Local positive Z faces the playable yard. A stationary cage carries the
existing three-cell warning optic. Its moving leaf is carried by Panel,
with the same body, travel, mission callback and collision as before.
"""

from __future__ import annotations

import argparse
import difflib
from math import atan2, hypot
import re
import struct

if __package__:
    from .draft_guard import cage, pack as draft_part
    from .draft_room import skin
    from .line_fittings import packet
    from .reserve_leaf import check_shell
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
    from .yard_crate import BASE, LAYOUTS, PREFIX, normal
else:
    from draft_guard import cage, pack as draft_part
    from draft_room import skin
    from line_fittings import packet
    from reserve_leaf import check_shell
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit
    from yard_crate import BASE, LAYOUTS, PREFIX, normal


FIELD, ORIGINAL = [BASE / path for path in LAYOUTS[0][:2]]
KEYS = ("GateE1", "GateE2", "GateW1", "GateN1")
SLATS = ("Slat_8", "Slat_17", "Slat_26")
PARTS = ("YardPortLeaf", "YardPortHead", "DraftLens")


def rail(m, a, b, width, z, back, paint, grade):
    x, y = a
    u, v = b
    d = hypot(x - u, y - v)
    if grade:
        m.plate(
            (x + u) * 0.5,
            (y + v) * 0.5,
            (z + back) * 0.5,
            d,
            width,
            z - back,
            paint,
            0.014 if grade == 2 else 0,
            turn=atan2(v - y, u - x),
            rim=SALT,
            rear=False,
        )
    else:
        q = width * 0.5 / d
        dx, dy = q * (v - y), q * (x - u)
        m.face(
            [(x + dx, y + dy, z), (u + dx, v + dy, z), (u - dx, v - dy, z), (x - dx, y - dy, z)],
            paint,
            0.93,
        )


def lock_plate(m, x, y, grade, side):
    """Dished panel between the original oxblood lift battens."""
    if grade == 0:
        skin(m, x, y, 1.93, 0.62, 0.046, 0.028, TEAL, 0)
        return
    skin(m, x, y, 2.051, 0.655, 0.053, 0.013, TEAL, grade, 0.103, rim=BRONZE)
    skin(m, x, y, 1.854, 0.489, 0.067, 0.046, GLAZE, grade, 0.093, rim=SALT, ao=0.93)
    if grade == 2:
        for s in (-1, 1):
            m.stud(x + 0.956 * s, y, 0.047, 0.031, BRONZE)
    # The exposed lip catches the cold station light even at the west stop.
    rail(m, (x - 0.81 * side, y - 0.221), (x + 0.81 * side, y + 0.221), 0.097, 0.095, 0.043, BRONZE, grade)
    rail(m, (x - 0.786 * side, y - 0.191), (x + 0.786 * side, y + 0.238), 0.026, 0.101, 0.085, GILT, 0)
    if grade == 2:
        m.plate(x, y, 0.101, 0.19, 0.18, 0.046, IRON, 0.014, 0.039, rim=TEAL, rear=False)
        m.stud(x, y, 0.119, 0.038, SALT)
    else:
        skin(m, x, y, 0.19, 0.18, 0.124, 0.087, IRON, grade)
        skin(m, x, y, 0.075, 0.081, 0.137, 0.12, SALT, 0)


def skirt(m, side, grade):
    """Rounded runners and perforated armour flank the old lifting panel."""
    x = side * 2.296
    skin(m, x, 0, 0.243, 3.309, 0.101, 0.011, IRON, grade, 0.062, rim=BRONZE)
    if grade:
        skin(m, x, 0, 0.079, 3.278, 0.109, 0.096, GLAZE, 0)
    for sign in (-1, 1):
        y = sign * 1.262
        skin(m, side * 1.107, y, 1.981, 0.473, 0.061, 0.011, INK, grade, 0.056, rim=IRON)
        if not grade:
            continue
        for i in range(-2, 3):
            u = side * (1.107 + i * 0.372)
            if grade == 2:
                m.louvre(u, y, 0.053, 0.335, 0.254, 0.049)
            else:
                skin(m, u, y, 0.332, 0.173, 0.082, 0.051, GLAZE, 0, ao=0.77)
                skin(m, u, y - 0.073, 0.332, 0.025, 0.088, 0.051, SALT, 0)
    if grade == 2:
        for y in (-1.51, 1.51):
            skin(m, x, y, 0.288, 0.223, 0.117, 0.051, BRONZE, 2, 0.041, rim=SALT)
            m.stud(x, y, 0.112, 0.044, IRON)


def leaf(grade):
    """Inside the 300 mm shutter stop. Closed rear and top faces keep the
    hoisted toe visible from inside the maintenance bays.
    """
    m = Coach()
    m.plate(0, 0, -0.026, 5.8, 3.4, 0.112, INK, 0.021 if grade else 0, rim=IRON)
    check_shell(m, m.indices)
    for side in (-1, 1):
        skirt(m, side, grade)
        for sign in (-1, 1):
            lock_plate(m, side * 1.098, sign * 0.451, grade, side * sign)
    for i in (-1, 0, 1):
        y = i * 0.9
        skin(m, 0, y, 4.896, 0.162, 0.112, 0.018, OXBLOOD, grade, 0.027, rim=BRONZE)
        if grade:
            skin(m, 0, y - 0.048, 4.854, 0.025, 0.119, 0.097, GILT, 0)
        if grade == 2:
            for side in (-1, 1):
                for x in (0.265, 1.912, 2.291):
                    m.stud(x * side, y + 0.012, 0.107, 0.033, SALT)
    # Centre spine and the deep rolled toe remain visible above the wave.
    skin(m, 0, 0, 0.156, 3.313, 0.126, 0.019, TEAL, grade, 0.031, rim=GLAZE)
    for sign in (-1, 1):
        y = sign * 1.597
        skin(m, 0, y, 5.012, 0.187, 0.12, 0.011, IRON, grade, rim=SALT)
        skin(m, 0, y, 4.996, 0.067, 0.131, 0.09, BRONZE, grade, rim=GILT)
        if grade:
            for i in (-2, -1, 0, 1, 2):
                skin(m, i * 0.927, y, 0.163, 0.131, 0.145, 0.093, TEAL, grade, 0.018, rim=IRON)
    return m


def cleat(m, x, y, pitch, grade):
    """Pressed impact stripe. Its metal heel and split lip face the yard."""

    def layer(w, h, z):
        return [(x + q * w, y + r * h + pitch * q * w, z) for q, r in ((-1, -1), (1, -1), (1, 1), (-1, 1))]

    rim = layer(0.139, 0.055, 0.596)
    if grade == 2:
        m.band(layer(0.151, 0.069, 0.563), rim, BRONZE, 0.63, 1.08)
    m.face(rim, IVORY, (0.58, 0.82, 1.08, 0.94))


def guide(m, s, grade):
    x = s * 2.767
    skin(m, x, 1.744, 0.502, 3.488, 0.543, 0.47, TEAL, grade, 0.049, rim=SALT)
    skin(m, x, 1.7, 0.37, 3.327, 0.566, 0.508, IRON, grade, 0.043, rim=BRONZE)
    if grade:
        skin(m, x, 1.48, 0.334, 1.675, 0.575, 0.562, INK, grade, 0.033, rim=TEAL)
        for i in range(6):
            cleat(m, x, 0.838 + i * 0.251, s * 0.587, grade)
        for sign in (-1, 1):
            skin(m, x + 0.189 * sign, 1.5, 0.041, 2.782, 0.574, 0.533, SALT, grade, rim=BRONZE)
    else:
        for i in range(3):
            cleat(m, x, 1.026 + i * 0.46, s * 0.587, 0)
    for i, y in enumerate((0.238, 0.557, 2.468, 3.211)):
        width = 0.528 if i in (0, 3) else 0.494
        height = 0.421 if i in (0, 3) else 0.157
        skin(m, x, y, width, height, 0.594, 0.499, TEAL if i in (0, 3) else BRONZE, grade, 0.026, rim=SALT)
        if grade == 2:
            for sign in (-1, 1):
                m.stud(x + 0.139 * sign, y, 0.587, 0.036, SALT)
        if i in (0, 3) and grade:
            skin(m, x, y, 0.402, 0.154, 0.607, 0.57, IRON, grade, 0.038, rim=BRONZE)
    if grade:
        for i in (-1, 0, 1):
            skin(m, x, 2.803 + i * 0.107, 0.269, 0.042, 0.57, 0.545, GLAZE, 0)


def lintel(m, grade):
    # The shade and all four live lamps match the First Light gate optics.
    cage(m, grade)
    skin(m, 0, 3.988, 6.375, 0.177, 0.612, 0.469, IRON, grade, 0.032, rim=BRONZE)
    skin(m, 0, 3.479, 6.045, 0.101, 0.562, 0.473, SALT, grade, rim=IRON)
    for s in (-1, 1):
        skin(m, s * 1.75, 3.719, 2.572, 0.362, 0.544, 0.47, TEAL, grade, 0.062, rim=GLAZE)
        skin(m, s * 1.706, 3.729, 2.298, 0.177, 0.563, 0.534, INK, grade, 0.04, rim=BRONZE)
        if grade:
            for i in range(5):
                u = s * (0.742 + 0.47 * i)
                skin(m, u, 3.727, 0.355, 0.094, 0.584, 0.557, GLAZE, grade, 0.022, rim=IRON)
                if grade == 2:
                    m.stud(u, 3.729, 0.578, 0.038, BRONZE)
            rail(m, (s * 0.091, 4.337), (s * 2.17, 4.01), 0.104, 0.581, 0.453, BRONZE, grade)
            skin(m, s * 0.557, 4.124, 0.815, 0.068, 0.543, 0.476, TEAL, grade, rim=GLAZE)
    if grade:
        skin(m, 0, 4.196, 0.273, 0.394, 0.607, 0.463, TEAL, grade, 0.06, rim=SALT)
        skin(m, 0, 4.16, 0.14, 0.193, 0.616, 0.596, GLAZE, 0)


def interior(m, grade):
    """Deep return wall below the wire loft. All linings stay at least
    0.52 m behind the rearmost possible centre of an arriving raider.
    """
    if not grade:
        return
    for s in (-1, 1):
        x = 1.201 * s
        skin(m, x, 1.917, 2.021, 2.478, -3.475, -3.517, IRON, grade, 0.083, rim=TEAL)
        skin(m, x, 1.936, 1.868, 2.246, -3.464, -3.489, INK, grade, 0.091, rim=BRONZE)
        for i in range(7):
            y = 1.045 + i * 0.288
            if grade == 2:
                m.louvre(x, y, -3.472, 1.729, 0.244, 0.045)
            else:
                skin(m, x, y, 1.673, 0.137, -3.446, -3.47, GLAZE, 0, ao=0.69)
        skin(m, x, 1.929, 0.071, 2.237, -3.421, -3.475, IRON, grade, rim=SALT)
        skin(m, s * 2.614, 1.925, 0.272, 3.829, -3.438, -3.534, TEAL, grade, 0.033, rim=BRONZE)
        if grade == 2:
            for y in (0.323, 2.948):
                skin(m, s * 2.614, y, 0.329, 0.132, -3.421, -3.472, SALT, 2, rim=BRONZE)
    skin(m, 0, 0.268, 5.766, 0.301, -3.469, -3.527, IRON, grade, rim=BRONZE)


def head(grade):
    m = Coach()
    lintel(m, grade)
    for side in (-1, 1):
        guide(m, side, grade)
    interior(m, grade)
    return m


def audit(m, moving, limit):
    """Restrict the panel to its box stop. Everything on the fixed frame
    lies either on one side of the five-metre opening or above the head.
    """
    count = len(m.indices) // 3
    if not 0 < count <= limit:
        raise ValueError(f"Too many shutter primitives: {count} vs {limit}")
    if moving:
        for x, y, z in m.points:
            if abs(x) > 2.90001 or abs(y) > 1.70001 or abs(z) > 0.15:
                raise ValueError("Plate projects beyond the moving box")
    normals = [normal(k) for k in struct.iter_unpack("<HH4x", m.bases)]
    for i in range(0, len(m.indices), 3):
        ids = m.indices[i : i + 3]
        a, b, c = [m.points[j] for j in ids]
        face = unit(cross(sub(c, a), sub(b, a)))
        if min(dot(face, normals[j]) for j in ids) < 0.46:
            raise ValueError(f"Folded corner at {a}")
        if moving:
            continue
        x, y, z = zip(a, b, c)
        if max(z) < -3.419:
            if min(z) < -3.54 or max(map(abs, x)) > 2.98:
                raise ValueError("Extractor beyond back wall")
            continue
        if min(z) < 0.45 or max(z) > 0.78 or min(y) < -0.0001:
            raise ValueError(f"Metalwork enters the path of the moving shutter at {a}")
        if min(y) < 3.4 and not (min(x) >= 2.5 or max(x) <= -2.5):
            raise ValueError(f"Bracket below lintel at {a}")
    return count


def bake(check):
    optic, counts = draft_part("Lens")
    if (ROOT / "DraftLens.tres").read_bytes() != optic:
        raise ValueError("The existing lens must fit the indexed cage")
    weights = list(counts)
    products = {}
    for key, build, limits in (
        ("YardPortHead", head, (3100, 850, 95)),
        ("YardPortLeaf", leaf, (2650, 650, 95)),
    ):
        mesh = Coach()
        lods = []
        for index, (grade, cost) in enumerate(((2, 0), (1, 0.019), (0, 0.067))):
            part = build(grade)
            weights[index] += audit(part, build is leaf, limits[index])
            start = len(mesh.points)
            mesh.points.extend(part.points)
            mesh.bases.extend(part.bases)
            mesh.attributes.extend(part.attributes)
            if grade == 2:
                mesh.indices = part.indices
            else:
                data = packet(struct.pack(f"<{len(part.indices)}H", *(i + start for i in part.indices)))
                lods.append(f'{cost}, PackedByteArray("{data}")')
        text = mesh.text().replace('"primitive": 3', '"lods": [' + ", ".join(lods) + '],\n"primitive": 3')
        products[ROOT / (key + ".tres")] = text.encode("ascii")
    size = sum(map(len, products.values()))
    if size > 560000:
        raise ValueError(f"Gate files total {size} bytes")
    for path, raw in products.items():
        if not path.exists() or path.read_bytes() != raw:
            if check:
                raise ValueError(f"Rebuild {path.name}")
            path.write_bytes(raw)
    print(f"YARD_PORT_BAKE_RESULT per_opening={weights} bytes={size} failures=0")


def instance(source, path):
    """Return the inherited node index and properties for one direct child."""
    parent, _, node = path.rpartition("/")
    headers = list(
        re.finditer(r'^\[node name="([^"]+)" [^\n]*parent="' + parent + r'" [^\n]*\]', source, re.M)
    )
    match = [(i, row) for i, row in enumerate(headers) if row[1] == node]
    if len(match) != 1:
        raise ValueError(f"Expected one {path}")
    i, row = match[0]
    return i, source[row.end() :].split("\n\n", 1)[0]


def fit(source, key):
    """Turn only the optics and the decorative surfaces. East and west
    shutters share a quarter turn on the base map, but face opposite ways.
    """
    west = not key.startswith("GateE")
    facing = 1 if west else -1
    gate = "Gates/" + key
    shutter = gate + "/Shutter"
    _, action = instance(source, shutter)
    if "open_offset = Vector3(0, 3.1, 0)" not in action:
        raise ValueError(f"Unexpected stroke at {key}")
    _, body = instance(source, shutter + "/Body/Shape")
    stop = re.search(r'shape = SubResource\("([^"]+)"\)', body)
    if not stop or f'id="{stop[1]}"]\nsize = Vector3(5.8, 3.4, 0.3)' not in source:
        raise ValueError(f"Unexpected shutter body at {key}")
    i, lamp = instance(source, gate + "/Lamp")
    original = re.search(r'material_override = SubResource\("([^"]+)"\)', lamp)
    if not original:
        raise ValueError(f"Expected a live signal in {key}")
    stamp = f'[sub_resource type="StandardMaterial3D" id="{original[1]}"]\n'
    template = source.split(stamp, 1)[1].split("\n\n", 1)[0]
    if "resource_local_to_scene = true" not in template or "shading_mode = 0" not in template:
        raise ValueError(f"Changed live material at {key}")
    material = f'[sub_resource type="StandardMaterial3D" id="PortGlass{key}"]\n{template}\nvertex_color_use_as_albedo = true\n'
    nodes = []
    frame = f'[node name="PortHead" type="MeshInstance3D" parent="{gate}"'
    sign = -facing
    optic = f'[node name="Lamp" parent="{gate}"'
    nodes.append(
        (
            optic,
            (
                f' index="{i}"]\n'
                f"transform = Transform3D({sign}, 0, 0, 0, 1, 0, 0, 0, {sign}, 0, 3.8, {facing * 0.6})\n"
                f'material_override = SubResource("PortGlass{key}")\n'
                'mesh = ExtResource("yard_DraftLens")\n'
            ),
        )
    )
    nodes.append(
        (
            frame,
            (
                ' groups=["scene_surface"]]\n'
                f"transform = Transform3D({facing}, 0, 0, 0, 1, 0, 0, 0, {facing}, 0, 0, 0)\n"
                "cast_shadow = 0\ngi_mode = 0\n"
                'mesh = ExtResource("yard_YardPortHead")\n'
                'material_override = ExtResource("throw_livery")\n'
            ),
        )
    )
    for name in ("Panel", *SLATS):
        index, fields = instance(source, shutter + "/" + name)
        if "script =" in fields or f'parent="{shutter}/{name}"' in source:
            raise ValueError(f"Functional shutter part: {name}")
        data = f' index="{index}"]\n'
        if name == "Panel":
            if "0, 1.7, 0)" not in fields:
                raise ValueError(f"Panel shifted in {key}")
            data += (
                f"transform = Transform3D({facing}, 0, 0, 0, 1, 0, 0, 0, {facing}, 0, 1.7, 0)\n"
                'mesh = ExtResource("yard_YardPortLeaf")\n'
                'material_override = ExtResource("throw_livery")\n'
            )
        else:
            data += "visible = false\n"
        nodes.append((f'[node name="{name}" parent="{shutter}"', data))
    return material, nodes


def bind(scene):
    source = ORIGINAL.read_text()
    if f'path="{PREFIX}Livery.tres" id="throw_livery"' not in scene:
        raise ValueError("Missing train enamel")
    definitions = []
    for model in PARTS:
        line = f'[ext_resource type="ArrayMesh" path="{PREFIX}{model}.tres" id="yard_{model}"]'
        if line in scene:
            continue
        if f'id="yard_{model}"' in scene or f'path="{PREFIX}{model}.tres"' in scene:
            raise ValueError(f"Unexpected resource for {model}")
        definitions.append(line)
    materials = []
    actions = []
    for key in KEYS:
        material, entries = fit(source, key)
        if material not in scene:
            if f'id="PortGlass{key}"' in scene:
                raise ValueError(f"Lamp already overridden in {key}")
            materials.append(material)
        for prefix, props in entries:
            if prefix + props in scene:
                continue
            if prefix in scene:
                raise ValueError(f"Existing override: {prefix}")
            actions.append(prefix + props)
    if definitions:
        end = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", scene, re.M))[-1].end()
        scene = scene[:end] + "\n".join(definitions) + "\n" + scene[end:]
    if materials:
        start = scene.index("[sub_resource ")
        spacer = "" if scene[:start].endswith("\n\n") else "\n"
        scene = scene[:start] + spacer + "\n".join(materials) + "\n" + scene[start:]
    if actions:
        start = scene.index('[node name="Backdrop" parent="."')
        scene = scene[:start] + "\n".join(actions) + "\n" + scene[start:]
    return scene


def attach(preview, write):
    old = FIELD.read_text()
    new = bind(old)
    if new != bind(new):
        raise ValueError("Repeated fit changed the scene")
    if new != old:
        if preview:
            print(
                "".join(
                    difflib.unified_diff(old.splitlines(True), new.splitlines(True), FIELD.name, FIELD.name)
                )
            )
        elif write:
            if FIELD.read_text() != old:
                raise ValueError("Scene edited while reading")
            FIELD.write_text(new)
        else:
            raise SystemExit("Gate overrides missing from FieldRailyard")
    print(f"YARD_PORT_MOUNT_RESULT units={len(KEYS)} changes={int(old != new)} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    for name in ("preview", "attach", "check"):
        mode.add_argument("--" + name, action="store_true")
    flags = parser.parse_args()
    request = flags.check or flags.preview or flags.attach
    bake(request)
    if request:
        attach(flags.preview, flags.attach)

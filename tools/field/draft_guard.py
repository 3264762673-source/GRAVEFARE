"""Dress the two First Light lift gates without changing their warning circuit.

    python3 -B tools/field/draft_guard.py
    python3 -B tools/field/draft_guard.py --preview
    python3 -B tools/field/draft_guard.py --attach
    python3 -B tools/field/draft_guard.py --check

The five diagonal pads and three keepers on each upright fit inside a
single folded shoe. All 430 PowerHall instance IDs stay fixed, preserving
the seeded patina on the rest of the hall. The lens is the same live Lamp
node, with a smaller luminous aperture and a recessed three-cell face.
"""

from __future__ import annotations

import argparse
import difflib
from math import cos, hypot, pi, sin
import re
import struct

if __package__:
    from .draft_room import BASE, SCENE, skin
    from .line_fittings import FORMAT, packet
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
    from .yard_crate import normal
else:
    from draft_room import BASE, SCENE, skin
    from line_fittings import FORMAT, packet
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit
    from yard_crate import normal


HALL = SCENE.with_name("SignalHouse.tscn")
IDS = {"Guard": "78_draft_guard", "Lens": "79_draft_lens"}
CENTRES = (1.029, 3.175, 4.013)


def pins(m, x, y, grade):
    """Two flat-sided dogs hold a bright packing strip against the casting."""
    if grade == 2:
        m.mould(x, y, 1.174, 0.563, 0.373, 0.065, 0.075, 0.024, IRON, rim=BRONZE)
        m.plate(x, y, 1.174, 0.473, 0.257, 0.026, INK, 0.009, 0.039, rim=SALT, rear=False)
        m.plate(x, y, 1.188, 0.186, 0.192, 0.033, GILT, 0.013, 0.023, rim=BRONZE, rear=False)
        skin(m, x, y, 0.107, 0.027, 1.208, 1.204, INK, 0)
        for s in (-1, 1):
            m.stud(x + s * 0.16, y, 1.186, 0.044, GLAZE, 8)
    elif grade:
        m.plate(x, y, 1.156, 0.563, 0.353, 0.091, IRON, 0.027, rim=BRONZE, rear=False)
        skin(m, x, y, 0.214, 0.159, 1.207, 1.20, GILT, 0)
    else:
        skin(m, x, y, 0.514, 0.244, 1.203, 1.152, BRONZE, 0)


def warning(m, side, i, grade):
    """A raked yellow inlay with a rolled lip, cut vertically at each jamb."""
    cx = side * 2.36
    cy = 1.38 + 0.3 * i
    slope = -side * 0.4878

    def layer(width, height, z):
        return [
            (cx + dx * width, cy + dy * height + slope * dx * width, z)
            for dx, dy in ((-1, -1), (1, -1), (1, 1), (-1, 1))
        ]

    rim = layer(0.203, 0.069, 1.179)
    if grade == 2:
        m.band(layer(0.206, 0.077, 1.16), rim, BRONZE, 0.52, 0.84)
        lip = layer(0.196, 0.061, 1.187)
        m.band(rim, lip, GILT, 0.75, 1.08)
        rim = lip
    m.face(rim, IVORY, (0.79, 0.97, 1.09, 0.93))
    if grade == 2:
        # Broken paint follows the heel of each stamping. The small marks
        # disappear at the first LOD rather than shimmering in the distance.
        k = i + (5 if side > 0 else 0)
        u = -0.178 + 0.031 * (7 * k % 10)
        edge = 1 if k % 3 == 1 else -1
        length = 0.024 + 0.009 * (k % 5)
        bite = 0.004 + 0.003 * ((3 * k + 1) % 4)
        profile = ((0, 0), (0.21, 0.54), (0.58, 0.33), (0.71, 1), (1, 0))
        border = []
        outline = []
        for t, depth in profile:
            dx = u + length * t
            border.append((cx + dx, cy + slope * dx + edge * 0.061, 1.188))
            outline.append((cx + dx, cy + slope * dx + edge * (0.061 - bite * depth), 1.188))
        for j in range(4):
            row = [border[j], outline[j], outline[j + 1], border[j + 1]]
            if j == 0:
                row = row[1:]
            elif j == 3:
                row = row[:-1]
            m.face(row if edge > 0 else row[::-1], BRONZE if k % 2 else IRON, 0.84)


def shoe(m, side, grade):
    x = side * 2.36
    # The fold encloses the front corners even when looking across the gate.
    for cy, height in ((2.102, 2.562), (4.013, 0.424)):
        m.plate(
            x,
            cy,
            1.026,
            0.552,
            height,
            0.25,
            INK,
            0.018 if grade else 0.0,
            0.026 if grade == 2 else 0,
            rear=True,
            rim=IRON,
            ao=0.83,
        )
    skin(m, x, 2.01, 0.471, 1.69, 1.168, 1.145, INK, grade, 0.031, rim=SALT, ao=0.85)
    if grade:
        for s in (-1, 1):
            skin(m, x + s * 0.242, 2.08, 0.032, 1.897, 1.176, 1.139, BRONZE, grade, rim=GLAZE, ao=0.91)
    for i in range(5):
        warning(m, side, i, grade)
    for y in CENTRES:
        pins(m, x, y, grade)


def cage(m, grade):
    """A hood, two cheeks and a pair of bars shade the real lamp. The back
    beds into the lintel and the top clears the beam at y=3.8805.
    """
    skin(m, 0, 3.755, 0.879, 0.24, 0.643, 0.496, IRON, grade, 0.071, rim=BRONZE)
    skin(m, 0, 3.768, 0.761, 0.207, 0.684, 0.633, INK, grade, 0.042, rim=TEAL)
    if not grade:
        return
    for s in (-1, 1):
        skin(m, 0, 3.769 + s * 0.092, 0.697, 0.034, 0.749, 0.671, IRON, grade, rim=GLAZE)
        skin(m, s * 0.302, 3.769, 0.071, 0.163, 0.756, 0.655, BRONZE, grade, 0.019, rim=SALT)
        skin(m, s * 0.092, 3.769, 0.019, 0.159, 0.742, 0.673, IRON, grade, rim=SALT)
        if grade == 2:
            m.stud(s * 0.304, 3.766, 0.753, 0.023, TEAL)


def beam(m, grade):
    """The seven old spacers stand clear of the red plate. The casting
    seats them in a continuous mounting strip above the warning lamp.
    """
    m.plate(
        0,
        4.232,
        1.032 if grade else 1.08,
        4,
        0.632,
        0.232 if grade else 0.33,
        INK,
        0.024 if grade == 2 else 0,
        0.042 if grade == 2 else 0,
        rim=BRONZE,
    )
    skin(m, 0, 4.232, 3.902, 0.471, 1.168 if grade else 1.249, 1.143, OXBLOOD, grade, 0.05, rim=GILT)
    for i in range(-3, 4):
        x = 0.011 + 0.576 * i
        if grade:
            profile = [(0.185, 1.153, INK, 0.38), (0.161, 1.242, IRON, 0.97)]
            if grade == 2:
                profile.append((0.123, 1.263, GILT, 1.13))
            m.spin(x, 4.238, profile, 6)
            if grade == 2:
                skin(m, x, 4.238, 0.153, 0.044, 1.266, 1.254, INK, 0)
        else:
            skin(m, x, 4.238, 0.245, 0.22, 1.259, 1.257, BRONZE, 0)


def guard(grade):
    m = Coach()
    m.mount((0, 0, 0), pi)
    for s in (-1, 1):
        shoe(m, s, grade)
    cage(m, grade)
    beam(m, grade)
    return m


def lens(grade):
    """Keep the live material on all three glass lights. This mesh fits
    wholly inside the old 600 by 250 by 250 mm warning lamp.
    """
    m = Coach()
    m.mount((0, 0, 0), pi)
    for i in (-1, 0, 1):
        if grade == 2:
            m.mould(
                i * 0.182,
                -0.031,
                0.122,
                0.164,
                0.133,
                0.064,
                0.038,
                0.027,
                IVORY,
                steps=2,
                roll=1,
                rear=True,
                fill=False,
                ao=0.71,
            )
            # Pick up the rolled rim and focus it into a small off-centre
            # hot spot. The same field multiplies the live cold/hot signal.
            ring = []
            core = []
            for j, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
                for k in range(3):
                    a = (j + k / 2) * pi / 2
                    dx = 0.044 * sx + 0.011 * round(cos(a), 12)
                    dy = 0.0285 * sy + 0.011 * round(sin(a), 12)
                    ring.append((i * 0.182 + dx, -0.031 + dy, 0.122))
                    core.append((i * 0.182 + 0.36 * dx - 0.007, -0.028 + 0.26 * dy, 0.122))
            m.band(ring, core, IVORY, 0.71, 1.0)
            m.face(core, IVORY)
        else:
            m.plate(
                i * 0.182, -0.031, 0.09, 0.164, 0.133, 0.064, IVORY, clip=0.025 if grade else 0, ao=0.83
            )
    return m


def stock():
    """For each of the 48 covered instances, derive all eight world corners
    from the transformed unit cube and test the shoulder of the near cover.
    """
    raw = HALL.read_text().split('[sub_resource type="MultiMesh" id="PowerHall"]', 1)[1]
    fields = [float(v) for v in raw.split("buffer = PackedFloat32Array(", 1)[1].split(")", 1)[0].split(",")]
    if len(fields) != 430 * 16:
        raise ValueError("PowerHall instance layout changed")

    def corners(index):
        start = index * 16
        for k in range(8):
            p = [((k >> j) & 1) - 0.5 for j in range(3)] + [1.0]
            yield [sum(fields[start + 4 * row + j] * p[j] for j in range(4)) for row in range(3)]

    for gate, z in ((0, -6.0), (31, 14.0)):
        for x, y, w in corners(gate + 21):
            dx = abs(w - z)
            dy = abs(y - 4.232)
            if dx > 2 or dy > 0.316 or dx + dy > 2.274 or not 0.916 < 22.5 - x < 1.124:
                raise ValueError("Upper painted rail is exposed")
        for i in range(-3, 4):
            for x, y, w in corners(gate + 25 + i):
                r = hypot(y - 4.238, w - z - 0.011 - 0.576 * i)
                if r > 0.139 or not 0.916 < 22.5 - x < 1.242:
                    raise ValueError("Exposed spacer")
        for side in (-1, 1):
            base = gate + (10 if side > 0 else 0)
            for i in range(2, 10):
                for x, y, w in corners(base + i):
                    dx = abs(w - (z + side * 2.36))
                    cy, h = (4.013, 0.212) if i == 4 else (2.102, 1.281)
                    if (
                        dx > 0.258
                        or abs(y - cy) > h - 0.018
                        or dx + abs(y - cy) > 0.258 + h - 0.018 - 0.026
                        or not 0.901 < 22.5 - x < 1.133
                    ):
                        raise ValueError(f"Exposed corner on instance {base + i}")


def audit(key, m):
    seen = set()
    norms = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    for i in range(0, len(m.indices), 3):
        tri = m.indices[i : i + 3]
        a, b, c = [m.points[k] for k in tri]
        n = unit(cross(sub(c, a), sub(b, a)))
        if min(dot(n, norms[k]) for k in tri) < 0.16:
            raise ValueError(f"{key} winding at {a}")
        sample = tuple(sorted(struct.pack("<3f", *point) for point in (a, b, c)))
        if sample in seen:
            raise ValueError(f"Duplicate {key} triangle near {a}")
        seen.add(sample)
        if key == "Guard":
            x, y, z = zip(a, b, c)
            if min(y) < 3.61 and min(x) < 2.065 and max(x) > -2.065:
                raise ValueError(f"Intrudes on clear opening near {a}")
            if max(z) > -0.49 or min(z) < (-1.27 if min(y) >= 3.91 else -1.218):
                raise ValueError("Guard leaves jamb")
        elif any(abs(v[i]) + 0.002 > lim for v in (a, b, c) for i, lim in enumerate((0.30, 0.125, 0.125))):
            raise ValueError("Lamp exceeds original housing")
    return len(m.indices) // 3


def pack(key):
    levels = [guard(n) if key == "Guard" else lens(n) for n in (2, 1, 0)]
    counts = [audit(key, m) for m in levels]
    m = levels[0]
    lod = []
    for other, threshold in zip(levels[1:], (0.026, 0.062)):
        n = len(m.points)
        m.points.extend(other.points)
        m.attributes += other.attributes
        m.bases += other.bases
        data = packet(struct.pack(f"<{len(other.indices)}H", *(n + i for i in other.indices)))
        lod.append(f'{threshold}, PackedByteArray("{data}")')
    text = m.text().replace('"primitive": 3', '"lods": [' + ", ".join(lod) + '],\n"primitive": 3')
    if key == "Lens":
        # Replace the unused finish UV stream with RGBA8 light transmission.
        # The gate drives the unshaded albedo, retaining its live warning.
        colors = bytearray()
        for p, (_, gain) in zip(m.points, struct.iter_unpack("<ff", m.attributes)):
            if p[2] > -0.10:
                gain *= 0.42
            colors.extend((round(255 * gain), round(255 * gain**2), round(255 * gain**2), 255))
        text = text.replace(packet(m.attributes), packet(colors))
        text = text.replace(f'"format": {FORMAT},', f'"format": {FORMAT - 16 + 8},')
    return text.encode("ascii"), counts


def bake(check):
    stock()
    files = {}
    totals = [0, 0, 0]
    for key in IDS:
        data, counts = pack(key)
        print(key, counts, len(data))
        totals = [a + b for a, b in zip(totals, counts)]
        files[ROOT / f"Draft{key}.tres"] = data
    size = sum(map(len, files.values()))
    if size > 280000 or any(a > b for a, b in zip(totals, (2650, 810, 180))):
        raise ValueError(f"Over budget at {totals} faces, {size} bytes")
    for path, data in files.items():
        if not path.is_file() or path.read_bytes() != data:
            if check:
                raise SystemExit(f"Rebuild {path.name}")
            path.write_bytes(data)
    print(f"DRAFT_GUARD_BAKE_RESULT triangles={totals} bytes={size} failures=0")


def mount(original):
    material = re.search(r'path="res://assets/client/greyline/fittings/Livery.tres" id="([^"]+)"', original)
    if not material:
        raise ValueError("The shared Livery material must already be present")
    resources = []
    for key, rid in IDS.items():
        path = f"res://assets/client/greyline/fittings/Draft{key}.tres"
        line = f'[ext_resource type="ArrayMesh" path="{path}" id="{rid}"]'
        if line in original:
            continue
        if f'path="{path}"' in original or f'id="{rid}"' in original:
            raise ValueError(f"Conflict in {key}")
        resources.append(line)
    updated = original
    if resources:
        start = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", updated, re.M))[-1].end()
        updated = updated[:start] + "\n".join(resources) + "\n" + updated[start:]
    source = BASE.read_text()
    blocks = []
    glass = []
    for gate in ("GateE", "GateSE"):
        path = f"Gates/{gate}"
        siblings = re.findall(rf'^\[node name="([^"]+)" [^\n]*parent="{path}" ', source, re.M)
        if siblings.count("Lamp") != 1:
            raise ValueError(f"Missing original warning light at {path}")
        old = source.split(f'[node name="Lamp" type="MeshInstance3D" parent="{path}" ', 1)[-1].split(
            "\n\n", 1
        )[0]
        reference = re.search(r'material_override = SubResource\("([^"]+)"\)', old)
        if not reference:
            raise ValueError(f"Missing local lamp material at {path}")
        material_head = f'[sub_resource type="StandardMaterial3D" id="{reference[1]}"]\n'
        template = source.split(material_head, 1)[-1].split("\n\n", 1)[0]
        if "resource_local_to_scene = true" not in template or "shading_mode = 0" not in template:
            raise ValueError(f"Changed live lamp setup at {path}")
        name = "DraftGlass" + gate
        instance = (
            f'[sub_resource type="StandardMaterial3D" id="{name}"]\n{template}\n'
            "vertex_color_use_as_albedo = true\n"
        )
        if instance not in updated:
            if f'id="{name}"' in updated:
                raise ValueError(f"Existing material at {path}")
            glass.append(instance)
        lamp = f'[node name="Lamp" parent="{path}"'
        cage = f'[node name="DraftGuard" type="MeshInstance3D" parent="{path}"'
        previous = f' index="{siblings.index("Lamp")}"]\nmesh = ExtResource("{IDS["Lens"]}")\n'
        lighting = previous + f'material_override = SubResource("{name}")\n'
        if lamp + previous + "\n" in updated:
            updated = updated.replace(lamp + previous + "\n", lamp + lighting + "\n", 1)
        for head, props in (
            (lamp, lighting),
            (
                cage,
                ' groups=["scene_surface"]]\n'
                f'mesh = ExtResource("{IDS["Guard"]}")\n'
                f'material_override = ExtResource("{material[1]}")\n'
                "cast_shadow = 0\ngi_mode = 0\n",
            ),
        ):
            if head + props in updated:
                continue
            if head in updated:
                raise ValueError(f"Existing override for {head}")
            blocks.append(head + props)
    if glass:
        start = updated.index("[sub_resource ")
        updated = updated[:start] + "\n".join(glass) + "\n" + updated[start:]
    if blocks:
        start = updated.index('[node name="AshGround" parent="Backdrop"')
        updated = updated[:start] + "\n".join(blocks) + "\n" + updated[start:]
    return updated


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    flags = parser.add_mutually_exclusive_group()
    for key in ("check", "attach", "preview"):
        flags.add_argument("--" + key, action="store_true")
    args = parser.parse_args()
    verify = args.check or args.attach or args.preview
    bake(verify)
    if not verify:
        return
    before = SCENE.read_text()
    after = mount(before)
    if mount(after) != after:
        raise ValueError("The guards must attach only once")
    if before != after:
        if args.preview:
            print("".join(difflib.unified_diff(before.splitlines(True), after.splitlines(True))))
        elif args.attach:
            if SCENE.read_text() != before:
                raise ValueError("The field changed while preparing the overrides")
            SCENE.write_text(after)
        else:
            raise SystemExit("Apply the warning guards with --attach")
    print("DRAFT_GUARD_ATTACH_RESULT uprights=4 lamps=2 failures=0")


if __name__ == "__main__":
    main()

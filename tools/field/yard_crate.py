"""Rebuild Grey Line freight chests with one opaque surface and two mesh LODs.

    python3 -B tools/field/yard_crate.py
    python3 -B tools/field/yard_crate.py --preview
    python3 -B tools/field/yard_crate.py --mount
    python3 -B tools/field/yard_crate.py --check

The mount pass replaces only the visual mesh and material in the derived
field scenes. The inherited collision, staging, transforms and groups remain
owned by the maps. All sizes are measured along the box's own axes.
"""

from __future__ import annotations

import argparse
import difflib
from math import sin, cos, pi
from pathlib import Path
import re
import struct

if __package__:
    from .line_fittings import ROOT, cross, packet, sub, unit
    from .mail_coach import Foundry
else:
    from line_fittings import ROOT, cross, packet, sub, unit
    from mail_coach import Foundry


INK, IRON, PATINA, BRASS, SALT, RIM, HIDE, IVORY, BEAM, OAK = range(10)
PLANK, LID, STAIN = 10, 20, 30
SIZES = (120, 100, 130, 140)
BASE = Path(__file__).resolve().parents[2]
PREFIX = "res://assets/client/greyline/fittings/"
LAYOUTS = (
    (
        "game/greyline/yard/FieldRailyard.tscn",
        "game/d54/m3_railyard/D54Railyard.tscn",
        "Shed",
        {f"Crate_{k}": n for k, n in enumerate([140, 100, 120, 130, 100])},
    ),
    (
        "game/greyline/dawn/FieldDawn.tscn",
        "game/d54/m5_dawn/D54Dawn.tscn",
        "Cover",
        {f"Crate_{key}": 120 for key in ["18_-11", "19_-9", "-5_17", "8_-13"]},
    ),
)


def rolled(m, finish, profile, segments=2):
    """Lathed lip around a rectangular frame. The inner edge curls down."""
    m.mount((0, 0, 0), tilt=-pi / 2)
    prev = []
    for j, (at, w, shade) in enumerate(profile):
        back = profile[max(j - 1, 0)]
        top = profile[min(j + 1, len(profile) - 1)]
        u = top[0] - back[0]
        v = back[1] - top[1]
        ring = []
        for corner, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for step in range(segments + 1):
                a = (corner + step / segments) * pi / 2
                c, s = cos(a), sin(a)
                r = w - 0.499
                ring.append(
                    m.smooth(
                        (0.499 * sx + r * c, 0.499 * sy + r * s, at), (u * c, u * s, v), finish, shade
                    )
                )
        if prev:
            m.join(prev, ring)
        prev = ring


def timber(m, res):
    m.mount((0, 0, 0))
    if not res:
        m.plate(0, 0, 0, 1.135, 1.111, 1.135, OAK)
        return
    # The backing remains visible only in the shadowed spaces between boards.
    m.plate(0, 0, 0, 1.044, 1.052, 1.044, INK, ao=0.56)
    for i in range(4):
        m.mount((0, 0, 0), i * pi / 2)
        for j in range(5):
            z = 0.531 + (0.002 if j % 2 else 0)
            m.plate(
                0,
                (j - 2) * 0.173,
                z,
                0.979,
                0.164,
                0.044,
                PLANK + j,
                0.006,
                rear=False,
                ao=0.94 - j * 0.012,
            )
    m.mount((0, 0, 0), tilt=-pi / 2)
    for j in range(6):
        m.plate(
            0,
            (j - 2.5) * 0.177,
            0.541,
            1.058,
            0.168,
            0.055,
            LID + j,
            0.007,
            rear=False,
            ao=0.98 if j % 2 else 0.88,
        )


def skeleton(m, res):
    # Four upright oak stiles with iron corner armour wrapping both faces.
    for i in range(4):
        m.mount((0, 0, 0), i * pi / 2)
        if not res:
            continue
        for side in (-1, 1):
            m.plate(0.475 * side, -0.002, 0.553, 0.094, 0.92, 0.038, BEAM, 0.007, rear=False)
        m.mount((0, 0, 0), i * pi / 2, tilt=pi / 2)
        m.trace(
            [(0.465, 0.572), (0.551, 0.572), (0.572, 0.551), (0.572, 0.465)],
            0,
            0.024,
            0.891,
            IRON,
            BRASS,
            False,
        )
        if res == 2:
            m.trace(
                [(0.504, 0.581), (0.554, 0.581), (0.581, 0.554), (0.581, 0.504)],
                0.364,
                0.031,
                0.108,
                PATINA,
                RIM,
            )
            m.trace(
                [(0.504, 0.581), (0.554, 0.581), (0.581, 0.554), (0.581, 0.504)],
                -0.37,
                0.031,
                0.087,
                PATINA,
                RIM,
            )
    if res:
        rolled(
            m,
            IRON,
            [
                (-0.542, 0.542, 0.43),
                (-0.537, 0.573, 0.76),
                (-0.523, 0.584, 1.15),
                (-0.455, 0.584, 0.95),
                (-0.44, 0.575, 1.13),
                (-0.436, 0.517, 0.61),
            ],
            res,
        )
        rolled(
            m,
            BRASS,
            [
                (0.406, 0.53, 0.47),
                (0.41, 0.573, 0.91),
                (0.418, 0.581, 1.12),
                (0.435, 0.581, 0.94),
                (0.443, 0.572, 1.2),
                (0.444, 0.518, 0.67),
            ],
            res,
        )
        rolled(
            m,
            PATINA,
            [
                (0.447, 0.524, 0.53),
                (0.45, 0.58, 0.78),
                (0.464, 0.591, 1.16),
                (0.543, 0.591, 0.89),
                (0.561, 0.583, 1.16),
                (0.571, 0.567, 1.08),
                (0.571, 0.535, 0.89),
                (0.566, 0.522, 0.75),
                (0.534, 0.517, 0.43),
            ],
            res,
        )
        # A closed dark groove below the lid.
        rolled(m, INK, [(0.439, 0.563, 0.57), (0.459, 0.563, 0.54)], 1)
    else:
        m.mount((0, 0, 0))
        m.plate(0, 0.493, 0, 1.166, 0.151, 1.166, PATINA)
        m.plate(0, -0.487, 0, 1.152, 0.106, 1.152, IRON)
    for s in (-1, 1):
        m.mount((0, 0, 0), tilt=pi / 2)
        if res:
            m.plate(0.405 * s, 0, 0.555, 0.201, 1.135, 0.09, IRON, 0.012, 0.023, rear=False)
        else:
            m.plate(0.405 * s, 0, 0.55, 0.2, 1.114, 0.1, IRON, rear=False)


def bands(m, res):
    """Twin steel straps run down both sides of the lid, ending in keepers."""
    for s in (-1, 1):
        m.mount((0, 0, 0), tilt=-pi / 2)
        x = s * 0.31
        if res == 2:
            m.plate(x, 0, 0.572, 0.076, 1.15, 0.038, INK, 0.005, rear=False)
            m.plate(x, 0, 0.587, 0.062, 1.16, 0.018, SALT, 0.005, rim=RIM, rear=False)
            for end in (-1, 1):
                m.plate(x, end * 0.493, 0.587, 0.079, 0.071, 0.023, BRASS, 0.004, rear=False)
        else:
            m.plate(x, 0, 0.573, 0.072, 1.153, 0.042, SALT, rear=False)
        for yaw in (0, pi):
            m.mount((0, 0, 0), yaw)
            m.plate(
                x,
                0.006,
                0.556,
                0.07,
                0.887,
                0.044,
                IRON if res == 2 else SALT,
                0.006 if res == 2 else 0,
                rim=SALT,
                rear=False,
            )
            if res != 2:
                continue
            m.plate(x, 0.013, 0.576, 0.049, 0.855, 0.014, SALT, 0.003, rim=RIM, rear=False)
            for y in (-0.481, 0.505):
                m.plate(x, y, 0.575, 0.084, 0.137, 0.048, BRASS, 0.009, rim=RIM, rear=False)
                m.plate(x, y, 0.598, 0.052, 0.084, 0.003, IRON, rear=False)
            # A turned knuckle carries the slim steel strap around the rolled lid.
            first = len(m.points)
            m.turn(
                x,
                0.5735,
                0.573,
                BRASS,
                [
                    (-0.036, 0.016, 0.63),
                    (-0.031, 0.024, 1.16),
                    (0.031, 0.024, 1.16),
                    (0.036, 0.016, 0.72),
                ],
                8,
                across=True,
            )
            m.cap(list(range(first + 7, first - 1, -1)))
            for y in (-0.337, 0.333):
                m.plate(x, y, 0.578, 0.086, 0.099, 0.018, IRON, 0.004, rim=BRASS, rear=False)
                m.stud(x, y, 0.586, 0.019, RIM, 6)


def lid(m, res):
    """One recessed latch on the front and two knuckles on the hinge side."""
    m.mount((0, 0, 0))
    m.plate(
        0,
        0.427,
        0.565,
        0.202,
        0.251,
        0.051,
        IRON,
        0.009 if res else 0,
        0.019 if res else 0,
        rim=BRASS,
        rear=False,
    )
    if res != 2:
        return
    m.plate(0, 0.48, 0.588, 0.135, 0.101, 0.019, BRASS, 0.004, rim=RIM, rear=False)
    m.plate(0, 0.385, 0.588, 0.07, 0.132, 0.016, HIDE, 0.004, rim=BRASS, rear=False)
    m.plate(0, 0.391, 0.594, 0.047, 0.045, 0.01, INK, 0.002, rear=False)
    for s in (-1, 1):
        m.stud(s * 0.076, 0.526, 0.59, 0.011, SALT)
        m.stud(s * 0.076, 0.331, 0.59, 0.011, SALT)
    m.plate(0, 0.502, 0.595, 0.088, 0.013, 0.009, SALT, 0.003, rear=False)
    m.mount((0, 0, 0), pi)
    for s in (-1, 1):
        x = 0.153 * s
        m.plate(x, 0.424, 0.566, 0.103, 0.171, 0.045, IRON, 0.007, rim=SALT, rear=False)
        m.turn(
            x,
            0.447,
            0.575,
            BRASS,
            [(-0.061, 0.017, 0.5), (-0.054, 0.024, 1.04), (0.054, 0.024, 1.04), (0.061, 0.017, 0.75)],
            8,
            across=True,
        )
    m.mount((0, 0, 0), tilt=-pi / 2)
    for i in (-1, 1):
        for j in (-1, 1):
            x, y = 0.489 * i, 0.489 * j
            m.plate(x, y, 0.569, 0.153, 0.153, 0.04, IRON, 0.009, 0.035, rim=BRASS, rear=False)
            m.stud(x, y, 0.588, 0.017, SALT, 7)


def pulls(m, res):
    for yaw in (-pi / 2, pi / 2):
        m.mount((0, 0, 0), yaw)
        m.plate(
            0,
            0.158,
            0.551,
            0.417,
            0.184,
            0.04,
            IRON,
            0.011 if res else 0,
            0.027 if res else 0,
            rim=BRASS,
            rear=False,
        )
        if res != 2:
            continue
        m.plate(0, 0.16, 0.571, 0.338, 0.111, 0.012, INK, 0.004, 0.025, rear=False)
        m.turn(
            0,
            0.187,
            0.579,
            HIDE,
            [(-0.153, 0.016, 0.51), (-0.12, 0.02, 0.86), (0.12, 0.02, 0.89), (0.153, 0.016, 0.48)],
            8,
            across=True,
            closed=False,
        )
        for s in (-1, 1):
            m.plate(0.148 * s, 0.181, 0.579, 0.044, 0.091, 0.037, BRASS, 0.007, rim=RIM, rear=False)
            m.stud(0.19 * s, 0.112, 0.569, 0.012, SALT)
            m.stud(0.19 * s, 0.203, 0.569, 0.012, SALT)
        # The lower brace is bolted across the end grain.
        m.plate(0, -0.196, 0.557, 0.869, 0.1, 0.039, BEAM, 0.008, turn=0.35, rear=False)
        for s in (-1, 1):
            m.stud(0.335 * s, -0.196 + 0.122 * s, 0.576, 0.018, BRASS)


def hardware(m):
    for i in range(4):
        m.mount((0, 0, 0), i * pi / 2)
        for x in (-0.496, 0.496):
            for y in (-0.266, 0.265):
                m.stud(x, y, 0.582, 0.02, BRASS, 5)
            m.stud(x, 0.505, 0.59, 0.014, SALT, 6)
    # A blind mail seal on the oak. The brass fold is never a live prompt.
    m.mount((0, 0, 0))
    m.plate(0, -0.017, 0.557, 0.325, 0.17, 0.021, PATINA, 0.006, 0.019, rear=False)
    m.plate(0, -0.017, 0.569, 0.242, 0.114, 0.01, BRASS, 0.003, rear=False)
    m.plate(0, -0.017, 0.573, 0.214, 0.092, 0.008, INK, 0.002, rear=False)
    m.trace([(-0.102, 0.025), (0, -0.039), (0.102, 0.025)], 0.581, 0.014, 0.011, IVORY, RIM, rear=False)
    m.turn(
        0, -0.039, 0.581, STAIN, [(-0.007, 0.025, 0.59), (0.006, 0.023, 1.17), (0.011, 0.019, 0.92)], 9
    )
    for s in (-1, 1):
        m.stud(s * 0.14, -0.016, 0.567, 0.011, SALT)


def chest(res):
    m = Foundry()
    timber(m, res)
    skeleton(m, res)
    bands(m, res)
    lid(m, res)
    pulls(m, res)
    if res == 2:
        hardware(m)
    return m


def normal(pair):
    x, y = (v / 32767.5 - 1 for v in pair)
    z = 1 - abs(x) - abs(y)
    if z < 0:
        x, y = ((1 - abs(y)) * (1 if x >= 0 else -1), (1 - abs(x)) * (1 if y >= 0 else -1))
    return unit((x, y, z))


def inspect(m, budget):
    faces = len(m.indices) // 3
    if not 0 < faces <= budget:
        raise ValueError(f"{faces} triangles exceed limit {budget}")
    for p in m.points:
        if max(map(abs, p)) > 0.600001:
            raise ValueError(f"Corner exceeds collision: {p}")
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    grades = list(struct.iter_unpack("<ff", m.attributes))
    for i in range(0, len(m.indices), 3):
        a, b, c = m.indices[i : i + 3]
        face = unit(cross(sub(m.points[c], m.points[a]), sub(m.points[b], m.points[a])))
        for k in (a, b, c):
            if sum(x * y for x, y in zip(face, normals[k])) < 0.25:
                raise ValueError(f"Inverted edge at {m.points[k]}")
            if grades[k][0] != grades[a][0] or not 0.23 <= grades[k][1] <= 1.201:
                raise ValueError("Mixed surface or invalid shading")


def pack(size, models):
    """Weld vertices shared by the three levels. Retain UV seams at hard edges."""
    mesh = Foundry()
    table = {}
    levels = []
    for part in models:
        indices = []
        for i in part.indices:
            pos = tuple(round(v * size / 120, 7) for v in part.points[i])
            norm = bytes(part.bases[8 * i : 8 * i + 8])
            material, ao = struct.unpack_from("<ff", part.attributes, 8 * i)
            # The fractional channel carries local scale, keeping the grain
            # and recesses registered to the same board on every box size.
            uv = struct.pack("<ff", material + (size - 100) / 200, ao)
            key = (pos, norm, uv)
            if key not in table:
                table[key] = len(mesh.points)
                mesh.points.append(pos)
                mesh.bases.extend(norm)
                mesh.attributes.extend(uv)
            indices.append(table[key])
        levels.append(indices)
    mesh.indices = levels[0]
    lod = []
    for length, indices in zip((0.024, 0.061), levels[1:]):
        blob = packet(struct.pack(f"<{len(indices)}H", *indices))
        lod.append(f'{length * size / 120:.6f}, PackedByteArray("{blob}")')
    body = mesh.text().replace('"primitive": 3', '"lods": [' + ", ".join(lod) + '],\n"primitive": 3')
    dim = size / 100
    bounds = ", ".join(f"{v:.6f}" for v in [-dim / 2] * 3 + [dim] * 3)
    body = re.sub(r"AABB\([^)]+\)", f"AABB({bounds})", body, count=1)
    return body.encode("ascii")


def bake(check):
    levels = [chest(grade) for grade in (2, 1, 0)]
    for model, budget in zip(levels, (4100, 1450, 180)):
        inspect(model, budget)
    assets = {ROOT / f"YardCrate{size}.tres": pack(size, levels) for size in SIZES}
    total = sum(map(len, assets.values()))
    if total > 1270000:
        raise ValueError(f"Unexpected freight storage: {total} B")
    for path, raw in assets.items():
        if not path.exists() or path.read_bytes() != raw:
            if check:
                raise SystemExit(f"{path.name} is stale. Run yard_crate.py")
            path.write_bytes(raw)
    counts = [len(m.indices) // 3 for m in levels]
    print(f"YARD_CRATE_BAKE_RESULT triangles={counts} bytes={total} failures=0")


def inherited(layout):
    """Read sibling order and shape references directly from the generated map."""
    _, path, branch, expected = layout
    source = (BASE / path).read_text()
    group = f"Generated/Navigation/Geometry/{branch}"
    headers = list(
        re.finditer(r'^\[node name="([^"]+)" [^\n]*parent="' + group + r'" [^\n]*\]', source, re.M)
    )
    entries = []
    for index, match in enumerate(headers):
        name = match[1]
        if name not in expected:
            continue
        if 'type="MeshInstance3D"' not in match[0]:
            raise ValueError(f"Unexpected source: {match[0]}")
        info = source[match.end() :].split("\n\n", 1)[0]
        visual = re.search(r'mesh = SubResource\("([^"]+)"\)', info)
        body = source.split(f'parent="{group}/{name}/Collision" ', 1)[-1].split("\n\n", 1)[0]
        shape = re.search(r'shape = SubResource\("([^"]+)"\)', body)
        for target, kind in ((visual, "BoxMesh"), (shape, "BoxShape3D")):
            if not target:
                raise ValueError(f"{name} missing {kind}")
            text = source.split(f'[sub_resource type="{kind}" id="{target[1]}"]', 1)
            if len(text) != 2:
                raise ValueError(f"Expected original {kind} at {name}")
            block = text[1].split("\n\n", 1)[0]
            dims = re.search(r"size = Vector3\(([^)]+)\)", block)
            sides = [float(v) for v in dims[1].split(",")] if dims else [1.0] * 3
            target_size = expected[name]
            if isinstance(target_size, int):
                target_size = (target_size / 100,) * 3
            if len(sides) != 3 or any(abs(v - w) > 0.00001 for v, w in zip(sides, target_size)):
                raise ValueError(f"{name} no longer matches {kind}")
        entries.append((index, name, group, expected[name]))
    if len(entries) != len(expected):
        raise ValueError(f"{branch} no longer has the expected cover")
    return entries


def mount(layout, original):
    entries = [(i, key, group, f"YardCrate{size}") for i, key, group, size in inherited(layout)]
    wanted = [("Material", "YardCrate", "56_crate")]
    for i, size in enumerate(SIZES, 57):
        if size in layout[3].values():
            wanted.append(("ArrayMesh", f"YardCrate{size}", f"{i}_crate{size}"))
    return bind_cover(layout, original, entries, wanted)


def bind_cover(layout, original, entries, wanted):
    """Insert visually distinct models using one material for this family of cover."""
    material = wanted[0][2]
    defs = []
    ids = {}
    for kind, file, key in wanted:
        path = PREFIX + file + ".tres"
        definition = f'[ext_resource type="{kind}" path="{path}" id="{key}"]'
        ids[file] = key
        if definition in original:
            continue
        if f'id="{key}"' in original or f'path="{path}"' in original:
            raise ValueError(f"Inconsistent binding for {key} in {layout[0]}")
        defs.append(definition)
    updated = original
    if defs:
        loc = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", updated, re.M))[-1].end()
        updated = updated[:loc] + "\n".join(defs) + "\n" + updated[loc:]
    blocks = []
    for index, name, group, model in entries:
        node = f'[node name="{name}" parent="{group}" index="{index}"]'
        identifier = ids[model]
        block = (
            node
            + f'\nmaterial_override = ExtResource("{material}")\nmesh = ExtResource("{identifier}")\n'
        )
        if block in updated:
            continue
        if f'[node name="{name}" parent="{group}"' in updated:
            raise ValueError(f"{name} already has an override. Review before merging.")
        blocks.append(block)
    if blocks:
        last = list(
            re.finditer(
                r'^\[node [^\n]*parent="Generated/Navigation/Geometry[^"]*"[^\n]*\]', updated, re.M
            )
        )[-1]
        loc = updated.index("\n\n", last.end()) + 2
        updated = updated[:loc] + "\n".join(blocks) + "\n" + updated[loc:]
    return updated


def scenes(preview, write, build=mount, marker="YARD_CRATE", count=None):
    staged = []
    for layout in LAYOUTS:
        path = BASE / layout[0]
        old = path.read_text()
        new = build(layout, old)
        if build(layout, new) != new:
            raise ValueError("Repeated rebind changed the scene")
        if old != new:
            if preview:
                print(
                    "".join(
                        difflib.unified_diff(
                            old.splitlines(True), new.splitlines(True), layout[0], layout[0]
                        )
                    )
                )
            elif not write:
                raise SystemExit(f"{layout[0]} is missing the freight overrides")
            staged.append((path, old, new))
    if write:
        for path, old, new in staged:
            if path.read_text() != old:
                raise SystemExit(f"{path.name} changed while preparing overrides")
            path.write_text(new)
            print(f"Rebound {path.name}")
    if count is None:
        count = sum(len(row[3]) for row in LAYOUTS)
    print(f"{marker}_MOUNT_RESULT instances={count} changes={len(staged)} failures=0")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    mode = p.add_mutually_exclusive_group()
    for name in ("preview", "mount", "check"):
        mode.add_argument("--" + name, action="store_true")
    a = p.parse_args()
    bake(a.check or a.preview or a.mount)
    if a.preview or a.mount or a.check:
        scenes(a.preview, a.mount)

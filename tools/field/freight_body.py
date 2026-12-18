"""Rebuild the thirteen containers in the Grey Line sorting yard.

    python3 -B tools/field/freight_body.py
    python3 -B tools/field/freight_body.py --preview
    python3 -B tools/field/freight_body.py --mount
    python3 -B tools/field/freight_body.py --check

All lids, corrugations, latches and cast corners live inside the original
Body collision. Only the seven obsolete visual strips are hidden per unit.
"""

from __future__ import annotations

import argparse
import difflib
from math import pi
import re
import struct

if __package__:
    from .yard_crate import (
        BASE,
        LAYOUTS,
        PREFIX,
        ROOT,
        Foundry,
        cross,
        inherited,
        normal,
        packet,
        sub,
        unit,
    )
else:
    from yard_crate import (
        BASE,
        LAYOUTS,
        PREFIX,
        ROOT,
        Foundry,
        cross,
        inherited,
        normal,
        packet,
        sub,
        unit,
    )


RECESSED, METAL, STRAP, SALT, BRONZE, COAT, SEAM, ALLOY, IVORY, FLANK, CLOUD = range(11)
HULL = (2.5, 2.6, 6.0)
SIDES = (-1, 1)
NAMES = tuple(
    f"C_{key}_{i}" for key, count in [("lane", 3), ("depot", 2), ("mid", 8)] for i in range(count)
)
RUST = {"C_lane_0", "C_depot_1", "C_mid_0", "C_mid_3", "C_mid_4", "C_mid_7"}
OLD = tuple(f"Rib_{i}" for i in range(5)) + ("DoorBar", "DoorBar2")


def pressed(m, level, width, courses, z, relief):
    """A pressed steel sheet. Each raised flange flattens into the two sills."""
    profile = (
        (0.0, 0.0, 0.66),
        (0.173, 0.0, 0.733),
        (0.277, 0.552, 0.992),
        (0.367, 1.0, 1.17),
        (0.633, 1.0, 1.17),
        (0.723, 0.552, 0.992),
        (0.827, 0.0, 0.733),
    )
    rows = ((-1.146, 0.0, 0.58), (-0.967, 0.97, 0.93), (0.967, 1.0, 1.0), (1.146, 0.0, 0.64))
    if level == 1:
        profile = (
            (0.0, 0.0, 0.65),
            (0.173, 0.0, 0.79),
            (0.342, 1.0, 1.17),
            (0.658, 1.0, 1.17),
            (0.827, 0.0, 0.79),
        )
        rows = ((-1.14, 1.0, 0.94), (1.14, 1.0, 1.0))
    pitch = width / courses
    cells = []
    for i in range(courses):
        cells.extend([(-width / 2 + (i + pos) * pitch, h, ao) for pos, h, ao in profile])
    cells.append((width / 2, 0.0, 0.66))
    prev = []
    for j, (y, rise, trim) in enumerate(rows):
        section = []
        lo = rows[max(0, j - 1)]
        hi = rows[min(j + 1, len(rows) - 1)]
        for k, (x, h, shine) in enumerate(cells):
            before = cells[max(0, k - 1)]
            after = cells[min(len(cells) - 1, k + 1)]
            rise_x = (after[1] - before[1]) * rise * relief / (after[0] - before[0])
            rise_y = (hi[1] - lo[1]) * h * relief / (hi[0] - lo[0])
            # The pressed crown is almost flat. Only the sloping webs
            # pick up the long reflection from the yard lights.
            if level == 2 and h in (0, 1):
                rise_x *= 0.17
            elif level == 1:
                rise_x *= 0.79
            v = m.smooth((x, y, z + rise * relief * h), (-rise_x, -rise_y, 1), FLANK, trim * shine)
            section.append(v)
        if prev:
            for i in range(1, len(cells)):
                a, b, c, d = prev[i - 1], prev[i], section[i], section[i - 1]
                m.indices.extend((a, c, b, a, d, c))
        prev = section


def frame(m, grade):
    m.mount((0, 0, 0))
    m.plate(0, 0, -0.016, 2.218, 2.359, 5.619, METAL)
    lip = 0.014 if grade == 2 else 0
    for sign in SIDES:
        m.mount((0, 0, 0), sign * pi / 2)
        pressed(m, grade, 5.738, 16, 1.147, 0.058)
        for side in SIDES:
            m.plate(0, side * 1.183, 1.155, 5.831, 0.17, 0.151, STRAP, lip, rim=SALT, rear=False)
            m.plate(side * 2.896, 0, 1.159, 0.162, 2.373, 0.159, COAT, lip, rim=SEAM, rear=False)
            m.plate(
                0, side * 1.115, 1.223, 5.687, 0.032, 0.029, ALLOY, 0.005 if grade == 2 else 0, rear=False
            )
            m.plate(
                side * 2.837, 0, 1.235, 0.024, 2.184, 0.017, METAL, 0.004 if grade == 2 else 0, rear=False
            )
            if grade == 2:
                for y in (-0.883, 0.0, 0.883):
                    m.stud(side * 2.909, y, 1.234, 0.022, BRONZE, 6)
                # The cargo lifter bears on a reinforced, dark-lined slot.
                m.plate(
                    side * 1.096,
                    -1.181,
                    1.229,
                    0.426,
                    0.127,
                    0.033,
                    BRONZE,
                    0.009,
                    0.022,
                    rim=ALLOY,
                    rear=False,
                )
                m.plate(
                    side * 1.096, -1.181, 1.241, 0.341, 0.082, 0.017, RECESSED, 0.006, 0.016, rear=False
                )
    for yaw in (0, pi):
        m.mount((0, 0, 0), yaw)
        for side in SIDES:
            m.plate(0, side * 1.176, 2.885, 2.343, 0.174, 0.15, STRAP, lip, rim=SALT, rear=False)
            m.plate(side * 1.137, 0, 2.887, 0.157, 2.319, 0.168, COAT, lip, rim=SEAM, rear=False)
    m.mount((0, 0, 0), pi)
    pressed(m, grade, 2.143, 6, 2.83, 0.087)


def lid(m, grade):
    # Bearing rails meet exactly at the handover between successive boxes.
    for sign in SIDES:
        m.mount((0, 0, 0), tilt=-sign * pi / 2)
        m.plate(0, 0, 1.175, 2.302, 5.857, 0.074, COAT, 0.01 if grade == 2 else 0, rear=False)
        for s in SIDES:
            m.plate(
                s * 1.056,
                0,
                1.253,
                0.247,
                5.68,
                0.094,
                METAL,
                0.009 if grade == 2 else 0,
                rim=SALT,
                rear=False,
            )
        if sign < 0:
            continue
        for i in range(-2, 3):
            m.plate(
                0,
                i * 1.17,
                1.228,
                2.132,
                0.172,
                0.078,
                STRAP,
                0.019 if grade == 2 else 0,
                rim=SEAM,
                rear=False,
            )
        if grade == 2:
            for i in range(-2, 2):
                center = (i + 0.5) * 1.17
                m.plate(0, center, 1.204, 1.881, 0.736, 0.049, COAT, 0.019, rim=SEAM, rear=False)


def corners(m, grade):
    # Terminal blocks bridge the seams at the ends of the bearing rails.
    for yaw in (0, pi):
        m.mount((0, 0, 0), yaw)
        for sx in SIDES:
            for sy in SIDES:
                x, y = sx * 1.121, sy * 1.184
                m.plate(
                    x, y, 2.918, 0.246, 0.232, 0.156, METAL, 0.018, 0.019 if grade == 2 else 0, rim=ALLOY
                )
                m.plate(
                    x, y, 2.993, 0.127, 0.094, 0.014, RECESSED, 0.004 if grade == 2 else 0, rear=False
                )
    if grade != 2:
        return
    for s in SIDES:
        m.mount((0, 0, 0), s * pi / 2)
        for sx in SIDES:
            for sy in SIDES:
                # Dark inset in the side of the corner casting.
                m.plate(sx * 2.92, sy * 1.184, 1.242, 0.085, 0.121, 0.016, RECESSED, 0.005, rear=False)
                m.plate(
                    sx * 2.73,
                    sy * 1.186,
                    1.227,
                    0.162,
                    0.102,
                    0.024,
                    BRONZE,
                    0.007,
                    rim=ALLOY,
                    rear=False,
                )
                m.stud(sx * 2.73, sy * 1.186, 1.235, 0.019, SALT)


def doors(m, grade):
    m.mount((0, 0, 0))
    for s in SIDES:
        x = 0.531 * s
        m.plate(x, 0, 2.847, 1.048, 2.241, 0.098, COAT, 0.012, rim=SEAM, rear=False)
        for y in (-0.78, -0.265, 0.265, 0.78):
            m.plate(
                x,
                y,
                2.89,
                0.898,
                0.392,
                0.044,
                FLANK,
                0.017 if grade == 2 else 0,
                0,
                rim=SEAM,
                rear=False,
            )
        m.plate(s * 0.035, 0, 2.91, 0.052, 2.212, 0.044, METAL, 0.008 if grade == 2 else 0, rear=False)
        if grade == 2:
            for y in (-0.85, 0.013, 0.85):
                m.plate(s * 0.981, y, 2.903, 0.233, 0.13, 0.062, STRAP, 0.012, rim=ALLOY, rear=False)
                m.stud(s * 0.91, y, 2.933, 0.021, SALT)
                m.mount((0, 0, 0), tilt=-pi / 2)
                m.turn(
                    1.041 * s,
                    -2.935,
                    y,
                    BRONZE,
                    [
                        (-0.079, 0.021, 0.63),
                        (-0.061, 0.038, 1.11),
                        (0.061, 0.038, 1.12),
                        (0.079, 0.021, 0.83),
                    ],
                    7,
                )
                m.mount((0, 0, 0))
            for y in (-0.989, -0.352, 0.38, 0.985):
                m.plate(x, y, 2.935, 0.14, 0.114, 0.084, METAL, 0.009, rim=SEAM, rear=False)
                m.plate(x, y, 2.976, 0.108, 0.054, 0.036, BRONZE, 0.009, rim=ALLOY, rear=False)
            # Two opposed hand levers with a retaining buckle.
            m.plate(
                0.384 * s, -0.23, 2.918, 0.546, 0.274, 0.049, STRAP, 0.011, 0.028, rim=SEAM, rear=False
            )
            m.plate(
                0.371 * s,
                -0.214,
                2.954,
                0.405,
                0.068,
                0.071,
                SALT,
                0.009,
                0.012,
                rim=ALLOY,
                turn=0.113 * s,
                rear=False,
            )
            m.plate(0.225 * s, -0.241, 2.969, 0.077, 0.143, 0.058, BRONZE, 0.013, rim=ALLOY, rear=False)
        m.mount((0, 0, 0), tilt=-pi / 2)
        m.turn(
            x,
            -2.946,
            0,
            SALT,
            [(-1.111, 0.027, 0.7), (-1.052, 0.034, 1.12), (1.052, 0.034, 1.12), (1.111, 0.026, 0.71)]
            if grade == 2
            else [(-1.1, 0.036, 0.79), (1.1, 0.036, 1.06)],
            9 if grade == 2 else 6,
            closed=False,
        )
        m.mount((0, 0, 0))


def crest(m, grade):
    # An enamel docket carries a folded dispatch motif. No glow is used on cargo.
    for sign in SIDES:
        m.mount((0, 0, 0), sign * pi / 2)
        x, y = 1.941, 0.426
        m.plate(x, y, 1.19, 1.117, 0.672, 0.047, STRAP, 0.009, 0.054, rim=SEAM, rear=False)
        m.plate(
            x,
            y,
            1.207,
            1.059,
            0.60,
            0.036,
            METAL,
            0.009 if grade == 2 else 0,
            0.051 if grade == 2 else 0,
            rim=BRONZE,
            rear=False,
        )
        m.plate(x, y, 1.228, 0.471, 0.282, 0.017, IVORY, 0.005 if grade == 2 else 0, rear=False)
        m.trace(
            [(x - 0.229, y + 0.131), (x, y - 0.028), (x + 0.229, y + 0.131)],
            1.239,
            0.041,
            0.012,
            STRAP,
            BRONZE,
            rear=False,
        )
        if grade == 2:
            m.turn(
                x,
                y - 0.029,
                1.238,
                BRONZE,
                [(-0.006, 0.048, 0.67), (0.007, 0.044, 1.14), (0.011, 0.033, 0.96)],
                8,
            )
            for side in SIDES:
                for stroke in range(3):
                    m.plate(
                        x + side * (0.364 - 0.013 * stroke),
                        y + 0.094 - 0.085 * stroke,
                        1.228,
                        0.174 - 0.027 * stroke,
                        0.037,
                        0.015,
                        BRONZE,
                        0.004,
                        rear=False,
                    )
                for ysign in SIDES:
                    m.stud(x + 0.469 * side, y + ysign * 0.242, 1.224, 0.019, SALT)


def distant(m):
    m.plate(0, 0, 0, 2.37, 2.423, 5.819, CLOUD)
    for sign in SIDES:
        m.mount((0, 0, 0), sign * pi / 2)
        for side in SIDES:
            m.plate(0, side * 1.203, 1.185, 5.958, 0.194, 0.123, STRAP)
            m.plate(side * 2.907, 0, 1.168, 0.18, 2.586, 0.164, METAL)
        m.plate(1.941, 0.426, 1.19, 1.117, 0.672, 0.059, STRAP, rear=False)
    m.mount((0, 0, 0))
    for side in SIDES:
        m.plate(side * 0.531, 0, 2.909, 1.044, 2.315, 0.068, COAT, rear=False)
        m.plate(side * 0.531, 0, 2.966, 0.076, 2.207, 0.068, SALT, rear=False)


def freight(level):
    m = Foundry()
    if not level:
        distant(m)
        return m
    for fn in (frame, lid, corners, doors, crest):
        fn(m, level)
    return m


def inspect(m, limit):
    count = len(m.indices) // 3
    if not 0 < count <= limit:
        raise ValueError(f"Dense exposed side: {count} faces vs {limit}")
    for p in m.points:
        if any(abs(v) > extent / 2 + 0.000001 for v, extent in zip(p, HULL)):
            raise ValueError(f"Cargo outside inherited stop at {p}")
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    for i in range(0, len(m.indices), 3):
        a, b, c = m.indices[i : i + 3]
        face = unit(cross(sub(m.points[c], m.points[a]), sub(m.points[b], m.points[a])))
        for k in (a, b, c):
            if sum(x * y for x, y in zip(face, normals[k])) < 0.33:
                raise ValueError(f"Loose corner at {m.points[k]}")
    return count


def bake(check):
    model = Foundry()
    saved = {}
    counts = []
    lod = []
    # Weld identical edge vertices shared between resolution levels.
    # ArrayMesh LOD keys are object-space errors in metres. Keep the
    # window's screen-space threshold and every inherited LOD bias intact.
    for grade, error, budget in ((2, 0, 5800), (1, 0.018, 1450), (0, 0.061, 205)):
        layer = freight(grade)
        counts.append(inspect(layer, budget))
        indices = []
        for i in layer.indices:
            point = tuple(round(v, 7) for v in layer.points[i])
            basis = bytes(layer.bases[8 * i : 8 * i + 8])
            uv = bytes(layer.attributes[8 * i : 8 * i + 8])
            key = (point, basis, uv)
            if key not in saved:
                saved[key] = len(model.points)
                model.points.append(point)
                model.bases.extend(basis)
                model.attributes.extend(uv)
            indices.append(saved[key])
        if grade == 2:
            model.indices = indices
        else:
            data = packet(struct.pack(f"<{len(indices)}H", *indices))
            lod.append(f'{error}, PackedByteArray("{data}")')
    text = model.text().replace('"primitive": 3', '"lods": [' + ", ".join(lod) + '],\n"primitive": 3')
    bounds = ", ".join(f"{v:.6f}" for v in [-v / 2 for v in HULL] + list(HULL))
    text = re.sub(r"AABB\([^)]+\)", f"AABB({bounds})", text, count=1)
    raw = text.encode("ascii")
    if len(raw) > 485000:
        raise ValueError(f"Oversized shared casting: {len(raw)} B")
    path = ROOT / "FreightBody.tres"
    if not path.exists() or path.read_bytes() != raw:
        if check:
            raise SystemExit("Rebuild FreightBody.tres")
        path.write_bytes(raw)
    print(
        f"FREIGHT_BODY_BAKE_RESULT triangles={counts} vertices={len(model.points)} bytes={len(raw)} failures=0"
    )


def assembly(name, base):
    """Read all eight sibling paths from the parent instead of assuming node order."""
    layout = LAYOUTS[0]
    visual = inherited((layout[0], layout[1], "Cover/" + name, {"Body": HULL}))
    index, key, branch, _ = visual[0]
    siblings = list(
        re.finditer(r'^\[node name="([^"]+)" [^\n]*parent="' + branch + r'" [^\n]*\]', base, re.M)
    )
    if len(siblings) != 8 or set(s[1] for s in siblings) != {"Body", *OLD}:
        raise ValueError(f"{name} no longer has the standard eight visuals")
    color = "68_freight_red" if name in RUST else "69_freight_blue"
    blocks = []
    for j, header in enumerate(siblings):
        part = header[1]
        record = base[header.end() :].split("\n\n", 1)[0]
        if 'type="MeshInstance3D"' not in header[0] or 'groups=["scene_surface"]' not in header[0]:
            raise ValueError(f"Unexpected part in {name}: {part}")
        if part == key:
            ext = re.search(r'material_override = ExtResource\("([^"]+)"\)', record)
            old_color = "v2_iron_crimson.tres" if name in RUST else "v2_iron.tres"
            if j != index or not ext or f'/{old_color}" id="{ext[1]}"' not in base:
                raise ValueError(f"{name} changed colour or order")
            props = f'material_override = ExtResource("{color}")\nmesh = ExtResource("67_freight")\n'
        else:
            if f'parent="{branch}/{part}"' in base or "script = " in record:
                raise ValueError(f"Cannot hide a functional node ({name}/{part})")
            props = "visible = false\n"
        node = f'[node name="{part}" parent="{branch}"'
        blocks.append((node, node + f' index="{j}"]\n' + props))
    return blocks


def mount(old):
    layout = LAYOUTS[0]
    base = (BASE / layout[1]).read_text()
    wanted = [
        ("ArrayMesh", "FreightBody", "67_freight"),
        ("Material", "FreightOxide", "68_freight_red"),
        ("Material", "FreightSlate", "69_freight_blue"),
    ]
    defs = []
    for kind, model, key in wanted:
        path = PREFIX + model + ".tres"
        line = f'[ext_resource type="{kind}" path="{path}" id="{key}"]'
        if line in old:
            continue
        if f'id="{key}"' in old or f'path="{path}"' in old:
            raise ValueError(f"Unrecognised binding for {model}")
        defs.append(line)
    new = old
    if defs:
        location = list(re.finditer(r"^\[ext_resource [^\n]*\]\n", new, re.M))[-1].end()
        new = new[:location] + "\n".join(defs) + "\n" + new[location:]
    blocks = []
    for name in NAMES:
        for tag, body in assembly(name, base):
            if body in old:
                continue
            if tag in old:
                raise ValueError(f"Review existing override {tag}")
            blocks.append(body)
    if blocks:
        last = list(
            re.finditer(r'^\[node [^\n]*parent="Generated/Navigation/Geometry[^"]*"[^\n]*\]', new, re.M)
        )[-1]
        location = new.index("\n\n", last.end()) + 2
        new = new[:location] + "\n".join(blocks) + "\n" + new[location:]
    return new


def bind(preview, write):
    name = LAYOUTS[0][0]
    path = BASE / name
    old = path.read_text()
    new = mount(old)
    if new != mount(new):
        raise ValueError("Repeated assembly changed the yard")
    if new != old:
        if preview:
            print("".join(difflib.unified_diff(old.splitlines(True), new.splitlines(True), name, name)))
        elif write:
            if path.read_text() != old:
                raise ValueError("FieldRailyard changed while reading")
            path.write_text(new)
        else:
            raise SystemExit("Freight bodies missing from FieldRailyard")
    print(f"FREIGHT_BODY_MOUNT_RESULT units={len(NAMES)} changes={int(new != old)} failures=0")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    mode = p.add_mutually_exclusive_group()
    for option in ("preview", "mount", "check"):
        mode.add_argument("--" + option, action="store_true")
    options = p.parse_args()
    bake(options.check or options.preview or options.mount)
    if options.preview or options.mount or options.check:
        bind(options.preview, options.mount)

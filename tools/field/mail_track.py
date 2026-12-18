"""Rebuild the Mail Run rail sections from the frozen D54 survey.

    python3 -B tools/field/mail_track.py
    python3 -B tools/field/mail_track.py --attach
    python3 -B tools/field/mail_track.py --check

The live Path3D, switch pivots, cart contacts, gates and collision stay
in the map. Three static indexed surfaces use the original three batches.
"""

from __future__ import annotations

import argparse
import base64
from math import hypot
from pathlib import Path
import re
import struct

if __package__:
    from .line_fittings import INK, IRON, BRONZE, SALT, ROOT, Mesh
else:
    from line_fittings import INK, IRON, BRONZE, SALT, ROOT, Mesh

GAME = Path(__file__).resolve().parents[2] / "game"
SOURCE = GAME / "d54/m3_railyard/D54Railyard.tscn"
STATION = GAME / "greyline/yard/FieldRailyard.tscn"
SPURS = ((0.0, 31.0), (12.0, -11.0))
ANCHORS = (
    ("Ballast", 4, "MailBed"),
    ("Sleepers", 5, "MailTies"),
    ("Rails", 6, "MailRails"),
)


TURNOUT = (
    ("Blade_-7", 0, "MailBlade"),
    ("Blade_7", 1, "MailBlade"),
    ("Tie", 1, "MailStretcher"),
)


def shift(p, direction, scale):
    return p[0] + direction[0] * scale, p[1] + direction[1] * scale


def normal(a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    length = hypot(dx, dz)
    if length < 0.01:
        raise ValueError(f"Degenerate track between {a} and {b}")
    return -dz / length, dx / length


def mean(a, b):
    return (a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5


def vertex(p, y):
    return p[0], y, p[1]


def survey():
    """Read the actual two stock rails and remove their 20 mm joint overlaps.
    Recover the full precision of the Godot bake on both Python versions.
    """
    text = SOURCE.read_text()
    tag = re.search(
        r'^\[node name="Rails".+parent="Track/Bed".+\]\n[^\n]+\nmesh = SubResource\("([^"]+)"',
        text,
        re.M,
    )
    section = text.split(f'[sub_resource type="ArrayMesh" id="{tag[1]}"]')[1].split("\n\n")[0]
    data = base64.b64decode(re.search(r'"vertex_data": PackedByteArray\("([^"]+)"', section)[1])
    count = int(re.search(r'"vertex_count": (\d+)', section)[1])
    if count != 48 * 150 or len(data) != count * 20:
        raise ValueError("Check the current 150 stock lengths before rebuilding")
    coords = [(x, z) for x, _, z in struct.iter_unpack("<fff", data[: 12 * count])]
    path = []
    ties = []
    for i in range(150):
        pts = coords[i * 48 : i * 48 + 48]
        rear = mean(mean(pts[0], pts[2]), mean(pts[24], pts[26]))
        front = mean(mean(pts[1], pts[3]), mean(pts[25], pts[27]))
        axis = normal(rear, front)
        along = axis[1], -axis[0]
        ties.append((mean(rear, front), axis))
        if i >= 130:
            continue
        start, end = shift(rear, along, 0.02), shift(front, along, -0.02)
        if path:
            if hypot(start[0] - path[-1][0], start[1] - path[-1][1]) > 0.00010:
                raise ValueError(f"Discontinuous baked survey at metre {i}")
            path[-1] = mean(path[-1], start)
        else:
            path.append(start)
        path.append(end)
    for n, (x, z) in enumerate(SPURS):
        for j in range(10):
            px, pz = ties[130 + n * 10 + j][0]
            assert abs(px - x) < 0.001 and abs(pz - z + j + 0.5) < 0.001
    # Straight rails need neither expansion slits every metre nor overdraw.
    # Retain each chord of the curve, plus break points at the moving tongues.
    result = [path[0]]
    for a, b, c in zip(path, path[1:], path[2:]):
        ab = normal(a, b)
        bc = normal(b, c)
        moving = any(abs(b[1] - z) < 0.64 or abs(b[1] - z - 4) < 0.64 for _, z in SPURS)
        if moving or abs(ab[0] - bc[0]) + abs(ab[1] - bc[1]) > 0.0001:
            result.append(b)
    result.append(path[-1])
    if not 48 <= len(result) <= 78:
        raise ValueError("Unexpected number of retained curves")
    return result, ties


def mitres(path):
    axes = [normal(a, b) for a, b in zip(path, path[1:])]
    yield path[0], axes[0]
    for a, b, p in zip(axes, axes[1:], path[1:]):
        norm = 1.0 + a[0] * b[0] + a[1] * b[1]
        yield p, ((a[0] + b[0]) / norm, (a[1] + b[1]) / norm)
    yield path[-1], axes[-1]


def sweep(mesh, route, profile, coats):
    prev = None
    for point, axis in mitres(route):
        row = [vertex(shift(point, axis, x), h) for x, h in profile]
        if prev is not None:
            for j, (material, lo, hi) in enumerate(coats):
                mesh.face([prev[j], prev[j + 1], row[j + 1], row[j]], material, [lo, hi, hi, lo])
        prev = row


def iron(rails, path, spur=False):
    """Worn silver railhead with a darker web above a pair of low rusted feet."""
    profile = [
        (-0.073, 0.116),
        (-0.064, 0.132),
        (-0.020, 0.141),
        (-0.020, 0.179),
        (-0.049, 0.195),
        (-0.049, 0.212),
        (-0.041, 0.220),
    ]
    coats = [
        (IRON, 0.56, 0.75),
        (BRONZE, 0.80, 0.51),
        (IRON, 0.56, 0.46),
        (INK, 0.35, 0.61),
        (IRON, 0.68, 0.82),
        (SALT, 0.87, 1.08),
    ]
    full = profile + [(-x, y) for x, y in reversed(profile)]
    finishes = coats + [(SALT, 0.96, 0.96)] + [(p, b, a) for p, a, b in reversed(coats)]
    for x in (-0.72, 0.72):
        # The standing spur is recessed 4 mm across the diamond. No
        # coplanar crown at the crossing and no change to the through rail.
        shape = [(x + dx, h - (0.004 if spur else 0.0)) for dx, h in full]
        sweep(rails, path, shape, finishes)


def timber(mesh, center, right, left, end, variant):
    dz = (right[1], -right[0])
    # Variation is keyed to the survey index, not runtime noise.
    w = 0.119 + ((variant * 17) % 7 - 3) * 0.003
    low, high = 0.039, 0.114
    shape = [(-w, low), (-w, 0.093), (-w + 0.018, high), (w - 0.018, high), (w, 0.093), (w, low)]
    # Width increases down the line. The cross section is swept east.
    ends = [
        [vertex(shift(shift(center, right, k), dz, z), y) for z, y in shape] for k in (left, end)
    ]
    a, b = ends
    for i in range(len(shape) - 1):
        mesh.face([a[i], b[i], b[i + 1], a[i + 1]], IRON)
    mesh.face(a, IRON)
    mesh.face(b[::-1], IRON)


def chair(mesh, point, side, along):
    """A dull steel cradle with two worn bronze track clips."""

    def pt(x, y, z):
        return vertex(shift(shift(point, side, x), along, z), y)

    mesh.face(
        [
            pt(x, 0.1165, z)
            for x, z in ((-0.17, -0.089), (0.17, -0.089), (0.17, 0.089), (-0.17, 0.089))
        ],
        IRON,
        0.66,
    )
    for sign in (-1, 1):
        # Two bends catch alternating light along the edge. Keep a dark
        # pocket between each track shoe and its fastener.
        edge = [(-0.151, 0.115), (-0.128, 0.144), (-0.093, 0.144), (-0.060, 0.129)]
        if sign > 0:
            edge = [(-x, y) for x, y in reversed(edge)]
        for i in range(3):
            x, y = edge[i]
            a, b = edge[i + 1]
            mesh.face(
                [pt(x, y, -0.055), pt(a, b, -0.055), pt(a, b, 0.055), pt(x, y, 0.055)],
                (IRON, BRONZE, IRON)[i],
                (0.78, 0.92, 0.94)[i],
            )


def sleepers(wood, steel, ties):
    keys = []
    for i, (p, axis) in enumerate(ties):
        # The two turnouts share long timbers until the beds are far enough
        # apart to take separate cross ties. Eliminate stacked oak faces.
        if i >= 130 and i % 10 < 7:
            continue
        left, right = -1.20, 1.20
        local = [-0.72, 0.72]
        if i < 130:
            for x, z in SPURS:
                if not 0 < z - p[1] < 7.05:
                    continue
                left = min(left, x - p[0] - 1.20)
                right = max(right, x - p[0] + 1.20)
                local = [k / axis[0] for k in local]
                axis = (1.0, 0.0)
                local += [x - p[0] - 0.72, x - p[0] + 0.72]
        else:
            # End the spur timbers before the fixed stop.
            if i % 10 == 9:
                continue
        timber(wood, p, axis, left, right, i)
        ordered = []
        for k in sorted(local):
            if ordered and k - ordered[-1] < 0.39:
                ordered[-1] = (ordered[-1] + k) * 0.5
            else:
                ordered.append(k)
        for k in ordered:
            t = shift(p, axis, k)
            chair(steel, t, axis, (axis[1], -axis[0]))
            keys.append(t)
    return len(keys)


def tongue():
    """A travelling tongue with a flat shoe, mill scale and a burnished land.

    In the heritage map both cuboids had their entire upper face coincident
    with the steel. Shear the neutral shape about the *existing* hinge: a 4°
    signal throw seats it beside the fixed rail, below the running surface.
    """
    steel = Mesh()
    heel = [
        (-0.031, -0.021),
        (-0.020, 0.015),
        (-0.024, 0.031),
        (-0.018, 0.038),
        (0.018, 0.038),
        (0.025, 0.031),
        (0.022, 0.007),
        (0.034, -0.021),
    ]
    coats = [BRONZE, IRON, SALT, SALT, SALT, IRON, BRONZE, INK]
    # Toe narrows towards the nose. Width and depth share one scale factor
    # so the connecting facets remain planar.
    last = None
    for d, k in [
        (0.015, 0.84),
        (0.053, 1.0),
        (2.94, 1.0),
        (3.44, 0.87),
        (3.90, 0.52),
        (3.987, 0.27),
    ]:
        x = -0.109 - d * 0.069926812
        row = [(x + a * k, b * k + 0.027 * (1 - k), 2.0 - d) for a, b in heel]
        if last is None:
            # Close the gently concave end with two saddles and the crown.
            for i in range(len(row)):
                steel.face([row[i], row[i - 1], (x, 0.009, 2.0 - d)], IRON, 0.73)
        else:
            for i, coat in enumerate(coats):
                n = (i + 1) % len(row)
                steel.face(
                    [last[i], last[n], row[n], row[i]],
                    coat,
                    (0.68, 0.84, 1.10, 0.92, 0.97, 0.91, 0.67, 0.4)[i],
                )
        last = row
    for i in range(len(row)):
        steel.face([row[i - 1], row[i], (x, 0.021, 2.0 - d)], IRON, 0.87)
    # The lower face sits on the chairs and at the pivot. The riveted jaw
    # moves with the casting rather than clipping through the static rail.
    for d in (0.13, 3.25):
        steel.mount((-0.109 - d * 0.069926812, -0.055, 2.0 - d), yaw=0.06981317, tilt=-1.570796327)
        steel.plate(
            -0.026, 0, 0.019, 0.119, 0.169, 0.038, IRON, 0.006, 0.014, rim=BRONZE, rear=False
        )
        steel.plate(-0.042, 0, 0.047, 0.042, 0.1, 0.025, BRONZE, 0.005, 0.008, rim=SALT, rear=False)
        steel.stud(-0.05, 0, 0.059, 0.014)
    return steel


def stretcher():
    """Red oxide crossbar, stops, recessed slot and two hex caps per end."""
    beam = Mesh()
    oxblood = 8
    beam.mount((0, 0, 0), tilt=-1.570796327)
    beam.plate(-0.119, 0, -0.013, 2.22, 0.192, 0.034, oxblood, 0.009, 0.032, rim=BRONZE)
    for x in (-1.165, 0.928):
        beam.plate(x, 0, 0.017, 0.108, 0.16, 0.029, IRON, 0.006, 0.018, rim=SALT, rear=False)
        for y in (-0.037, 0.037):
            beam.stud(x, y, 0.031, 0.026)
    beam.plate(-0.087, 0, 0.012, 0.745, 0.126, 0.022, BRONZE, 0.006, 0.018, rear=False)
    beam.plate(-0.087, 0, 0.022, 0.696, 0.069, 0.008, INK, clip=0.014, rear=False)
    for x in (-0.317, -0.087, 0.143):
        beam.plate(x, 0, 0.031, 0.147, 0.032, 0.014, SALT, 0.003, 0.004, rear=False)
    return beam


def bake():
    path, ties = survey()
    bed, wood, rails = Mesh(), Mesh(), Mesh()
    iron(rails, path)
    bank = [(-1.6, 0.002), (-1.43, 0.049), (1.43, 0.049), (1.6, 0.002)]
    stone = [(IRON, 1, 1)] * 3
    sweep(bed, path, bank, stone)
    for x, z in SPURS:
        iron(rails, [(x, z - 1.71), (x, z - 9.60)], True)
        sweep(bed, [(x, z - 0.45), (x, z - 9.62)], [(a, b - 0.005) for a, b in bank], stone)
    count = sleepers(wood, rails, ties)
    values = [bed, wood, rails, tongue(), stretcher()]
    tris = [len(m.indices) // 3 for m in values]
    data = [m.text().encode() for m in values]
    if sum(tris) > 12700 or sum(map(len, data)) > 1630000:
        raise ValueError(f"Track budget {tris} / {list(map(len, data))}")
    print(
        "TRACK_SURVEY",
        len(path),
        "joints",
        count,
        "chairs",
        tris,
        "faces",
        sum(map(len, data)),
        "bytes",
    )
    return data


def attach(text):
    for name, i, key in ANCHORS + TURNOUT:
        spec = f'[ext_resource type="ArrayMesh" path="res://assets/client/greyline/fittings/{key}.tres" id="bed_{key}"]\n'
        if spec not in text:
            j = text.index("[sub_resource ")
            text = text[:j] + spec + text[j:]
    parts = []
    for name, i, key in ANCHORS:
        row = (
            f'[node name="{name}" parent="Track/Bed" index="{i}"]\n'
            f'mesh = ExtResource("bed_{key}")\n'
        )
        if name == "Rails":
            row += 'material_override = ExtResource("throw_livery")\n'
        parts.append(row + "\n")
    section = "".join(parts)
    if not all(text.count(s) == 1 for s in parts):
        if 'parent="Track/Bed"' in text:
            raise ValueError("Unexpected bed assignment")
        j = text.index('[node name="Post" parent="Track/PointsS1/Signal"')
        text = text[:j] + section + text[j:]
    for yard in (1, 2):
        stop = f'[node name="Post" parent="Track/PointsS{yard}/Signal"'
        row = ""
        for node, index, item in TURNOUT:
            parent = f"Track/PointsS{yard}"
            if node.startswith("Blade"):
                parent += "/Blades"
            row += (
                f'[node name="{node}" parent="{parent}" index="{index}"]\n'
                f'mesh = ExtResource("bed_{item}")\n'
                'material_override = ExtResource("throw_livery")\n\n'
            )
        if row not in text:
            if 'parent="Track/PointsS%d/Blades"' % yard in text:
                raise ValueError("The switch has changed")
            j = text.index(stop)
            text = text[:j] + row + text[j:]
    return text


def main():
    cli = argparse.ArgumentParser()
    mode = cli.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = cli.parse_args()
    data = bake()
    for raw, (_, _, key) in zip(data, ANCHORS + TURNOUT[::2]):
        file = ROOT / (key + ".tres")
        if not file.is_file() or raw != file.read_bytes():
            if args.check or args.attach:
                raise SystemExit(f"Rebuild {key}")
            file.write_bytes(raw)
    if args.check or args.attach:
        text = STATION.read_text()
        updated = attach(text)
        if attach(updated) != updated:
            raise ValueError("Unstable bed assembly")
        if text != updated:
            if args.check:
                raise SystemExit("Missing bed on the line")
            STATION.write_text(updated)
    print("MAIL_TRACK_BAKE_RESULT groups=3 moving=4 ties=2 failures=0")


if __name__ == "__main__":
    main()

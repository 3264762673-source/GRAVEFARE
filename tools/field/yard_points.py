"""Machine the M3 signal and snowplough in their original local envelopes.

Run python3 -B tools/field/yard_points.py to bake the three ArrayMesh files.
--attach updates only the five mesh references in the inherited field scene.
--check verifies both baking and attachment without writing.
"""
from __future__ import annotations

import argparse
from math import isfinite, pi
from pathlib import Path
import re
import struct

if __package__:
    from .line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, packet
    from .span_car import Coach, cross, dot, sub, unit
    from .throw_lantern import normal
else:
    from line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, packet
    from span_car import Coach, cross, dot, sub, unit
    from throw_lantern import normal


GAME = Path(__file__).resolve().parents[2] / "game"
SCENE = GAME / "greyline/yard/FieldRailyard.tscn"
SIGNALS = ("Track/PointsS1/Signal", "Track/PointsS2/Signal")
PAINT = 'ExtResource("throw_livery")'


def post(grade: int) -> Coach:
    """Ribbed standard on a bell foot. Heights here are measured from the bed."""
    m = Coach()
    m.mount((0, -1.6, 0), tilt=-pi / 2)
    profile = [
        (.070, 0, IRON, .43), (.070, .096, IRON, .90),
        (.064, .116, SALT, 1.11), (.064, .386, TEAL, .91),
        (.070, .401, BRONZE, .90), (.070, .448, BRONZE, 1.07),
        (.054, .511, IRON, .78), (.054, 2.735, TEAL, .96),
        (.069, 2.773, SALT, 1.12), (.069, 2.806, IRON, .91),
        (.059, 2.822, BRONZE, .94), (.059, 3.2, IRON, .42),
    ]
    if grade == 0:
        profile = [profile[i] for i in (0, 1, 4, 5, 6, 7, 8, 9, 11)]
    m.spin(0, 0, profile, (8, 8, 12)[grade], cap=False)
    if grade:
        for y in (.60, 2.63):
            m.spin(0, 0, [
                (.049, y-.059, INK, .43), (.065, y-.041, IRON, .83),
                (.065, y-.027, SALT, 1.11), (.062, y+.024, BRONZE, .91),
                (.066, y+.036, SALT, 1.1), (.049, y+.051, IRON, .57),
            ], 8 if grade == 1 else 12, cap=False)
        for sign in (-1, 1):
            m.mount((0, 0, 0), yaw=sign*pi/2)
            m.plate(0, .015, .054, .043, 1.974, .020, IRON, .005, .012,
                    rim=SALT, rear=False)
            if grade == 2:
                m.plate(0, .015, .064, .017, 1.869, .007, BRONZE, .002, rear=False)
        m.mount((0, 0, 0))
        m.plate(0, -1.345, .056, .072, .182, .020, IRON, .007, .017, rim=SALT)
        if grade == 2:
            for y in (-1.402, -1.288):
                m.stud(0, y, .065, .007, BRONZE)
            for yaw in (0, pi):
                m.mount((0, 0, 0), yaw)
                m.plate(0, .015, .052, .024, 1.963, .020, INK, .004, rear=False)
                m.plate(0, .015, .062, .012, 1.876, .004, GLAZE, .001, rear=False)
    return m


def hood(grade: int) -> Coach:
    """Deep rear access plate, stepped lens socket and water-shedding brow.

    The existing live lens is centred at (0, .05, .18), radius .16. Keep
    the yoke behind its equator and the socket clear of the glass.
    """
    m = Coach()
    if grade:
        m.mould(0, 0, .068, .50, .80, .198, .116, .033, TEAL, rim=IRON,
                steps=grade+1, roll=grade, rear=True)
    else:
        m.plate(0, 0, -.031, .50, .80, .198, TEAL, .026, .087, rim=IRON)
    rim = [
        (.194, .056, INK, .48), (.224, .076, IRON, .71),
        (.224, .097, IRON, .91), (.213, .111, SALT, 1.17),
        (.202, .116, BRONZE, 1.01), (.197, .135, BRONZE, 1.06),
        (.187, .140, GILT, 1.09), (.172, .135, IRON, .89),
        (.167, .124, INK, .81), (.164, .063, INK, .44),
    ]
    if grade < 2:
        rim = [rim[i] for i in ((0, 3, 6, 8, 9) if grade == 0 else (0, 2, 3, 5, 6, 8, 9))]
    m.spin(0, .05, rim, (12, 16, 24)[grade], cap=False)
    m.arc(0, .05, .099, .225, .245, 22, 158, .031, .102,
          IRON, SALT, steps=(6, 10, 16)[grade], rear=False)
    m.plate(0, -.272, .070, .326, .122, .044, IRON, .010, .034,
            rim=BRONZE, rear=False)
    if grade:
        for side in (-1, 1):
            m.stud(.116*side, -.272, .091, .023, SALT)
            m.plate(.178*side, -.218, .068, .057, .182, .039, BRONZE,
                    .010, .017, turn=side*-.35, rim=IRON, rear=False)
        for y in (-.249, -.293):
            m.plate(0, y, .093, .136, .020, .014, INK, .005, rim=SALT, rear=False)
        if grade == 2:
            for side in (-1, 1):
                m.mount((0, 0, 0), yaw=side*pi/2)
                m.plate(-.051*side, .006, .236, .039, .431, .028, IRON,
                        .008, .014, rim=BRONZE, rear=False)
    # The reverse side is close to the camera after leaving the switch.
    m.mount((0, 0, 0), yaw=pi)
    m.plate(0, .012, .135 if not grade else .129, .399, .638, .030, IRON, .010, .060,
            rim=SALT, rear=False)
    if grade:
        for y in (-.071, .005, .081):
            m.plate(0, y, .146, .278, .047, .008, INK, .003, .021, rear=False)
    return m


def pressing(m: Coach, left: float, right: float, grade: int, paint: int):
    """One folded panel, creased along the direction of travel.

    Each face has a physical slope in both directions. Adjacent stampings
    terminate on a recessed web rather than sharing a coplanar front.
    """
    rows = [
        (-.403, .088, IRON, .48), (-.304, .124, SALT, 1.09),
        (-.249, .108, paint, .94), (.222, .070, paint, 1.02),
        (.280, .084, SALT, 1.11), (.354, .046, IRON, .88),
        (.412, -.042, TEAL, .61),
    ]
    if grade == 0:
        rows = [rows[i] for i in (0, 1, 4, 6)]
    elif grade == 1:
        rows = [rows[i] for i in (0, 1, 2, 4, 6)]

    def shape(y, z):
        out = []
        for x, rise in ((left, -.019), (left+.020, 0), (right-.020, 0), (right, -.019)):
            out.append((x, y, z+rise-.049*abs(x)))
        return out if grade else [out[0], out[-1]]

    rings = [shape(y, z) for y, z, _, _ in rows]
    for i, (a, b) in enumerate(zip(rings, rings[1:])):
        ao, bright = rows[i][3], rows[i+1][3]
        for j in range(len(a)-1):
            finish = rows[i+1][2] if not grade or j == 1 else IRON
            m.face([a[j], a[j+1], b[j+1], b[j]], finish, (ao, ao, bright, bright))
        for j in (0, -1):
            side = [a[j], b[j], (*b[j][:2], -.145), (*a[j][:2], -.145)]
            m.face(side if j == 0 else side[::-1], IRON, (.79, .79, .42, .42))


def apron(grade: int) -> Coach:
    """The solid cart keeps its slanted local frame. The nose faces -Z."""
    m = Coach()
    m.mount((0, 0, 0), yaw=pi)
    m.plate(0, -.008, -.103, 2.84, 1.034, .144, IRON, .023, .061, rim=TEAL)
    m.plate(0, .492, -.105, 2.786, .116, .130, TEAL, .029, .047, rim=SALT)
    m.plate(0, -.461, .027, 2.900, .178, .228, IRON, .039, .058, rim=SALT)
    m.plate(0, -.461, .149, 2.704, .071, .052, SALT, .012, .025,
            rim=IRON, rear=False)
    # Five angled sections meet at the cast shoe under the nose.
    cuts = (-1.35, -.867, -.282, .282, .867, 1.35)
    for i, (x, xx) in enumerate(zip(cuts, cuts[1:])):
        pressing(m, x+.009, xx-.009, grade, TEAL if i % 2 else IRON)
    for side in (-1, 1):
        if grade == 2:
            m.mould(1.367*side, -.01, .098, .166, .926, .240, .063,
                    .039, TEAL, rim=SALT, rear=True)
        else:
            m.plate(1.367*side, -.01, -.022, .166, .926, .240, TEAL, .039,
                    .063, rim=SALT)
        if grade:
            m.plate(1.371*side, .005, .099, .077, .611, .035, IRON, .014,
                    .028, rim=BRONZE, rear=False)
            for y in (-.335, .337):
                m.stud(1.368*side, y, .096, .037, BRONZE)
        for x, run in ((.282, .148), (.867, -.12)):
            lip = .153 - .047*x
            m.plate(x*side, -.006, lip-.088, .104, .790, .176,
                    IRON, .022, .039 if grade else 0.0, rim=SALT, rear=False)
            if grade:
                m.plate((x+.116)*side, -.017, lip-.102, .062, .513,
                        .166, TEAL, .014, .017 if grade == 2 else 0.0,
                        turn=run*side, rim=IRON, rear=False)
                if grade == 2:
                    for y in (-.318, .305):
                        m.stud(side*x, y, lip-.001, .032, BRONZE)
            if grade == 2:
                m.plate(side*x, -.01, lip+.001, .024, .418, .010,
                        INK, .003, .011, rear=False)
    if grade:
        m.plate(0, .002, .071, .358, .403, .174, TEAL, .031, .074,
                rim=BRONZE, rear=False)
        for y in (-.075, 0, .075):
            m.plate(0, y, .157, .183, .035, .028, IRON, .009, .016, rim=SALT, rear=False)
        if grade == 2:
            for x in (-1.166, -.694, -.274, .274, .694, 1.166):
                m.stud(x, -.403, .124, .024, IRON)
            for side in (-1, 1):
                for y in (-.124, .124):
                    m.stud(.119*side, y, .157, .025, SALT)
            for x in (-1.174, -.67, -.39, 0, .39, .67, 1.174):
                m.stud(x, .459, -.042, .031, BRONZE)
    return m


# Distances are object-space errors in metres. All levels use the same
# extents, UV convention and material as the nearest indexed surface.
PARTS = {
    "PointsPost": (post, (.14, 3.2, .14), (800, 480, 140), (.016, .044)),
    "PointsHood": (hood, (.5, .8, .3), (1120, 700, 270), (.018, .046)),
    "CartApron": (apron, (2.9, 1.1, .35), (1850, 1000, 450), (.022, .062)),
}


def inspect(key, mesh, size, limit, finish=GLAZE):
    count = len(mesh.indices) // 3
    if not 0 < count <= limit:
        raise ValueError(f"{key} exceeds its {limit} triangle allowance")
    for extent, axis in zip(size or (), zip(*mesh.points)):
        if abs(min(axis) + extent/2) > 1e-6 or abs(max(axis) - extent/2) > 1e-6:
            raise ValueError(f"{key} left the original bounds")
    paint = list(struct.iter_unpack("<ff", mesh.attributes))
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", mesh.bases)]
    faces = set()
    for j in range(0, len(mesh.indices), 3):
        tri = mesh.indices[j:j+3]
        a, b, c = verts = tuple(mesh.points[n] for n in tri)
        face = unit(cross(sub(c, a), sub(b, a)))
        positions = tuple(sorted(verts))
        if positions in faces:
            raise ValueError(f"{key} contains duplicate faces")
        faces.add(positions)
        for n in tri:
            coat, ao = paint[n]
            if not INK <= coat <= finish or coat != paint[tri[0]][0] or not .25 <= ao <= 1.201:
                raise ValueError(f"{key} invalid finish on face {j//3}")
            if dot(face, normals[n]) <= .05 or not all(map(isfinite, mesh.points[n])):
                raise ValueError(f"{key} invalid winding on face {j//3}")
        if key == "CartApron":
            # Both front lamps have a lower edge at y=1.24 in cart space.
            x0, x1 = min(p[0] for p in verts), max(p[0] for p in verts)
            if any(x0 <= x+.17 and x1 >= x-.17 for x in (-.95, .95)):
                if max(.75+.906*y-.423*z for _, y, z in verts) >= 1.24:
                    raise ValueError("Fold obscures a cab light")
        elif key == "PointsHood" and max(v[2] for v in verts) >= .18:
            raise ValueError("Visor projects over the lamp equator")
    return count


def encode(key, parts=PARTS, finish=GLAZE, validate=None):
    """Store all distance tiers on one indexed surface with a true, unpadded AABB."""
    build, size, limits, thresholds = parts[key]
    model = Coach()
    shared = {}
    lods, counts = [], []
    for grade, limit in zip((2, 1, 0), limits):
        level = build(grade)
        counts.append(inspect(key, level, size, limit, finish))
        if validate is not None:
            validate(key, level, grade)
        indices = []
        for i in level.indices:
            pos = tuple(round(q, 8) for q in level.points[i])
            basis = bytes(level.bases[8*i:8*i+8])
            uv = bytes(level.attributes[8*i:8*i+8])
            signature = (pos, basis, uv)
            if signature not in shared:
                shared[signature] = len(model.points)
                model.points.append(pos)
                model.bases += basis
                model.attributes += uv
            indices.append(shared[signature])
        if grade == 2:
            model.indices = indices
        else:
            buf = struct.pack(f"<{len(indices)}H", *indices)
            lods.append(f'{thresholds[1-grade]}, PackedByteArray("{packet(buf)}")')
    text = model.text().replace('"primitive": 3', '"lods": [' + ", ".join(lods) + '],\n"primitive": 3')
    ranges = [(min(axis), max(axis)) for axis in zip(*model.points)]
    box = ", ".join(f"{v:.6f}" for v in [lo for lo, _ in ranges] + [hi-lo for lo, hi in ranges])
    text = re.sub(r"AABB\([^)]+\)", f"AABB({box})", text, count=1)
    return text.encode("ascii"), counts


def header(scene, parent, name):
    pattern = rf'^\[node name="{name}" [^\n]*parent="{re.escape(parent)}"[^\n]*\]$'
    matches = list(re.finditer(pattern, scene, re.MULTILINE))
    if len(matches) != 1:
        raise ValueError(f"Expected one inherited {parent}/{name}")
    return matches[0]


def mount(scene: str) -> str:
    """Bind the fittings without serialising the parent map or replacing its groups."""
    yard = (GAME / "d54/m3_railyard/D54Railyard.tscn").read_text(encoding="utf-8")
    cart = (GAME / "d54/common/TransportCart.tscn").read_text(encoding="utf-8")
    surface = 'id="throw_livery"]'
    if scene.count(surface) != 1:
        raise ValueError("Missing carriage enamel")
    declarations = []
    for name in PARTS:
        path = f"res://assets/client/greyline/fittings/{name}.tres"
        declaration = f'[ext_resource type="ArrayMesh" path="{path}" id="yard_{name}"]'
        if declaration not in scene:
            if path in scene or f'id="yard_{name}"' in scene:
                raise ValueError(f"{name} already attached under a different identity")
            declarations.append(declaration)
    if declarations:
        scene = scene.replace(surface, surface + "\n" + "\n".join(declarations))
    parts = [(parent, "Post", "PointsPost") for parent in SIGNALS]
    parts += [(parent, "Head", "PointsHood") for parent in SIGNALS]
    parts += [(parent, "Lamp", None) for parent in SIGNALS]
    parts.append(("Track/Cart", "Plow", "CartApron"))
    for parent, node, key in parts:
        base = header(cart, ".", node) if node == "Plow" else header(yard, parent, node)
        group = "scene_surface_exempt" if node == "Lamp" else "scene_surface"
        current = header(scene, parent, node)
        if f'"{group}"' not in base[0] or '"field_foreground"' not in current[0]:
            raise ValueError(f"Lost a surface or camera group on {parent}/{node}")
        if key is None:
            continue
        start = current.end()
        end = scene.index("\n[", start)
        body = scene[start:end]
        for prop, value in (("mesh", f'ExtResource("yard_{key}")'), ("material_override", PAINT)):
            line = f"{prop} = {value}"
            if line in body.splitlines():
                continue
            if re.search(rf"^{prop} =", body, re.MULTILINE):
                raise ValueError(f"Conflicting {prop} override at {parent}/{node}")
            body = "\n" + line + body
        scene = scene[:start] + body + scene[end:]
    return scene


def main():
    args = argparse.ArgumentParser(description=__doc__)
    options = args.add_mutually_exclusive_group()
    options.add_argument("--attach", action="store_true")
    options.add_argument("--check", action="store_true")
    flags = args.parse_args()
    generated = {}
    for name in PARTS:
        data, counts = encode(name)
        generated[ROOT / f"{name}.tres"] = data
        print(f"{name} triangles={counts} bytes={len(data)}")
    size = sum(map(len, generated.values()))
    if size > 415000:
        raise ValueError(f"Shared fitting budget exceeded ({size} bytes)")
    for path, data in generated.items():
        if not path.exists() or path.read_bytes() != data:
            if flags.attach or flags.check:
                raise SystemExit(f"Rebuild {path.name} first")
            path.write_bytes(data)
    if flags.check or flags.attach:
        source = SCENE.read_text(encoding="utf-8")
        updated = mount(source)
        if mount(updated) != updated:
            raise ValueError("Non-idempotent yard attachment")
        if updated != source:
            if flags.check:
                raise SystemExit("Attach yard_points.py to the field scene")
            SCENE.write_text(updated, encoding="utf-8")
    print(f"YARD_POINTS_BAKE_RESULT meshes=3 bytes={size} failures=0")


if __name__ == "__main__":
    main()

"""Bake the bridge, curbs and charged caps in the FieldBelfry scene.

python3 -B tools/field/belfry_span.py bakes the three moving meshes.
Use --attach separately to update FieldBelfry and its Sanctum ornament.
Use --check to compare the authored ironwork and scene without writing.
"""
from __future__ import annotations

import argparse
from math import cos, pi, sin
import re
import struct

if __package__:
    from . import yard_points
    from .line_fittings import BRONZE, INK, IRON, ROOT, SALT
    from .span_car import Coach, OXBLOOD
else:
    import yard_points
    from line_fittings import BRONZE, INK, IRON, ROOT, SALT
    from span_car import Coach, OXBLOOD

BASE = yard_points.GAME / "d54/m1_belfry/D54Belfry.tscn"
SCENE = yard_points.GAME / "induction/FieldBelfry.tscn"
PARENT = "Belfry/Bridge"
WEB = "BelfryCurb"
BED = "BelfryTread"
RAIL = "BelfryCoping"
SANCTUM = yard_points.GAME / "induction/sanctum/Sanctum.tscn"


def curb(grade):
    """Six cassettes between the seven existing staples on span.obj.

    Distances measured from the walking plane. The inboard hand rail is at
    577–631 mm. Keep the centre of each cassette connected to it on both
    handed copies and the full width of the 897 mm cap supported.
    """
    m = Coach()
    m.mount((0, -.45, 0))
    # Rolled sections span the full six metres. A solid spine remains
    # behind every seam, including from a low camera beside the hoist.
    m.plate(0, .45, 0, .168, .866, 5.962, OXBLOOD)
    m.plate(0, .039, 0, .24, .078, 6, IRON)
    m.mount((0, -.45, 0), tilt=-pi/2)
    m.plate(0, 0, .869, .24, 6, .062, IRON, .013, rim=BRONZE)
    m.mount((0, -.45, 0))
    m.plate(0, .604, 0, .24, .045, 5.976, BRONZE)
    for sign in (-1, 1):
        m.mount((0, -.45, 0), yaw=sign*pi/2)
        # A bare-steel return along the foot and a narrow reveal beneath
        # the live hand rail. Both are recessed inside the original curb.
        m.plate(0, .097, .092, 5.988, .065, .049, IRON, .012, rim=SALT, rear=False)
        m.plate(0, .788, .091, 5.968, .123, .04, OXBLOOD, .014, rim=BRONZE, rear=False)
        if grade:
            m.plate(0, .55, .09, 5.943, .065, .048, IRON, .014, rim=SALT, rear=False)
            for bay in range(-3, 3):
                x = .91*(bay+.5)
                m.plate(x, .326, .088, .786, .419, .034, OXBLOOD, .016, .052,
                        rear=False, rim=BRONZE, ao=.88)
                if grade == 2:
                    # Embossed flutes with darker feet. The long facet
                    # picks up the lamplight as the player crosses.
                    m.plate(x, .333, .105, .618, .079, .024, IRON, .011,
                            rear=False, rim=SALT, ao=.81)
                    for s in (-1, 1):
                        m.stud(x+s*.321, .452, .103, .021, BRONZE)
                        m.stud(x+s*.321, .204, .103, .021, IRON)
            for i in range(-3, 4):
                m.plate(.91*i, .448, .096, .144, .795, .043, IRON, .014,
                        rim=BRONZE, rear=False)
        for end in (-1, 1):
            m.plate(end*2.883, .459, .09, .198, .763, .043, OXBLOOD, .018,
                    rim=IRON, rear=False)
            if grade:
                for y in (.207, .695):
                    m.plate(end*2.874, y, .108, .108, .092, .024, BRONZE, .008,
                            rim=IRON, rear=False)
        # The end plate closes the spine without narrowing the entrance.
        m.mount((0, -.45, 0), yaw=pi if sign < 0 else 0)
        m.plate(0, .452, 2.957, .232, .809, .065, IRON, .018,
                rim=BRONZE, rear=False)
        if grade:
            m.plate(0, .453, 2.988, .111, .577, .024, OXBLOOD, .012,
                    rim=IRON, rear=False)
    return m


def tread(grade):
    """Six-metre bridge pan with a flush register for the live lift icon.

    The capstan shader carries all luminous inlay. No new vertex rises
    above y = 0. Raised anti-slip lugs sit in shallow recesses outboard of
    the 1.143 m powered strip, away from the central emblem.
    """
    m = Coach()
    m.mount((0, .22, 0), tilt=-pi/2)
    m.plate(0, 0, -.231, 2.943 if grade else 3, 6, .418, IRON, .025, .036, rim=BRONZE, ao=.72)
    if not grade:
        m.plate(0, 0, -.026, 2.965, 5.981, .052, IRON, .015, rim=SALT, rear=False)
        return m
    for sign in (-1, 1):
        m.plate(sign*1.368, 0, -.027, .259, 5.962, .054, OXBLOOD, .013,
                rim=BRONZE, rear=False)
        m.plate(sign*1.191, 0, -.036, .145, 5.954, .048, INK, .006, rear=False)
        m.plate(sign*1.047, 0, -.023, .204, 5.988, .046, IRON, .009,
                rim=BRONZE, rear=False)
        if grade == 2:
            for i in range(-5, 6):
                m.plate(sign*1.194, .546*i, -.013, .075, .434, .026, IRON, .009, rim=SALT, rear=False)
        # A continuous tie strip backs the two rows of rivets.
        m.plate(sign*.894, 0, -.034, .087, 5.963, .04, BRONZE, .008, rim=IRON, rear=False)
        if grade == 2:
            for i in range(-5, 6):
                m.stud(sign*.894, .533*i, -.015, .021, SALT)
    m.plate(0, 0, -.023, 1.684, 2.238, .046, IRON, .011, .031,
            rim=SALT, rear=False)
    for end in (-1, 1):
        for j in range(6):
            m.plate(0, end*(1.284+.306*j), -.022, 1.68, .293, .044, IRON, .011,
                    .032, rim=SALT, rear=False)
        # Recessed sill and a narrow chamfer on each approach.
        m.plate(0, end*2.982, -.023, 1.622, .036, .042, BRONZE, .008,
                rim=IRON, rear=False)
        m.mount((0, .22, 0), yaw=end*pi/2)
        m.plate(0, -.244, 1.461, 5.932, .231, .078, OXBLOOD, .016, .041,
                rim=IRON, rear=False)
        m.mount((0, .22, 0), tilt=-pi/2)
    return m


# The Sanctum shader selects a material with floor(U * 6). As in the
# original OBJ, only the existing two live strips on each side use 2.
DARK, ALLOY, LIGHT = 0.083333, .25, .416667


def handrail(m, sign, grade):
    """A turned brass grip with a continuous dark fillet at the back."""
    x = 1.2255 * sign
    m.mount((0, 0, 0))
    if not grade:
        m.plate(sign*1.231, .604, 0, .065, .054, 5.98, ALLOY)
        return
    m.plate(sign*1.249, .604, 0, .029, .03, 5.963, DARK)
    r = .0235 if grade == 2 else .027
    ends = [(.017, -2.99), (r, -2.972), (r, 2.972), (.017, 2.99)]
    count = 12 if grade == 2 else 8
    m.spin(x, .604, [(rad, z, ALLOY, .5) for rad, z in ends], count)
    m.face([(x+cos(i*2*pi/count)*.017, .604+sin(i*2*pi/count)*.017, -2.99)
            for i in reversed(range(count))], ALLOY)
    if grade == 2:
        for i in range(-3, 4):
            z = i*.91
            m.spin(x, .604, [(.022, z-.048, ALLOY, .5), (.027, z-.038, ALLOY, .5),
                              (.027, z+.038, DARK, .5), (.022, z+.048, ALLOY, .5)],
                   8, cap=False)


def harness(grade):
    """Folded bronze coping, two grips and fourteen iron retaining straps.

    Local frame, light-channel UVs and every contact surface match the
    existing ornament shader. Its shared charge continues to own both banks.
    """
    m = Coach()
    for sign in (-1, 1):
        x = 1.38*sign
        m.mount((0, 0, 0), tilt=-pi/2)
        m.plate(1.11*sign, 0, .009, .066, 5.98, .019, LIGHT)
        m.plate(x, 0, .952, .064, 5.96, .027, LIGHT)
        if grade == 2:
            m.mould(x, 0, .941, .24, 5.98, .044, .035, .014, ALLOY,
                    steps=2, roll=2, rear=True)
        else:
            m.plate(x, 0, .919, .24, 5.98, .044, ALLOY, .011)
        handrail(m, sign, grade)
        for i in range(-3, 4):
            z = .91*i
            m.mount((0, 0, 0), tilt=-pi/2)
            if grade == 2:
                m.plate(x, -z, .952, .153, .109, .033, DARK, .009,
                        rim=ALLOY, rear=False)
                m.stud(x, -z, .9669, .020, ALLOY)
            else:
                m.plate(x, -z, .9585, .153, .109, .044, ALLOY, .01 if grade else 0,
                        rear=False)
            if not grade:
                m.mount((0, 0, 0))
                m.plate(x, .49, z, .28, .92, .085, DARK)
                continue
            for side in (-1, 1):
                m.mount((x, 0, 0), yaw=side*pi/2)
                rivets = grade == 2 and side == -sign
                height = .128 if rivets else .14
                m.plate(-side*z, .49, height-.037, .085, .92, .074, DARK, .009,
                        rim=ALLOY, rear=False)
                if rivets:
                    for y in (.174, .787):
                        m.stud(-side*z, y, .1264, .02, ALLOY)
    return m


def verify_ornament(key, mesh, grade):
    if key != RAIL:
        return
    envelope = [(-1.52, 1.52), (-.0005, .9805), (-2.99, 2.99)]
    for axis, (lo, hi) in zip(zip(*mesh.points), envelope):
        if abs(min(axis)-lo) + abs(max(axis)-hi) > 1e-6:
            raise ValueError("Altered cap clearance")
    expected = set()
    vertices, palette = [], []
    for row in (ROOT.parents[2]/"models/FieldSanctum/span.obj").read_text().splitlines():
        values = row.split()
        if not values:
            continue
        if values[0] == "v":
            vertices.append(tuple(map(float, values[1:])))
        elif values[0] == "vt":
            palette.append(int(float(values[1])*6))
        elif values[0] == "f":
            for vertex in values[1:]:
                index, uv, _ = map(int, vertex.split("/"))
                if palette[uv-1] == 2:
                    expected.add(vertices[index-1])
    active = set()
    for point, (u, _) in zip(mesh.points, struct.iter_unpack("<ff", mesh.attributes)):
        if int(u*6) == 2:
            active.add(tuple(round(v, 6) for v in point))
    if active != expected or len(active) != 32:
        raise ValueError(f"Changed active strips for grade {grade}")


PARTS = {
    RAIL: (harness, None, (3340, 1550, 570), (.017, .044)),
    WEB: (curb, (.24, .9, 6.), (2450, 1180, 335), (.021, .064)),
    BED: (tread, (3., .44, 6.), (1820, 950, 165), (.016, .046)),
}
ANCHORS = {"Deck": BED, "CurbL": WEB, "CurbR": WEB}


def verify_stock():
    """The walking plane, cap height and camera tests use stock dimensions."""
    base = BASE.read_text(encoding="utf-8")
    for node, key in ANCHORS.items():
        for suffix, prop, kind in (("", "mesh", "BoxMesh"), ("Shape", "shape", "BoxShape3D")):
            start = yard_points.header(base, PARENT, node + suffix).end()
            block = base[start:].split("\n\n", 1)[0]
            ref = re.search(rf'{prop} = SubResource\("([^"]+)"\)', block)
            if not ref:
                raise ValueError(f"Unknown collider or mesh for {node}")
            header = f'[sub_resource type="{kind}" id="{ref[1]}"]'
            size = base.split(header+"\nsize = Vector3(", 1)[1].split(")", 1)[0]
            if tuple(map(float, size.split(", "))) != PARTS[key][1]:
                raise ValueError(f"Stock {node} no longer matches its skin")


def mount(scene):
    verify_stock()
    pivot = 'id="enamel"]'
    if scene.count(pivot) != 1:
        raise ValueError("No bell ironwork in the target scene")
    declarations = []
    for name in ("Livery", WEB, BED):
        kind = "ShaderMaterial" if name == "Livery" else "ArrayMesh"
        path = f"res://assets/client/greyline/fittings/{name}.tres"
        line = f'[ext_resource type="{kind}" path="{path}" id="span_{name}"]'
        if line not in scene:
            if path in scene or f'id="span_{name}"' in scene:
                raise ValueError(f"{name} has an existing binding")
            declarations.append(line)
    if declarations:
        scene = scene.replace(pivot, pivot + "\n" + "\n".join(declarations))
    deck = f'[node name="Deck" parent="{PARENT}" index="0"]'
    if deck not in scene:
        if f'[node name="Deck" parent="{PARENT}"' in scene:
            raise ValueError("Unexpected render order")
        at = yard_points.header(scene, PARENT, "CurbL").start()
        scene = scene[:at] + deck + "\n\n" + scene[at:]
    for node, key in ANCHORS.items():
        head = yard_points.header(scene, PARENT, node)
        if node != "Deck" and '"field_foreground"' not in head[0]:
            raise ValueError(f"Lost foreground group on {node}")
        material = 'material_override = ExtResource("span_Livery")'
        geometry = f'mesh = ExtResource("span_{key}")'
        binding = "\n" + material + "\n" + geometry
        block = scene[head.end():].split("\n\n", 1)[0]
        if block == binding:
            continue
        if block.strip():
            raise ValueError(f"Conflicting override on {node}")
        scene = scene[:head.end()] + binding + scene[head.end():]
    return scene


def bind_caps(scene):
    source = 'path="res://assets/models/FieldSanctum/span.obj" id="4_rails"'
    target = f'path="res://assets/client/greyline/fittings/{RAIL}.tres" id="4_rails"'
    if scene.count(source)+scene.count(target) != 1 or scene.count('mesh = ExtResource("4_rails")') != 1:
        raise ValueError("Unknown moving ornament")
    return scene.replace(source, target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    payload = {}
    for key in PARTS:
        data, counts = yard_points.encode(key, PARTS, OXBLOOD, verify_ornament)
        payload[ROOT / (key+".tres")] = data
        print(f"{key} triangles={counts} bytes={len(data)}")
    total = sum(map(len, payload.values()))
    if total > 640000:
        raise ValueError("Unexpected span budget")
    current = SCENE.read_text(encoding="utf-8")
    target = mount(current)
    caps = SANCTUM.read_text(encoding="utf-8")
    fitted = bind_caps(caps)
    if mount(target) != target or bind_caps(fitted) != fitted:
        raise ValueError("Non-idempotent bridge attachment")
    for path, body in payload.items():
        if not path.exists() or path.read_bytes() != body:
            if args.attach or args.check:
                raise SystemExit("Rebuild " + path.name)
            path.write_bytes(body)
    for path, old, new in ((SCENE, current, target), (SANCTUM, caps, fitted)):
        if old == new:
            continue
        if args.check:
            raise SystemExit("Attach belfry_span.py to " + path.name)
        if args.attach:
            path.write_text(new, encoding="utf-8")
    print(f"BELFRY_SPAN_BAKE_RESULT meshes={len(payload)} bytes={total} failures=0")


if __name__ == "__main__":
    main()

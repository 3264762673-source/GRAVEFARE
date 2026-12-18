"""Registry brake and lift-control casings for the inherited D54 throw.

Run python3 -B tools/field/register_stand.py to bake the three shared meshes.
--attach changes six static parts of FieldReliquary. --check verifies that
the baked files, authored switch geometry and map still agree.
"""

from __future__ import annotations

import argparse
from math import cos, pi, radians, sin
import re

if __package__:
    from . import throw_lantern, yard_points
    from .line_fittings import BRONZE, GILT, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, IVORY, OXBLOOD
else:
    import throw_lantern
    import yard_points
    from line_fittings import BRONZE, GILT, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, IVORY, OXBLOOD


SCENE = yard_points.GAME / "greyline/archive/FieldReliquary.tscn"
BASE = yard_points.GAME / "d54/common/LeverSwitch.tscn"
LEVERS = ("GateLever", "ShutterBrake")


def foundation(grade):
    """Flared toe, two tie-down shoes and a narrow levelling shim."""
    m = Coach()
    m.mount((0, -.125, 0), tilt=-pi/2)
    if grade:
        m.mould(0, 0, .083, 1.10, .9, .083, .104, .024, IRON, rim=SALT,
                steps=grade, roll=grade, rear=True)
        m.mould(0, 0, .172, 1.055, .832, .111, .096, .044, TEAL,
                rim=IRON, steps=grade, roll=grade)
        m.mould(0, 0, .209, .844, .606, .071, .074, .025, OXBLOOD,
                rim=BRONZE, steps=grade)
        for side in (-1, 1):
            for z in (-.299, .175):
                x = .444*side
                m.spin(x, z, [(.065, .145, INK, .58), (.065, .17, IRON, .87),
                               (.059, .181, BRONZE, 1.15), (.042, .181, INK, .71)],
                       10 if grade == 2 else 6)
                m.stud(x, z, .18, .036, SALT)
    else:
        m.plate(0, 0, .069, 1.10, .9, .138, IRON, .041, .099, rim=SALT)
        m.plate(0, 0, .161, .907, .685, .106, TEAL, .031, .052, rim=BRONZE)
    m.plate(0, 0, .225, .798, .565, .05, INK, .012, .055, rim=SALT, rear=False)
    if grade == 2:
        # Raised steel ribs along the exposed front lip stop below the bolts.
        for i in range(-5, 6):
            m.plate(.066*i, -.337, .167, .026, .092, .021, IRON, .006, .01,
                    rim=SALT, rear=False)
    return m


def cheek(m, s, grade):
    """Curved corner castings carry the index and back up the hub."""
    x = s*.277
    if grade:
        m.mould(x, .865, .217, .196, 1.167, .198, .093, .041, TEAL,
                rim=BRONZE, steps=1+grade, roll=grade)
        m.mould(x, .886, .228, .119, .892, .035, .057, .016, IRON,
                rim=SALT, steps=grade)
    else:
        m.plate(x, .865, .153, .196, 1.167, .194, TEAL, .043, .083, rim=BRONZE)
    if not grade:
        return
    for y in (.448, 1.308):
        m.stud(x, y, .216, .042, BRONZE)
    # Recess the front enough for a row of flutes and a polished stop
    # at either end. These are mechanical marks and never emit light.
    if grade == 2:
        for y in (.63, .677, .724, .771, .818):
            m.louvre(x, y, .225, .117, .044, .022)
    m.mount((0, -.875, 0), yaw=s*pi/2)
    m.plate(0, .877, .339, .235, .975, .063, OXBLOOD, .02, .063, rim=IRON, rear=False)
    if grade == 2:
        for y in (.55, .971, 1.225):
            m.stud(.047, y, .360, .020, BRONZE)
    m.mount((0, -.875, 0))


def cabinet(grade):
    m = Coach()
    m.mount((0, -.875, 0))
    # The shoulder of the surrounding threshold passes behind the upper
    # half of each case. Only the small rear heel reaches full depth.
    m.plate(0, .872, -.031, .696, 1.203, .321, TEAL, .039, .093, rim=IRON)
    m.plate(0, .714, -.208, .547, .808, .084, IRON, .023, .055)
    m.plate(0, .318, -.008, .735, .136, .447, IRON, .026, .043, rim=BRONZE)
    m.plate(0, .862, .151, .421, 1.078, .156, IRON, .028, .075, rim=TEAL, rear=False)
    for side in (-1, 1):
        cheek(m, side, grade)
    m.plate(0, 1.419, -.006, .706, .116, .443, TEAL, .034, .052, rim=SALT)
    if grade:
        m.plate(0, 1.422, .211, .326, .072, .043, OXBLOOD, .012, .026,
                rim=BRONZE, rear=False)
        m.plate(0, 1.422, .228, .207, .027, .014, BRONZE, .005, .011,
                rim=GILT, rear=False)
        m.plate(0, .518, .223, .338, .242, .031, INK, .013, .043,
                rim=BRONZE, rear=False)
        for k in range(4):
            m.louvre(0, .457+k*.042, .237, .278, .033, .013)
        for s in (-1, 1):
            m.plate(.116*s, 1, .223, .047, .729, .033, TEAL, .014, .020,
                    rim=BRONZE, rear=False)
            if grade == 2:
                for edge in (-1, 1):
                    m.stud(.114*s, 1+edge*.316, .233, .018, SALT)
    m.mount((0, -.875, 0), tilt=-pi/2)
    # The lamp ferrule is part of ThrowHub, with its foot at y = 1.498.
    # Give it full support throughout the original 2 mm seat overlap.
    m.spin(0, -.1, [(.122, 1.45, INK, .55), (.117, 1.481, IRON, .94),
                     (.105, 1.5, BRONZE, 1.09)], (8, 12, 16)[grade])
    return m


def guide(grade):
    """Oxide-red slideway recessed between two bare copper edges."""
    m = Coach()
    if grade:
        m.mould(0, 0, .022, .160, .70, .052, .049, .014, OXBLOOD,
                rim=BRONZE, steps=grade+1, roll=grade, rear=True)
        m.plate(0, 0, .021, .067, .574, .018, INK, .006, .028, rim=IRON, rear=False)
        if grade == 2:
            for y in (-.302, .302):
                m.stud(0, y, .02048, .014, SALT)
    else:
        m.plate(0, 0, 0, .160, .70, .06, OXBLOOD, .014, .041, rim=SALT)
    return m


PARTS = {
    "RegistryPlinth": (foundation, (1.1, .25, .9), (1200, 630, 160), (.022, .07)),
    "RegistryCase": (cabinet, (.75, 1.25, .5), (1640, 950, 380), (.017, .047)),
    "RegistrySlide": (guide, (.16, .7, .06), (230, 145, 50), (.014, .042)),
}
STATIC = {"Plinth": "RegistryPlinth", "Housing": "RegistryCase", "Slot": "RegistrySlide"}


def measured_clearance():
    """Bound every vertex of the two actual crank assemblies against the
    frontmost point of the new casing and the top of its plinth. The ends
    of the arc are insufficient for the longer reserve switch.
    """
    gap = 1.
    floor = 1.
    for tool, part in (("rod", throw_lantern.rod()), ("grip", throw_lantern.grip())):
        for start, stop, reach in ((-74, -45, .485), (-62, 38, .54)):
            path = set((y, z*reach/.54+reach/2 if tool == "rod" else z+reach)
                       for _, y, z in part.points)
            for i in range(201):
                radians_x = radians(start+(stop-start)*i/200.0)
                a, b = sin(radians_x), cos(radians_x)
                gap = min(gap, min(.32 + a*y + b*z for y, z in path)-.28)
                floor = min(floor, min(1 + b*y - a*z for y, z in path)-.25)
    if gap < .007 or floor < .35:
        raise ValueError("Reduced clearance near a moving part")
    return gap, floor


def mount(scene):
    base = BASE.read_text(encoding="utf-8")
    pivot = 'id="throw_livery"]'
    if scene.count(pivot) != 1:
        raise ValueError("Missing shared switch metal")
    extra = []
    for key in PARTS:
        path = f"res://assets/client/greyline/fittings/{key}.tres"
        link = f'[ext_resource type="ArrayMesh" path="{path}" id="stand_{key}"]'
        if link not in scene:
            if path in scene or f'id="stand_{key}"' in scene:
                raise ValueError(f"Duplicate resource {key}")
            extra.append(link)
    if extra:
        scene = scene.replace(pivot, pivot+"\n"+"\n".join(extra))
    siblings = re.findall(r'^\[node name="([^"]+)" [^\n]*parent="\."', base, re.M)
    for lever in LEVERS:
        parent = "Machines/" + lever
        if f'[editable path="{parent}"]' not in scene:
            raise ValueError(f"Lost editable switch {lever}")
        for node, key in STATIC.items():
            stock = yard_points.header(base, ".", node)
            if 'type="MeshInstance3D"' not in stock[0] or siblings.count(node) != 1:
                raise ValueError(f"Unknown stock {node}")
            head = f'[node name="{node}" parent="{parent}" index="{siblings.index(node)}"]'
            patch = (
                f'{head}\nmaterial_override = ExtResource("throw_livery")\n'
                f'mesh = ExtResource("stand_{key}")\n\n'
            )
            if patch in scene:
                continue
            if f'[node name="{node}" parent="{parent}"' in scene:
                raise ValueError(f"Conflicting part {parent}/{node}")
            at = yard_points.header(scene, parent, "Hub").start()
            scene = scene[:at] + patch + scene[at:]
    return scene


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    gap, height = measured_clearance()
    payload = {}
    for key in PARTS:
        data, counts = yard_points.encode(key, PARTS, IVORY)
        payload[ROOT / (key+".tres")] = data
        print(f"{key} triangles={counts} bytes={len(data)}")
    total = sum(map(len, payload.values()))
    if total > 285000:
        raise ValueError("Unexpected size for a shared control case")
    for path, body in payload.items():
        if not path.exists() or path.read_bytes() != body:
            if args.attach or args.check:
                raise SystemExit("Rebuild " + path.name)
            path.write_bytes(body)
    if args.attach or args.check:
        original = SCENE.read_text(encoding="utf-8")
        target = mount(original)
        if mount(target) != target:
            raise ValueError("Non-idempotent registry attachment")
        if target != original:
            if args.check:
                raise SystemExit("Attach register_stand.py to FieldReliquary")
            SCENE.write_text(target, encoding="utf-8")
    print(f"REGISTER_STAND_BAKE_RESULT bytes={total} gap_mm={gap*1000:.2f} "
          f"step_mm={height*1000:.2f} failures=0")


if __name__ == "__main__":
    main()

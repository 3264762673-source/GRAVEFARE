"""Bake the clearance shoes around the first bridge's four live signals.

    python3 -B tools/field/bridge_shoes.py
    python3 -B tools/field/bridge_shoes.py --check

The one casting is in metres from the foot of an Abutment. Local +Z
looks along the approach and -Z looks across the gap. The plate, deck
and two illuminated courses are separate assemblies with live owners.
"""

from __future__ import annotations

import argparse
from math import pi

if __package__:
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
else:
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit


BASE = (0, 0, 0)


def hood(m: Coach):
    """A saddle and two bronze clips around the original signal cap.
    The narrow toe of the lower sill drains away from the lit course.
    """
    m.mount(BASE, tilt=-pi/2)
    m.mould(0, 0, 1.653, .592, .694, .185, .077, .023,
            GLAZE, steps=3, rim=BRONZE, rear=True)
    for s in (-1, 1):
        m.mould(.184*s, 0, 1.662, .075, .719, .255, .033, .017,
                GILT, rim=BRONZE, rear=True)
    m.mould(0, 0, 1.168, .589, .69, .169, .064, .027,
            TEAL, rim=GILT, rear=True)
    m.mould(0, 0, .417, .591, .707, .167, .076, .029,
            TEAL, rim=BRONZE, rear=True)
    for angle in (0, pi):
        m.mount(BASE, angle)
        for s in (-1, 1):
            m.stud(.184*s, 1.546, .357, .029, SALT)
            m.stud(.184*s, 1.074, .343, .031, BRONZE)


def bearing(m: Coach):
    """The winch spindle sits within the pointed recess. Its red key and
    the ribs of the arch are visible as one shape at phone size.
    """
    m.mount(BASE)
    m.spin(0, .656, (
        (.169, .226, INK, .49), (.172, .293, TEAL, .9),
        (.163, .312, BRONZE, 1.17), (.142, .319, GILT, .94),
        (.138, .317, BRONZE, 1.11), (.125, .305, INK, .57),
        (.099, .306, IRON, .93), (.095, .332, TEAL, .92),
        (.087, .342, SALT, 1.16), (.069, .342, BRONZE, .9),
        (.061, .331, INK, .57),
    ), 18)
    m.spin(0, .656, ((.054, .325, INK, .58), (.054, .353, BRONZE, .94),
                     (.045, .362, GILT, 1.15), (.041, .362, OXBLOOD, .98)), 6)
    m.plate(0, .656, .361, .063, .016, .009, INK, turn=.36, rear=False)
    # A pinned arch bears on the two forged uprights. Keep the recess
    # between the arch and the turned bearing open.
    m.trace([(-.21, .717), (-.181, .816), (-.127, .884), (0, .969),
             (.127, .884), (.181, .816), (.21, .717)], .287, .039, .06,
            BRONZE, GILT, rear=False)
    for s in (-1, 1):
        m.mould(.217*s, .608, .332, .114, .478, .091, .052, .021,
                GLAZE, rim=BRONZE)
        m.plug(.217*s, .699, .33, .043, GILT)
        m.plate(.217*s, .232, .304, .151, .287, .118, IRON, .019, .041,
                rim=BRONZE)
        m.stud(.217*s, .212, .358, .042, SALT)


def return_plate(m: Coach):
    """The blind end faces the gap. The crossing and rails come up
    alongside this face, inside the existing gap between the abutments.
    """
    m.mount(BASE, pi)
    m.spin(0, .674, ((.185, .225, INK, .55), (.185, .292, TEAL, .85),
                     (.175, .309, BRONZE, 1.16), (.137, .309, IRON, .95),
                     (.127, .298, INK, .56), (.108, .337, BRONZE, .9),
                     (.093, .349, GILT, 1.16), (.077, .349, TEAL, .87)), 10)
    m.stud(0, .674, .347, .051, SALT)
    for s in (-1, 1):
        m.plate(.214*s, .712, .28, .078, .58, .075, IRON, .014, .031,
                rim=BRONZE, rear=False)


def build() -> Coach:
    m = Coach()
    for part in (hood, bearing, return_plate):
        part(m)
    for i in range(0, len(m.indices), 3):
        p = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = p
        unit(cross(sub(c, a), sub(b, a)))
        ys = [v[1] for v in p]
        # Banks owns the active band at 1.2355..1.3445, as well as the
        # small cap from 1.6715..1.7065. Leave room for angled views.
        if min(ys) < 1.395 and max(ys) > 1.19:
            raise ValueError(f"Signal obscured at {p}")
        if max(ys) > 1.6621:
            raise ValueError(f"Cap obscured at {p}")
        for x, y, z in p:
            if abs(x) > .297 or y < .05 or abs(z) > .39:
                raise ValueError(f"Beyond the post at {(x, y, z)}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"BridgeShoes: {len(m.points)} vertices, {triangles} triangles x 4, {len(data)/1024:.1f} KiB")
    if 4*triangles > 7000 or len(data) > 110000:
        raise ValueError("Shoe budget exceeded")
    path = ROOT / "BridgeShoes.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("BridgeShoes.tres differs from its source, run bridge_shoes.py")
        path.write_bytes(data)
    print("BRIDGE_SHOES_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

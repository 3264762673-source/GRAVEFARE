"""Cast paired guard plates on the Registry's upper balcony.

    python3 -B tools/field/register_guard.py
    python3 -B tools/field/register_guard.py --check

The original RailRecess is 140 mm deep. Both visible skins seat flush on
opposite faces. The deck, protective rail collider and operating handle stay
with the map. Positions for both castings are in RegisterGuard.tscn.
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


def carriage_face(m: Coach):
    """The rider sees the rolled edge first, then the two short buffers.
    Set the fasteners into each shoe as the red panel catches the lamp.
    """
    m.mount((0, 0, .07))
    m.mould(0, .4, .019, 2.078, .697, .019, .098, .012, IRON,
            rim=BRONZE, steps=3)
    m.mould(0, .4, .029, 1.872, .587, .015, .087, .01, OXBLOOD, rim=BRONZE)
    m.plate(0, .397, .032, 1.533, .243, .018, INK, .009, .073, rim=BRONZE, rear=False)
    for i in (-1, 0, 1):
        m.plate(0, .397+i*.052, .044, 1.391, .032, .013, IRON, .006,
                rim=GLAZE if i == 1 else SALT, rear=False)
    for sign in (-1, 1):
        x = sign*.804
        m.mould(x, .397, .048, .219, .368, .025, .076, .016, TEAL, rim=BRONZE)
        m.spin(x, .397, (
            (.079, .046, INK, .48), (.075, .053, BRONZE, .92),
            (.062, .059, GILT, 1.15), (.053, .055, INK, .57),
            (.044, .056, IRON, .86),
        ), 10)
        m.stud(x, .397, .053, .016, SALT, 8)
        m.plate(.461*sign, .397, .041, .082, .283, .028, TEAL, .007, .024,
                rim=BRONZE, rear=False)
        for y in (.29, .504):
            m.stud(.461*sign, y, .054, .014, BRONZE)
        m.plate(0, .4+sign*.227, .03, 1.574, .027, .012, BRONZE, .005,
                rim=GILT, rear=False)
        for y in (.176, .624):
            m.stud(.982*sign, y, .018, .026, SALT)


def gallery_face(m: Coach):
    """Shallower shoulders on the walkable gallery side. They stop short
    of the existing Index posts, including their iron caps in medium.
    """
    m.mount((0, 0, -.07), pi)
    m.mould(0, .4, .018, 2.062, .685, .018, .082, .012, IRON, rim=BRONZE)
    m.plate(0, .4, .018, 1.867, .52, .014, OXBLOOD, .007, .078, rim=GLAZE, rear=False)
    m.plate(0, .401, .028, 1.659, .16, .018, GLAZE, .01, .046, rim=GILT, rear=False)
    for sign in (-1, 1):
        x = sign*.823
        m.plate(x, .4, .032, .124, .453, .016, BRONZE, .006, .038, rim=SALT, rear=False)
        for y in (.244, .556):
            m.stud(x, y, .039, .021, IRON, 8)


def build() -> Coach:
    m = Coach()
    carriage_face(m)
    gallery_face(m)
    # Every triangle belongs entirely to one skin, so the buried backs
    # never span the original wall. The maps repeat this part at x=±1.2.
    for i in range(0, len(m.indices), 3):
        tri = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = tri
        unit(cross(sub(c, a), sub(b, a)))
        # Leave 490 mm after conservatively padding both bounds by 2 mm.
        near = all(.07 <= z <= .1375 for x, y, z in tri)
        far = all(-.125 <= z <= -.07 for x, y, z in tri)
        if not (near or far) or not all(abs(x) < 1.06 and .04 < y < .76 for x, y, z in tri):
            raise ValueError(f"Outside the protective rail at {a}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"RegisterGuard: {len(m.points)} vertices, {triangles} triangles x 2, {len(data)/1024:.1f} KiB")
    if triangles*2 > 2500 or len(data) > 78000:
        raise ValueError("Guard budget exceeded")
    path = ROOT / "RegisterGuard.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("RegisterGuard.tres differs from its source, run register_guard.py")
        path.write_bytes(data)
    print("REGISTER_GUARD_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

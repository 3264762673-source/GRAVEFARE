"""Emboss the relief on the wall behind the optional west brake.

    python3 -B tools/field/brake_case.py
    python3 -B tools/field/brake_case.py --check

All parts form one weathered casting. The rolls show the cable's path
between the counterweights. The brake handle and lamp remain independent.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLASS, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
else:
    from span_car import BRONZE, GILT, GLASS, GLAZE, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit


def frame(m: Coach):
    """Three separate pressure-door panels within a common weather sill."""
    m.mould(0, 0, .006, 5.442, 3.68, .008, .192, .005, IRON, rim=BRONZE, steps=3)
    m.mould(0, .02, .012, 2.484, 3.296, .009, .235, .007, TEAL, rim=BRONZE, steps=3)
    m.mould(0, .043, .016, 2.286, 3.123, .006, .168, .004, INK, rim=IRON, ao=.79)
    for side in (-1, 1):
        x = 1.946*side
        m.mould(x, .02, .011, 1.144, 3.27, .008, .152, .006, TEAL, rim=SALT, steps=3)
        m.mould(x, .03, .015, 1.026, 3.125, .006, .119, .004, GLASS, rim=BRONZE)
        for v, w in ((1.31, .068), (2.585, .094)):
            m.plate(v*side, .01, .014, w, 3.379, .02, BRONZE, .008, rim=GILT, rear=False)
            for y in (-1.51, -.49, .49, 1.51):
                m.stud(v*side, y, .023, .023, SALT)
        for y in (-1.726, 1.726):
            m.plate(1.306*side, y, .013, 2.598, .099, .018, IRON, .008, rim=GILT, rear=False)
            m.plate(1.306*side, y, .026, 2.151, .027, .009, BRONZE, rear=False)


def drum(m: Coach, x, y, radius, spokes, sides, coat):
    """Tension wheel with a turned race, radial webs and a slotted cap."""
    r = radius
    # The dark backing is visible between the open ribs.
    face = [(x + .962*r*cos(i*2*pi/sides), y + .962*r*sin(i*2*pi/sides), .018)
            for i in range(sides)]
    m.face(face, IRON, .64)
    m.spin(x, y, (
        (r, .014, INK, .52), (r, .031, IRON, .93),
        (.96*r, .04, GILT, 1.18), (.909*r, .04, BRONZE, .94),
        (.884*r, .034, IRON, .64), (.825*r, .037, coat, .98),
        (.793*r, .03, GILT, 1.08), (.793*r, .017, IRON, .49),
    ), sides, cap=False)
    for i in range(spokes):
        a = (i + .5)*2*pi/spokes
        c, s = cos(a), sin(a)
        m.plate(x+.538*r*c, y+.538*r*s, .023, .554*r, .103*r, .012,
                coat, .005, turn=a, rim=BRONZE, rear=False)
        if r > .5:
            m.plate(x+.559*r*c, y+.559*r*s, .031, .372*r, .034*r,
                    .006, GILT, turn=a, rear=False)
        m.stud(x+.856*r*c, y+.856*r*s, .035, .016 if r > .5 else .011, SALT)
    m.spin(x, y, (
        (.317*r, .013, INK, .57), (.317*r, .03, IRON, .78),
        (.278*r, .039, GILT, 1.17), (.227*r, .039, BRONZE, .93),
        (.204*r, .035, INK, .52), (.147*r, .043, coat, 1.07),
        (.112*r, .044, SALT, .97),
    ), sides//2)
    m.plate(x, y, .045, .168*r, .045*r, .004, INK, rear=False, turn=.61*radius)


def carrier(m: Coach, side):
    """The chain trails to a guided weight with three ceramic spacers."""
    x = 1.946*side
    upper = .898
    drum(m, x, upper, .379, 8, 20, TEAL)
    for offset in (-.031, .031):
        m.trace([(side*.395, .94+offset), (side*.924, 1.292+offset),
                 (side*1.701, 1.353+offset), (x, 1.226+offset)],
                .026, .035, .008, IRON, GILT, rear=False)
    for direction in (-1, 1):
        guide = direction*.393
        m.plate(x+guide, -.277, .022, .047, 2.479, .016, BRONZE, .006, rim=SALT, rear=False)
        m.plate(x+direction*.106, .229, .021, .064, .808, .009, GILT, rear=False)
        for y in (.02, .127, .234, .341, .448):
            m.plate(x+direction*.106, y, .028, .088, .042, .006, IRON, rear=False)
    m.mould(x, -.641, .031, .64, 1.203, .018, .084, .011, OXBLOOD, rim=BRONZE)
    m.plate(x, -.635, .031, .467, .961, .009, INK, .006, .053, rear=False)
    for y in (-.975, -.639, -.303):
        m.plate(x, y, .037, .382, .251, .009, GLAZE, .006, .036, rear=False, rim=GILT)
        m.plate(x, y, .043, .247, .128, .007, IVORY, .004, .017, rear=False)
    for y in (-1.175, -.107):
        m.plate(x, y, .034, .843, .087, .013, BRONZE, .005, .018, rear=False, rim=SALT)


def lower_gate(m: Coach):
    """Opposed brake shoes. The worn teeth face the drum on both sides."""
    for side in (-1, 1):
        m.arc(0, .282, .024, .912, .912, 229 if side < 0 else 311,
              267 if side < 0 else 273, .116, .014, IRON, BRONZE, 8, rear=False)
        m.plate(side*.333, -.981, .022, .143, .746, .016, BRONZE,
                .005, turn=side*.327, rear=False, rim=GILT)
        for i in range(3):
            m.plate(side*(.776+.099*i), -.843-.086*i, .022,
                    .064, .734-.138*i, .017, TEAL, .007, rear=False, rim=SALT)
    m.mould(0, -1.36, .035, 1.244, .279, .021, .081, .012, IRON, rim=BRONZE)
    for i in range(-3, 4):
        m.plate(.144*i, -1.36, .036, .091, .173, .009, BRONZE, .004, .016,
                turn=-.27, rear=False, rim=GILT)


def build() -> Coach:
    m = Coach()
    frame(m)
    drum(m, 0, .282, .826, 12, 36, OXBLOOD)
    for side in (-1, 1):
        carrier(m, side)
    lower_gate(m)
    for i in range(0, len(m.indices), 3):
        a, b, c = (m.points[k] for k in m.indices[i:i+3])
        unit(cross(sub(c, a), sub(b, a)))
    for x, y, z in m.points:
        if abs(x) > 2.722 or abs(y) > 1.841 or not -.0021 <= z < .048:
            raise ValueError(f"Outside brake clearance at {(x, y, z)}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify without writing")
    args = parser.parse_args()
    mesh = build()
    data = mesh.text().encode("ascii")
    count = len(mesh.indices)//3
    print(f"BrakeCase: {count} triangles, one surface, {len(data)} bytes")
    if count > 6000 or len(data) > 380000:
        raise ValueError("West brake wall budget exceeded")
    path = ROOT / "BrakeCase.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("BrakeCase.tres differs from source, run brake_case.py")
        path.write_bytes(data)
    print("BRAKE_CASE_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

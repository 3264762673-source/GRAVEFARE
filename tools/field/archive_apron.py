"""Build the Registry's relay trough and reserve door trim in hall metres.

    python3 -B tools/field/archive_apron.py
    python3 -B tools/field/archive_apron.py --check

The band hugs EastFill. A separate draw on the opposite wall preserves
the existing SideDoor opening, its moving leaf and all marker lights.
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


def seam(m: Coach, x: float):
    """One cast coupling. Each dog straddles a joint between backing plates."""
    m.mould(x, -3.275, .037, .198, .609, .037, .073, .013, IRON, rim=BRONZE)
    m.plate(x, -3.275, .038, .137, .363, .012, TEAL, .004, .043, rim=GLAZE, rear=False)
    m.spin(x, -3.292, (
        (.084, .032, INK, .57), (.084, .041, BRONZE, .88),
        (.077, .048, GILT, 1.12), (.059, .048, BRONZE, .94),
        (.052, .044, INK, .64), (.039, .047, OXBLOOD, .94),
        (.031, .051, SALT, 1.06),
    ), 12 if x < -4 else 10)
    m.plate(x, -3.292, .051, .044, .008, .002, INK, turn=.37, rear=False)
    for sign in (-1, 1):
        m.stud(x, -3.275 + sign*.238, .036, .026, BRONZE, 8)


def trough(m: Coach):
    """The cold rolled gutter catches light across the top face. The
    narrow skirt projects just far enough to shade the conduit below it.
    """
    profile = (
        (-.095, .005, INK, .55), (-.092, .019, INK, .73),
        (-.077, .027, IRON, .88), (-.062, .027, SALT, .96),
        (-.057, .018, IRON, .67), (-.041, .018, INK, .57),
        (-.036, .025, BRONZE, .94), (-.029, .029, GILT, 1.12),
        (-.019, .03, BRONZE, .95), (-.009, .024, BRONZE, .85),
        (-.003, .017, INK, .58), (.019, .017, INK, .62),
        (.026, .032, BRONZE, .91), (.043, .032, TEAL, .92),
        (.053, .026, GLAZE, 1.06), (.063, .011, IRON, .77),
    )
    last = []
    for dy, z, coat, ao in profile:
        row = [(x, -3.267 + dy, z) for x in (-6.846, 6.846)]
        if last:
            m.face([last[0], last[1], row[1], row[0]], coat, ao)
        last = row


def cable() -> Coach:
    m = Coach()
    m.mount((7, 0, 0), -pi/2)
    # The top of EastFill is at -2.9. Its brickwork stays visible below
    # this 65 cm band, beyond arm's reach from the upper ramp.
    for i in range(-3, 4):
        x = i * 1.96
        m.mould(x, -3.275, .011, 1.952, .646, .011, .078, .007, TEAL, rim=BRONZE)
        m.plate(x, -3.29, .012, 1.829, .467, .006, IRON, .003, .047, rim=SALT, rear=False)
        for s in (-1, 1):
            end = x + s*.767
            m.plate(end, -3.282, .013, .153, .381, .013, TEAL, .005,
                    rim=BRONZE, rear=False)
            for y in (-3.415, -3.143):
                m.stud(end, y, .019, .022, SALT)
            m.plate(x, -3.275 + .274*s, .012, 1.852, .024, .012, BRONZE,
                    .004, rim=GILT, rear=False)
        # Only three inspection panels carry slits. The brass rail stays
        # continuous, easy to follow from either side of the lower hall.
        if i in (-3, -1, 2):
            for j in range(-3, 4):
                m.louvre(x + j*.158, -3.433, .015, .132, .069, .009)
    trough(m)
    for i in range(-3, 5):
        seam(m, (i-.5)*1.96)
    return m


def door() -> Coach:
    m = Coach()
    m.mount((-10, 0, 0), pi/2)
    # This reserve opening is 3 m across, 3.5 m high. All jambs are
    # outboard of it. Its original sliding gate moves behind the masonry.
    for s in (-1, 1):
        x = 1.675*s
        m.mould(x, -3.221, .021, .282, 3.528, .021, .077, .012, IRON, rim=BRONZE)
        m.plate(x, -3.24, .02, .192, 3.101, .012, INK, .005, .064, rim=GLAZE, rear=False)
        m.plate(x, -3.24, .028, .112, 2.967, .016, GLAZE, .008, .029,
                rim=SALT, rear=False)
        m.plate(x-s*.112, -3.24, .024, .027, 2.97, .012, GILT, .006,
                rim=BRONZE, rear=False)
        for y in (-4.78, -3.692, -2.597, -1.663):
            m.plate(x, y, .026, .325, .171, .03, BRONZE, .011, .05, rim=GILT, rear=False)
            for dx in (-.088, .088):
                m.stud(x+dx, y, .04, .021, IRON, 8)
    m.mould(0, -1.323, .029, 3.665, .319, .029, .101, .019, TEAL, rim=BRONZE)
    m.plate(0, -1.323, .031, 3.423, .164, .014, GLAZE, .006, .051,
            rim=SALT, rear=False)
    for s in (-1, 1):
        m.plate(1.01*s, -1.331, .04, 1.402, .053, .013, BRONZE, .007, .01,
                rim=GILT, rear=False)
        m.mould(.164*s, -1.337, .047, .147, .258, .021, .041, .011, IRON,
                rim=BRONZE)
    # A quiet, dark seal with no emissive centre. The existing guidance
    # marker and the orange reserve lamp retain the brighter accents.
    m.spin(0, -1.311, (
        (.122, .029, INK, .57), (.119, .041, IRON, .95),
        (.099, .049, BRONZE, 1.1), (.085, .049, GILT, .92),
        (.072, .043, INK, .54), (.058, .048, OXBLOOD, .94),
    ), 16)
    return m


def check(m: Coach, east: bool):
    for i in range(0, len(m.indices), 3):
        tri = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = tri
        unit(cross(sub(c, a), sub(b, a)))
        if east:
            for x, y, z in tri:
                if not (6.945 <= x <= 7 and -3.61 < y < -2.91 and abs(z) < 6.97):
                    raise ValueError(f"Beyond EastFill at {(x, y, z)}")
        else:
            for x, y, z in tri:
                if not (-10 <= x <= -9.945 and -5 < y < -1.14 and abs(z) < 1.85):
                    raise ValueError(f"Outside the reserve frame at {(x, y, z)}")
            if not (min(y for x, y, z in tri) > -1.5 or
                    min(z for x, y, z in tri) > 1.5 or
                    max(z for x, y, z in tri) < -1.5):
                raise ValueError(f"Inside the reserve doorway at {a}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    output = {}
    total = 0
    for key, make in (("ApronCable", cable), ("ApronDoor", door)):
        m = make()
        check(m, make is cable)
        data = m.text().encode("ascii")
        triangles = len(m.indices)//3
        print(f"{key}: {len(m.points)} vertices, {triangles} triangles, {len(data)/1024:.1f} KiB")
        output[ROOT / (key + ".tres")] = data
        total += triangles
    if total > 6300 or sum(map(len, output.values())) > 410000:
        raise ValueError("Apron budget exceeded")
    for path, data in output.items():
        if not path.exists() or path.read_bytes() != data:
            if args.check:
                raise SystemExit(f"{path.name} differs from its source, run archive_apron.py")
            path.write_bytes(data)
    print("ARCHIVE_APRON_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

"""Bake the Registry stair gallery and the twin-horn reader.

    python3 -B tools/field/archive_nave.py
    python3 -B tools/field/archive_nave.py --check

The six sets of sealed voices share one cabinet mesh. Their offsets are
editable in ArchiveNave.tscn. The horn and shoe positions use hall metres.
The reader's live drum, all flames and the gate remain in their own scenes.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, INK, IRON, IVORY, LEATHER, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
else:
    from span_car import BRONZE, GILT, INK, IRON, IVORY, LEATHER, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit


def register() -> Coach:
    """Eight drawer faces with pressed label holders sit below a folded
    cornice. The wax seal is dark, leaving live lights to the route.
    """
    m = Coach()
    m.mould(0, 1.238, .101, 3.19, 2.447, .129, .119, .037, IRON, rim=TEAL)
    m.plate(0, .998, .112, 2.998, 1.68, .043, INK, .014, rim=BRONZE, rear=False)
    for j in range(4):
        x = (j-1.5)*.705
        for row in range(2):
            y = .612+row*.758
            colour = LEATHER if (row+j)%3 == 0 else TEAL
            m.plate(x, y, .139, .672, .722, .073, colour, .028, .055,
                    rim=IRON, rear=False, ao=.91)
            # Pressed pull and a dull porcelain slip beneath the lip.
            m.plate(x, y+.116, .181, .33, .129, .037, IVORY, .014,
                    rim=BRONZE, rear=False)
            m.plate(x, y-.102, .195, .255, .059, .084, BRONZE,
                    .014, rim=GILT, rear=False)
    for h in (.152, 1.863):
        m.plate(0, h, .129, 3.241, .115, .212, TEAL, .038, rim=BRONZE, rear=False)
    m.plate(0, 2.405, .118, 3.259, .142, .251, BRONZE, .036, rim=IRON, rear=False)
    for s in (-1, 1):
        x = s*.886
        m.plate(x, 2.127, .108, 1.186, .291, .051, INK, .012, rim=TEAL, rear=False)
        for i in range(2):
            m.plate(x, 2.073+i*.106, .145, 1.001-i*.167, .036, .048,
                    GILT, .009, rim=BRONZE, rear=False, ao=.93)
        m.plate(s*1.514, 1.01, .154, .113, 1.739, .128, IRON, .021,
                rim=BRONZE, rear=False)
        # The top return has enough clearance for the enclosing vault arch.
        m.trace([(s*1.36, 2.439), (s*1.14, 2.58), (s*.681, 2.596),
                 (s*.421, 2.699), (s*.225, 2.859), (s*.078, 2.886)],
                .081, .094, .106, BRONZE, GILT)
        m.plate(s*.381, 2.588, .086, .072, .272, .117, TEAL,
                .016, turn=-s*.305, rim=BRONZE, rear=False)
    m.plate(0, 2.684, .087, .291, .536, .182, TEAL, .035, .1,
            rim=BRONZE, rear=False)
    m.stud(0, 2.773, .177, .073, BRONZE, 8)
    m.spin(0, 2.128, ((.229, .093, INK, .54), (.227, .147, IRON, .86),
                      (.198, .171, BRONZE, 1.09), (.157, .162, OXBLOOD, .97)), 12)
    m.plate(0, 2.128, .164, .155, .154, .031, GILT, .013,
            turn=pi/4, rim=BRONZE, rear=False)
    return m


def horn(m: Coach, side: int):
    """A spun brass bell, complete with an inner throat. Align its axis with
    ArchiveReader's rotated pipe and reuse the original rolled rim.
    """
    m.mount((-.022*side, 1.976, 23.5), .793*side, -.986-pi/2)
    m.spin(0, 0, (
        (.118, .109, INK, .46), (.151, .187, TEAL, .88), (.151, .253, BRONZE, 1.16),
        (.129, .286, IRON, .8), (.129, .422, BRONZE, .89), (.167, .461, GILT, 1.13),
        (.167, .509, TEAL, .87), (.136, .537, BRONZE, .95),
    ), 12, cap=False)
    m.spin(0, 0, (
        (.135, .498, INK, .61), (.156, .615, TEAL, .83),
        (.229, .73, TEAL, .91), (.281, .808, BRONZE, 1.16),
        (.296, .84, BRONZE, .93), (.359, .958, OXBLOOD, .99),
        (.395, 1.05, OXBLOOD, .92), (.432, 1.094, BRONZE, 1.11),
        (.439, 1.134, GILT, .98), (.396, 1.138, BRONZE, 1.14),
        (.368, 1.071, BRONZE, .91), (.261, .916, BRONZE, .83),
        (.166, .749, BRONZE, .71), (.087, .598, IRON, .51),
        (.056, .588, INK, .46),
    ), 24)
    # Six ribs run down the outer flare, with their ends buried in its
    # rolled lip. They leave the open throat and the drum below unobscured.
    for i in range(6):
        angle = pi*i/3
        c, s = cos(angle), sin(angle)
        last = []
        for r, h in ((.145, .606), (.229, .73), (.281, .808),
                     (.296, .84), (.359, .958), (.395, 1.05), (.422, 1.096)):
            row = []
            for f, w in ((-.024, -.024), (.013, -.014), (.013, .014), (-.024, .024)):
                row.append(((r+f)*c - w*s, (r+f)*s + w*c, h))
            if last:
                for k, colour in enumerate((BRONZE, GILT, BRONZE)):
                    ao = 1.12 if k == 1 else .75
                    m.face([last[k], last[k+1], row[k+1], row[k]], colour, ao)
            last = row


def dais(m: Coach):
    """Octagonal base in the reader's old footprint. Do not obscure the
    cylinder's curved tape or its two coloured registration marks.
    """
    m.mount((0, .12, 23.5), tilt=-pi/2)
    m.spin(0, 0, (
        (.792, .007, IRON, .56), (.823, .051, IRON, .74),
        (.823, .119, TEAL, .96), (.797, .145, BRONZE, 1.14),
        (.744, .281, TEAL, .87), (.744, .319, BRONZE, .96),
        (.709, .345, GILT, 1.14), (.656, .351, IRON, .78),
    ), 24, cap=False)
    m.spin(0, 0, ((.675, .352, INK, .51), (.683, .389, TEAL, .87),
                  (.573, .472, BRONZE, 1.14), (.451, .477, INK, .68),
                  (.453, .519, IRON, .84), (.332, .531, TEAL, .91)), 24, cap=False)
    for i in range(8):
        a = pi*i/4
        m.mount((0, .12, 23.5), a)
        m.plate(0, .217, .762, .245, .195, .126, IRON, .024, .042,
                rim=BRONZE, rear=False)
        m.stud(0, .217, .824, .05, BRONZE, 8)
    m.mount((0, .12, 23.5), tilt=-pi/2)
    m.spin(0, 0, ((.345, 1.712, IRON, .62), (.364, 1.743, TEAL, .92),
                  (.358, 1.775, BRONZE, 1.13), (.242, 1.897, TEAL, .94),
                  (.183, 1.945, BRONZE, .86)), 16, cap=False)


def stair(m: Coach):
    """Pressings over the existing support feet, viewable at arm's length.
    Use the same post centres as the original Ledger. The player can still
    look between the supports at the lower bays of the eastern wall.
    """
    m.mount((3.976, 0, 0), -pi/2)
    for i in range(4):
        x, top = 15.8+i*1.97, 4.426-i*1.08
        m.mould(x, .276, .246, .444, .344, .118, .061, .029, IRON, rim=BRONZE)
        m.plug(x, .276, .245, .093, BRONZE)
        m.spin(x, top-.196, ((.124, .205, INK, .58), (.119, .269, TEAL, .89),
                             (.096, .299, BRONZE, 1.16), (.08, .298, IRON, .93)), 12)
        m.stud(x, top-.196, .297, .048, SALT, 8)
    # Grilles above and below the ramp frame the two rows of drawers.
    # Stay behind the columns and below the existing arch spring line.
    m.mount((7, 0, 0), -pi/2)
    for x, y, h in ((15.375, 5.537, .748), (19.155, .806, 1.213)):
        m.mould(x, y, .167, 3.152, h, .19, .164, .048, TEAL, rim=BRONZE)
        m.plate(x, y, .164, 2.867, h-.251, .061, INK, .025, rim=IRON, rear=False)
        for i in range(-3, 4):
            m.plate(x+i*.358, y, .194, .132, h-.311, .125, IRON,
                    .036, rim=BRONZE, rear=False)


def reader() -> Coach:
    m = Coach()
    for side in (-1, 1):
        horn(m, side)
    dais(m)
    stair(m)
    # Six bays contain forty-eight spaces. The selector has only forty-seven
    # voices. At the foot of the ramp, a single unlabelled pocket holds an
    # angled ticket in place of the last drawer's usual pull and name slip.
    m.mount((7, 2.503, 23.9925), -pi/2)
    m.mould(0, 0, .246, .614, .655, .094, .067, .029, INK, rim=LEATHER)
    m.plate(0, -.028, .245, .516, .517, .019, INK, .006, .042,
            rim=IRON, rear=False, ao=.67)
    m.plate(.036, -.059, .257, .346, .185, .019, IVORY, .006, .028,
            turn=.224, rim=GILT, rear=False)
    return m


def clearance(m: Coach, repeated: bool):
    for i in range(0, len(m.indices), 3):
        a, b, c = [m.points[k] for k in m.indices[i:i+3]]
        unit(cross(sub(c, a), sub(b, a)))
    for x, y, z in m.points:
        if repeated:
            if abs(x) > 1.64 or z > .28 or y < 0 or y > 2.96:
                raise ValueError(f"Register protrudes through a pillar at {(x,y,z)}")
        elif z < 13.1 or z > 25:
            raise ValueError("Keep the landing and clock clear")
        elif x > 3.1:
            if not (3.639 < x < 4.169 or x > 6.71):
                raise ValueError(f"Obstructed ramp at {(x,y,z)}")
        elif not (abs(x) < 1.194 and abs(z-23.5) < 1.13 and y <= 3.05):
            raise ValueError(f"Outside reader at {(x,y,z)}")
        elif .69 < y < 1.818 and hypot(x, z-23.5) < .51:
            raise ValueError(f"Voice drum obscured at {(x,y,z)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    files = {}
    total = 0
    for name, model, copies in (("RegisterBay", register(), 6), ("VoiceStand", reader(), 1)):
        clearance(model, copies > 1)
        data = model.text().encode("ascii")
        files[ROOT / f"{name}.tres"] = data
        triangles = len(model.indices)//3
        total += triangles * copies
        print(f"{name}: {len(model.points)} vertices, {triangles} triangles x {copies}, "
              f"{len(data)/1024:.1f} KiB")
    print(f"ArchiveNave: {total} triangles")
    if total > 12000 or sum(map(len, files.values())) > 400000:
        raise ValueError("Registry gallery budget exceeded")
    for path, data in files.items():
        if path.exists() and path.read_bytes() == data:
            continue
        if args.check:
            raise SystemExit(f"{path.name} differs from its source, run archive_nave.py")
        path.write_bytes(data)
    print("ARCHIVE_NAVE_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

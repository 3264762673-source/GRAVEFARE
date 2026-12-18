"""Bake the Registry's two guide pairs and the return arch in one surface.

    python3 -B tools/field/well_guides.py
    python3 -B tools/field/well_guides.py --check

The static support is in metres relative to ArchiveVault. The reader, gears,
lift carriage, gate, collision shapes and signal lamps retain their owners.
"""

from __future__ import annotations

import argparse
from math import atan2, cos, hypot, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
else:
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit


def joists(m: Coach):
    """Crossed web in the two open bays. The old stone stays visible
    between plates. Flat rear edges sit against the tower masonry.
    """
    for y, h in ((-.618, .344), (-2.165, .213), (-3.701, .358)):
        m.mould(0, y, .093, 1.994, h, .093, .086, .024, TEAL, rim=BRONZE)
        m.plate(0, y, .103, 1.72, h*.465, .061, IRON, .018, .032, rim=SALT, rear=False)
        for s in (-1, 1):
            m.stud(.392*s, y, .131, .045, BRONZE, 8)
    for y in (-1.414, -2.912):
        for s in (-1, 1):
            w, h = 1.185, 1.386
            m.plate(0, y, .044+s*.015, hypot(w, h), .137, .052, BRONZE if s < 0 else TEAL,
                    .016, .041, turn=s*atan2(h, w), rim=BRONZE, rear=False)
        m.plate(0, y, .085, .265, .254, .099, IRON, .018, .065,
                turn=.784, rim=BRONZE, rear=False)
        m.plug(0, y, .128, .069, SALT)
    for s in (-1, 1):
        m.plate(.959*s, -2.165, .027, .063, 3.021, .054, BRONZE,
                .012, rim=IRON, rear=False)


def guide(m: Coach):
    """A vertical pair of rails bracket the lubricated rack at each side.
    The lower landing grate, return lever and carriage retain their travel.
    """
    for s in (-1, 1):
        x = .715*s
        m.mould(x, -2.165, .143, .391, 3.388, .143, .098, .027, IRON, rim=GLAZE)
        m.plate(x, -2.165, .147, .28, 3.215, .031, INK, .011, .066, rim=BRONZE, rear=False)
        for sign in (-1, 1):
            m.plate(x+.102*sign, -2.165, .168, .058, 3.17, .087, IRON,
                    .012, .016, rim=SALT, rear=False)
        for i in (-5, -4, -2, -1, 1, 2, 4, 5):
            m.plate(x, -2.164+i*.269, .162, .135, .094, .084, BRONZE,
                    .014, .024, rim=GILT, rear=False)
        for y in (-.645, -2.165, -3.677):
            m.plate(x, y, .175, .438, .161, .116, BRONZE, .021, .046,
                    rim=GILT, rear=False)
            for dx in (-.151, .151):
                m.stud(x+dx, y, .231, .043, IRON)
        for y in (-1.356, -2.973):
            m.mould(x, y, .239, .492, .337, .151, .121, .039, TEAL, rim=BRONZE)
            m.spin(x, y, ((.142, .221, INK, .52), (.142, .249, IRON, .94),
                         (.131, .262, GILT, 1.15), (.099, .262, BRONZE, .99),
                         (.093, .253, INK, .56), (.078, .27, OXBLOOD, .93)), 14)
            m.stud(x, y, .266, .056, SALT, 8)
            for dx in (-.19, .19):
                m.stud(x+dx, y, .237, .039, BRONZE)


def crown(m: Coach):
    """A folded return runs along the cabin side of Threshold. The
    original bronze edge remains visible along both sides of the fold.
    """
    m.mount((0, 0, 9.946))
    half = ((.7517, -1.562), (1.3667, -1.6612), (1.8458, -1.779),
            (2.1875, -1.914), (2.265, -1.972))
    path = [(-x, y) for x, y in reversed(half)] + [(0, -1.479)] + list(half)
    normals = [unit((y-v, u-x, 0)) for (x, y), (u, v) in zip(path, path[1:])]
    # The miter shares both edges with the next pressing. Each fold is
    # planar even along the short, steep pieces at the spring of the arch.
    sections = []
    for prev, nxt in zip([normals[0]]+normals, normals+[normals[-1]]):
        sections.append(tuple((a+b)/(1+dot(prev, nxt)) for a, b in zip(prev, nxt)))
    last = []
    for width, depth, finish, light in (
        (-.051, 0, INK, .51), (-.051, .018, IRON, .82),
        (-.042, .033, GILT, 1.13), (-.032, .033, BRONZE, .9),
        (-.024, .025, INK, .63), (.017, .025, TEAL, .94),
        (.026, .036, BRONZE, 1.12), (.041, .036, IRON, .95),
        (.051, .024, SALT, 1.11), (.051, 0, IRON, .74),
    ):
        layer = [(x+width*dx, y+width*dy, depth)
                 for (x, y), (dx, dy, _) in zip(path, sections)]
        if last:
            for j in range(1, len(path)):
                m.face([last[j-1], last[j], layer[j], layer[j-1]], finish, light)
        last = layer

    # Each clip follows its bronze segment. The terminal lug caps the
    # open end ahead of the existing lantern instead of covering its glass.
    for s in (-1, 1):
        for i, (x, y, slope) in enumerate((
            (.37583, -1.52022, .10968), (1.05917, -1.61154, .16292),
            (1.60583, -1.72062, .24659), (2.01583, -1.84745, .39721),
            (2.235, -1.949, .74865),
        )):
            a = -s*atan2(slope, 1)
            m.mount((x*s, y, 9.946))
            m.frame = ((cos(a), sin(a), 0), (-sin(a), cos(a), 0), (0, 0, 1))
            w, h = (.159, .196) if i == 4 else (.117, .171)
            m.mould(0, 0, .073, w, h, .073, .046, .018, TEAL,
                    rim=BRONZE, rear=True)
            m.plug(0, 0, .071, .043, SALT if i%2 else GILT)
    m.mount((0, 0, 9.946))
    m.mould(0, -1.437, .049, .432, .297, .049, .089, .026,
            TEAL, rim=BRONZE, steps=3, rear=True)
    m.spin(0, -1.437, (
        (.133, .031, INK, .52), (.129, .061, IRON, .91),
        (.119, .073, GILT, 1.15), (.104, .073, BRONZE, .97),
        (.096, .063, INK, .57), (.078, .071, IRON, .94),
        (.067, .081, BRONZE, 1.11), (.053, .081, OXBLOOD, .95),
    ), 16)
    m.stud(0, -1.437, .076, .037, SALT, 8)


def build() -> Coach:
    # Bake in hall coordinates so both rails and their return cost a
    # single draw. The moving cabin and both gate tracks are independent.
    m = Coach()
    for side in (-1, 1):
        m.mount((side*2.4, 0, 11.6), -side*pi/2)
        joists(m)
        guide(m)
    crown(m)
    for i in range(0, len(m.indices), 3):
        tri = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = tri
        unit(cross(sub(c, a), sub(b, a)))
        # Reserve both side ledges above -0.4, the lower cheeks up to
        # -3.95 and the entire sliding grille to z=10.509. The rear rack
        # and the rotating wheels lie within the 3.10 m carriage sweep.
        if all(9.9459 <= z < 10.051 for x, y, z in tri):
            if not all(abs(x) < 2.38 and -2.08 < y < -1.22 for x, y, z in tri):
                raise ValueError(f"Outside the spring of the existing arch at {a}")
        else:
            side = 1 if a[0] > 0 else -1
            for x, y, z in tri:
                if not (2.08 < side*x <= 2.4 and -3.9 < y < -.43 and 10.59 < z < 12.61):
                    raise ValueError(f"Outside the wall bay at {(x, y, z)}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"WellGuides: {len(m.points)} vertices, {triangles} triangles, {len(data)/1024:.1f} KiB")
    if triangles > 9500 or len(data) > 590000:
        raise ValueError("Guide budget exceeded")
    path = ROOT / "WellGuides.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("WellGuides.tres differs from its source, run well_guides.py")
        path.write_bytes(data)
    print("WELL_GUIDES_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

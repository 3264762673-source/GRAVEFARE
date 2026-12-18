"""Turn the Registry's 47-channel selector and fixed ceiling hangers.

    python3 -B tools/field/register_lamp.py
    python3 -B tools/field/register_lamp.py --check

The original scene owns rotations, instance transforms and visibility.
One opaque surface per existing batch. RegisterGlass uses UV.x to select
the optical axis and UV.y for the signed distance from a lamp's waist.
Everything else uses the same Livery finishes as the travelling cabin.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLASS, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
else:
    from span_car import BRONZE, GILT, GLASS, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit


def turn(sections, count, *, down=False) -> Coach:
    """Local Z becomes world Y with the first vertex on the first socket.
    A negative sweep faces down the tapered recording needles instead.
    """
    model = Coach()
    model.frame = ((0, 0, 1), (-1 if down else 1, 0, 0), (0, -1 if down else 1, 0))
    model.spin(0, 0, sections, count, cap=False)
    return model


def bearing():
    # The lower rolled band supports the piston barrels. Leave a narrower
    # vertical face for the individual sockets so each one casts a dark seam.
    return turn((
        (3.28, -.242, INK, .60), (3.339, -.299, IRON, .87),
        (3.777, -.299, TEAL, .72), (3.851, -.268, BRONZE, 1.15),
        (3.912, -.221, GILT, 1.05), (3.926, -.18, IRON, .8),
        (3.926, .117, TEAL, .79), (3.858, .14, IRON, .61),
        (3.28, .114, INK, .52), (3.28, -.242, IRON, .65),
    ), 94)


def flange():
    # The wire masks only the central strip. Expose both lips to direct light.
    return turn((
        (3.455, -.181, INK, .49), (3.933, -.155, BRONZE, .86),
        (3.996, -.125, GILT, 1.16), (3.996, -.089, BRONZE, .84),
        (3.966, -.077, INK, .46), (3.966, .11, IRON, .64),
        (3.921, .192, BRONZE, 1.15), (3.509, .192, TEAL, .85),
        (3.455, .129, GILT, .93), (3.455, -.181, IRON, .69),
    ), 94)


def wire():
    return turn((
        (3.944, -.105, 0, -1.12), (4.024, -.06, 0, -.68),
        (4.024, .06, 0, .68), (3.944, .105, 0, 1.12),
    ), 141)


def sleeve():
    return turn((
        (3.068, -.12, IRON, .68), (3.34, -.12, BRONZE, .92),
        (3.345, .135, IRON, .61), (3.108, .135, TEAL, .91),
        (3.038, .079, GILT, 1.17), (3.068, -.12, IRON, .7),
    ), 80)


def conduit():
    return turn((
        (2.091, -.104, TEAL, .71), (2.222, -.104, GILT, .97),
        (2.267, -.063, BRONZE, 1.14), (2.267, .064, TEAL, .81),
        (2.209, .1, SALT, 1.11), (2.052, .072, IRON, .87),
        (2.091, -.104, TEAL, .65),
    ), 64)


def rib():
    model = Coach()

    def loop(z, w, h):
        u, v = w-.025, h-.025
        return [(x, y, z) for x, y in ((-u, -h), (u, -h), (w, -v), (w, v),
                                       (u, h), (-u, h), (-w, v), (-w, -v))]

    tip = loop(-.704, .093, .066)
    collar = loop(-.495, .093, .091)
    neck = loop(-.46, .069, .067)
    stem = loop(.282, .065, .065)
    heel = loop(.783, .109, .097)
    model.band(tip, collar, IRON, .52, .93)
    model.band(collar, neck, GILT, 1.12, .74)
    model.band(neck, stem, TEAL, .84, .73)
    model.band(stem, heel, BRONZE, .97, .5)
    return model


def piston():
    # Each voice has a different length. The last lip still frames the lamp
    # when the middle-tier sliding cuff is not present.
    return turn((
        (.179, -.49, IRON, .44), (.164, -.227, TEAL, .73),
        (.114, -.173, BRONZE, 1.16), (.1, .273, GILT, .85),
        (.146, .38, IRON, .79), (.146, .466, BRONZE, 1.07),
        (.108, .5, GILT, .82),
    ), 9, down=True)


def cuff():
    return turn((
        (.09, -.068, IRON, .55), (.165, -.035, GILT, 1.14),
        (.165, .039, TEAL, .89), (.106, .055, GILT, .75),
    ), 8, down=True)


def lens():
    # A closed amber drop below the bronze nozzle. The end face is bright
    # when viewed from the lower gallery, even straight up the bore.
    model = turn((
        (.093, -.061, 1, 1.13), (.12, -.023, 1, .63),
        (.101, .035, 1, -.13), (.061, .064, 1, -.34),
    ), 10, down=True)
    model.face([(.061*cos(i*pi/5), .061*sin(i*pi/5), .064) for i in range(10)], 1, -.34)
    return model


def socket():
    model = Coach()
    model.mould(0, 0, .12, .314, .257, .264, .072, .03, GLASS,
                steps=1, roll=1, rim=BRONZE, ao=.78)
    return model


def contact():
    # The original pivot sits 13 mm ahead of its bronze socket. The pressed
    # glass touches the recess and the centre stays clear at grazing angles.
    model = Coach()
    outer, inside, cover = [], [], []
    for i in range(12):
        c, s = cos(i*pi/6), sin(i*pi/6)
        p = (.077*c, .061*s, .14)
        outer.append(((.116*c, .093*s, .099), unit((c, s, .26)), 0))
        inside.append((p, unit((.26*c, .26*s, 1)), 0))
        cover.append(p)
    model.strip(outer, inside, 2)
    model.face(cover, 2)
    return model


def stud():
    # Seat studs outside the radius swept by the stationary suspension.
    model = Coach()
    model.mount((0, -.061, .122), tilt=-pi/2)
    model.stud(0, 0, 0, .048, SALT)
    return model


def strut():
    return turn((
        (.066, -2.78, INK, .49), (.047, -2.38, BRONZE, .81),
        (.05, 2.08, IRON, .85),
        (.078, 2.133, BRONZE, 1.06), (.078, 2.414, TEAL, .89),
        (.115, 2.78, IRON, .53),
    ), 8)


def stop():
    return turn((
        (.051, -.292, INK, .42), (.124, -.247, BRONZE, 1.13),
        (.159, -.189, GILT, .94), (.143, .136, TEAL, .81),
        (.164, .178, BRONZE, 1.17), (.164, .235, IRON, .93),
        (.034, .296, GILT, .54),
    ), 9)


# Builder, repeated instances, lowest visible tier, previous triangles per copy.
PARTS = (
    (bearing, 1, 0, 1280), (flange, 1, 0, 1280), (wire, 1, 0, 1280),
    (sleeve, 1, 0, 1280), (conduit, 1, 0, 1280), (rib, 12, 0, 12),
    (piston, 47, 0, 40), (cuff, 47, 1, 40), (lens, 47, 0, 32),
    (socket, 47, 0, 12), (contact, 47, 0, 12), (stud, 94, 2, 12),
    (strut, 8, 0, 32), (stop, 8, 0, 32),
)


def build():
    totals = [[0, 0] for _ in range(3)]
    meshes = {}
    for factory, copies, start, previous in PARTS:
        key = "Register" + factory.__name__.capitalize()
        model = factory()
        count = len(model.indices)//3
        for tier in range(start, 3):
            totals[tier][0] += previous*copies
            totals[tier][1] += count*copies
        for base in range(0, len(model.indices), 3):
            a, b, c = (model.points[k] for k in model.indices[base:base+3])
            unit(cross(sub(c, a), sub(b, a)))
        if factory in (bearing, flange, sleeve, wire, conduit):
            # The innermost face stays outside the two-metre well.
            if any(not 2.04 < hypot(x, z) < 4.03 for x, y, z in model.points):
                raise ValueError(f"{key} entered the well or suspension")
        meshes[key] = model.text().encode("ascii")
        print(f"{key}: {count} triangles x {copies} = {count*copies}")
    for label, (old, new) in zip(("low", "medium", "high"), totals):
        print(f"{label}: {old} -> {new} triangles, +{new-old}")
        if new-old > 9000:
            raise ValueError(f"{label}: suspension budget exceeded")
    if sum(map(len, meshes.values())) > 445000:
        raise ValueError("Suspension byte budget exceeded")
    return meshes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify without writing")
    args = parser.parse_args()
    for key, data in build().items():
        path = ROOT / f"{key}.tres"
        if not path.exists() or path.read_bytes() != data:
            if args.check:
                raise SystemExit(f"{key} differs from source, run register_lamp.py")
            path.write_bytes(data)
    print("REGISTER_LAMP_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

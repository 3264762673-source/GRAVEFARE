"""Bake the broken yard fountain's astronomical instrument and basin clips.

    python3 -B tools/field/station_orrery.py
    python3 -B tools/field/station_orrery.py --check

One opaque surface around the original rim and luminous scale, in metres
relative to the fountain's axis. The low-detail silhouette remains in
SignalHouse beyond the detail range.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLASS, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
    from .south_works import belt
else:
    from span_car import BRONZE, GILT, GLASS, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit
    from south_works import belt


CENTRE = (0, 4.02, 0)


def meridian(m: Coach):
    """Double-sided bronze bezel around the old sixteen-segment carrier.
    The numbers on the clock are replaced by groups of physical hour pins.
    """
    m.mount(CENTRE)
    m.spin(0, 0, (
        (.751, -.058, IRON, .69), (.773, -.091, BRONZE, 1.16),
        (.868, -.091, TEAL, .86), (.906, -.102, GILT, 1.15),
        (.931, -.084, BRONZE, .89), (.944, -.054, IRON, .79),
        (.944, .056, TEAL, .98), (.933, .083, BRONZE, 1.13),
        (.916, .105, GILT, .98), (.892, .106, GILT, 1.16),
        (.877, .089, INK, .57), (.801, .089, TEAL, .97),
        (.784, .101, BRONZE, 1.18), (.764, .101, GILT, .87),
        (.751, .078, BRONZE, .88), (.751, -.058, IRON, .72),
    ), 40, cap=False)
    for i in range(24):
        t = i*pi/12
        x, y = .838*cos(t), .838*sin(t)
        if i in (4, 16):
            continue
        if i % 6 == 0:
            m.plate(x, y, .021, .161, .146, .203, OXBLOOD, .018, .046,
                    turn=t+pi/4, rim=BRONZE)
            m.stud(x, y, .121, .039, IVORY, 8)
        else:
            w, h = (.082, .029) if i % 2 == 0 else (.045, .021)
            m.plate(x, y, .093, w, h, .032, BRONZE, .006,
                    turn=t, rim=IVORY, rear=False)
    # Both ends of the existing tilted axle sit under pinned end caps.
    for s in (-1, 1):
        x, y = s*.393, s*.738
        m.spin(x, y, ((.119, .053, INK, .58), (.116, .109, IRON, .85),
                      (.099, .132, GILT, 1.15), (.074, .132, BRONZE, .9),
                      (.058, .143, OXBLOOD, .92)), 12)
        m.stud(x, y, .142, .038, SALT)


def globe(m: Coach):
    """Smoked glass globe in a second meridian inclined to the shaft.
    The broad equatorial belt reflects the same warm light as the cab.
    """
    m.mount(CENTRE, .948, -.491)
    m.spin(0, 0, (
        (.316, -.024, BRONZE, .79), (.332, -.042, GILT, 1.17),
        (.372, -.037, BRONZE, .89), (.384, -.026, SALT, 1.11),
        (.384, .026, TEAL, .92), (.368, .044, GILT, 1.18),
        (.331, .044, BRONZE, .9), (.316, .028, IRON, .78),
        (.316, -.024, BRONZE, .79),
    ), 24, cap=False)
    for s in (-1, 1):
        m.plate(.247*s, 0, 0, .209, .052, .06, BRONZE, .012, rim=GILT)
        m.plug(.348*s, 0, .04, .042, SALT, notch=False)
    # Small metal caps close the two poles. Smooth normals turn through the
    # full latitude, keeping one specular highlight when viewed from below.
    m.mount(CENTRE, 0, -pi/2)
    prev = None
    for j in range(11):
        latitude = pi * (.082 + .0836*j - .5)
        y, r = sin(latitude), cos(latitude)
        ring = []
        for k in range(18):
            a = k*pi/9
            n = r*cos(a), r*sin(a), y
            p = tuple(.183*v for v in n)
            ring.append((p, n, .96))
        if prev:
            m.strip(prev, ring, GLASS)
        else:
            m.face([v[0] for v in reversed(ring)], BRONZE, .86)
        prev = ring
    m.face([v[0] for v in prev], BRONZE, .94)
    m.spin(0, 0, ((.175, -.043, INK, .61), (.195, -.033, BRONZE, 1.14),
                  (.195, .033, OXBLOOD, .97), (.175, .043, GILT, 1.16)), 20, cap=False)


def support(m: Coach):
    """Folded feet on the original square slab. Leave a deep return under
    the lintel and a draining slot at each of its four corners.
    """
    m.mount((0, 0, 0))
    for side in (-1, 1):
        x = .626*side
        m.mould(x, 3.281, .164, .318, .411, .327, .097, .041,
                TEAL, rim=BRONZE, rear=True)
        m.plug(x, 3.351, .161, .077)
    belt(m, ((.976, 2.85, INK, .5), (1.035, 2.887, TEAL, .81),
             (1.035, 2.994, TEAL, .95), (1.06, 3.018, BRONZE, 1.14),
             (1.06, 3.077, BRONZE, .94), (1.029, 3.111, GILT, 1.16),
             (.942, 3.112, IRON, .89), (.923, 3.079, INK, .54)))
    belt(m, ((.485, 2.369, INK, .48), (.585, 2.414, BRONZE, .92),
             (.635, 2.57, TEAL, .83), (.819, 2.736, IRON, .91),
             (.854, 2.777, BRONZE, 1.12), (.859, 2.826, TEAL, .7)))
    for i in range(4):
        m.mount((0, 0, 0), pi*i/2)
        for s in (-1, 1):
            m.plate(.734*s, 2.958, 1.02, .333, .072, .078, INK,
                    .014, .025, rim=BRONZE, rear=False)
        m.plate(0, 2.837, .982, .377, .287, .202, IRON, .035, .062,
                rim=BRONZE)
        m.plate(0, 2.834, 1.087, .242, .153, .03, INK, .012, .041,
                rim=SALT, rear=False)
        for dx in (-.073, 0, .073):
            m.plate(dx, 2.834, 1.103, .032, .13, .043, BRONZE,
                    .007, rim=GILT, rear=False)


def catchment(m: Coach):
    """Corner saddles and overflow grates lie inside the old coping.
    The centre is dry, with the swollen shoe of the column left exposed.
    """
    m.mount((0, 0, 0), tilt=-pi/2)
    m.spin(0, 0, ((1.018, .004, INK, .46), (1.018, .187, IRON, .76),
                  (.938, .25, BRONZE, 1.12), (.839, .28, TEAL, .94),
                  (.762, .534, IRON, .8), (.778, .599, BRONZE, 1.08),
                  (.778, .683, BRONZE, .98), (.71, .734, TEAL, .8),
                  (.479, .742, INK, .59)), 16, cap=False)
    for i in range(8):
        m.mount((0, 0, 0), pi*(i+.5)/4)
        m.mould(0, .771, 3.026, .232, .444, .398, .086, .029,
                TEAL, rim=BRONZE, rear=True)
        m.stud(0, .842, 3.023, .053, BRONZE)
        m.mount((0, 0, 0), pi*i/4)
        m.plate(0, .529, 2.846, 1.043, .349, .059, INK, .016, .066,
                rim=BRONZE, rear=False)
        for j in range(-2, 3):
            m.plate(j*.185, .524, 2.873, .052, .295, .036, TEAL,
                    .009, rim=BRONZE, rear=False)


def build() -> Coach:
    m = Coach()
    for part in (meridian, globe, support, catchment):
        part(m)
    # The original illuminated ring is a 16-sided band in the XY plane.
    # Reserve a radial gap around it on both sides of the instrument.
    for i in range(0, len(m.indices), 3):
        p = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = p
        unit(cross(sub(c, a), sub(b, a)))
        radii = [hypot(x, y-4.02) for x, y, z in p]
        if min(radii) < .687 and max(radii) > .542:
            raise ValueError(f"Instrument crosses the luminous band at {p}")
        for x, y, z in p:
            if hypot(x, z) > 1.56:
                side = max(x*cos(pi*k/4) + z*sin(pi*k/4) for k in range(8))
                if side > 2.90 or y > 1.016:
                    raise ValueError(f"Seat or drain beyond the rim at {(x,y,z)}")
            if 1.016 < y < 2.36 or (y > 3.15 and (abs(x) > 1.01 or y > 5.025)):
                raise ValueError(f"Column or instrument exceeds its profile at {(x,y,z)}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"StationOrrery: {len(m.points)} vertices, {triangles} triangles, {len(data)/1024:.1f} KiB")
    if triangles > 7000 or len(data) > 400000:
        raise ValueError("Fountain budget exceeded")
    path = ROOT / "StationOrrery.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("StationOrrery.tres differs from its source, run station_orrery.py")
        path.write_bytes(data)
    print("STATION_ORRERY_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

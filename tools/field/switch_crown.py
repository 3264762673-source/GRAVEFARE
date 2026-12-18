"""Bake the fixed contacts around the First Light bridge signal.

    python3 -B tools/field/switch_crown.py
    python3 -B tools/field/switch_crown.py --check

The origin is the front face of the existing sixteen teeth in SignalHouse.
The narrow inner ring seats on the new caps and retains the open centre.
DepartureRoad owns the four cyan bars. No cue is baked into the casting.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, cross, dot, sub, unit
else:
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, cross, dot, sub, unit


def rim(m: Coach):
    """A rolled edge with two bronze returns, flush against Intake's
    existing outer segments. The original warm metal shows around it.
    """
    m.spin(0, 0, (
        (1.224, -.182, INK, .53), (1.224, -.157, IRON, .87),
        (1.202, -.138, BRONZE, 1.14), (1.184, -.138, GILT, .94),
        (1.168, -.15, TEAL, .88), (1.124, -.15, TEAL, .91),
        (1.107, -.166, BRONZE, 1.1), (1.107, -.182, IRON, .65),
    ), 32, cap=False)
    for i in range(8):
        a = (i+.25)*pi/4
        m.stud(1.145*cos(a), 1.145*sin(a), -.151, .021, SALT)


def collar(m: Coach):
    """Backed annulus. Its outer seat meets all sixteen caps. The lip
    overhangs the original gear between successive contacts.
    """
    m.spin(0, 0, (
        (.863, .031, IRON, .59), (.863, .041, IRON, .93),
        (.851, .052, BRONZE, 1.17), (.837, .052, GILT, .97),
        (.806, .05, TEAL, .92), (.794, .039, GLAZE, 1.12),
        (.794, .029, IRON, .62), (.863, .031, INK, .52),
    ), 32, cap=False)


def contacts(m: Coach):
    for i in range(16):
        a = i*pi/8
        c, s = cos(a), sin(a)
        m.mount((.955*s, .955*c, 0), 0)
        m.frame = ((c, -s, 0), (s, c, 0), (0, 0, 1))
        # The quarter positions pick up the same deep teal as the
        # pedestal. Leave a rim of original brass visible at each end.
        coat = TEAL if i % 4 == 0 else BRONZE
        m.mould(0, 0, .033, .114, .256, .033, .036, .014, coat,
                steps=2, rim=GILT, ao=.91, wear=1.16)
        m.stud(0, .031, .032, .026, SALT if i % 4 else GLAZE)


def build() -> Coach:
    m = Coach()
    rim(m)
    collar(m)
    contacts(m)
    # A support plane tangent to each triangle bounds the whole face.
    # This also rejects a long chord through the clear signal aperture.
    for i in range(0, len(m.indices), 3):
        tri = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = tri
        unit(cross(sub(c, a), sub(b, a)))
        radial = unit((a[0]+b[0]+c[0], a[1]+b[1]+c[1], 0))
        for p in tri:
            if dot(p, radial) < .785 or p[0]**2 + p[1]**2 > 1.225**2:
                raise ValueError(f"Outside the switch ring at {p}")
            if not -.1821 <= p[2] <= .0521:
                raise ValueError(f"Inside the lamp or hand rails at {p}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"SwitchCrown: {len(m.points)} vertices, {triangles} triangles, {len(data)/1024:.1f} KiB")
    if triangles > 2600 or len(data) > 148000:
        raise ValueError("Switch crown budget exceeded")
    path = ROOT / "SwitchCrown.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("SwitchCrown.tres differs from its source, run switch_crown.py")
        path.write_bytes(data)
    print("SWITCH_CROWN_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

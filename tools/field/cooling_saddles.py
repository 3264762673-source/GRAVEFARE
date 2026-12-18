"""Build the six pipe saddles in the pump passage of the second chapter.

    python3 -B tools/field/cooling_saddles.py
    python3 -B tools/field/cooling_saddles.py --check

All dimensions are relative to the centre of a lower passage frame. The
original ten-sided ducts and their lights live in hall_routes.tunnel.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, cross, sub, unit
else:
    from span_car import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, cross, sub, unit


BASE = (0, 0, 0)


def hoop(m: Coach, x: float, y: float, bore: float, coat: int):
    """Roll a half band against a vertical base. Both ends finish inside
    the base plate. Only the curved outer face needs to be drawn.
    """
    profile = (
        (bore-.019, -.129, INK, .54), (bore+.013, -.126, BRONZE, .95),
        (bore+.02, -.111, GILT, 1.16), (bore+.02, -.081, BRONZE, .92),
        (bore+.011, -.053, INK, .69), (bore+.012, .078, coat, .97),
        (bore+.02, .109, GILT, 1.15), (bore-.018, .127, BRONZE, .72),
    )
    turn = pi if x > 0 else 0
    length = .91 if x > 0 else 1.0
    angles = (turn+i*.401 for i in range(-4, 5))
    circle = [(cos(t), sin(t)) for t in angles]
    for start, finish in zip(profile, profile[1:]):
        r0, z0, _, _ = start
        r1, z1, metal, _ = finish
        u, v, _ = unit(((z1-z0)*length, r0-r1, 0))
        a, b = [
            [m.vertex((x+r*c, y+r*s, z*length), (u*c, u*s, v), metal, ao) for c, s in circle]
            for r, z, _, ao in (start, finish)
        ]
        for i in range(1, len(a)):
            m.indices.extend((a[i-1], b[i], a[i], a[i-1], b[i-1], b[i]))


def feed(m: Coach):
    """Two return lines to the west and the raised cold feed to the east.
    The collars stop under the existing filament lanterns.
    """
    m.mount(BASE)
    hoop(m, -2.22, 1.13, .258, TEAL)
    hoop(m, -2.26, 1.68, .16, GLAZE)
    hoop(m, 2.32, 2.04, .125, GLAZE)
    for x, y, bore in ((-1.31, 3.27, .24), (.65, 3.28, .25)):
        m.spin(x, y, (
            (bore-.024, -.112, INK, .52), (bore+.027, -.108, BRONZE, .93),
            (bore+.036, -.081, GILT, 1.14), (bore+.033, .073, TEAL, .95),
            (bore+.028, .098, BRONZE, 1.16), (bore-.019, .11, IRON, .73),
        ), 10, cap=False)


def anchors(m: Coach):
    """The eastern shoe carries its key on the end to clear the path.
    On the western wall one shared lug ties together the two warm pipes.
    """
    for s in (-1, 1):
        m.mount((s*2.365, 0, 0), -s*pi/2)
        m.plate(0, .423, .126, .436, .463, .091, TEAL, .028, rim=GILT)
        if s < 0:
            m.plate(0, 1.297, .085, .377, 1.341, .19, IRON, .026, .056, rim=BRONZE)
            m.mould(0, 1.458, .358, .351, .107, .261, .047, .022, TEAL, rim=GILT)
            m.stud(0, 1.458, .355, .047, SALT)
        else:
            # Keep the bearing above the backing plate. The folded copper
            # strip catches the reflection of the opposite lantern.
            m.plate(0, 1.252, .084, .351, 1.259, .171, IRON, .023, .058, rim=GILT)
            m.plate(0, 1.166, .174, .153, .921, .042, BRONZE, .014, .043,
                    rim=GILT, rear=False)
            m.plate(0, 1.166, .195, .047, .742, .019, GLAZE, rear=False)
    m.mount(BASE)
    m.mould(2.32, 1.804, .231, .236, .193, .357, .087, .027, IRON, rim=GILT)
    m.stud(2.32, 1.804, .227, .057, BRONZE)


def build() -> Coach:
    m = Coach()
    feed(m)
    anchors(m)
    # Reserve a continuous 4.10 m passage under the main arch. Neither
    # the warning stripe nor the old floor signals are part of this mesh.
    for i in range(0, len(m.indices), 3):
        p = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = p
        unit(cross(sub(c, a), sub(b, a)))
        if min(v[1] for v in p) < 2.94:
            if max(v[0] for v in p) > -1.94 and min(v[0] for v in p) < 2.16:
                raise ValueError(f"Intrusion into the pump route at {a}")
        elif min(abs(v[0]) for v in p) < .36:
            raise ValueError(f"Central lamp obscured at {a}")
        for x, y, z in p:
            if abs(x) > 2.5 or y < .19 or y > 3.59 or abs(z) > .28:
                raise ValueError(f"Outside the host frame at {(x, y, z)}")
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"CoolingSaddles: {len(m.points)} vertices, {triangles} triangles x 6, "
          f"{len(data)/1024:.1f} KiB")
    if 6*triangles > 5450 or len(data) > 64000:
        raise ValueError("Cooling passage budget exceeded")
    path = ROOT / "CoolingSaddles.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("CoolingSaddles.tres differs from its source, run cooling_saddles.py")
        path.write_bytes(data)
    print("COOLING_SADDLES_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

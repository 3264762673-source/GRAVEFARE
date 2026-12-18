"""Bake one double-sided First Light route signal in local metres.

    python3 -B tools/field/switch_lens.py
    python3 -B tools/field/switch_lens.py --check

Four signals share the existing Pull/Climb batch and its live visibility.
The wings span the fixed posts inside the toothed wheel. RegisterGlass
uses its cool elliptical aperture for both lenses. Values above one on
the warm axis form the copper edge outside the filament.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .span_car import ROOT, Coach, cross, sub, unit
else:
    from span_car import ROOT, Coach, cross, sub, unit


def lens(m: Coach):
    # Keep the front within 31 mm of the cue centre. The uppermost lamp
    # must still present a large, bright centre when viewed from below.
    profile = (
        (.083, .068, -.053, 2, .99),
        (.116, .094, -.032, 2, 1.23),
        (.148, .133, -.053, 0, 1.42),
        (.162, .146, -.032, 0, 1.08),
        (.162, .146, .003, 0, 1.35),
        (.144, .128, .018, 0, 1.01),
        (.114, .092, .002, 0, 1.28),
        (.08, .065, .031, 2, .88),
    )
    circle = [(cos(i*pi/7), sin(i*pi/7)) for i in range(14)]
    for a, b in zip(profile, profile[1:]):
        da, db, dz = (q-p for p, q in zip(a[:3], b[:3]))
        loops = []
        for rx, ry, z, _, shade in (a, b):
            loop = []
            for c, s in circle:
                n = unit((ry*c*dz, rx*s*dz, -ry*da*c*c - rx*db*s*s))
                loop.append(((rx*c, ry*s, z), n, shade))
            loops.append(loop)
        m.strip(*loops, b[3])
    for i in (0, -1):
        rx, ry, z, coat, ao = profile[i]
        cap = [(rx*c, ry*s, z) for c, s in circle]
        m.face(cap if i else cap[::-1], coat, ao)


def wing(m: Coach, side: int):
    # At the contact, the fins enter the barrel instead of protruding
    # through the lip. The other end seats in the original upright.
    m.frame = ((0, 0, -side), (0, 1, 0), (side, 0, 0))
    m.origin = 0, 0, -.016

    def loop(z, depth, height):
        d, h = depth-.008, height-.008
        return [(x, y, z) for x, y in ((-d, -height), (d, -height), (depth, -h),
                                       (depth, h), (d, height), (-d, height),
                                       (-depth, h), (-depth, -h))]

    m.band(loop(.143, .014, .047), loop(.421, .025, .029), 0, 1.21, 1.46)


def build() -> Coach:
    model = Coach()
    lens(model)
    for side in (-1, 1):
        wing(model, side)
    for i in range(0, len(model.indices), 3):
        a, b, c = (model.points[k] for k in model.indices[i:i+3])
        unit(cross(sub(c, a), sub(b, a)))
    for x, y, z in model.points:
        if abs(y) > .1461 or abs(x) > .4211 or not -.0531 <= z <= .0311:
            raise ValueError("Signal outside the uprights")
        for slot in range(4):
            if hypot(x, y + 2.155 + slot*.34 - 2.679) >= .785:
                raise ValueError("Signal entered the crown")
    return model


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify without writing")
    args = parser.parse_args()
    mesh = build()
    data = mesh.text().encode("ascii")
    count = len(mesh.indices)//3
    print(f"SwitchLens: {count} triangles x 4, one surface, {len(data)} bytes")
    if count > 260 or len(data) > 16000:
        raise ValueError("Switch signal budget exceeded")
    path = ROOT / "SwitchLens.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("SwitchLens.tres differs from source, run switch_lens.py")
        path.write_bytes(data)
    print("SWITCH_LENS_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

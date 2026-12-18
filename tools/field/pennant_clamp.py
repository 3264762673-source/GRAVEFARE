"""Turn one double-ended hanging rail for the Spanwatch shoulder standard.

The centre of the spindle is the existing cloth pin. All geometry sits on
one opaque surface and follows the same Spine01 attachment. Units are metres.
Rebuild with python3 -B tools/field/pennant_clamp.py and repeat with --check.
"""
from __future__ import annotations

import argparse
from math import pi

if __package__:
    from .mail_coach import Foundry, ROOT, INK, SALT, BRONZE, GILT, GLAZE, TEAL, RED
else:
    from mail_coach import Foundry, ROOT, INK, SALT, BRONZE, GILT, GLAZE, TEAL, RED


def spindle():
    m = Foundry()
    m.turn(0, 0, 0, TEAL, [
        (-.181, .022, .61), (-.076, .022, .92),
        (.076, .022, .92), (.181, .022, .61)
    ], 16, across=True, closed=False)
    m.turn(0, 0, 0, GILT, [
        (-.009, .021, .55), (-.008, .024, 1.1), (.008, .024, 1.1), (.009, .021, .55)
    ], 16, across=True, closed=False)
    for sign in (1, -1):
        # Straps wrap around both faces. Bury the seams inside the folded hem.
        m.mount((0, 0, 0), pi if sign < 0 else 0)
        for side in (-1, 1):
            x = side * .116
            m.pad(x, -.019, .009, .031, .045, .010, BRONZE, .006, .002, segments=2, sections=1)
            m.screw(x, -.034, .0191, .0046, GILT)
        # Looking down the spindle, the cap should read as a stepped
        # bronze rim enclosing a recessed garnet and a pale retaining pin.
        m.mount((0, 0, 0), sign * pi / 2)
        m.turn(0, 0, 0, BRONZE, [
            (.094, .021, .55), (.095, .026, .89), (.098, .029, 1.12),
            (.134, .029, .97), (.137, .026, 1.04), (.138, .021, .54)
        ], 16, closed=False)
        for start in (.101, .126, .146):
            r = .029 if start < .14 else .022
            m.turn(0, 0, start, SALT if start > .14 else GILT, [
                (0, r-.0004, .81), (.0008, r+.0012, 1.17),
                (.004, r+.0012, 1.11), (.0048, r-.0004, .71)
            ], 12, closed=False)
        m.turn(0, 0, 0, INK, [
            (.153, .0215, .46), (.154, .028, .67), (.166, .028, .84),
            (.173, .031, .72), (.183, .031, .67), (.190, .028, .88)
        ], 16)
        m.turn(0, 0, 0, BRONZE, [
            (.158, .027, .53), (.161, .034, .92), (.165, .0365, 1.13),
            (.181, .0365, .94), (.185, .034, 1.11), (.186, .027, .77)
        ], 10, phase=pi/10, closed=False)
        m.turn(0, 0, 0, GILT, [
            (.182, .0305, .83), (.187, .0332, 1.04), (.194, .0332, 1.2),
            (.197, .030, 1.08), (.197, .025, .94), (.194, .022, .62), (.189, .022, .48)
        ], 16, closed=False)
        m.turn(0, 0, 0, RED, [
            (.189, .019, .65), (.193, .019, .93), (.195, .016, 1.04),
            (.196, .012, .86), (.195, .009, .73)
        ], 14)
        m.turn(0, 0, 0, GLAZE, [
            (.194, .0078, .68), (.199, .0078, 1.09), (.201, .0058, 1.19)
        ], 6, phase=pi/6)
        # Flat cap hardware remains readable in the leading over-shoulder shot.
        for at in (-1, 1):
            m.mount((sign*.172, 0, at*.0345), pi if at < 0 else 0)
            m.screw(0, 0, 0, .005, GILT)
    return m


def bake(check: bool):
    m = spindle()
    faces = len(m.indices)//3
    assert faces < 3400 and max(abs(p[0]) for p in m.points) < .202
    assert max(abs(p[2]) for p in m.points) < .038
    target = ROOT / "PennantClamp.tres"
    if check:
        if m.text() != target.read_text():
            raise ValueError("Stale standard fitting")
    else:
        target.write_text(m.text())
    print(f"PENNANT_BAKE_RESULT vertices={len(m.points)} faces={faces} checks=3 failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    bake(parser.parse_args().check)

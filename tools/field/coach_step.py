"""Stamp one of the twenty-four non-slip footboards on the last coach.

Local +Z faces the passenger. The fixture origin is 1.344 m from the cart
centre and 0.840 m above its wheels' contact plane. The bearing tongue
under the tread engages the side of the deck above the moving tyre.

    python3 -B tools/field/coach_step.py [--check]
"""

from __future__ import annotations

import argparse
from math import pi

if __package__:
    from .mail_coach import Foundry, INK, IRON, ROOT, SALT
else:
    from mail_coach import Foundry, INK, IRON, ROOT, SALT


def web(a, b, depth, corner):
    """Eight folds around a panel centred below the nosing."""
    outline = ((-a + corner, -b), (a - corner, -b), (a, -b + corner),
               (a, b - corner), (a - corner, b), (-a + corner, b),
               (-a, b - corner), (-a, -b + corner))
    return [(x, y - .029, depth) for x, y in outline]


def step() -> Foundry:
    m = Foundry()
    back = web(.202, .088, -.029, .026)
    side = web(.202, .088, .011, .026)
    lip = web(.190, .076, .023, .024)
    seat = web(.122, .050, .023, .019)
    well = web(.113, .041, .008, .016)
    m.face(back[::-1], IRON, .53)
    m.band(back, side, IRON, .43, .88)
    m.band(side, lip, IRON, .89, 1.16)
    m.band(lip, seat, IRON, 1.03, .74)
    m.band(seat, well, IRON, .76, .37)
    m.face(well, INK, .76)
    for x in (-.158, .158):
        m.stud(x, -.029, .023, .018, SALT)
    # Short channels give the recessed face a readable rhythm in raking light.
    for i in range(4):
        m.plate((i - 1.5) * .047, -.029, .014, .023, .064,
                .013, IRON, turn=-.32, rear=False, ao=.85)
    # Front-edge bevel and a covered tongue with 8.5 mm of purchase.
    m.plate(0, .0775, -.012, .416, .072, .081, IRON, .008, .017)
    # Raised iron chevrons lie below the height of the original board.
    m.mount((0, .1125, -.011), tilt=-pi / 2)
    for i in range(-3, 4):
        angle = .36 if i < 0 else (-.36 if i > 0 else 0.)
        m.plate(i * .051, 0, .005, .021, .051, .011, IRON,
                turn=angle, rear=False, ao=1.13)
    return m


def inspect(m: Foundry) -> None:
    # Both sides share the same profile. Only the tab above the sill may
    # pass behind the side wall. The lowest edge stays above the old line.
    fasteners = 0
    for x, y, z in m.points:
        face = 1.344 + z
        if abs(x) > .20801 or abs(y) > .12301 or face > 1.3805:
            raise ValueError("Step exceeds its original silhouette")
        if face < 1.3:
            if not .880 <= .840 + y <= 1.05 or face < 1.288:
                raise ValueError("Tongue must bear on the side of the real deck")
            fasteners += 1
        if face - 1.249 < .04:
            raise ValueError("Insufficient room around the rolling hub")
    if fasteners < 4 or len(m.indices) // 3 > 285:
        raise ValueError("Check the bearing plate or per-board triangle budget")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    m = step()
    inspect(m)
    dest = ROOT / "CoachStep.tres"
    output = m.text()
    if not dest.is_file() or dest.read_text() != output:
        if args.check:
            raise ValueError("Rebake " + dest.name)
        dest.write_text(output)
    print("COACH_STEP_RESULT each=%d total=%d failures=0" % (
        len(m.indices) // 3, len(m.indices) * 8))


if __name__ == "__main__":
    main()

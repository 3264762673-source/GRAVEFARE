"""Bake the carriage tyres, wheel wells and the lift bridge's pair of running rails.

The pivot is 1.10 m off the centreline and the rails are 0.72 m either
side of the track. On the sharp bends the rigid axles run diagonally over
the crowns. The turned tread must span the swept contact, including the
front and rear axles. Its outer shoulder leaves room for the mail plates.

    python3 -B tools/field/traction_drum.py [--check]
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .mail_coach import Foundry, BRONZE, IRON, SALT, TEAL, ROOT
else:
    from mail_coach import Foundry, BRONZE, IRON, SALT, TEAL, ROOT


DEPTH = 1.215
WEB = .236
RADIUS = .450
PAD = .420
CUTS = 12
CAP = .881


def drum() -> Foundry:
    m = Foundry()
    # Local +Z faces the side platform. The opposite journal meets this
    # one under the spine of the carriage at x = 0.
    m.turn(0, 0, 0, IRON, [(-1.10, .104, .55), (-.797, .104, .31)], 12, closed=False)
    m.turn(0, 0, 0, IRON, [
        (-.803, .099, .28),
        (-.803, .381, .73),
        (-.786, .412, .98),
        (-.764, .420, .91),
        ( .013, .420, .94),
        ( .021, .401, .96),
        ( .108, .382, .58),
        ( .129, .348, 1.11),
        ( .123, .290, .63),
        ( .126, .118, .46),
    ], 32)
    # Lock ring and six studs remain visible on the last car. The postal
    # coach dresses the same face with its six inspection plugs.
    m.turn(0, 0, 0, BRONZE, [
        (.120, .129, .58), (.147, .111, 1.07), (.149, .074, .62),
    ], 16)
    for k in range(6):
        a = pi * (k + .5) / 3
        m.turn(.222 * cos(a), .222 * sin(a), .121, SALT,
               [(0, .022, .47), (.017, .016, 1.05)], 6)
    return m


def leaf_rails() -> Foundry:
    """The four existing strap tops on the moving leaf are 40 mm above deck."""
    m = Foundry()
    for x in (-.72, .72):
        # Fixed track ends at local z = -.02000 / -9.98019. Keep a short
        # expansion joint at either end and a polished 220 mm crown.
        for shape in (
            [(-.068, .080), (.068, .080), (.068, .093),
             (.016, .117), (-.016, .117), (-.068, .093)],
            [(-.016, .117), (.016, .117), (.016, .173), (-.016, .173)],
            [(.016, .173), (.046, .184), (.046, .211), (.040, .220),
             (-.040, .220), (-.046, .211), (-.046, .184), (-.016, .173)],
        ):
            cap = [(x + px, py, -.023) for px, py in shape]
            toe = [(x + px, py, -9.976) for px, py in shape]
            m.face(cap, IRON, .76)
            m.face(toe[::-1], IRON, .76)
            for i, (_, height) in enumerate(shape):
                if height == shape[i - 1][1] and height in (.117, .173):
                    continue
                ao = 1.11 if height >= .211 else .53 if height < .173 else .71
                m.face([toe[i - 1], toe[i], cap[i], cap[i - 1]], IRON, ao)
        # Clip plates and paired pins anchor the rail feet to each strap.
        for z in (-1.0, -3.6, -6.2, -8.8):
            m.mount((x, .040, z), tilt=-pi / 2)
            m.plate(0, 0, .019, .324, .246, .042, IRON, .011, rear=False, ao=.85)
            for side in (-1, 1):
                m.stud(.11 * side, 0, .040, .029, BRONZE)
        m.mount((0, 0, 0))
    return m


def rim(m: Foundry, pivot: float, arc: list[float]) -> None:
    """Taper the forging towards the crown so the deck can sit lower."""
    edge = []
    for a in arc:
        inner = RADIUS + .002
        outer = .482 - .023 * sin(a) ** 2
        lip = outer - .20 * (outer - inner)
        section = [(inner, -.001), (inner, .022), (lip, .022), (outer, .012), (outer, -.001)]
        edge.append([(pivot + r * cos(a), PAD + r * sin(a), DEPTH + d) for r, d in section])
    for left, right in zip(edge, edge[1:]):
        m.face([left[1], left[0], right[0], right[1]], IRON, .42)
        m.face([left[1], right[1], right[2], left[2]], BRONZE, .91)
        m.face([left[2], right[2], right[3]], BRONZE, 1.17)
        m.face([left[2], right[3], left[3]], BRONZE, 1.17)
        m.face([left[4], left[3], right[3], right[4]], IRON, .56)
    m.face(edge[0], IRON, .61)
    m.face(edge[-1][::-1], IRON, .61)


def wheel_well() -> Foundry:
    """Twelve chords under each return leave 26 mm clear of the moving tread."""
    m = Foundry()
    # Centre beam clears the shaft and carries an uninterrupted top skin.
    m.mount((0, -.600, 0), tilt=-pi / 2)
    m.plate(0, 0, (CAP + .544) / 2, WEB * 2, 6.60, CAP - .544, IRON, ao=.68)
    for side in (-1, 1):
        m.mount((0, -.600, 0), side * pi / 2)
        path = [(-3.3, PAD)]
        for pivot in (-2.4, -.8, .8, 2.4):
            arc = [pi * (1 - k / CUTS) for k in range(CUTS + 1)]
            path.extend((pivot + RADIUS * cos(a), PAD + RADIUS * sin(a)) for a in arc)
            rim(m, pivot, arc)
        path.append((3.3, PAD))
        for (x, y), (u, v) in zip(path, path[1:]):
            floor = [(x, y, WEB), (u, v, WEB), (u, v, DEPTH), (x, y, DEPTH)]
            top = [(a, CAP, c) for a, b, c in floor]
            m.face(floor, IRON, (.30, .30, .54, .54))
            m.face(top[::-1], IRON, .77)
            m.face([floor[3], floor[2], top[2], top[3]], IRON, (.64, .64, .46, .46))
            # The inner face is open against the spine above the axle.
            if min(y, v) < .544:
                if max(y, v) < .544:
                    m.face([floor[1], floor[0], (x, .544, WEB), (u, .544, WEB)], IRON, .41)
                else:
                    cut = (x + (u - x) * (.544 - y) / (v - y), .544, WEB)
                    if y < .544:
                        m.face([cut, floor[0], (x, .544, WEB)], IRON, .41)
                    else:
                        m.face([floor[1], cut, (u, .544, WEB)], IRON, .41)
        for x in (-3.3, 3.3):
            end = [(x, PAD, WEB), (x, PAD, DEPTH), (x, CAP, DEPTH), (x, CAP, WEB)]
            m.face(end if x < 0 else end[::-1], IRON, (.53, .86, .63, .41))
        # Bolt plates carry the three mid-span webs and each end stop.
        for x in (-3.065, -1.60, 0, 1.60, 3.065):
            w = .54 if abs(x) < 3 else .38
            m.plate(x, .674, DEPTH + .011, w, .338, .024,
                    TEAL, .013, .067, rim=IRON, rear=False, ao=.85)
            for dx in (-.5 * w + .072, .5 * w - .072):
                m.stud(x + dx, .674, DEPTH + .023, .037, SALT)
            m.plate(x, .674, DEPTH + .031, w - .254, .059, .019,
                    BRONZE, .009, rear=False)
    return m


def inspect(m: Foundry) -> None:
    for x, y, z in m.points:
        if hypot(x, y) > .420001 or not -1.10 <= z <= .15:
            raise ValueError("Outside the tyre or the journal")
        if z > .022 and hypot(x, y) > .391:
            raise ValueError("Mail face clearance")
    edges = [z + 1.10 for x, y, z in m.points if abs(hypot(x, y) - .42) < .000001]
    if min(edges) > .34 or max(edges) < 1.11:
        raise ValueError("The load-bearing band must cover both curved rails")
    if len(m.indices) // 3 > 820:
        raise ValueError("Roller exceeds the close-range triangle budget")


def inspect_frame(frame: Foundry) -> None:
    if len(frame.indices) > 2500 * 3 or RADIUS * cos(pi / (2 * CUTS)) < .445:
        raise ValueError("Check the arch clearance or triangle budget")
    if max(abs(x) for x, y, z in frame.points) >= 1.29:
        raise ValueError("Contact with the suspension pack")
    # The top faces must cover the full length of the cab and deck.
    # They meet the continuous upper body with a 1 mm lap.
    area = 0.0
    for i in range(0, len(frame.indices), 3):
        a, b, c = (frame.points[j] for j in frame.indices[i:i + 3])
        if all(abs(p[1] + .600 - CAP) < 1e-6 for p in (a, b, c)):
            area += ((b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])) / 2
    if abs(area - DEPTH * 2 * 6.60) > 1e-5:
        raise ValueError("Broken seam under the carriage")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    m = drum()
    inspect(m)
    rails = leaf_rails()
    if max(y for x, y, z in rails.points) != .220 or len(rails.indices) > 600 * 3:
        raise ValueError("Check the bridge crown or triangle budget")
    frame = wheel_well()
    inspect_frame(frame)
    size = 0
    for name, mesh in (("TractionDrum", m), ("LeafRail", rails), ("WheelWell", frame)):
        data = mesh.text().encode("ascii")
        size += len(data)
        dest = ROOT / (name + ".tres")
        if not dest.is_file() or dest.read_bytes() != data:
            if args.check:
                raise ValueError("Rebake " + dest.name)
            dest.write_bytes(data)
    print("TRACTION_DRUM_RESULT tyre=%d bridge=%d frame=%d bytes=%d failures=0" % (
        len(m.indices) // 3, len(rails.indices) // 3, len(frame.indices) // 3, size))


if __name__ == "__main__":
    main()

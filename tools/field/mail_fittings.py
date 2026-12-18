"""Bake the Mail Yard's lift fittings and moving luggage in ordinary Python.

    python3 -B tools/field/mail_fittings.py
    python3 -B tools/field/mail_fittings.py --check

Desktop and mobile use the same four opaque draws. Only the original
LetterBox moves. Its luggage uses the existing local-space postmark finish.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin

if __package__:
    from .line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, Mesh
    from .works_fittings import Fixture
else:
    from line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, Mesh
    from works_fittings import Fixture


def stamp(m: Fixture, x, y, z, width, rise, finish, points):
    """Coin a clipped silhouette with a narrow rolled bevel, in relief."""
    def layer(fraction, level):
        return [(x + u * width * fraction, y + v * width * fraction, z + level * rise)
                for u, v in points]

    bottom, edge, cap = layer(1, 0), layer(1, .43), layer(.916, 1)
    m.band(bottom, edge, IRON, .42, .76)
    m.band(edge, cap, BRONZE, .78)
    m.face(cap, finish)


def postmark(m: Fixture, x, y, z, width, rise):
    """Folded envelope with three swept strokes for each brass wing."""
    for side in (-1, 1):
        for row in range(3):
            feather = [(-.123 + .046 * row, -.052), (.083, -.009),
                       (.132 - .015 * row, .052), (-.108 + .046 * row, .023)]
            points = [(u * side, v) for u, v in feather[::side]]
            stamp(m, x + side * width * (.37 - .04 * row), y + (.091 - row * .084) * width,
                  z, width, rise * (.91 - row * .13), GILT if row != 1 else BRONZE, points)
    def vertex(u, v, lift):
        return x + u * width, y + v * width, z + rise * lift

    blank = [(-.222, -.126), (.222, -.126), (.222, .126), (-.222, .126)]
    base = [vertex(u, v, 0) for u, v in blank]
    edges = [vertex(u, v, .58) for u, v in blank]
    m.band(base, edges, BRONZE)
    tip = vertex(0, -.031, 1.1)
    # The crease falls below the centre and catches light on the upper flap.
    for i, finish in enumerate((BRONZE, GILT, BRONZE, GILT)):
        m.face([edges[i - 1], edges[i], tip], finish, (.85, .85, .99))
    shadow = [(-.209, .114), (0, -.03), (.209, .114)]
    m.trace([(x + a * width, y + b * width) for a, b in shadow],
            z + rise, .021 * width, rise * 1.03, IRON, INK, rear=False)
    # The square seal remains a readable silhouette in the small return plate.
    stamp(m, x, y - .028 * width, z + .93 * rise, .079 * width, rise,
          TEAL, [(-.56, 0), (0, -.56), (.56, 0), (0, .56)])


def portal() -> Fixture:
    """Three connected surfaces at the mouth of the terminal lift."""
    m = Fixture()
    for s in (-1, 1):
        # One metre of brick return. The original closed door bands clear
        # the masonry by only 30 mm. Stay within 25 mm even at the seal.
        m.mount((s * 2.8, 0, -44.5), -s * pi / 2)
        m.plate(0, 1.76, .002, .941, 2.731, .013, IRON, .006, .101, rim=SALT, rear=False)
        m.plate(0, 1.708, .01, .843, 1.055, .008, TEAL, .003, .097, rim=BRONZE, rear=False)
        m.plate(0, 1.721, .014, .733, .795, .006, INK, .003, .091, rim=GLAZE, rear=False)
        postmark(m, s * .071, 1.795, .0165, .546, .0039)
        # Read left on the eastern wall, right on the western wall. The
        # tips point to world -Z on both sides, away from the yard.
        for j, coat in enumerate((GILT, GLAZE, GILT)):
            dx = (.173, .017, -.268)[j]
            m.trace([(-s * (dx - .081), 1.45), (-s * (dx + .026), 1.556),
                     (-s * (dx - .081), 1.662)], .019 - j * .00034,
                    .055, .006, BRONZE, coat, rear=False)
        for h in (.778, 2.675):
            m.plate(0, h, .009, .719, .462, .011, TEAL, .005, .061, rim=BRONZE, rear=False)
            for i in (-1, 0, 1):
                m.plate(i * .157, h, .015, .099, .261, .007,
                        GLAZE, .003, turn=-.29 * s, rim=IRON, rear=False, ao=.74)
        for sign in (-1, 1):
            m.plate(sign * .443, 1.703, .009, .061, 3.323,
                    .017, BRONZE, .007, rim=SALT, rear=False)
            for h in (1.128, 2.292):
                m.plate(sign * .318, h, .014, .078, .055, .008, SALT,
                        .003, .022, turn=pi / 4, rear=False)
        # A shadowed return on the lift side, with an enamel belt, three
        # oblique staples and a rolled arris disappearing into the corner.
        m.mount((s * 2.8, 0, -45), pi)
        m.plate(-s * .747, 1.681, .023, 1.501, 2.711, .08, IRON, .028, .142,
                rim=SALT, rear=False)
        m.plate(-s * .739, 1.705, .065, 1.323, .909, .054, TEAL, .018, .141,
                rim=BRONZE, rear=False)
        for j in range(3):
            m.plate(-s * (.419 + j * .312), 1.697, .098, .149, .501,
                    .044, BRONZE, .016, turn=-s * .347, rim=GILT, rear=False)
        for h in (.617, 2.767):
            m.plate(-s * .699, h, .058, 1.439, .153, .077, TEAL, .023,
                    rim=BRONZE, rear=False)
        m.plate(-s * .041, 1.696, .044, .108, 3.297, .128, BRONZE, .027, rim=GILT)
        # Behind the old semaphore pillars, the apron turns inward. Leave
        # their whole outline, including the live signal lenses, exposed.
        m.mount((s * 4.893, 0, -44))
        m.plate(0, 1.907, .039, 2.274, 3.096, .136, INK, .053, .258, rim=SALT, rear=False)
        m.plate(0, 1.944, .113, 2.047, 2.874, .093, TEAL, .041, .236, rim=BRONZE, rear=False)
        m.plate(0, 1.836, .149, 1.776, 1.838, .051, IRON, .022, .174, rim=SALT)
        postmark(m, 0, 1.933, .172, 1.551, .043)
        for j in range(3):
            m.plate(.265 * (j - 1), 1.374, .179, .116, .239, .038,
                    BRONZE, .012, turn=-.26 * s, rim=GILT, rear=False)
        for h in (.493, 3.429):
            m.plate(0, h, .116, 2.295, .161, .277, TEAL, .057, rim=BRONZE)
            for dx in (-.891, .891):
                m.stud(dx, h, .2545, .062, SALT)
    return m


def descent() -> Fixture:
    """The brass weight cage behind the lift's existing live exit strip."""
    m = Fixture()
    m.mount((0, 0, -58.9))
    m.plate(0, 3.011, .026, 7.896, 5.713, .104, INK, .036, .348, rim=IRON, rear=False)
    m.plate(0, 4.227, .118, 5.641, 2.478, .149, IRON, .064, .398, rim=BRONZE)
    m.plate(0, 4.254, .187, 5.199, 2.192, .108, TEAL, .042, .381, rim=SALT)
    postmark(m, 0, 4.309, .238, 4.537, .062)
    # The two horizontal brass rails return to the rear of the active
    # 6.0 x 0.4 m lamp. Nothing is in front of its face in either state.
    for y in (2.278, 2.922):
        m.plate(0, y, .137, 6.616, .156, .293, BRONZE, .039, rim=GILT)
    m.plate(0, 2.6, .113, 6.134, .574, .222, IRON, .062, rim=SALT)
    for s in (-1, 1):
        x = 3.482 * s
        m.plate(x, 3.04, .113, .682, 5.817, .234, TEAL, .045, .108, rim=SALT)
        m.plate(x, 3.032, .224, .269, 4.803, .129, INK, .037, rim=BRONZE)
        for i in range(8):
            m.plate(x, .978 + i * .579, .273, .301, .142, .103,
                    IRON, .033, rim=GLAZE, rear=False)
        for h in (.427, 5.655):
            m.plate(x, h, .156, .781, .569, .298, IRON, .059, .127, rim=BRONZE)
            m.stud(x, h, .305, .164, GILT, 8)
        # Two scale pans echo the raised mark but leave the dark central
        # concavity and the line of sight to the vertical descent chevrons.
        x = s * 1.84
        m.plate(x, 1.26, .1, 1.889, 1.612, .169, TEAL, .047, .198, rim=BRONZE)
        for j in range(4):
            m.louvre(x, .759 + j * .341, .147, 1.559, .309, .145)
        m.plate(x, .525, .179, 1.891, .164, .326, IRON, .037, rim=SALT)
    for i in range(3):
        y = 1.811 - .412 * i
        m.trace([(-.562, y), (0, y - .243), (.562, y)], .148, .151, .153,
                IRON, GILT if i == 2 else BRONZE, rear=False)
    # Thin brass strike plates follow the two real crane uprights. The lip
    # on each has a sliver of reflected skylight on the way into the lift.
    for s in (-1, 1):
        m.mount((4.6 * s, 0, -57.4))
        m.plate(0, 3.309, .016, .371, 6.229, .057, IRON,
                .018, .106, rim=BRONZE, rear=False)
        m.plate(0, 3.414, .046, .137, 5.131, .041, TEAL, .015, rim=SALT)
        for h in (.614, 2.244, 5.939):
            m.plate(0, h, .012, .398, .351, .163, BRONZE, .041, .07, rim=GILT)
            m.stud(0, h, .0935, .052, SALT)
    return m


def bench() -> Fixture:
    """Two sorting racks inset between the actual 2.98 m lamp standards."""
    m = Fixture()
    for s in (-1, 1):
        m.mount((s * 1.49, 0, 0))
        m.plate(0, 1.932, .021, 2.176, 3.281, .095,
                IRON, .043, .207, rim=SALT, rear=False)
        m.plate(0, 1.911, .072, 1.902, 2.947, .092, INK, .034, .174, rim=BRONZE)
        for side in (-1, 1):
            x = .994 * side
            m.plate(x, 1.819, .067, .169, 3.485, .162, TEAL, .054, rim=SALT)
            m.plate(x, .586, .11, .209, .864, .253, IRON, .049, rim=BRONZE)
            m.stud(x, .638, .2365, .066)
        for y in (.493, 1.182, 2.926, 3.402):
            m.plate(0, y, .106, 2.113, .119, .219, TEAL, .031, rim=BRONZE)
        m.plate(0, 1.117, .164, 2.007, .148, .346, BRONZE, .046, rim=GILT)
        # Slanted staples correspond to the occupied slots in each rack.
        slots = 1 if s < 0 else 2
        for i in range(slots):
            m.plate((i - (slots - 1) * .5) * .219, 3.163, .152,
                    .113, .249, .083, GILT, .021, turn=-.27, rim=BRONZE)
        # A stamped drawer below the shelf with contrasting return clips.
        m.plate(0, .792, .132, 1.781, .489, .101, TEAL, .024, .071, rim=SALT)
        m.plate(0, .824, .187, .773, .099, .074, IRON, .026, rim=BRONZE)
        for dx in (-.338, .338):
            m.stud(dx, .824, .224, .035)
        for j in range(slots):
            x = (.856 * j - .428 * (slots - 1))
            width = 1.619 if slots == 1 else .783
            m.plate(x, 2.049, .13, width, 1.491, .089, TEAL, .039, .104,
                    rim=GLAZE, rear=False)
            m.plate(x, 2.437, .174, width * .78, .243, .059, INK, .021, .066,
                    rim=BRONZE, rear=False)
            m.plate(x, 2.59, .214, width * .86, .079, .157, BRONZE, .021, rim=GILT)
            # A pair of folded notices and one stamped packet, held in
            # place behind the lower drawer lip. No glowing interaction cue.
            slips = 2 if slots == 1 else (1 - j)
            for i in range(slips):
                tab_x = x - .145 * (slips - 1) + i * .313
                turn = (-.137, .093)[i] * -s
                height = 1.904 - .077 * i - .037 * slots
                depth = .191 + .041 * i
                m.plate(tab_x, height, depth, .429, .564, .037, GLAZE if i else SALT,
                        .011, .044, turn=turn, rim=BRONZE)
                m.plate(tab_x - turn * .158, height + .157, depth + .022,
                        .308, .037, .016, IRON, .006, turn=turn, rear=False)
                m.stud(tab_x, height + .039, depth + .0185, .048, BRONZE, 8)
            m.plate(x, 1.577, .217, width * .91, .376, .169, IRON, .048, .081, rim=BRONZE)
            m.plate(x, 1.711, .27, width * .88, .081, .081, BRONZE, .018, rim=GILT)
            m.stud(x, 1.591, .3015, .062, GILT)
    return m


# Postmark's lacquer is index 3 and its non-metal paper is index 4.
# No luggage triangle may select the mission-controlled lenses at 8+.
RUBBER, BUCKLE, PARCHMENT, HIDE, LINEN, NICKEL, WAX = range(7)


def holdall(m: Fixture, x: float, phase: float):
    """A sack compressed onto the floor with an irregular open drawstring."""
    m.mount((x, 0, 1.627))
    count = 16
    # Radius, height, crease depth, fabric at the outer edge. Radius is
    # reduced above the loading line and opens out into the folded rim.
    rows = (
        (.798, -.594, .013, RUBBER), (.986, -.556, .017, HIDE),
        (.996, -.519, .025, HIDE), (.971, -.486, .035, LINEN),
        (.996, -.188, .025, LINEN), (.889, -.051, .046, LINEN),
        (.653, .064, .073, LINEN), (.434, .139, .057, LINEN),
        (.423, .158, .006, HIDE), (.417, .193, .009, HIDE),
        (.476, .204, .032, LINEN), (.632, .268, .128, LINEN),
        (.615, .296, .139, HIDE), (.486, .281, .137, BUCKLE),
        (.292, .195, .087, RUBBER),
    )
    previous = []
    for row, (radius, height, fold, finish) in enumerate(rows):
        up = max(0.0, min(1.0, (height + .35) * 1.42))
        ring = []
        for i in range(count):
            angle = (i + .19) * 2 * pi / count
            crimp = cos(angle * 7 + phase * .41) + .61 * cos(angle * 4 - .28 * row + phase)
            r = radius * (1 + fold * crimp)
            sag = max(height - .198, 0) * (.255 * cos(angle * 3 + phase) - .154)
            ring.append((.19 * r * cos(angle) + .017 * up * sin(phase), height + sag,
                         -.249 * r * sin(angle) - .033 * up * cos(phase)))
        if previous:
            for i in range(count):
                coat = HIDE if i in (3, 11) and 3 <= row <= 7 else finish
                a, b, c, d = previous[i - 1], previous[i], ring[i], ring[i - 1]
                # Triangle facets allow the irregular rim to sag and the
                # drawstring to pull the upper pleats sharply inwards.
                m.face([a, b, c], coat)
                m.face([c, d, a], coat)
        previous = ring
    m.face([(.002, .174, -.006), previous[-1], previous[0]], RUBBER)
    for i in range(1, count):
        m.face([(.002, .174, -.006), previous[i - 1], previous[i]], RUBBER)
    # A loop around the pinch is fixed to a real folded ticket. Its tip
    # tilts away from the body of the bag, following the canvas bulge.
    m.mount((x + .021 * sin(phase), .14, 1.727), tilt=-.47)
    m.plate(0, -.051, .004, .055, .151, .041, HIDE, .013, rim=BUCKLE)
    m.plate(0, -.182, .023, .143, .201, .041, BUCKLE,
            .014, .027, turn=phase * .054, rim=NICKEL)
    m.plate(0, -.181, .048, .104, .158, .024, PARCHMENT,
            .007, turn=phase * .054, rim=HIDE)
    m.stud(0, -.115, .06, .02, RUBBER, 6)
    m.stud(0, -.207, .06, .034, WAX, 8)


def cargo() -> Fixture:
    """The two spare slots alongside the letter press and the rear footrail."""
    m = Fixture()
    for s in (-1, 1):
        x = .908 * s
        holdall(m, x, 2.329 if s < 0 else -.821)
        m.mount((0, 0, 0))
        # End restraints for the bags and two bumper shoes. The lower
        # limb sits just ahead of the upper deck's rear face at z 2.2.
        m.plate(x, -.536, 1.969, .471, .091, .104, RUBBER, .027, rim=BUCKLE)
        m.plate(x, -.379, 1.933, .448, .068, .093, HIDE, .029, rim=BUCKLE)
        for dx in (-.177, .177):
            m.plate(x + dx, -.439, 1.971, .058, .293,
                    .058, BUCKLE, .021, rim=NICKEL)
            m.stud(x + dx, -.376, 2, .021, WAX)
        m.plate(s * 1.193, -.737, 2.208, .229, .299, .128,
                RUBBER, .047, .083, rim=BUCKLE)
        m.stud(s * 1.193, -.729, 2.272, .052, NICKEL)
        m.plate(s * .856, -.716, 2.221, .459, .207, .087, HIDE, .031, .079, rim=NICKEL)
        for i in range(3):
            m.plate(s * (.745 + .112 * i), -.716, 2.264, .058, .137,
                    .021, BUCKLE, .008, turn=-s * .407, rear=False)
        # Rolled hold-downs and the recessed brass battery rails on the
        # outer flanks. The uninterrupted signal light is above these.
        m.mount((0, 0, 0), s * pi / 2)
        m.plate(0, -.454, 1.302, 3.459, .365, .079,
                HIDE, .026, .087, rim=BUCKLE, rear=False)
        m.plate(0, -.438, 1.336, 3.278, .201, .056,
                RUBBER, .023, .077, rim=NICKEL, rear=False)
        for dx in (-1.463, .001, 1.463):
            m.plate(dx, -.431, 1.337, .241, .317, .12,
                    HIDE, .032, .076, rim=BUCKLE)
            m.stud(dx, -.44, 1.397, .053, BUCKLE)
        for dx in (-.742, .742):
            m.plate(dx, -.432, 1.366, 1.164, .044, .035, BUCKLE, .013, rim=PARCHMENT)
    return m


def clearance(label: str, m: Mesh):
    """Check the usable aisle, closed gate, transfer lights and rear signals."""
    for x, y, z in m.points:
        if label == "MailPortals":
            if abs(x) < 2.774 or abs(x) > 6.49 or y < .03 or y > 3.62:
                raise ValueError(f"Door reveals exceed the clear opening at {(x, y, z)}")
            if abs(x) < 3.7 and z > -43.885:
                raise ValueError("An apron overlaps the register")
        elif label == "MailCage":
            if abs(x) > 4.86 or y > 6.47 or y < .06:
                raise ValueError("Rear casting outside the cage")
            if abs(x) < 4.4 and z > -58.45:
                raise ValueError("Rear casting in transfer area")
        elif label == "MailBench":
            if not .37 <= abs(x) <= 2.61 or not .05 <= y < 4 or z > .35:
                raise ValueError("Sorting rack intersects a lamp standard or the side aisle")
        else:
            if abs(x) >= 1.48 or not -.92 <= y < .505 or not -1.80 < z < 2.32:
                raise ValueError(f"Luggage outside the carriage at {(x, y, z)}")

    for i in range(0, len(m.indices), 3):
        corners = [m.points[k] for k in m.indices[i:i + 3]]
        if label == "MailCage":
            xs, ys, zs = zip(*corners)
            if (min(xs) < 3.03 and max(xs) > -3.03 and min(ys) < 2.83
                    and max(ys) > 2.37 and max(zs) > -58.672):
                raise ValueError("Fitting overlaps the platform light")
        elif label == "MailCargo":
            xs, ys, zs = zip(*corners)
            if max(zs) > 1.17 and min(xs) < .574 and max(xs) > -.574:
                raise ValueError("Luggage crosses the rear letter")
            if min(zs) <= 1.1 and max(zs) >= -1.1 and max(ys) > -.26:
                raise ValueError("Luggage crosses the side letter or live lens")
            if max(ys) >= -.233 and min(ys) <= -.18 and max(map(abs, xs)) > 1.13:
                raise ValueError("The signal stripe is blocked")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify baked bytes without writing")
    args = parser.parse_args()
    pieces = (("MailPortals", portal(), 1), ("MailCage", descent(), 1),
              ("MailBench", bench(), 2), ("MailCargo", cargo(), 1))
    total = memory = 0
    pending = []
    for name, mesh, copies in pieces:
        clearance(name, mesh)
        count = len(mesh.indices) // 3
        total += copies * count
        data = mesh.text().encode("ascii")
        memory += len(data)
        print(f"{name}: {len(mesh.points)} vertices, {count} triangles x {copies}")
        path = ROOT / (name + ".tres")
        if not path.exists() or path.read_bytes() != data:
            pending.append((path, data))
    print(f"Mail Yard: {total} triangles, {memory / 1024:.1f} KiB")
    if total > 12_000 or memory > 1_000_000:
        raise ValueError("Mail casting budget exceeded")
    for path, data in pending:
        if args.check:
            raise SystemExit(f"{path.name} differs from its source, run mail_fittings.py")
        path.write_bytes(data)
    print("MAIL_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

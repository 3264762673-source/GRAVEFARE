"""Bake the six shoulder fittings worn by Grey Line keepers.

One indexed opaque surface per encounter. Coordinates are metres in the
animated mantle frame. Negative Z faces the passenger. The ornament fits over
the articulated spur, leaving the mask, wrists and chest free. UV.x encodes
the finish and the pendulum group, UV.y the cavity and edge illumination.
Run from the project root with python3 -B tools/field/keeper_castings.py.
"""

from __future__ import annotations

import argparse
from contextlib import contextmanager
from math import cos, sin, pi, tau, hypot
from pathlib import Path

if __package__:
    from .mail_coach import Foundry, INK, IRON, TEAL, BRONZE, SALT, GILT, RED, HIDE, IVORY, AMBER
    from .line_fittings import unit, cross, sub
else:
    from mail_coach import Foundry, INK, IRON, TEAL, BRONZE, SALT, GILT, RED, HIDE, IVORY, AMBER
    from line_fittings import unit, cross, sub

OUT = Path(__file__).resolve().parents[2] / 'assets/client/greyline/keepers'
RUBY, WAX, PAPER, PENDULUM, VANE = 12, 13, 14, 16, 32


class Brass(Foundry):
    @contextmanager
    def bearing(self, centre, normal, horizontal):
        """Work in an orthonormal frame relative to the current shoulder."""
        pos, frame = self.origin, self.frame
        axis = unit(normal)
        up = unit(cross(axis, horizontal))
        right = cross(up, axis)
        self.frame = tuple(sub(self.world(v), pos) for v in (right, up, axis))
        self.origin = tuple(pos[i] + sum(frame[k][i] * centre[k] for k in range(3))
                            for i in range(3))
        try:
            yield
        finally:
            self.origin, self.frame = pos, frame

    def pipe(self, a, b, r, finish, sides=8, rim=False):
        d = sub(b, a)
        h = hypot(*d)
        guide = (1, 0, 0) if abs(d[0]) < .92 * h else (0, 0, 1)
        with self.bearing(a, d, guide):
            lip = min(.12 * h, .32 * r)
            profile = [(0, r, .61), (h - lip, r, .94), (h, r * .89, 1.22)]
            if rim:
                profile[1:1] = [(lip, r * 1.28, 1), (2 * lip, r, .63)]
            self.turn(0, 0, 0, finish, profile, sides)

    def eye(self, x, y, z, radius, metal, gem, n=12):
        self.turn(x, y, z, metal, [
            (-.46 * radius, radius, .55), (0, radius, 1.08),
            (.17 * radius, radius * .83, 1.2), (.12 * radius, radius * .62, .4)
        ], n, closed=False)
        self.turn(x, y, z, gem, [
            (.08 * radius, radius * .69, .60), (.36 * radius, radius * .55, 1.0),
            (.50 * radius, radius * .25, 1.21)
        ], n)

    def loop(self, x, y, z, rx, ry, radius, finish, n=12, facets=6):
        """Closed, curved chain links with a real aperture and round sections."""
        rings = []
        for i in range(n):
            a = i * tau / n
            u, v, _ = unit((ry * cos(a), rx * sin(a), 0))
            ring = []
            for j in range(facets):
                b = j * tau / facets
                normal = (u * cos(b), v * cos(b), sin(b))
                p = (x + rx * cos(a) + normal[0] * radius,
                     y + ry * sin(a) + normal[1] * radius, z + sin(b) * radius)
                ring.append(self.smooth(p, normal, finish, .84 + .24 * sin(b)))
            rings.append(ring)
        for a, b in zip(rings, rings[1:] + rings[:1]):
            self.join(b, a)


def ferrule(m, steps, profile, finishes):
    """Close both ends. Vary both axes and the centre to follow the spur.
    Share the circumferential highlights but keep the folds sharp in depth.
    """
    angles = [(cos((i + .5) * tau / steps), sin((i + .5) * tau / steps))
              for i in range(steps)]
    courses = [[(x + u * a, y + v * b, z) for u, v in angles]
               for z, x, y, a, b in profile]
    m.face(courses[0][::-1], finishes[0][0], .68)
    for index, (metal, lo, hi) in enumerate(finishes):
        lower, upper = courses[index:index + 2]
        along = [sub(b, a) for a, b in zip(lower, upper)]
        rings = []
        for k, (course, ao) in enumerate(((lower, lo), (upper, hi))):
            _, _, _, a, b = profile[index + k]
            ring = []
            for point, axis, (u, v) in zip(course, along, angles):
                n = cross((-v * a, u * b, 0), axis)
                ring.append(m.smooth(point, n, metal, ao))
            rings.append(ring)
        m.join(*rings)
    m.face(courses[-1], finishes[-1][0], .92)


def socket(m, side):
    """A cupped leather foot, rolled hoop and pinned enamel swivel.
    The foot leans into the rib. The same hard stop carries every emblem.
    """
    with m.bearing((0, 0, 0), (0, 1, 0), (1, 0, 0)):
        ferrule(m, 8, [
            (-.331, -.061 * side, .209, .102, .098),
            (-.234, -.045 * side, .196, .120, .108),
            (-.217, -.042 * side, .192, .127, .120),
            (-.182, -.040 * side, .187, .129, .118),
            (-.158, -.037 * side, .186, .111, .098),
            ( .031, -.011 * side, .165, .099, .095),
            ( .069, -.009 * side, .148, .074, .072),
        ], [(HIDE, .59, .96), (BRONZE, .76, 1.1), (GILT, 1.17, .84),
            (BRONZE, .81, 1.04), (TEAL, .73, 1.06), (BRONZE, .94, 1.11)])
    ferrule(m, 10, [
        (-.127, 0, -.043, .116, .153),
        (-.069, 0, -.028, .173, .199),
        (-.018, 0, -.026, .158, .184),
    ], [(IRON, .56, 1.04), (BRONZE, .75, 1.14)])
    for sign in (-1, 1):
        # Sink the entire pentagonal heel into the tapered enamel.
        at = (sign * .0745 - side * .024, -.068, -.182)
        with m.bearing(at, (sign, 0, 0), (0, 0, 1)):
            m.stud(0, 0, 0, .049, GILT, 5)


def yoke_cheeks(m):
    """Bolt the two narrow cheek plates to the exact rake of the bell yoke.
    The inside of the yoke and the swing clearance remain unchanged.
    """
    for sign in (-1, 1):
        centre = (sign * .20864, .0117, -.001)
        with m.bearing(centre, (sign, .05596, 0), (0, 0, -sign)):
            m.plate(0, 0, .002, .079, .277, .021, TEAL, .008, rim=GILT, rear=False)
            for y in (-.091, .091):
                m.stud(0, y, .012, .026, GILT, 5)
            edges = [(0, -.066, .0115), (.014, 0, .0115),
                     (0, .066, .0115), (-.014, 0, .0115)]
            for i in range(4):
                m.face([edges[i-1], edges[i], (0, 0, .022)], SALT, (.76, .76, 1.18))
        # Lay a narrow fluted strip on the old front rail. Keep the return
        # separate from the side bolts so neither intrudes on the bell lip.
        with m.bearing((sign * .177, .0075, .043), (0, 0, 1), (1, sign * .05461, 0)):
            m.plate(0, 0, 0, .037, .255, .013, TEAL, .005, rim=BRONZE, rear=False)
            m.stud(0, -.087, .006, .0124, SALT, 5)


def grate_keys(m):
    """Bridge the unsupported kiln bars and pin alternate drive teeth."""
    for sign in (-1, 1):
        m.plate(0, .073 * sign, .127, .235, .013, .016, INK,
                .004, rim=BRONZE, rear=False)
    for i in range(0, 12, 2):
        a = i * tau / 12
        with m.bearing((.267 * cos(a), .267 * sin(a), .048),
                       (cos(a), sin(a), 0), (-sin(a), cos(a), 0)):
            m.stud(0, 0, 0, .021, IRON, 5)


def folio_clips(m):
    """Warm rivets on the cold folded returns of the dispatch case."""
    for sign in (-1, 1):
        with m.bearing((sign * .2355, .007, .008), (sign, 0, 0), (0, 0, -sign)):
            m.plate(0, 0, 0, .054, .183, .018, TEAL, .006, .014,
                    rim=BRONZE, rear=False)
            for y in (-.056, .056):
                m.stud(0, y, .008, .019, GILT, 6)


def winch_splines(m):
    """Fold an inlaid metal rib into each side of the heavy lift block."""
    for sign in (-1, 1):
        with m.bearing((sign * .176, .072, -.0125), (sign, 0, 0), (0, 0, -sign)):
            base, tip = (0, -.179, .004), (0, .179, .004)
            m.face([base, (.023, .005, -.001), tip], BRONZE, (.53, 1.13, .86))
            m.face([base, tip, (-.023, .005, -.001)], SALT, (.73, 1.04, .65))


def belfry(m, side):
    # A flared, hollow bronze bell in a black iron yoke. The lower ring
    # returns inside the mouth, so the lip also reads from the floor.
    m.trace([(-.185, -.139), (-.169, .154), (-.105, .235), (.105, .235),
             (.169, .154), (.185, -.139)], -.001, .064, .085, BRONZE, GILT)
    m.plate(0, .179, .042, .381, .072, .087, INK, .011, .021, rim=SALT)
    for direction in (-1, 1):
        m.stud(.151 * direction, .179, .087, .025, GILT, 8)
    m.loop(0, .254, -.009, .053, .073, .019, BRONZE)
    with m.bearing((0, .168, .106), (side * .065, -.974, .216), (1, 0, 0)):
        m.turn(0, 0, 0, BRONZE, [
            (.014, .044, .42), (.047, .058, .67), (.054, .084, 1.14),
            (.093, .111, .96), (.172, .118, .94), (.237, .139, 1.08),
            (.273, .163, .82), (.288, .176, 1.18), (.311, .178, .95),
            (.322, .165, .75), (.321, .144, .48), (.286, .132, .24),
            (.23, .071, .19), (.135, .013, .19),
        ], 20, closed=False)
        for at, radius, metal in ((.095, .114, GILT), (.221, .137, INK), (.25, .151, GILT)):
            m.turn(0, 0, 0, metal, [(at - .006, radius, .5), (at, radius + .006, 1.2),
                                     (at + .009, radius + .002, .84)], 16, closed=False)
        m.turn(0, 0, 0, INK + PENDULUM, [(.168, .021, .43), (.366, .028, .77)], 8)
        m.turn(0, 0, 0, RUBY + PENDULUM, [(.301, .032, .46), (.351, .053, 1),
                                             (.39, .033, .9), (.403, .006, .7)], 10)


def kiln(m, side):
    # Paired stacks are deliberately uneven. A bright firebox is visible
    # through the iron grille, inside a deep toothed gear.
    for i in (-1, 1):
        height = .375 if i == side else .267
        with m.bearing((i * .088, .021, -.072), (-side * .18, 1, -.23), (1, 0, 0)):
            m.turn(0, 0, 0, IRON, [(0, .073, .48), (height - .076, .071, .88),
                                     (height - .07, .081, 1.2), (height, .079, .83),
                                     (height, .047, .3), (height - .086, .043, .16)], 10)
            m.turn(0, 0, 0, BRONZE, [(height - .033, .082, .7),
                                       (height - .022, .087, 1.2), (height - .008, .083, 1)], 10, closed=False)
    m.turn(0, 0, 0, INK, [(-.06, .186, .37), (.048, .213, .84), (.085, .199, .92)], 20)
    for i in range(12):
        a = i * tau / 12
        m.plate(.227 * cos(a), .227 * sin(a), .055, .086, .069, .105, BRONZE, .012, turn=a, rim=GILT)
    m.turn(0, 0, 0, BRONZE, [(.067, .213, .55), (.108, .211, 1.04), (.124, .195, 1.1),
                              (.121, .163, .96), (.118, .142, .41), (.087, .133, .47)], 24, closed=False)
    m.turn(0, 0, 0, AMBER, [(.086, .146, .56), (.109, .142, .95)], 16)
    for i in range(-2, 3):
        m.plate(.055 * i, 0, .129, .021, .228 if abs(i) == 2 else .312,
                .032, IRON, .004, rim=SALT, rear=False)
    m.eye(0, 0, .149, .057, BRONZE, RUBY)


def dead_letter(m, side):
    # Funeral mail: three brass-framed folded vanes and a waxed order.
    for i in range(3):
        length = (.3, .407, .336)[i] * (1.0 if side > 0 or i != 1 else .8)
        a = side * (.025 + .42 * i)
        p = (-.159 * sin(a), .153 * cos(a), -.031 - .047 * i)
        with m.bearing(p, (0, .08, 1), (cos(a), sin(a), 0)):
            finish = IVORY if i == 1 else RED
            m.plate(0, length * .35, 0, .127, length, .04, finish + VANE, .012, .038,
                    rim=GILT + VANE)
            m.plate(.016, length * .40, .024, .065, length * .69, .012, HIDE + VANE,
                    .003, .012, rim=BRONZE + VANE, rear=False)
            m.trace([(-.004, .027), (-.004, length * .61), (.031, length * .68)],
                    .033, .012, .009, SALT + VANE, rear=False)
    m.plate(0, .007, .019, .471, .313, .106, RED, .022, .047, rim=BRONZE)
    m.plate(0, .007, .075, .416, .243, .024, HIDE, .008, .018, rim=GILT)
    m.plate(0, .007, .089, .357, .201, .012, PAPER, .004, .011, rim=BRONZE, rear=False)
    for j in (-1, 1):
        m.trace([(j * .182, .116), (0, -.023), (j * .176, -.095)], .098, .022, .012,
                HIDE, BRONZE, rear=False)
        m.stud(.202 * j, -.107, .07, .018, BRONZE)
        m.plate(j * .158, -.002, .107, .026, .282, .023, HIDE, .004, .01, rim=BRONZE)
        m.stud(j * .158, .093, .117, .015, GILT)
    for j in (-1, 1):
        m.plate(j * .043, -.123, .105, .047, .223, .027, RED + VANE,
                .005, turn=j * .32, rim=BRONZE + VANE)
    m.turn(0, -.008, .118, WAX, [(-.032, .092, .4), (.019, .095, .97),
                                (.028, .080, 1.27), (.011, .065, .7)], 13)
    m.plate(0, -.011, .141, .079, .079, .019, BRONZE, .007, .008,
            turn=pi / 4, rim=GILT)
    m.stud(0, -.011, .151, .025, RUBY, 8)


def winch(m, side):
    # Twin wire returns over a broad upright lift block. The front hanging
    # link goes through the shackle rather than ending against a flat lid.
    m.plate(0, .072, 0, .352, .564, .104, IRON, .025, .079, rim=BRONZE)
    m.plate(0, .066, .052, .29, .493, .029, INK, .012, .065, rim=TEAL)
    for j in (-1, 1):
        x = .104 * j
        for dx in (-.021, .021):
            m.pipe((x + dx, -.113, .069), (x + dx, .332, .067), .017,
                   BRONZE if dx < 0 else GILT, 8, rim=True)
        m.plate(x, .261, .073, .113, .046, .058, BRONZE, .011, .016, rim=SALT)
    m.loop(0, .315, -.021, .091, .129 if side > 0 else .182, .038, SALT, 14, 8)
    m.loop(0, .098, .131, .18, .092, .039, IRON, 16, 8)
    with m.bearing((0, -.039, .132), (.78, 0, .626), (.626, 0, -.78)):
        m.loop(0, 0, 0, .086, .148, .035, BRONZE, 14, 7)
    m.plate(0, .060, .198, .153, .186, .061, TEAL, .012, .03, rim=GILT)
    m.eye(0, .06, .237, .052, BRONZE, RUBY)


def crown(m, side, whole):
    # Low sun in a broken double arch on the tower. All five vanes stand
    # proud on the last conductor, above an open diamond with a red lens.
    for i in range(-2, 3):
        if not whole and i in (-2, 0, 2):
            continue
        angle = i * .378
        h = (.426 - abs(i) * .067) if whole else .282
        p = (-.154 * sin(angle), .154 * cos(angle), -.089 + abs(i) * .014)
        with m.bearing(p, (0, .19, 1), (cos(angle), sin(angle), 0)):
            m.plate(0, .33 * h, .0, .091, .77 * h, .061, BRONZE, .014, .031, rim=GILT)
            m.plate(0, .37 * h, .033, .049, .61 * h, .011,
                    RED if whole else TEAL, .005, .01, rear=False)
            m.plate(0, .755 * h, .006, .093, .093, .057, GILT, .011, .009, turn=pi / 4)
            m.stud(0, .755 * h, .036, .031, RUBY if whole else AMBER, 6)
    for j in (-1, 1):
        for i in range(3):
            mx = .225 - i * .036
            my = .154 - i * .094
            m.plate(j * mx, my, -.024 - i * .014, .125, .074, .109,
                    BRONZE, .016, .024, turn=j * .42, rim=GILT)
    m.plate(0, -.014, .002, .342, .342, .107, INK, .023, .048, turn=pi / 4, rim=GILT)
    jewel = RUBY if whole else AMBER
    m.plate(0, -.014, .058, .261, .261, .061, INK if whole else TEAL,
            .014, .031, turn=pi / 4, rim=BRONZE)
    if whole:
        m.plate(0, -.014, .091, .190, .190, .051, BRONZE, .014, .012, turn=pi / 4)
        m.turn(0, -.014, .117, jewel, [(0, .101, .44), (.041, .072, .67), (.073, .018, 1.2)], 6)
        for j in (-1, 1):
            m.stud(.151 * j, -.014, .089, .021, GILT)
    else:
        m.eye(0, -.014, .104, .134, GILT, jewel)
        m.plate(0, -.014, .178, .032, .138, .022, INK, .005, .011)


def cast(name: str) -> Brass:
    m = Brass()
    for side in (-1, 1):
        # Tip the dressed side out towards the approaching camera.
        # Set the saddle behind the front spur and above the mask. The
        # lower rim must clear the lit iris in the coiled sweep pose.
        centre = (side * .70, .905, -.116)
        if name == 'Furnace':
            centre = (side * .65, .916, -.144)
        m.mount(centre, pi - side * .36, tilt=-.18)
        socket(m, side)
        if name == 'Vesper':
            yoke_cheeks(m)
            belfry(m, side)
        elif name == 'Furnace':
            grate_keys(m)
            kiln(m, side)
        elif name == 'DeadLetter':
            folio_clips(m)
            dead_letter(m, side)
        elif name == 'Haulage':
            winch_splines(m)
            winch(m, side)
        else:
            crown(m, side, name == 'Conductor')
    return m


def bake(check: bool) -> None:
    for name in ('Vesper', 'Furnace', 'DeadLetter', 'Haulage', 'EastTower', 'Conductor'):
        m = cast(name)
        path = OUT / (name + '.tres')
        data = m.text().encode('ascii')
        faces = len(m.indices) // 3
        print(f'{name} vertices={len(m.points)} faces={faces} bytes={len(data)}')
        if faces > 3000:
            raise ValueError('Shoulder budget exceeded')
        for x, y, z in m.points:
            if not (.245 < abs(x) < 1.075 and .21 < y < 1.43 and -.595 < z < .42):
                raise ValueError(f'{name} outside socket at {x,y,z}')
        if not path.is_file() or path.read_bytes() != data:
            if check:
                raise ValueError(f'Rebake {name}')
            OUT.mkdir(exist_ok=True, parents=True)
            path.write_bytes(data)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    bake(parser.parse_args().check)

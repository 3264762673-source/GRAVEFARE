"""Bake the Grey Line field supplies and one reusable glass cutting die.

    python3 -B tools/field/field_displays.py [--check]

Local +Y is up, local +Z faces the reader. Dimensions are in metres.
The case lid and lower casting share one coating so a single low-tier draw
can replace both without sacrificing the silhouette or animated holder.
"""
from __future__ import annotations

import argparse
from collections import Counter
from itertools import product
from math import pi, sqrt
import struct

if __package__:
    from .mail_coach import (AMBER, BRONZE, Foundry, GILT, INK, IRON, MINT,
                             RED, ROOT, SALT, TEAL, cross, sub)
else:
    from mail_coach import (AMBER, BRONZE, Foundry, GILT, INK, IRON, MINT,
                            RED, ROOT, SALT, TEAL, cross, sub)


def glass_die() -> Foundry:
    """A closed convex die. Face labels survive batch merges in the UV channel.

    The centres of its broad faces stretch independently. All edges use the
    same chamfer width, even on long, thin miniatures. Only the central
    rectangles stretch. Their tangents stay parallel to a coordinate axis.
    """
    m = Foundry()

    def facet(face, code):
        n = cross(sub(face[1], face[0]), sub(face[-1], face[0]))
        if sum(a * b for a, b in zip(n, face[0])) < 0:
            face.reverse()
        start = len(m.points)
        m.face(face, code)
        if code == 8:
            # Bits 0 and 1 identify each corner in the projected plate.
            # Leave UV.y for the material value copied at fitting time.
            for i, tag in enumerate((0, 1, 3, 2)):
                struct.pack_into("<f", m.attributes, (start + i) * 8, code + tag / 8)

    # The fitting rescales all +/-0.335 marks to sit 16.5% of the short
    # side in from the original boundary. Use a UV band outside image space.
    a, b = .5, .335
    for axis in range(3):
        def cycle(x, y, z):
            v = x, y, z
            return v[axis:] + v[:axis]

        for s in (-1, 1):
            facet([cycle(s*a, x*b, y*b) for x, y in
                   ((-1, -1), (1, -1), (1, 1), (-1, 1))], 8)
        for s, t in product((-1, 1), repeat=2):
            facet([cycle(s*a, t*b, -b), cycle(s*b, t*a, -b),
                   cycle(s*b, t*a, b), cycle(s*a, t*b, b)], 9)
    for x, y, z in product((-1, 1), repeat=3):
        facet([(x*a, y*b, z*b), (x*b, y*a, z*b), (x*b, y*b, z*a)], 10)
    return m


def lower_case() -> Foundry:
    """Blackened bronze, raised toe guards and three inset amber cells."""
    m = Foundry()
    m.mount((0, -.073, .018), tilt=-pi / 2)
    m.plate(0, 0, 0, .232, .128, .09, IRON, .007, .015, rim=BRONZE)
    m.plate(0, 0, -.043, .248, .14, .016, BRONZE, .004, .016, rim=GILT)
    m.plate(0, 0, .041, .25, .14, .017, GILT, .004, .016)
    m.plate(0, 0, .048, .222, .115, .009, INK, .002, .01, rear=False)
    for i in range(-2, 3):
        x = i * .04
        m.plate(x, 0, .063, .034, .091, .028, BRONZE, .005, .006, rim=GILT)
        m.plate(x, 0, .075, .018, .064, .007, AMBER, .002, rear=False)
    for side in (0, pi):
        m.mount((0, -.073, .018), yaw=side)
        m.plate(0, 0, .064, .142, .057, .009, INK, .003, .009,
                rear=False, rim=SALT)
        for i in (-1, 0, 1):
            m.plate(i * .035, 0, .068, .021, .037, .004, AMBER, turn=-.26, rear=False)
        for s in (-1, 1):
            m.plate(s * .092, 0, .064, .023, .079, .01, GILT, .004)
            m.stud(s * .092, 0, .069, .006, INK)
    return m


def upper_case() -> Foundry:
    """An open mail seal. A broad golden double chevron reads from both sides."""
    m = Foundry()
    m.mount((0, .045, -.062), tilt=-.14)
    m.plate(0, 0, 0, .245, .154, .018, BRONZE, .004, .018, rim=GILT)
    for side in (0, pi):
        m.mount((0, .045, -.062), yaw=side, tilt=.14 if side else -.14)
        m.plate(0, 0, .011, .222, .133, .01, TEAL, .003, .017, rim=GILT, rear=False)
        m.plate(0, .006, .016, .098, .098, .005, INK, .002, .018,
                turn=pi / 4, rim=GILT, rear=False)
        for dy in (.012, -.018):
            m.trace([(-.037, dy - .007), (0, dy + .019), (.037, dy - .007)],
                    .02, .017, .005, AMBER, rear=False)
        for sign in (-1, 1):
            m.plate(.083 * sign, 0, .016, .016, .105, .006, BRONZE, .002, rear=False)
            for y in (-.038, .038):
                m.stud(.083 * sign, y, .019, .006, SALT)
    m.mount((0, -.028, -.049))
    m.turn(0, 0, 0, IRON, [(-.109, .008, .6), (-.104, .012, 1.1),
                            (.104, .012, .91), (.109, .008, 1.)], 8, across=True)
    return m


def ward() -> Foundry:
    """Three fanned enamel scales and a small cool-glass ward on each face."""
    m = Foundry()
    for side in (0, pi):
        m.mount((0, .012, 0), yaw=side)
        m.plate(-.102, .004, .041, .334, .409, .054, IRON, .012,
                .046, turn=.342, rim=SALT)
        m.plate(-.102, .004, .067, .29, .36, .016, RED, .009, .035,
                turn=.342, rim=BRONZE, rear=False)
        # Two high ridges on the outer plate remain visible around the crest.
        for dx, dy in ((-.198, .081), (-.219, -.014)):
            m.plate(dx, dy, .075, .113, .023, .011, BRONZE, .004,
                    turn=.342, rear=False, rim=GILT)
        for x, y in ((-.261, .115), (-.188, -.117), (-.112, .17)):
            m.stud(x, y, .074, .014, SALT)
    for side in (0, pi):
        m.mount((0, .012, 0), yaw=side)
        # Tapered bottom, recessed lip and stamped shoulder. The inner
        # flanks continue through both crimson scales to close the edges.
        contour = [(0, -.245), (.14, -.149), (.181, .132),
                   (.121, .204), (-.121, .204), (-.181, .132), (-.14, -.149)]
        def shell(factor, depth):
            return [(x * factor, y * factor, depth) for x, y in contour]
        last = shell(.90, 0)
        for factor, depth, metal, ao0, ao1 in (
                (.91, .079, INK, .49, .72), (1., .093, BRONZE, .56, .95),
                (1., .102, IRON, .83, 1.), (.94, .117, SALT, .89, 1.15),
                (.85, .117, IRON, 1., .75), (.81, .104, INK, .72, .44),
                (.765, .11, BRONZE, .68, 1.12)):
            top = shell(factor, depth)
            m.band(last, top, metal, ao0, ao1)
            last = top
        m.face(last, RED)
        for s in (-1, 1):
            m.stud(s*.102, .107, .109, .012, GILT)
            m.trace([(s*.094, -.031), (s*.083, -.08), (s*.036, -.123)],
                    .111, .014, .009, BRONZE, rear=False)
        m.plate(0, .025, .114, .156, .156, .024, IRON, .011, .028,
                turn=pi/4, rim=GILT, rear=False)
        m.plate(0, .025, .126, .104, .104, .018, MINT, .008,
                turn=pi/4, rim=SALT, rear=False)
        m.plate(0, .025, .135, .051, .051, .009, INK, .003, turn=pi/4, rear=False)
    return m


def validate(m, half_size, budget):
    assert len(m.indices) // 3 <= budget, len(m.indices) // 3
    assert all(abs(c) <= limit + .00001 for p in m.points for c, limit in zip(p, half_size))
    for i in range(0, len(m.indices), 3):
        a, b, c = [m.points[k] for k in m.indices[i:i+3]]
        normal = cross(sub(a, b), sub(c, a))
        assert sqrt(sum(x*x for x in normal)) > 1e-8
    assert all(-.001 < ao <= 1.201 for _, ao in struct.iter_unpack("<ff", m.attributes))


def verify_die(m):
    assert len(m.points) == 96 and len(m.indices) == 132
    labels = [u for u, _ in struct.iter_unpack("<ff", m.attributes)]
    assert Counter(labels) == {8.: 6, 8.125: 6, 8.25: 6, 8.375: 6, 9.: 48, 10.: 24}
    edges = Counter()
    for i in range(0, len(m.indices), 3):
        t = [m.points[j] for j in m.indices[i:i+3]]
        for x, y in zip(t, t[1:] + t[:1]):
            edges[x, y] += 1
        n = cross(sub(t[2], t[0]), sub(t[1], t[0]))
        assert sum(x * y for x, y in zip(n, t[0])) > 0
    assert all(v == 1 and edges[b, a] == 1 for (a, b), v in edges.items())


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true")
    options = cli.parse_args()
    die = glass_die()
    verify_die(die)
    items = {"GlassDie": (die, (.5, .5, .5), 44),
             "SignalBox": (lower_case(), (.125, .1242, .0912), 820),
             "SignalLid": (upper_case(), (.125, .1242, .0912), 590),
             "CopperWard": (ward(), (.337, .277, .17), 1040)}
    for key, (mesh, limits, budget) in items.items():
        validate(mesh, limits, budget)
        dest = ROOT / (key + ".tres")
        text = mesh.text()
        if not dest.exists() or dest.read_text() != text:
            if options.check:
                raise ValueError("Stale casting " + key)
            dest.write_text(text)
        print(key, "triangles", len(mesh.indices) // 3, "bytes", len(text))
    print("FIELD_CASTINGS_RESULT failures=0")


if __name__ == "__main__":
    main()

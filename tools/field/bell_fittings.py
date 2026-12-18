"""Fabricate static bell-house fittings for the first Grey Line chapter.

    python3 -B tools/field/bell_fittings.py
    python3 -B tools/field/bell_fittings.py --check

The bridge panels are one-for-one replacements for two existing BoxMesh
resources. Their physical parents still own the latch and visibility.
"""

from __future__ import annotations

import argparse
from math import acos, cos, pi, sin

if __package__:
    from .line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, Mesh
    from .works_fittings import Fixture
else:
    from line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, Mesh
    from works_fittings import Fixture


def brake() -> Mesh:
    """Two faces of the same 3.00 x 1.10 x 0.12 m crossing barrier."""
    m = Fixture()
    m.plate(0, 0, 0, 3, 1.006, .044, INK)
    for y in (-.51, .51):
        m.plate(0, y, 0, 2.993, .08, .12, BRONZE)
    for yaw in (0, pi):
        m.mount((0, 0, 0), yaw)
        m.plate(0, 0, .028, 2.879, .943, .014, TEAL, .009, .126, rim=SALT, rear=False)
        for s in (-1, 1):
            x = s * .757
            m.plate(x, 0, .036, 1.186, .739, .012, IRON, .008, .147, rim=BRONZE, rear=False)
            for side in (-1, 1):
                m.plate(x, 0, .043 + .003 * side, 1.216, .101, .013, TEAL,
                        .006, turn=s * side * .478, rim=SALT, rear=False)
            # These unlit, worn diagonals echo the striped crossing board
            # at the entrance. Both hands of the gate carry the same rake.
            m.plate(x, 0, .045, .843, .235, .02, INK, .009,
                    .058, rim=BRONZE, rear=False)
            for i in range(4):
                m.plate(x + .173 * (i - 1.5), 0, .056, .091, .173,
                        .007, GILT, turn=-.42, rear=False, ao=.87)
            # Cast guide jaws and their flush, square-headed retainers.
            m.plate(s * 1.382, 0, .027, .173, 1.037, .051, IRON, .016, .05, rim=GILT)
            for side in (-1, 1):
                m.plate(s * 1.382, side * .359, .054, .082, .082, .011, BRONZE,
                        .006, turn=pi / 4, rear=False, rim=SALT)
            m.plate(s * .255, 0, .05, .117, .464, .018,
                    BRONZE, .008, .029, rim=GILT, rear=False)
        # A pair of heavy dogs pin the centre seam. Avoid a glowing dial
        # or another navigation arrow on the locked, non-interactive gate.
        m.plate(0, 0, .039, .403, .911, .03, TEAL, .012, .094, rim=SALT, rear=False)
        for s in (-1, 1):
            m.plate(0, s * .125, .054, .361, .125, .012, BRONZE,
                    .005, .032, rim=GILT, rear=False)
    return m


def socket(m: Fixture, x: float, up: bool):
    """Faceted collars around the existing eight-sided vertical feed pipes."""
    m.mount((x, 0, -.25), tilt=-pi / 2)
    previous = []
    foot = ((.075, .208, IRON), (.153, .208, TEAL), (.182, .173, SALT),
            (.23, .173, BRONZE), (.252, .146, GILT), (.51, .117, IRON),
            (.538, .096, SALT), (.541, .084, INK))
    head = ((2.42, .065, INK), (2.458, .12, BRONZE), (2.49, .143, SALT),
            (2.758, .143, TEAL), (2.784, .164, BRONZE), (2.85, .164, GILT),
            (2.918, .128, IRON), (2.937, .103, SALT))
    for h, radius, finish in (head if up else foot):
        ring = [(radius * cos(i * pi / 5), radius * sin(i * pi / 5), h)
                for i in range(10)]
        if previous:
            m.band(previous, ring, finish, .76)
        previous = ring
    if up:
        m.face(previous, TEAL)


def relay() -> Mesh:
    """Mechanical cradle for the tilted reader, in the fixed relay frame."""
    m = Fixture()
    # Folded perimeter on the existing 80 mm plinth and two short treads.
    for s in (-1, 1):
        m.plate(0, .069, s * 1.185, 3.386, .068, .049, BRONZE, .011, rim=SALT)
        m.plate(s * 1.677, .06, 0, .067, .081, 2.417, IRON, .011, rim=BRONZE)
    m.mount((0, 0, 0), tilt=-pi / 2)
    for s in (-1, 1):
        x = s * .738
        m.plate(x, -.79, .085, 1.305, .467, .026, INK, .01, .078, rear=False, rim=SALT)
        for index in range(-2, 3):
            m.plate(x + .232 * index, -.79, .101, .164, .291,
                    .018, TEAL, .011, .044, rear=False, rim=IRON)

    m.mount((0, 0, 0))
    # Keep the front casting shallow enough for the legacy progress slot.
    m.plate(0, .62, .412, 1.825, 1.025, .066, IRON, .028, .081, rim=SALT, rear=False)
    m.plate(0, .649, .444, 1.291, .727, .042, INK, .018, .104, rim=BRONZE)
    for index in range(6):
        m.louvre(0, .39 + .103 * index, .451, 1.132, .093, .054)
    for y in (.175, 1.089):
        m.plate(0, y, .412, 1.912, .128, .115, TEAL, .024, .029, rim=BRONZE)
    for s in (-1, 1):
        x = s * .792
        m.plate(x, .628, .402, .193, .949, .131, TEAL, .028, .074, rim=SALT)
        m.plate(x, .62, .469, .094, .37, .022, BRONZE, .009, .028, rim=GILT)
        for y in (.319, .945):
            m.stud(x, y, .4675, .049, SALT)
        # Shoulders grip the back edge of the old trim. Both support limbs
        # are attached to the pedestal, not to the mission-owned display.
        m.plate(s * .627, 1.205, .061, .34, .141, .402,
                IRON, .032, .044, rim=SALT)
        m.plate(s * .627, 1.219, .226, .26, .082, .109, TEAL, .018, rim=BRONZE)
        m.plate(s * 1.25, 1.13, -.25, .273, .261, .288, IRON, .041, .074, rim=SALT)
        m.plate(s * 1.079, 1.117, -.231, .411, .139, .14, BRONZE, .024, rim=GILT)
        m.plate(s * 1.127, 2.578, -.241, .384, .109, .152,
                IRON, .019, .038, rim=SALT)
        m.plate(s * 1.25, 1.926, -.251, .223, .129, .238, BRONZE, .021, rim=GILT)
        m.plate(s * 1.25, 1.785, -.252, .196, .073, .222, TEAL, .017, rim=SALT)

    # Rear carrier pitched exactly like RelayReader. No part crosses the
    # face in either the legacy or the station-reader configuration.
    m.mount((0, 1.95, .03), tilt=-pi / 12)
    m.plate(0, 0, -.123, 2.058, 1.191, .085, IRON, .025, .154, rim=BRONZE)
    for s in (-1, 1):
        m.plate(s * .627, -.693, -.021, .249, .126, .151,
                TEAL, .019, .036, rim=SALT)
        m.plate(s * 1.072, 0, -.118, .119, .897, .176,
                BRONZE, .026, .052, rim=GILT)
    for s in (-1, 1):
        socket(m, s * 1.25, False)
        socket(m, s * 1.25, True)
        # The end covers return behind the front fascia. These are visible
        # from the side aisles and the chamber exit once the bell rings.
        m.mount((0, 0, 0), s * pi / 2)
        m.plate(0, .605, .904, .806, .935, .078, TEAL, .032, .098, rim=SALT)
        m.plate(0, .582, .941, .579, .654, .044, IRON, .021, .075, rim=BRONZE)
        for delta in (-.158, .158):
            m.plate(delta, .581, .962, .069, .526, .04, BRONZE, .011, rim=GILT)
            m.stud(delta, .653, .982, .035, SALT)
    return m


def recess(m: Fixture):
    """Fit the original pointed opening, 300 mm behind the room face."""
    end = acos(.4 / 1.137)
    outline = [(-.737, .917), (.737, .917)]
    outline += [(1.137 * cos(end * i / 8) - .4, 2 + 1.137 * sin(end * i / 8))
                for i in range(9)]
    outline += [(-x, y) for x, y in outline[2:-1][::-1]]
    m.face([(x, y, -.279) for x, y in outline], INK, .8)
    # Work around both arcs in one unbroken return to avoid a light leak
    # under the peak. The last straight descends the left jamb.
    m.trace(outline[1:] + outline[:1], -.196, .102, .181, IRON, BRONZE, rear=False)
    m.plate(0, .964, -.128, 1.521, .116, .26, TEAL, .022, rim=SALT)
    m.plate(0, 2.017, -.144, 1.491, .09, .182, TEAL, .018, rim=GILT)
    for s in (-1, 1):
        m.trace([(s * .064, 2.026), (s * .271, 2.593), (s * .427, 2.773)],
                -.184, .072, .136, TEAL, SALT)
        m.plate(s * .706, 2.021, -.116, .142, .181, .176, BRONZE, .024, rim=SALT)
    m.plate(0, 2.493, -.181, .095, 1.049, .18, BRONZE, .02, rim=GILT)


def register() -> Mesh:
    """Four passive vent bays, well behind the gallery's existing stone lip."""
    m = Fixture()
    recess(m)
    for i in range(6):
        m.louvre(0, 1.111 + i * .152, -.253, 1.426, .141, .134)
    for x in (-.386, .386):
        m.plate(x, 1.47, -.141, .081, .98, .169, IRON, .014, rim=BRONZE)
        for y in (1.171, 1.804):
            m.stud(x, y, -.0565, .039)
    return m


def governors() -> Mesh:
    """Copper risers and fluted insulators in the two centre recesses."""
    m = Fixture()
    recess(m)
    for s in (-1, 1):
        x = s * .293
        m.plate(x, 1.487, -.179, .19, 1.015, .165, BRONZE,
                .042, .055, rim=GILT)
        m.plate(x, 1.509, -.084, .097, 1.036, .087, TEAL, .026, rim=SALT)
        for i in range(4):
            m.plate(x, 1.681 - .099 * i, -.095, .284, .061, .188,
                    GLAZE, .013, rim=SALT)
        for y in (1.124, 1.899):
            m.plate(x, y, -.11, .327, .103, .249, IRON, .022, rim=BRONZE)
            m.stud(x, y, .0145, .045)
    return m


def check_envelope(name: str, m: Mesh) -> None:
    """Keep the original barrier size, wall recesses and both reader faces."""
    if name == "BellBrake":
        for axis, limit in zip(zip(*m.points), (1.5, .55, .06)):
            if abs(min(axis) + limit) > 1e-6 or abs(max(axis) - limit) > 1e-6:
                raise ValueError("Bridge plate must match its existing box")
    elif name == "BellRelay":
        c, s = cos(-pi / 12), sin(-pi / 12)
        for x, y, z in m.points:
            if abs(x) > 1.714 or abs(z) > 1.215 or y < 0 or y > 2.95:
                raise ValueError("Relay base outside the dais")
            if y > .11 and abs(z) > .52:
                raise ValueError("Relay fittings in walking space")
        for i in range(0, len(m.indices), 3):
            corners = [m.points[k] for k in m.indices[i:i + 3]]
            for label, offset, limits in (
                    ("reader", (0, 1.95, .03), (.958, .521, .064)),
                    ("legacy slot", (0, 1.32, 0), (.964, .094, .352))):
                transformed = []
                for x, y, z in corners:
                    y, z = y - offset[1], z - offset[2]
                    if label == "reader":
                        y, z = c * y + s * z, c * z - s * y
                    transformed.append((x, y, z))
                xs, ys, zs = zip(*transformed)
                w, h, depth = limits
                if (max(xs) > -w and min(xs) < w and max(ys) > -h
                        and min(ys) < h and max(zs) > depth):
                    raise ValueError(f"Triangle {i // 3} crosses {label}")
    else:
        for x, y, z in m.points:
            if abs(x) > .797 or y < .902 or not -.299 <= z < .075:
                raise ValueError(f"Register touches stone at {(x, y, z)}")
            if y > 2 and (abs(x) + .4) ** 2 + (y - 2) ** 2 > 1.196 ** 2:
                raise ValueError(f"Register touches arch at {(x, y, z)}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify baked bytes without writing")
    args = parser.parse_args()
    pieces = (("BellBrake", brake(), 2), ("BellRelay", relay(), 1),
              ("BellRegister", register(), 4), ("BellGovernors", governors(), 2))
    total = memory = 0
    pending = []
    for name, mesh, copies in pieces:
        check_envelope(name, mesh)
        count = len(mesh.indices) // 3
        total += copies * count
        data = mesh.text().encode("ascii")
        memory += len(data)
        print(f"{name}: {len(mesh.points)} vertices, {count} triangles x {copies}")
        path = ROOT / (name + ".tres")
        if not path.exists() or path.read_bytes() != data:
            pending.append((path, data))
    print(f"Belfry: {total} triangles, {memory / 1024:.1f} KiB")
    if total > 12_000 or memory > 1_500_000:
        raise ValueError("Bell casting budget exceeded")
    for path, data in pending:
        if args.check:
            raise SystemExit(f"{path.name} differs from its source, run bell_fittings.py")
        path.write_bytes(data)
    print("BELL_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

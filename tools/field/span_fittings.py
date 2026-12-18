"""Bake the departure cutting's west facade, skyline and track cornices.

    python3 -B tools/field/span_fittings.py
    python3 -B tools/field/span_fittings.py --check

The castings use the existing iron finish. Distances are metres in
SignalHouse. SpanHouse.tscn places the seven repeated bays and the
twenty-four cornices. DepartureRoad still owns all forty-eight windows.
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


def bay() -> Fixture:
    """A pointed return over the original three window slits."""
    m = Fixture()
    m.plate(0, 4.011, -.116, 3.412, 5.218, .131, INK, .051,
            .393, rim=BRONZE, rear=False)
    # The fan rises to just below the three gold clerestory panes. The
    # slope changes near the head, catching a softer reflection there.
    arch = [(-1.507, 4.621), (-1.507, 5.273), (-1.403, 5.762),
            (-1.199, 6.214), (-.868, 6.641), (-.47, 6.959), (0, 7.166)]
    m.trace(arch + [(-x, y) for x, y in arch[-2::-1]], .029,
            .192, .227, IRON, GILT, rear=False)
    inner = [(-.433, 5.905), (-.428, 6.308), (-.295, 6.602), (0, 6.925)]
    m.trace(inner + [(-x, y) for x, y in inner[-2::-1]], .039,
            .127, .156, TEAL, SALT, rear=False)
    m.plate(0, 5.912, .067, 2.954, .172, .272, TEAL, .046,
            rim=SALT, rear=False)
    for i in (-1, 1):
        x = i * 1.447
        m.plate(x, 3.323, .041, .267, 3.918, .298,
                TEAL, .058, rim=BRONZE, rear=False)
        m.plate(x, 5.029, .138, .364, .307, .203,
                IRON, .043, rim=SALT, rear=False)
        m.plate(i * .431, 3.768, .011, .158, 4.383, .162,
                IRON, .035, rim=BRONZE, rear=False)
        # Brass strike plates stiffen the existing copper columns. Their
        # forward corners sit well to the outside of the yellow side lights.
        x = i * 2.158
        m.plate(x, 3.682, .225, .229, 4.192, .134,
                TEAL, .036, rim=BRONZE, rear=False)
        for y in (1.65, 5.243, 8.521):
            m.plate(x, y, .247, .497, .19, .209, IRON, .057, rim=SALT, rear=False)
    for y in (2.782, 4.819):
        m.plate(0, y, .082, 3.159, .094, .243, TEAL, .032, rim=GLAZE, rear=False)
    m.plate(0, 1.489, .111, 3.725, .289, .548, IRON, .082, rim=SALT)
    m.plate(0, 1.573, .297, 3.564, .091, .224, BRONZE, .031, rim=GILT)
    m.plate(0, 6.978, .134, .271, .281, .196,
            TEAL, .063, turn=pi / 4, rim=GILT, rear=False)
    return m


def belt() -> Fixture:
    """One light two-window cornice. The track signal stays above it."""
    m = Fixture()
    # The folded shelf covers the top of both old lintels but stops
    # 290 mm short of the illuminated uprights at either end.
    m.plate(0, 3.264, .105, 5.294, .262, .414, IRON, .073, rim=BRONZE)
    m.plate(0, 3.366, .291, 5.393, .102, .112, TEAL, .029, rim=SALT)
    for s in (-1, 1):
        m.trace([(s * 2.477, 4.948), (s * 2.263, 4.387),
                 (s * 1.912, 3.976), (s * 1.366, 3.694), (s * .207, 3.444)],
                -.174, .173, .816, TEAL, BRONZE, rear=False)
        m.trace([(s * 2.411, 3.475), (s * 1.753, 3.819)],
                -.164, .127, .779, IRON, SALT, rear=False)
        m.plate(2.463 * s, 4.841, -.139, .278, .401, .894,
                IRON, .066, rim=BRONZE, rear=False)
        m.stud(2.463 * s, 4.838, .308, .074, SALT)
    m.plate(0, 3.781, -.173, .567, .558, .898,
            IRON, .063, turn=pi / 4, rim=GILT, rear=False)
    m.stud(0, 3.781, .276, .119, BRONZE)
    return m


def turned(m: Fixture, x, z, section, samples=10, cap=False):
    """Turn a profile of (height, radius, finish) sections about local Y."""
    previous = []
    step = 2 * pi / samples
    ring_axis = [(cos((i + .5) * step), -sin((i + .5) * step)) for i in range(samples)]
    for y, r, coat in section:
        ring = [(x + r * dx, y, z + r * dz) for dx, dz in ring_axis]
        if previous:
            m.band(previous, ring, coat, .71)
        previous = ring
    if cap:
        m.face(previous, IRON, .64)


def roof(m: Fixture, x, z, y, half, run, rise):
    """Closed folded roof pitched across a single bay."""
    left = (x - half, y)
    ridge = (x, y + rise)
    right = (x + half, y)
    edges = [[(*p, z + side * run) for p in (left, right, ridge)]
             for side in (-1, 1)]
    back, front = edges
    m.face(back[::-1], TEAL)
    m.face(front, IRON)
    m.face([back[0], front[0], front[2], back[2]], TEAL)
    m.face([back[2], front[2], front[1], back[1]], IRON)
    m.face([back[1], front[1], front[0], back[0]], INK)
    m.plate(x, y + rise, z, .153, .14, run * 2.07, BRONZE)
    m.trace([left, ridge, right], z + run + .022, .141, .216, TEAL, BRONZE)


def bell(m: Fixture):
    """A small open belfry on the centre sawtooth, visible against the sky."""
    m.mount((-15.635, 0, -55.036), pi / 2)
    m.plate(0, 11.894, 0, 5.071, .517, 3.704, IRON, .131, rim=BRONZE)
    m.plate(0, 12.148, .008, 4.825, .179, 3.831, TEAL, .061, rim=SALT)
    for side in (-1, 1):
        x = side * 1.879
        # A double frame gives a clear open silhouette in both directions.
        for z in (-1.127, 1.127):
            m.plate(x, 14.014, z, .369, 3.969, .523, IRON, .069, rim=BRONZE)
            m.plate(x, 12.356, z, .683, .387, .726, TEAL, .072, rim=GILT)
        m.plate(x, 15.426, 0, .543, .228, 3.15, BRONZE, .053, rim=SALT)
        m.trace([(x, 14.823), (side * 1.509, 15.329), (side * .968, 15.711),
                 (side * .136, 15.88)], 1.237, .214, .278, IRON, GILT)
        m.plate(x, 16.259, .209, .261, 2.314, .273, TEAL)
        m.plate(x, 17.399, .207, .457, .268, .415, BRONZE)
        m.plate(x, 17.985, .203, .133, 1.183, .117, IRON)
        # Rakers run down from the piers into the next lower roof.
        m.trace([(x, 13.917), (side * 2.314, 12.884), (side * 3.617, 10.578),
                 (side * 4.148, 9.942)], .115, .228, .325, IRON, SALT)
    # A hollow bell instead of a flat emblem. The dark rolled mouth turns
    # inside the skirt and the clapper hangs in front of the sky.
    turned(m, 0, 0, ((13.61, .529, INK), (13.099, .984, INK),
                     (13.059, 1.194, BRONZE), (13.229, 1.194, GILT),
                     (13.457, .881, BRONZE), (14.018, .741, GILT),
                     (14.686, .712, BRONZE), (14.758, .741, GILT),
                     (14.883, .625, GILT), (15.039, .154, BRONZE),
                     (15.714, .154, IRON)), 14)
    m.plate(0, 13.048, 0, .113, .979, .113, IRON)
    turned(m, 0, 0, ((12.517, .102, IRON), (12.63, .217, BRONZE),
                     (12.761, .122, GILT)), 8)
    m.plate(0, 15.947, -.197, .383, .539, 3.341, TEAL)
    m.plate(0, 16.303, 0, 4.825, .348, 3.797, IRON, .104, rim=GILT)
    turned(m, 0, 0, ((16.413, 2.377, INK), (16.712, 2.471, BRONZE),
                     (16.817, 2.387, GILT), (17.011, 1.788, IRON),
                     (17.994, .911, TEAL), (18.158, .948, BRONZE),
                     (19.943, .184, IRON), (20.158, .271, GILT),
                     (21.411, .046, TEAL)), 8, cap=True)
    m.plate(0, 16.747, 1.718, .632, .587, .364, BRONZE,
            .096, turn=pi / 4, rim=GILT)


def roofline(m: Fixture):
    for i in range(7):
        if i == 2:
            continue
        z = -65.2 + 5.082 * i
        y = 8.92 + 1.418 * (i % 3)
        m.mount((-15.62, 0, z), pi / 2)
        m.plate(0, y + .042, .144, 5.032, .277, 3.768, IRON, .081, rim=SALT)
        rise = (1.439, .761, 1.047)[i % 3]
        roof(m, 0, .154, y + .118, 2.467, 1.726, rise)
        if i in (0, 3, 6):
            # Inserted dormers on the three sections of lower roof.
            m.plate(0, y + .981, .93, 1.607, 1.43, 2.246,
                    TEAL, .087, rim=BRONZE)
            for j in range(3):
                m.plate(0, y + .691 + j * .277, 2.059,
                        1.384, .159, .146, IRON, .042, rim=SALT, rear=False)
            roof(m, 0, .954, y + 1.656, .976, 1.238, .628)
        elif i == 5:
            m.plate(0, y + .464, 0, 2.348, 1.332, 2.218, IRON)
            for j in (-1, 1):
                top = y + 2.983 + j * .56
                turned(m, .494 * j, 0, ((y + .907, .382, IRON), (top - .344, .319, IRON),
                        (top - .176, .469, BRONZE), (top, .469, TEAL)), 8, cap=True)


def skyline() -> Fixture:
    """Furnaces on a second ridge leave open sky over the departing track."""
    m = Fixture()
    roofline(m)
    bell(m)
    # Far structures are behind the western gameplay bound. The daylight
    # viaduct on the northern horizon and the overhead arch stay visible.
    m.mount((-47.1, 0, -54), pi / 2)
    for i, top in enumerate((11.4, 13.1, 18.6, 9.04, 14.4, 10.65, 16.84, 11.8, 9.13)):
        x = i * 6.2 - 22.1
        z = -2.77 * (i % 3)
        m.plate(x, top * .5, z, 6.184, top, 6.44, IRON, .232, rim=TEAL, ao=.79)
        m.plate(x, top - .419, z, 6.447, .489, 6.962, TEAL)
        if i in (2, 4, 6):
            for side in (-1, 1):
                stack = (7.19, 4.28, 8.21)[(i - 2) // 2] + side * 1.543
                h = top + stack
                turned(m, x + 1.236 * side, z, (
                    (top - .132, .875, IRON), (top + .789, .853, TEAL),
                    (h - .65, .592, IRON), (h - .39, .756, BRONZE),
                    (h, .746, TEAL)), 8, cap=True)
        else:
            roof(m, x, z, top - .136, 3.076, 3.617, 1.824)
    # A disused freight crossing runs between chimney houses and has a
    # broken picket above each second bay. The centre span remains open.
    m.mount((-41.582, 0, -55.354), pi / 2)
    m.plate(0, 14.565, 0, 34.902, .542, 2.216, IRON)
    m.plate(0, 16.053, 0, 34.786, .213, 1.846, TEAL)
    for i in range(-4, 5):
        x = 3.685 * i
        m.trace([(x - 1.776, 15.968), (x, 14.789), (x + 1.776, 15.968)],
                .834, .228, .338, IRON, BRONZE)
        if i % 2 == 0:
            m.plate(x, 7.337, 0, .799, 14.675, 1.944, IRON)
            m.plate(x, 14.161, .012, 1.448, .613, 2.47, TEAL)
            m.plate(x, 16.77, .411, .185, 1.55, .237, IRON)
    return m


def clearance(name: str, mesh: Mesh):
    """Ensure every triangle has stayed clear of lamps, panes and the track."""
    for x, y, z in mesh.points:
        if name == "SpanBay":
            if abs(x) > 2.51 or y < 1.33 or y > 8.72 or z > .47:
                raise ValueError("West coping crosses its bay")
        elif name == "SpanBelt":
            if abs(x) > 2.71 or not 3.126 <= y <= 5.053 or z > .42 or z < -.65:
                raise ValueError("Cornice crossed the glass or left the wall")
        elif not (x < -40.1 or (x < -13.23 and y > 8.67 and -68 < z < -32)):
            raise ValueError(f"Public crossing intruded upon at {(x, y, z)}")
    if name != "SpanBay":
        return
    for i in range(0, len(mesh.indices), 3):
        xs, ys, zs = zip(*(mesh.points[k] for k in mesh.indices[i:i + 3]))
        if min(ys) < 7.648 and max(ys) > 7.342 and min(xs) < .787 and max(xs) > -.787:
            raise ValueError("Dormer lights covered")
        if min(ys) < 6.379 and max(ys) > 5.602 and max(zs) > .39:
            if any(min(xs) < x + .105 and max(xs) > x - .105 for x in (-1.934, 1.934)):
                raise ValueError("Side lights covered")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify baked bytes without writing")
    args = parser.parse_args()
    total = memory = 0
    pending = []
    for name, mesh, copies in (("SpanBay", bay(), 7), ("SpanBelt", belt(), 24),
                               ("SpanRoofs", skyline(), 1)):
        clearance(name, mesh)
        count = len(mesh.indices) // 3
        total += copies * count
        data = mesh.text().encode("ascii")
        memory += len(data)
        print(f"{name}: {len(mesh.points)} vertices, {count} triangles x {copies}")
        path = ROOT / (name + ".tres")
        if not path.exists() or path.read_bytes() != data:
            pending.append((path, data))
    print(f"West span: {total} triangles, {memory / 1024:.1f} KiB")
    if total > 12_000 or memory > 700_000:
        raise ValueError("Signal house budget exceeded")
    for path, data in pending:
        if args.check:
            raise SystemExit(f"{path.name} differs from its source, run span_fittings.py")
        path.write_bytes(data)
    print("SPAN_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

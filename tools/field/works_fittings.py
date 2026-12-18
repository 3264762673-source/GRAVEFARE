"""Bake static foundry fittings with standard Python 3.9 or later.

    python3 -B tools/field/works_fittings.py
    python3 -B tools/field/works_fittings.py --check

The moving wheels, dials, readers and route signals belong to PressureHall
and the mission. These four meshes only dress the surrounding structure.
"""

from __future__ import annotations

import argparse
from math import atan, cos, pi, sin

if __package__:
    from .line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, Mesh
else:
    from line_fittings import BRONZE, GILT, GLAZE, INK, IRON, ROOT, SALT, TEAL, Mesh


class Fixture(Mesh):
    def mount(self, point, yaw=0.0, tilt=0.0):
        super().mount(point, yaw, tilt)
        # Keep quarter-turn axes exact. Otherwise tiny sin(pi) components
        # can round to opposite sides of the oct normal on Python 3.9/3.13.
        self.frame = tuple(tuple(0 if abs(v) < 1e-12 else v for v in axis)
                           for axis in self.frame)

    def louvre(self, x: float, y: float, z: float, width: float, rise: float, depth: float):
        """Folded steel slat. The return lip is bright on the way down."""
        profile = ((-.53, 0), (-.45, .78), (-.32, 1), (-.14, .95), (.51, 0))
        left, right = [
            [(x + side * width, y + h * rise, z + d * depth) for h, d in profile]
            for side in (-.5, .5)
        ]
        self.face(left, IRON, .73)
        self.face(right[::-1], IRON, .73)
        for i, coat in enumerate((IRON, BRONZE, SALT, GLAZE)):
            exposure = (.61, .81, 1, .84)[i]
            self.face([left[i], right[i], right[i + 1], left[i + 1]], coat, exposure)


def cradle() -> Mesh:
    """Split cast saddle behind the moving wheel, in valve-local metres."""
    m = Fixture()
    # A cut-away above the shaft leaves the ticket and pressure dial clear.
    # Each section is radius, axial position, finish and crease exposure.
    # Both ends terminate inside the cast shoes below.
    section = (
        (.646, -.054, INK, .57), (.784, -.054, IRON, .72),
        (.784, .117, SALT, .86), (.761, .14, TEAL, 1.0),
        (.728, .14, BRONZE, .95), (.717, .128, INK, .73),
        (.698, .128, BRONZE, .73), (.685, .147, GILT, .95),
        (.662, .147, SALT, .91), (.646, .129, IRON, .82),
    )
    last = []
    for i in range(29):
        theta = (158 + i * 224 / 28) * pi / 180
        row = [(r * cos(theta), 1.5 + r * sin(theta), z) for r, z, _, _ in section]
        if last:
            for j, (_, _, coat, ao) in enumerate(section):
                k = (j + 1) % len(section)
                rim = section[k][3]
                m.face([last[j], row[j], row[k], last[k]], coat, (ao, ao, rim, rim))
        last = row

    for s in (-1, 1):
        # Bolted outboard shoes bear directly on the old plinth. Two webs
        # support each union and carry the saddle forward of the pipe.
        x = s * .694
        m.plate(x, .427, -.236, .341, .103, .673, IRON, .021, .033, rim=SALT)
        m.plate(x, .706, -.348, .234, .514, .321, TEAL, .04, .053, rim=BRONZE)
        m.plate(x, .925, -.302, .318, .189, .401, IRON, .033, .04, rim=GILT)
        m.trace([(x, .453), (x, .82), (s * .589, 1.038)], -.048, .154, .343, IRON, SALT)
        m.plate(x, .683, .125, .092, .354, .044, TEAL, .013, .028, rim=BRONZE)
        m.stud(x, .568, .147, .035)
        m.plate(x, 1.727, .032, .226, .205, .255, IRON, .027, .066,
                turn=s * .388, rim=SALT)
        m.stud(s * .703, 1.727, .1595, .057, BRONZE)
        # The lower cleats lock the saddle at the legs. Nothing projects
        # into the swept volume of the crank or its rolled bearing blocks.
        x = s * .464
        m.plate(x, .946, .09, .178, .179, .128, TEAL, .021, .046,
                turn=s * .70, rim=SALT)
        m.plate(x, .946, .161, .076, .076, .023, BRONZE, .01, .021,
                turn=s * .70, rim=GILT, rear=False)

    # An inset oil plug on the outward faces. The original six bolts and
    # machined union remain visible around each fluted washer.
    for s in (-1, 1):
        m.mount((0, 1.3, -.3), s * pi / 2)
        m.plate(0, 0, 1.005, .397, .397, .036, INK, .013, .117, rim=BRONZE)
        m.plate(0, 0, 1.03, .303, .303, .021, IRON, .008, .087, rim=SALT)
        m.stud(0, 0, 1.0405, .071, BRONZE)
    return m


def gatehouse() -> Mesh:
    """Lipped flood collar and blind return grille at the low route."""
    m = Fixture()
    m.mount((0, 0, 39.5), pi / 2)
    # The two horizontal pipes below the ceiling and all three lamps are
    # existing live signals. Brackets end behind them or at either side.
    m.plate(0, 3.483, .171, 4.506, .24, .339, IRON, .057, .068, rim=SALT)
    m.plate(0, 3.567, .283, 4.398, .077, .191, BRONZE, .022, rim=GILT)
    for s in (-1, 1):
        x = 2.121 * s
        m.plate(x, 1.844, .086, .638, 3.658, .24, INK, .041, .108, rear=False)
        m.plate(x, 1.74, .179, .393, 3.192, .149, TEAL, .038, .139, rim=SALT)
        m.plate(x, 1.57, .26, .183, 1.864, .052, IRON, .017, .063, rim=BRONZE)
        for y in (.94, 1.215, 1.483, 1.748, 2.03, 2.237):
            m.plate(x, y, .294, .105, .158, .021, INK, .007, .025, rear=False)
        # Each pedestal has a recessed compression bolt, two copper straps,
        # a tapered capital and a bracket under the existing wayfinder.
        m.plate(x, .346, .199, .621, .69, .334, IRON, .056, .12, rim=SALT)
        m.plate(x, .338, .36, .431, .394, .109, TEAL, .036, .116, rim=BRONZE)
        m.stud(x, .339, .4145, .084)
        for y in (.705, 2.616):
            m.plate(x, y, .236, .553, .133, .232, BRONZE, .028, rim=GILT)
        m.plate(x, 2.998, .217, .606, .728, .243, IRON, .055, .137, rim=SALT)
        m.stud(x, 3.011, .3385, .105, BRONZE)
        m.trace([(x, 3.319), (x, 3.584), (s * 1.94, 3.843),
                 (s * 1.673, 4.008), (s * 1.204, 4.154), (s * .753, 4.181)],
                .167, .209, .279, IRON, BRONZE)
        m.trace([(s * 1.853, 3.561), (s * 1.544, 3.76),
                 (s * 1.279, 3.849), (s * .917, 3.886), (s * .54, 3.879)],
                .129, .08, .184, TEAL, SALT)
        m.plate(s * .841, 4.17, .208, .209, .573, .298, TEAL, .036, .068, rim=SALT)
        m.stud(s * .841, 4.188, .357, .064)
        for dx, y in ((.305, 2.192), (.458, 1.249)):
            m.plate(x + s * dx, y, .111, .112, 2.414, .174, IRON, .024, rim=BRONZE)

    # Sump strainer in the blank bay to the operator's left. Sloping fins
    # pick up a soft reflection at the top but close to near black below.
    x = -4.651
    m.plate(x, 1.826, .052, 3.396, 3.054, .147, INK, .041, .268, rear=False)
    m.plate(x, 1.831, .124, 3.137, 2.815, .115, IRON, .043, .241, rim=BRONZE)
    m.plate(x, 2.08, .171, 2.884, 1.903, .076, INK, .032, .172, rim=TEAL)
    for j in range(10):
        m.louvre(x, 1.313 + j * .168, .196, 2.689, .153, .093)
    for dx in (-1.157, -.407, .407, 1.157):
        m.plate(x + dx, 2.064, .259, .087, 1.974, .121,
                BRONZE, .016, rim=GILT)
        for y in (1.163, 2.96):
            m.stud(x + dx, y, .3195, .038, SALT)
    for y in (.903, 3.271):
        m.plate(x, y, .198, 3.312, .198, .301, TEAL, .049, .048, rim=SALT)
        m.plate(x, y + .056, .322, 3.17, .063, .102, BRONZE, .02, rim=GILT)
    for s in (-1, 1):
        m.plate(x + s * 1.678, 1.741, .099, .176, 3.382, .236, BRONZE, .032, rim=IRON)
        m.plate(x + s * 1.66, 3.293, .189, .327, .487, .333, IRON, .062, .085, rim=SALT)
        m.stud(x + s * 1.66, 3.293, .3555, .069)
    for j in range(5):
        m.plate(x + (j - 2) * .551, .595, .183, .468, .221, .11, INK,
                .026, .074, rim=IRON)
    m.plate(-4.645, .199, .071, 4.671, .353, .235, IRON, .042, .082, rim=SALT)
    return m


def rib() -> Mesh:
    """A coved girder clasp at each of seven existing pipe-tunnel frames."""
    m = Mesh()
    for s in (-1, 1):
        # Carry the ceiling pipes without covering the central strip light.
        path = [(s * x, y) for x, y in (
            (2.35, 2.27), (2.187, 2.534), (1.906, 2.744),
            (1.559, 2.879), (1.135, 2.945), (.673, 2.997))]
        m.trace(path, .03, .149, .265, IRON, BRONZE)
        m.trace(path, .162, .049, .041, TEAL, SALT, rear=False)
        m.trace(path[1:5], -.112, .057, .036, SALT)
        m.plate(s * 2.334, 2.393, .068, .361, .316, .313,
                TEAL, .043, .095, rim=SALT)
        m.stud(s * 2.332, 2.391, .2245, .078)
        m.plate(s * 1.575, 2.988, -.036, .183, .491, .171,
                IRON, .026, turn=-s * .32, rim=BRONZE)
        # The ends are seated in the roof rather than left floating between
        # the ducts and the original wall ties.
        m.plate(s * .656, 3.236, -.003, .19, .624, .221, IRON, .035, rim=SALT)
        m.plate(s * .656, 3.037, .059, .246, .209, .287,
                BRONZE, .031, .051, rim=SALT)
    return m


def incline() -> Mesh:
    """Flush cast cheeks and vented panels along the rising gallery ramp."""
    m = Fixture()
    for s in (-1, 1):
        m.mount((29, 0, 43 if s == 1 else 49), 0 if s == 1 else pi)
        # The old six-metre ramp rises exactly one metre in two. These
        # panels are mirrored around the centre without flipping normals.
        pitch = s * atan(.5)
        for i in range(6):
            x, floor = (i - 2.5) * s, 2.25 + i * .5
            m.plate(x, floor + .739, .054, .775, .348, .145, TEAL,
                    .031, .058, turn=pitch, rear=False, rim=SALT)
            m.plate(x, floor + .742, .129, .57, .161, .053, IRON,
                    .019, .049, turn=pitch, rear=False, rim=BRONZE)
            if i == 5:
                continue
            top, bottom = 5.964, floor + 1.578
            m.plate(x, (top + bottom) * .5, .042, .789, top - bottom, .107,
                    INK, .025, .083, rim=IRON, rear=False)
            for j in range(8 - 2 * i):
                m.louvre(x, 5.765 - j * .251, .081, .649, .216, .09)
        # Chased coping and stepped post caps clip over the square ends.
        m.plate(0, 6.129, .094, 6.191, .131, .148, IRON, .029, rim=BRONZE)
        for i in range(7):
            x = s * (i - 3)
            m.plate(x, 6.031, .084, .238, .372, .181, IRON,
                    .042, .066, rim=SALT)
            m.stud(x, 6.009, .1745, .048)
            if i < 5:
                m.plate(x, 3.618 + .5 * i, .064, .211, .229, .219,
                        BRONZE, .021, rim=GILT)
    return m


# Reserve the entire sweep, not just a single orientation of the mechanism.
# Repeated meshes use local space, the portal and ramp use world space.
CLEARANCES = {
    "WorksCradle": (
        ("wheel and handle", (-.647, .853, .176), (.647, 2.147, .613)),
        ("spindle", (-.211, 1.289, -.143), (.211, 1.711, .246)),
        ("pressure dial and reader", (-1, 1.928, -.36), (1, 3.01, .61)),
        ("pilot lamps", (-1, .02, .843), (1, .371, 1.01)),
    ),
    "WorksGate": (
        ("south opening", (-1, 0, 38), (1, 3.2, 41)),
        ("south marker", (.24, 3.728, 38.767), (1, 5.045, 40.233)),
        ("left lamp", (.25, 2.065, 41.06), (1, 2.535, 41.42)),
        ("right lamp", (.25, 2.065, 37.58), (1, 2.535, 37.94)),
    ),
    "WorksRib": (
        ("tunnel passage", (-2.1, 0, -.4), (2.1, 2.3, .4)),
        ("tunnel headroom", (-1.46, 0, -.4), (1.46, 2.63, .4)),
        ("strip light", (-.5, 2.85, -.4), (.5, 3.39, .4)),
    ),
    "WorksIncline": (("ramp handrails", (25.9, 0, 43.221), (32.1, 6.5, 48.779)),),
}


def check_sweep(name: str, mesh: Mesh) -> None:
    """Reject a triangle even if only its bounds enter a protected volume."""
    for i in range(0, len(mesh.indices), 3):
        points = (mesh.points[j] for j in mesh.indices[i:i + 3])
        bounds = [(min(axis), max(axis)) for axis in zip(*points)]
        for label, low, high in CLEARANCES[name]:
            if all(a < hi and b > lo for (a, b), lo, hi in zip(bounds, low, high)):
                raise ValueError(f"{name} triangle {i // 3} enters {label} at {bounds}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify baked bytes without writing")
    args = parser.parse_args()
    pieces = (("WorksCradle", cradle(), 2), ("WorksGate", gatehouse(), 1),
              ("WorksRib", rib(), 7), ("WorksIncline", incline(), 1))
    total = memory = 0
    pending = []
    for name, mesh, copies in pieces:
        check_sweep(name, mesh)
        count = len(mesh.indices) // 3
        total += copies * count
        data = mesh.text().encode("ascii")
        memory += len(data)
        print(f"{name}: {len(mesh.points)} vertices, {count} triangles x {copies}")
        path = ROOT / (name + ".tres")
        if not path.exists() or path.read_bytes() != data:
            pending.append((path, data))
    print(f"Foundry: {len(pieces)} batches, {total} triangles, {memory / 1024:.1f} KiB")
    if total > 12_000 or memory > 1_500_000:
        raise ValueError("Foundry casting budget exceeded")
    for path, data in pending:
        if args.check:
            raise SystemExit(f"{path.name} differs from its source, run works_fittings.py")
        path.write_bytes(data)
    print("WORKS_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

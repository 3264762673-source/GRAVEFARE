"""Bake the First Light carriage in cart-local metres, using stock Python.

    python3 -B tools/field/span_car.py
    python3 -B tools/field/span_car.py --check

The original cab, deck and voice case still belong to TransportCart. This
single surface fits the moving Afterdeck without replacing any live part.
Livery reads finish and exposure from UV; values above one weather a rim.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin
import struct

if __package__:
    from .line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from .line_fittings import V3, cross, octahedral, sub, unit
    from .works_fittings import Fixture
else:
    from line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from line_fittings import V3, cross, octahedral, sub, unit
    from works_fittings import Fixture

OXBLOOD, LEATHER, IVORY = 8, 9, 10


def dot(a: V3, b: V3) -> float:
    # Keep summation order stable on both sides of Python 3.12.
    return a[0]*b[0] + a[1]*b[1] + a[2]*b[2]


class Coach(Fixture):
    """Index neighbouring vertices along each rolled edge, retaining
    discontinuities between different finishes and at sharp corners.
    """

    def __init__(self):
        super().__init__()
        self._vertices = {}

    def vertex(self, point: V3, normal: V3, paint: int, exposure: float) -> int:
        p = self.world(point)
        n = tuple(dot(normal, axis) for axis in zip(*self.frame))
        # Match Livery's local scuff coordinates across separately cast parts.
        slope = (0.36, 1.0, -0.21)
        if abs(dot(n, slope)) > 1.02:
            slope = (1.0, 0.0, 0.847)
        # Oct encoding normalizes the vector. Avoid another normalization
        # here, which could round a half-unit tangent in either direction.
        tangent = cross(slope, n)
        nx, ny = octahedral(n)
        tx, ty = octahedral(tangent)
        basis = struct.pack("<4H", nx, ny, tx, 32768 + ty // 2)
        uv = struct.pack("<ff", paint, exposure)
        key = (p, basis, uv)
        if key not in self._vertices:
            self._vertices[key] = len(self.points)
            self.points.append(p)
            self.bases += basis
            self.attributes += uv
        return self._vertices[key]

    def strip(self, low, high, paint):
        """Connect two CCW circular loops, with precomputed smooth normals."""
        a, b = [[self.vertex(p, n, paint, ao) for p, n, ao in loop] for loop in (low, high)]
        assert len(a) == len(b)
        for i in range(len(a)):
            self.indices.extend((a[i-1], b[i], a[i], a[i-1], b[i-1], b[i]))

    def mould(self, x, y, front, w, h, depth, corner, radius, coat,
              *, rim=None, steps=2, roll=2, ao=.95, wear=1.15, rear=False, fill=True):
        """Raised rectangular pressing. Fillet normals follow the actual arc
        in both directions, including at the four compound-radius corners.
        """
        assert 0 < radius < min(corner, depth) and 2 * corner < min(w, h)
        arc = []
        for i, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for k in range(steps + 1):
                t = (i + k / steps) * pi * .5
                arc.append((x + sx * (w * .5 - corner), y + sy * (h * .5 - corner),
                            round(cos(t), 12), round(sin(t), 12)))

        def layer(z, angle, amount):
            c = round(cos(angle), 12)
            s = round(sin(angle), 12)
            r = corner - radius * (1 - c)
            return [((u + r * dx, v + r * dy, z), (c * dx, c * dy, s), amount)
                    for u, v, dx, dy in arc]

        back = layer(front - depth, 0, .49)
        near = layer(front - radius, 0, .86)
        if rear:
            self.face([v[0] for v in reversed(back)], coat, .62)
        self.strip(back, near, coat)
        for i in range(1, roll + 1):
            t = pi * i / (roll * 2)
            cap = layer(front - radius * (1 - sin(t)), t, wear if i < roll else ao)
            self.strip(near, cap, rim if rim is not None else coat)
            near = cap
        if fill:
            self.face([v[0] for v in near], coat, ao)

    def spin(self, x, y, sections, count=16, cap=True):
        """Turn a stepped profile about the local Z axis. The section at the
        destination specifies the coating, keeping the valley between rolls.
        """
        circle = [(cos(2*pi*i/count), sin(2*pi*i/count)) for i in range(count)]
        for start, end in zip(sections, sections[1:]):
            dr, dz = end[0] - start[0], end[1] - start[1]
            a, b, _ = unit((dz, -dr, 0))
            loops = [[((x + r*c, y + r*s, z), (a*c, a*s, b), exposure)
                      for c, s in circle] for r, z, _, exposure in (start, end)]
            self.strip(*loops, end[2])
        if cap:
            self.face([v[0] for v in loops[1]], end[2], end[3])

    def plug(self, x, y, z, r, coat=BRONZE, notch=True):
        """Countersunk washer, bright outside facet and an iron keyway."""
        self.spin(x, y, ((r, z, INK, .48), (.93*r, z+.23*r, INK, .78),
                         (.76*r, z+.39*r, coat, 1.12), (.66*r, z+.42*r, coat, .89)),
                  8)
        if notch:
            self.plate(x, y, z+.43*r, 1.006*r, .199*r, .08*r, INK, turn=.333, rear=False)


def roof(m: Coach):
    """A rolled sheet with a rain return. Keep the beacon above clear and
    the brow low enough to see the yard gate from the standing position.
    """
    m.mount((0, 0, -2.111), tilt=-pi/2)
    m.mould(0, 0, 2.788, 2.872, 2.551, .193, .182, .062, OXBLOOD,
            rim=BRONZE, steps=4, roll=3, rear=True)
    m.mould(0, 0, 2.809, 2.518, 2.301, .035, .138, .013, TEAL, rim=INK)
    # A pair of inset ventilators set off the central clasp.
    for side in (-1, 1):
        x = .827 * side
        m.mould(x, -.09, 2.848, .569, 1.698, .056, .113, .036, IRON, rim=SALT)
        m.mould(x, -.09, 2.853, .462, 1.525, .017, .052, .008, INK,
                rim=BRONZE, ao=.63)
        for i in range(7):
            m.louvre(x, -.722 + .209*i, 2.85, .411, .151, .045)
        for inset in (.484, 1.167):
            m.plate(side*inset, -.086, 2.82, .043, 1.831, .038, BRONZE,
                    .012, .011, rim=GILT, rear=False)
    m.mould(0, -.239, 2.844, .686, 1.384, .042, .174, .033, IRON,
            rim=TEAL, steps=3)
    m.spin(0, -.311, ((.276, 2.839, INK, .49), (.267, 2.868, BRONZE, .77),
                      (.239, 2.88, GILT, 1.18), (.224, 2.872, SALT, .81),
                      (.197, 2.872, INK, .62), (.186, 2.885, OXBLOOD, .95)))
    m.plate(0, -.311, 2.902, .213, .22, .062, BRONZE, .021, .028,
            turn=pi/4, rim=IVORY, rear=False)
    m.stud(0, -.311, 2.933, .059, IRON, 8)
    # The signal sphere is live on the base cart. Meet the underside at
    # 3.09 metres, so the lamp stays clear of the turned retaining ring.
    m.spin(0, .489, ((.272, 2.802, INK, .56), (.257, 2.868, TEAL, .88),
                     (.228, 2.885, BRONZE, 1.16), (.141, 2.886, INK, .61),
                     (.117, 3.018, IRON, .94), (.197, 3.061, BRONZE, .93),
                     (.193, 3.09, GILT, .87)), 12)


def badge(m: Coach):
    """The conductor's winged bell. The pin is a separate bronze casting."""
    m.spin(0, 2.351, ((.171, -.721, INK, .58), (.161, -.689, BRONZE, .92),
                      (.148, -.68, GILT, 1.17), (.139, -.693, IRON, .77),
                      (.119, -.69, INK, .53), (.111, -.679, TEAL, .92)), 20)
    m.plate(0, 2.369, -.667, .112, .101, .034, GILT, .012, .026, rim=IVORY, rear=False)
    m.plate(0, 2.318, -.663, .148, .035, .032, GILT, .009, .012, rim=IVORY, rear=False)
    m.stud(0, 2.291, -.676, .018, BRONZE, 8)
    for s in (-1, 1):
        for i in range(3):
            # Shortening each feather makes the mark readable at a distance.
            xc = s * (.32 - .028*i)
            m.plate(xc, 2.435 - .059*i, -.702, .338 - .055*i, .044, .063, GILT,
                    .011, rim=IVORY, turn=s*.194, rear=False)


def bulkhead(m: Coach):
    """The rear of the cab, a little under four metres from the rider.
    Hinges seat in the original trim. The vents keep their old spacing.
    """
    m.mount((0, 0, 0))
    m.mould(0, 1.901, -.742, 1.127, 1.367, .195, .165, .045,
            IRON, rim=BRONZE, steps=3)
    m.mould(0, 2.369, -.717, 1.013, .341, .041, .116, .021, TEAL,
            rim=INK)
    m.plate(0, 1.786, -.731, .847, .827, .033, INK, .014, .048, rim=SALT, rear=False)
    for i in range(6):
        m.louvre(0, 1.435+i*.1405, -.706, .796, .099, .054)
    badge(m)
    for s in (-1, 1):
        x = s*.868
        m.mould(x, 1.848, -.804, .596, 1.48, .182, .103, .051,
                OXBLOOD, rim=IRON, steps=3, roll=3)
        m.mould(x, 1.972, -.757, .454, 1.101, .071, .133, .028, TEAL,
                rim=BRONZE, steps=3)
        # Tilted ceramic scales along the twin instrument guards.
        m.mould(x, 2.113, -.733, .312, .681, .035, .12, .016, GLASS,
                rim=SALT, steps=3, ao=.87)
        for k in range(4):
            m.plate(x, 2.304-.127*k, -.719, .185, .043, .04,
                    IVORY if k == 0 else BRONZE, .013, .013,
                    turn=s*.21, rim=GILT, rear=False)
        m.plug(x, 1.588, -.761, .094)
        m.mould(1.258*s, 1.87, -.924, .205, 1.584, .227, .083, .043,
                OXBLOOD, rim=IRON)
        for y in (1.964, 2.492):
            m.stud(1.258*s, y, -.926, .046, BRONZE, 6)


def cab(m: Coach):
    """An inset ribbon of cab glazing with a bronze door pillar, rubber
    channels, brass grab and a swept front edge. Lamps and slit stay live.
    """
    for s in (-1, 1):
        m.mount((0, 0, -2.15), s*pi/2)
        # The side flashings just cover the old rectangular copper seams.
        m.mould(0, 1.904, 1.35, 2.228, 1.546, .087, .129, .043,
                OXBLOOD, rim=IRON, steps=3)
        m.mould(.022*s, 2.347, 1.396, 2.191, .572, .089, .124, .045,
                INK, rim=BRONZE, steps=3)
        for k, centre in enumerate((-.603, .413)):
            m.mould(s*centre, 2.352, 1.412, (.684, 1.177)[k], .407,
                    .031, .087, .017, GLASS, rim=SALT, steps=3)
        m.mould(-s*.181, 2.345, 1.425, .112, .541, .065,
                .041, .023, TEAL, rim=BRONZE)
        m.mould(-s*.547, 1.678, 1.37, .961, .76, .053, .078,
                .027, OXBLOOD, rim=INK)
        m.mould(s*.488, 1.699, 1.358, .921, .627, .031, .087,
                .019, IRON, rim=TEAL)
        for i in range(4):
            m.louvre(s*.491, 1.511 + i*.132, 1.351, .793, .109, .041)
        # A two-piece forged handle with actual space below the grip.
        for u in (-1, 1):
            m.plate(-s*.641+.157*u, 1.877, 1.393, .091, .117, .075,
                    IRON, .016, .028, rim=SALT, rear=False)
        m.mould(-s*.641, 1.878, 1.446, .43, .073, .046, .03, .022,
                BRONZE, rim=GILT, rear=True)
        for u in (-1, 1):
            m.stud(-s*.547+.352*u, 1.425, 1.368, .034, BRONZE, 6)
        m.plate(.01*s, 1.21, 1.372, 2.33, .178, .077, TEAL, .032, .031, rim=BRONZE)
    m.mount((0, 0, -3.3), pi)
    # Frame the slit with a half-round sun visor, leaving the centre clean.
    m.mould(0, 2.505, .127, 2.5, .197, .168, .089, .059, OXBLOOD,
            rim=BRONZE, steps=3)
    m.mould(0, 1.796, .069, 2.497, .399, .109, .125, .038, TEAL,
            rim=IRON, steps=3)
    for i in range(3):
        m.louvre(0, 1.689 + i*.104, .066, 1.387, .083, .064)
    for s in (-1, 1):
        m.mould(s*1.13, 2.222, .08, .282, .561, .123, .093, .059,
                IRON, rim=BRONZE)
        m.spin(s*.952, 1.347, ((.277, -.038, INK, .58), (.263, .102, IRON, .91),
                               (.249, .114, BRONZE, 1.16), (.23, .109, GILT, .93),
                               (.222, -.012, INK, .64)), count=14, cap=False)


def case(m: Coach):
    """Bright edge of the recorder around the existing cyan glass. All
    recessed strips are outside its bounds. The four ties and knurled
    screws follow the old strap pitch and leave room for the rear lock.
    """
    m.mount((0, 0, 1.1), tilt=-pi/2)
    for s in (-1, 1):
        # The green lip follows the case. The polished rim lives only at
        # the lift side, to avoid a solid block of metal reflecting the sun.
        m.mould(s*.463, 0, 2.145, .557, 2.666, .174, .124, .044,
                TEAL, rim=IRON, steps=3, roll=3)
        m.mould(s*.228, 0, 2.195, .076, 2.218, .087, .034, .029,
                BRONZE, rim=GILT, steps=3)
        m.mould(s*.637, 0, 2.177, .086, 2.456, .055, .034, .023,
                BRONZE, rim=SALT)
        m.mould(s*.431, .037, 2.15, .273, 2.259, .034, .121, .022,
                GLASS, rim=INK, steps=3)
        for i in range(4):
            y = .877 - .603*i
            m.mould(s*.445, y, 2.18, .338, .166, .043, .053, .022,
                    LEATHER, rim=BRONZE)
            m.plug(s*.434, y, 2.178, .049, SALT)
        for y in (.574, -.028, -.632):
            for i in range(2):
                m.plate(s*.428, y+.119*i-.059, 2.157, .175, .053, .023,
                        GLAZE, .011, .016, turn=-s*.26, rim=TEAL, rear=False)
    for i in (-1, 1):
        m.mould(0, i*1.148, 2.18, .591, .141, .074, .062,
                .036, TEAL, rim=BRONZE, steps=3)
        m.plate(0, i*1.143, 2.184, .303, .049, .018, IVORY,
                .006, .012, rim=GILT, rear=False)
    # The twin launch cleats are just forward of the tail lip. Round their
    # brass castings, adding a dark throat and a shallow central keeper.
    for s in (-1, 1):
        m.mould(s*.493, -1.302, 2.282, .175, .248, .178, .066, .047,
                BRONZE, rim=GILT, steps=3)
        m.plug(s*.493, -1.302, 2.281, .052, IRON)


def receiver(m: Coach):
    """Scalloped receiver below the pin bank. The seal fits the inner
    shoulder with a 10 mm gap, including when the six pins reset.
    """
    m.mount((0, 0, 0))
    m.mould(0, 1.389, 2.387, 1.337, .619, .117, .139, .04,
            OXBLOOD, rim=IRON, steps=3)
    m.spin(0, 1.462, ((.322, 2.38, IRON, .61), (.304, 2.422, TEAL, .93),
                      (.287, 2.434, SALT, 1.14), (.267, 2.43, BRONZE, .91),
                      (.25, 2.4, INK, .66)), count=20)
    m.mould(0, 1.894, 2.466, 1.383, .376, .146, .091, .029,
            TEAL, rim=BRONZE, steps=3)
    for s in (-1, 1):
        m.mould(s*.539, 1.393, 2.421, .151, .496, .073, .062,
                .03, LEATHER, rim=BRONZE)
        for y in (1.235, 1.543):
            m.plug(s*.539, y, 2.42, .044, SALT, False)
        m.plate(s*.641, 1.882, 2.472, .07, .261, .054,
                BRONZE, .016, .027, rim=GILT, rear=False)


def rail(m: Coach):
    """Ribbed rocker panels appear close to the camera on both approaches.
    Bolt the rolled burgundy and bronze plates through the old uprights.
    """
    for s in (-1, 1):
        m.mount((0, 0, 1.15), s*pi/2)
        m.mould(0, 1.348, 1.331, 4.222, .65, .108, .103, .031,
                OXBLOOD, rim=IRON, steps=3)
        m.mould(0, 1.59, 1.355, 4.16, .086, .05, .037, .017,
                BRONZE, rim=GILT)
        m.plate(0, 1.102, 1.337, 4.158, .041, .037, BRONZE,
                .01, .013, rim=IVORY, rear=False)
        for k in range(3):
            x = (k-1)*1.364
            m.mould(x, 1.341, 1.349, 1.207, .292, .036,
                    .118, .022, TEAL, rim=BRONZE)
            m.plate(x, 1.344, 1.353, .971, .065, .031,
                    IRON, .011, .026, rim=SALT, rear=False)
        m.mount((0, 0, 0))
        m.mould(s*1.23, 1.322, 3.265, .219, .678, .119, .091,
                .047, OXBLOOD, rim=BRONZE)
        m.plug(s*1.23, 1.444, 3.264, .068, IRON)
    # The rail's indicator bars live lower than these caps. New edges
    # are seated on the original cast posts instead of the luminous slots.
    m.mount((0, 0, 0), tilt=-pi/2)
    for x in (-1.209, 1.209):
        for z in (-.866, 1.163, 2.438):
            m.plate(x, -z, 1.776, .249, .209, .094, TEAL, .022, .014,
                    rim=BRONZE, rear=False)
            if z > 0:
                m.stud(x, -z, 1.822, .041, SALT, 6)


def over_lamp(points: list[V3], x: float) -> bool:
    """Test the projected triangle against the rectangular lamp aperture.
    The bevel around each aperture is round, so boxes alone are misleading.
    """
    triangle = [(u-x, v-1.35) for (u, v, _) in points]
    for axis in (0, 1):
        span = [p[axis] for p in triangle]
        limit = (.171, .111)[axis]
        if min(span) > limit or max(span) < -limit:
            return False
    for i, (u, v) in enumerate(triangle):
        a, b = triangle[i-1]
        dx, dy = v-b, a-u
        limit = abs(dx)*.171 + abs(dy)*.111
        dots = [dx*p + dy*q for p, q in triangle]
        if min(dots) > limit or max(dots) < -limit:
            return False
    return True


def clearance(m: Coach):
    """Test conservative triangle boxes against the paths of active parts."""
    if any(abs(x) > 1.46 or y < .86 or y > 3.09 or z < -3.49 or z > 3.30
           for x, y, z in m.points):
        raise ValueError("Carriage exceeds the envelope")
    clear = {
        "recorder": ((-.181, 2.086, .048), (.181, 2.242, 2.152)),
        "six pins": ((-.55, 1.8, 2.474), (.55, 1.981, 2.63)),
        "step": ((-1.066, 1.039, 3.051), (1.066, 1.107, 3.129)),
        "slit": ((-.957, 2.105, -3.365), (.957, 2.295, -3.292)),
    }
    for s in (-1, 1):
        x = s*1.23
        clear[f"side slots {s}"] = ((x-.054, 1.676, -.813), (x+.054, 1.727, 3.13))
    for i in range(0, len(m.indices), 3):
        points = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = points
        unit(cross(sub(c, a), sub(b, a)))
        extents = [(min(coords), max(coords)) for coords in zip(*points)]
        for label, (lo, hi) in clear.items():
            if all(u < r and v > l for (u, v), l, r in zip(extents, lo, hi)):
                raise ValueError(f"Carriage crosses {label} at {points}")
        # A round socket and two headlamps have non-rectangular bezels.
        (x0, x1), (y0, y1), (z0, z1) = extents
        if z1 > 2.446 and z0 < 2.62 and x0 < .239 and x1 > -.239:
            if y0 < 1.7 and y1 > 1.224:
                raise ValueError("The stamp is covered")
        if z0 < -3.28 and y1 > 1.23 and y0 < 1.47:
            if any(over_lamp(points, x) for x in (-.95, .95)):
                raise ValueError("The headlights are covered")


def build() -> Coach:
    m = Coach()
    for part in (roof, bulkhead, cab, case, receiver, rail):
        part(m)
    clearance(m)
    return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check the baked mesh without writing")
    args = parser.parse_args()
    m = build()
    data = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"SpanCar: {len(m.points)} vertices, {triangles} triangles, {len(data)/1024:.1f} KiB")
    if triangles > 12_000 or len(data) > 690_000:
        raise ValueError("Carriage detail budget exceeded")
    path = ROOT / "SpanCar.tres"
    if not path.exists() or path.read_bytes() != data:
        if args.check:
            raise SystemExit("SpanCar.tres differs from its source, run span_car.py")
        path.write_bytes(data)
    print("SPAN_CAR_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

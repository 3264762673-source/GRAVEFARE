"""Bake the Grey Line station ironwork for Godot 4.7 Compatibility.

Run from the project root with Python 3.9+ (no packages).

    python3 tools/field/line_fittings.py
    python3 tools/field/line_fittings.py --check

Each fitting is an opaque, static, non-colliding one-surface mesh. All
coordinates are metres in its parent scene. The UV channel stores an
enamel index and a crease occlusion factor. The shader adds light and
age in world space. Keep this authoring tool out of game packs.
"""

from __future__ import annotations

import argparse
import base64
from math import cos, hypot, pi, sin, sqrt
from pathlib import Path
import struct


ROOT = Path(__file__).resolve().parents[2] / "assets/client/greyline/fittings"
# Godot ArrayMesh v2, xyz + oct normal/tangent, UV, uint16 index.
FORMAT = 0x800001017
INK, IRON, TEAL, BRONZE, SALT, GILT, GLAZE, GLASS = range(8)
V2 = tuple[float, float]
V3 = tuple[float, float, float]
Frame = tuple[V3, V3, V3]


def sub(a: V3, b: V3) -> V3:
    return a[0] - b[0], a[1] - b[1], a[2] - b[2]


def cross(a: V3, b: V3) -> V3:
    x, y, z = a
    u, v, w = b
    return y * w - z * v, z * u - x * w, x * v - y * u


def unit(v: V3) -> V3:
    r = sqrt(sum(x * x for x in v))
    if r < 1e-7:
        raise ValueError(f"Degenerate face near {v}")
    return v[0] / r, v[1] / r, v[2] / r


def octahedral(v: V3) -> tuple[int, int]:
    length = sum(abs(x) for x in v)
    x, y, z = (q / length for q in v)
    if z < 0:
        x, y = ((1 - abs(y)) * (1 if x >= 0 else -1),
                (1 - abs(x)) * (1 if y >= 0 else -1))
    return round((1 + x) * 32767.5), round((1 + y) * 32767.5)


def packet(data: bytes) -> str:
    return base64.b64encode(data).decode("ascii")


class Mesh:
    def __init__(self):
        self.points: list[V3] = []
        self.bases = bytearray()
        self.attributes = bytearray()
        self.indices: list[int] = []
        self.origin: V3 = (0, 0, 0)
        self.frame: Frame = ((1, 0, 0), (0, 1, 0), (0, 0, 1))

    def mount(self, point: V3, yaw: float = 0.0, tilt: float = 0.0):
        """Local positive Z is the face seen by the approaching passenger."""
        self.origin = point
        c, s = cos(yaw), sin(yaw)
        u, v = cos(tilt), sin(tilt)
        self.frame = ((c, 0, -s), (s * v, u, c * v), (s * u, -v, c * u))

    def world(self, point: V3) -> V3:
        x, y, z = point
        i, j, k = self.frame
        ox, oy, oz = self.origin
        return (ox + i[0] * x + j[0] * y + k[0] * z,
                oy + i[1] * x + j[1] * y + k[1] * z,
                oz + i[2] * x + j[2] * y + k[2] * z)

    def face(self, points: list[V3], enamel: int, occlusion=1.0):
        """Convex polygons arrive counter-clockwise viewed from outside."""
        vertices = list(map(self.world, points))
        start = len(self.points)
        tangent = unit(sub(vertices[1], vertices[0]))
        normal = unit(cross(tangent, sub(vertices[-1], vertices[0])))
        nx, ny = octahedral(normal)
        tx, ty = octahedral(tangent)
        basis = struct.pack("<HHHH", nx, ny, tx, 32768 + ty // 2)
        if isinstance(occlusion, (float, int)):
            occlusion = [occlusion] * len(vertices)
        assert len(vertices) == len(occlusion)
        for p, ao in zip(vertices, occlusion):
            self.points.append(p)
            self.bases += basis
            self.attributes += struct.pack("<ff", enamel, ao)
        for index in range(1, len(vertices) - 1):
            tri = unit(cross(sub(vertices[index], vertices[0]), sub(vertices[index + 1], vertices[0])))
            if sum(x * y for x, y in zip(tri, normal)) < 0.999:
                raise ValueError(f"Non-planar or non-convex polygon at {vertices[0]}")
            # Clockwise front faces in Godot.
            self.indices.extend((start, start + index + 1, start + index))

    def band(self, back: list[V3], front: list[V3], enamel: int, back_ao=0.67, front_ao=1.0):
        for i in range(len(back)):
            self.face([back[i - 1], back[i], front[i], front[i - 1]], enamel,
                      (back_ao, back_ao, front_ao, front_ao))

    def plate(self, x: float, y: float, z: float, width: float, height: float,
              depth: float, enamel: int, bevel=0.0, clip=0.0, *, turn=0.0,
              rim=None, rear=True, ao=1.0):
        """Front chamfer for pieces fixed to masonry, ribs and iron plates."""
        c, s = cos(turn), sin(turn)

        def layer(at, inset):
            a, b = width / 2 - inset, height / 2 - inset
            assert min(a, b) > 0 and inset < depth
            if clip > 0:
                e = min(clip, a * 0.73, b * 0.73)
                outline = [(-a + e, -b), (a - e, -b), (a, -b + e), (a, b - e),
                           (a - e, b), (-a + e, b), (-a, b - e), (-a, -b + e)]
            else:
                outline = [(-a, -b), (a, -b), (a, b), (-a, b)]
            return [(x + c * u - s * v, y + s * u + c * v, z + at) for u, v in outline]

        back = layer(-depth / 2, 0)
        front = layer(depth / 2 - bevel, 0)
        self.band(back, front, enamel, ao * 0.61, ao)
        if rear:
            self.face(back[::-1], enamel, ao * 0.78)
        if bevel:
            cap = layer(depth / 2, bevel)
            self.band(front, cap, enamel if rim is None else rim, ao, 1.0)
            front = cap
        self.face(front, enamel, ao)

    def stud(self, x: float, y: float, z: float, radius: float, enamel=GILT, sides=6):
        """Tapered stud seated flush in the front face."""
        axis = [(cos(pi * (2 * i + 1) / sides), sin(pi * (2 * i + 1) / sides))
                for i in range(sides)]
        base = [(x + radius * c, y + radius * s, z) for c, s in axis]
        cap = [(x + radius * c * 0.65, y + radius * s * 0.65, z + radius * 0.68) for c, s in axis]
        self.band(base, cap, enamel, 0.38, 1.0)
        self.face(cap, enamel)

    def trace(self, points: list[V2], z: float, width: float, depth: float, enamel: int,
              lip=None, rear=True):
        """Extrude a continuous channel along a polyline in the wall plane."""
        halves = []
        for i, (x, y) in enumerate(points):
            a = points[max(i - 1, 0)]
            b = points[min(i + 1, len(points) - 1)]
            k = 0.5 * width / hypot(a[0] - b[0], a[1] - b[1])
            dx, dy = k * (a[1] - b[1]), k * (b[0] - a[0])
            lo, hi = z - depth / 2, z + depth / 2
            # CCW when viewed along the course from the finish.
            halves.append([(x - dx, y - dy, lo), (x + dx, y + dy, lo),
                           (x + dx, y + dy, hi), (x - dx, y - dy, hi)])
        self.face(halves[0][::-1], enamel)
        self.face(halves[-1], enamel)
        for a, b in zip(halves, halves[1:]):
            self.face([a[3], a[0], b[0], b[3]], enamel, 0.70)
            self.face([a[1], a[2], b[2], b[1]], enamel)
            if rear:
                self.face([a[0], a[1], b[1], b[0]], enamel, 0.66)
            self.face([a[2], a[3], b[3], b[2]], lip if lip is not None else enamel)

    def arc(self, x: float, y: float, z: float, rx: float, ry: float,
            start: float, end: float, width: float, depth: float, enamel: int,
            lip=None, steps=8, rear=True):
        path = []
        for i in range(steps + 1):
            angle = (start + (end - start) * (i / steps)) * pi / 180
            path.append((x + rx * cos(angle), y + ry * sin(angle)))
        self.trace(path, z, width, depth, enamel, lip, rear)

    def text(self) -> str:
        n = len(self.points)
        assert 0 < n < 65535 and len(self.bases) == n * 8 and len(self.attributes) == n * 8
        assert len(self.indices) % 3 == 0 and max(self.indices) < n
        positions = b"".join(struct.pack("<fff", *p) for p in self.points)
        index_data = struct.pack(f"<{len(self.indices)}H", *self.indices)
        ranges = [(min(axis) - 0.002, max(axis) + 0.002) for axis in zip(*self.points)]
        limits = [a for a, b in ranges] + [b - a for a, b in ranges]
        bounds = ", ".join(f"{x:.6f}" for x in limits)
        return f'''[gd_resource type="ArrayMesh" format=4]

[resource]
_surfaces = [{{
"aabb": AABB({bounds}),
"attribute_data": PackedByteArray("{packet(self.attributes)}"),
"format": {FORMAT},
"index_count": {len(self.indices)},
"index_data": PackedByteArray("{packet(index_data)}"),
"primitive": 3,
"uv_scale": Vector4(0, 0, 0, 0),
"vertex_count": {n},
"vertex_data": PackedByteArray("{packet(positions + self.bases)}")
}}]
'''


def sorting_office() -> Mesh:
    """A postmark fanlight above both clearances, paired hoppers and drains."""
    m = Mesh()
    for z, yaw in ((56.36, 0), (31.64, pi)):
        m.mount((-10, 0, z), yaw)
        # Above the existing sodium strip. The lowest point is above the
        # lintel so the passage keeps its original clearance and light.
        m.plate(0, 4.037, .218, 4.39, .702, .158, INK, .029, .12, rear=False)
        m.arc(0, 3.774, .383, 2.108, .649, 0, 180, .156, .186, TEAL, GILT, 14)
        m.arc(0, 3.761, .372, 1.543, .398, 0, 180, .058, .161, IRON, SALT, 10)
        m.plate(0, 3.752, .387, 4.492, .117, .184, BRONZE, .036, rim=GILT)
        for k in (-1, 1):
            for dx, dy in ((1.858, .281), (1.31, .529), (.729, .595)):
                m.trace([(k * dx * .38, 3.785), (k * dx, 3.774 + dy)],
                        .365, .081, .124, IRON, BRONZE)
            # A folded ventilator hood and sill protect the existing slats.
            x = k * 3.829
            m.plate(x, 3.772, .136, 2.11, .147, .447, TEAL, .046, rim=SALT)
            m.plate(x, 1.429, .112, 2.019, .172, .333, TEAL, .04, rim=BRONZE)
            for w in (-.836, .836):
                m.plate(x + w, 2.63, .097, .101, 2.33, .178, BRONZE, .025, rim=GILT)
            for h in (1.815, 2.557, 3.308):
                m.plate(x, h, .101, 1.839, .084, .123, IRON, .021, rim=SALT)
            m.plate(x, .824, .038, 1.742, .57, .143, INK, .052, .127)
            m.plate(x, .823, .116, 1.612, .421, .076, TEAL, .032, .099, rim=BRONZE)
            for w in (-.626, .626):
                m.stud(x + w, .828, .154, .069)

            # An iron shoe picks up each side of the arch.
            x = k * 2.368
            m.plate(x, 3.586, .206, .611, .848, .31, TEAL, .082, .163, rim=BRONZE)
            m.plate(x, 3.279, .20, .572, .131, .449, BRONZE, .029, rim=GILT)
            m.trace([(x, 3.79), (k * 2.649, 4.182), (k * 3.141, 4.324)],
                    .227, .174, .203, BRONZE, SALT)
            m.stud(x, 3.628, .361, .157, GILT, 8)
            for s in (-1, 1):
                m.plate(x + s * .162, 2.119, .139, .064, 2.336, .078, IRON, .017)
            m.plate(x, .914, .124, .637, .128, .355, BRONZE, .029, rim=GILT)
            # A strapped drain, set back inside the masonry corner.
            x = k * 5.339
            m.trace([(x, .141), (x, 3.67), (k * 5.21, 3.929), (k * 5.21, 4.435)],
                    .042, .249, .291, IRON, SALT)
            for y in (.381, 1.785, 3.433):
                m.plate(x, y, .041, .478, .166, .424, TEAL, .031, rim=GILT)
            m.plate(k * 5.21, 4.273, .115, .569, .308, .461, TEAL, .08, .107)
        m.plate(0, 4.08, .448, .539, .622, .137, BRONZE, .048, .125,
                turn=pi / 4, rim=GILT)
        m.stud(0, 4.077, .517, .197, GLAZE, 8)
        m.plate(0, 4.519, .365, 12.448, .188, .163, TEAL, .049, rim=SALT)

    # Raised, ribbed side panels break up the long masonry stretch without
    # projecting into the tracks or narrowing either firing slit.
    m.mount((-4.621, 0, 44), pi * .5)
    for x, half in ((-9.017, 1.741), (0, 1.644), (9.017, 1.741)):
        m.plate(x, 2.148, -.043, 2 * half, 3.342, .155, INK, .048, .219, rear=False)
        m.plate(x, 2.149, .046, 2 * half - .183, 3.123, .116,
                TEAL, .051, .215, rear=False, rim=IRON)
        m.plate(x, 2.149, .112, 2 * half - .513, 2.772, .063,
                IRON, .022, .407, rear=False, ao=.93)
        for k in (-1, 1):
            m.trace([(x + k * (half - .266), .929), (x + k * .54, 1.827),
                     (x + k * .54, 3.286)], .174, .137, .129, IRON, SALT)
            m.stud(x + k * .54, 1.956, .239, .074, GILT, sides=5)
            for y in (.818, 3.47):
                m.stud(x + k * (half - .295), y, .105, .071)
        # Air from the gallery passes through a protected wired transom.
        # Use small slats in place of a bright, target-like signal.
        m.trace([(x - .54, 2.85), (x - .289, 3.071), (x + .289, 3.071),
                 (x + .54, 2.85)], .171, .086, .131, TEAL, GILT)
        m.plate(x, 2.524, .163, .735, .851, .111, TEAL, .046, .088, rim=BRONZE, rear=False)
        m.plate(x, 2.524, .209, .566, .681, .073, GLASS, .029, rim=SALT, rear=False)
        for h in (2.353, 2.525, 2.697):
            m.plate(x, h, .249, .534, .058, .069, IRON)
        m.plate(x, 1.138, .14, .657, .763, .146, INK, .041, .139, rim=BRONZE)
        for y in (.971, 1.133, 1.295):
            m.plate(x, y, .215, .451, .072, .065, BRONZE, .021)
    for x in (-4.5, 4.5):
        m.arc(x, 3.502, .134, 2.036, .672, 0, 180, .161, .247, TEAL, BRONZE)
        m.plate(x, 3.746, .134, 1.934, .171, .151, IRON, .053, rim=SALT)
        for s in (-1, 1):
            m.plate(x + s * 1.654, 2.061, .041, .215, 1.989, .236,
                    TEAL, .064, rim=BRONZE)
            m.plate(x + s * 1.827, 3.273, .205, .429, .522, .223,
                    IRON, .048, .107, rim=SALT)
            m.stud(x + s * 1.827, 3.273, .317, .109)
    return m


def truss() -> Mesh:
    """One undercarriage of a high voltage bridge, instanced four times."""
    m = Mesh()
    for s in (-1, 1):
        # Split the original open web into arched bays with a cast haunch
        # at each lamp. The middle loop stays open above the lift.
        for x, y, run, rise in ((6, 12.09, 6, .09), (12, 11.71, 6, .38),
                                (18, 11.3, 6, .41), (23, 10.1, 5, 1.2),
                                (27, 8.01, 4, 2.09)):
            # Adjacent castings lap behind the plate, never in its plane.
            setting = .497 + s * (.022 if x in (12, 23) else -.022)
            m.trace([(s * (x - run * a), y + a * rise + .11 +
                      (13.89 - y - rise * .5) * sin(a * pi) ** .62)
                     for a in (0., .078, .267, .5, .733, .922, 1.)],
                    setting, .191, .398, TEAL, BRONZE)
            m.plate(s * x, y + .085, .659, .783, 1.027, .306, IRON, .094, .152, rim=SALT)
            m.stud(s * x, y + .14, .812, .208, sides=5)
            m.plate(s * x, 14.147, .73, .821, .49, .392, BRONZE)
            if x <= 18:
                m.plate(s * x, y - .457, .603, 2.413, .239, .287,
                        IRON, .067, rim=BRONZE)
                for dx in (-.691, .691):
                    m.plate(s * x + dx, y - .677, 0, .097, .291, 1.123, IRON)
        m.trace([(s * 29.53, 8.496), (s * 28.077, 9.781), (s * 27.07, 11.354),
                 (s * 26.94, 14.164)], .739, .489, .716, IRON, SALT)
        m.trace([(s * 29.777, 9.253), (s * 29.661, 10.758), (s * 28.769, 12.373),
                 (s * 27.124, 13.513)], .739, .319, .603, TEAL, BRONZE)
    m.plate(0, 11.644, .889, 2.461, .681, .317, TEAL, .082, .162, rim=SALT)
    m.plate(0, 11.656, 1.038, 1.874, .21, .088, BRONZE, .043, rim=GILT)
    m.plate(0, 13.077, .77, 1.205, 1.205, .306, BRONZE, .11, .213,
            turn=pi / 4, rim=GILT)
    m.stud(0, 13.077, .923, .422, GLASS, 8)
    return m


def coping() -> Mesh:
    """Reinforced parapet and water grilles on the octagonal courtyard well."""
    m = Mesh()
    for start, stop in ((-13.944, .783), (5.216, 7.952)):
        x = (start + stop) * .5
        m.plate(x, 4.98, 22.339, stop - start, .097, .624, IRON, .033, rim=SALT)
        m.plate(x, 4.266, 22.434, stop - start, .128, .214, TEAL, .029, rim=BRONZE)
        m.plate(x, 4.079, 22.439, stop - start, .095, .229, INK, .039)
    # Leave the amber lights open. The new cast ribs wrap the letters like
    # a blind arcade. Their upper edge sits below the line of fire.
    for i in range(20):
        x = -13.645 + i * .84 if i < 17 else 5.698 + (i - 17) * .84
        m.plate(x + .398, 4.539, 22.473, .147, .798, .255, TEAL, .051, rim=BRONZE)
        m.stud(x + .398, 4.392, 22.601, .058)
        if i < 17:
            m.trace([(x - .261, 4.712), (x - .134, 4.407),
                     (x, 4.351), (x + .134, 4.407), (x + .261, 4.712)],
                    22.573, .044, .079, IRON, BRONZE)
            m.stud(x, 4.619, 22.638, .055, GILT)
        else:
            m.plate(x, 4.561, 22.451, .602, .375, .151, IRON, .037, .071, rim=BRONZE)
            m.stud(x, 4.573, 22.527, .082)
    for x in (.602, 5.394):
        m.plate(x, 4.525, 22.418, .34, 1.02, .554, TEAL, .072, .088, rim=SALT)
        m.plate(x, 4.582, 22.698, .149, .666, .078, BRONZE, .04, rim=GILT)

    for i in range(8):
        a = i * pi / 4
        m.mount((2 + 2.853 * sin(a), 0, 4 + 2.853 * cos(a)), a)
        # The old brick is visible between the low collars.
        m.plate(0, .187, -.019, 2.198, .16, .199, IRON, .039, rim=SALT)
        m.plate(0, .495, -.014, .946, .581, .117, TEAL, .036, .103, rim=BRONZE)
        m.plate(0, .491, .045, .799, .426, .071, INK, .023, rear=False)
        for x in (-.224, -.075, .075, .224):
            m.plate(x, .489, .079, .076, .406, .079, BRONZE, .025, rim=GILT)
        for s in (-1, 1):
            x = s * .85
            m.plate(x, .493, .018, .168, .628, .137, IRON, .044, rim=BRONZE)
            m.stud(x, .658, .087, .057)

        # The upper basin projects beyond the stem. Carry it on four
        # curved castings so the wheel has a convincing seat.
        if i % 2 == 0:
            m.mount((2, 0, 4), a)
            m.plate(0, 2.944, .986, 1.898, .229, .145, TEAL, .043, rim=BRONZE)
            for x in (-.62, .62):
                m.plate(x, 2.939, 1.067, .124, .341, .089, BRONZE, .024)
            m.mount((2, 0, 4), a + pi / 2)
            m.trace([(-.486, 2.136), (-.582, 2.514), (-.694, 2.628),
                     (-.953, 2.79)], 0, .131, .205, BRONZE, GILT)
    return m


def arcade() -> Mesh:
    """Retaining wall, cross girders and iron galleries on the west platform."""
    m = Mesh()
    posts = (-20, -12, -4, 2, 12, 21)
    m.mount((-13.674, 0, 0), .5 * pi)
    for z0, z1 in zip(posts, posts[1:]):
        span = (z1 - z0) * .5
        mid = -.5 * (z1 + z0)
        m.arc(mid, 6.876, -.103, span - .233, 1.573, 0, 180,
              .194, .341, IRON, BRONZE, 10)
        m.plate(mid, 8.437, -.018, .572, .518, .375, TEAL, .075, .082, rim=GILT)
        m.stud(mid, 8.4, .17, .122)
        for s in (-1, 1):
            # A short dropper from the gutter to the curved spring.
            m.plate(mid + s * (span - .233) * .763, 8.269, -.076,
                    .139, .802, .246, TEAL, .031, rim=SALT)
    for z in posts:
        m.mount((-13.68, 0, z), .5 * pi)
        for s in (-1, 1):
            m.plate(s * .405, 6.248, -.093, .129, 3.5, .128,
                    TEAL, .039, rim=BRONZE)
        m.plate(0, 6.97, -.032, .524, .535, .191, TEAL,
                .051, .147, turn=pi / 4, rim=BRONZE)
        m.stud(0, 6.97, .064, .135)
        m.plate(0, 4.826, -.055, 1.01, .297, .263, IRON, .053, rim=GILT)
        # Keep these below the soffit, high above the playable walkway.
        m.mount((-17.924, 0, z))
        m.plate(0, 8.473, 0, 7.472, .387, .324, TEAL, .076, rim=SALT)
        m.arc(0, 7.112, 0, 3.257, 1.179, 0, 180, .171, .294, IRON, BRONZE, 8)
        for s in (-1, 1):
            m.plate(s * 3.24, 7.16, 0, .558, .402, .412, TEAL, .062, rim=GILT)
        m.plate(0, 8.149, 0, .745, .262, .439, BRONZE, .061, rim=GILT)
    # Low vents stop before the landing and the four-metre ramp. Only the
    # upper gutter continues along that stretch of wall.
    m.mount((-13.988, 0, 0), pi * .5)
    m.plate(-2.027, 3.857, .022, 39.941, .254, .122, TEAL, .042, rim=BRONZE)
    m.plate(-9.014, .23, .04, 25.71, .289, .154, IRON, .043, rim=SALT)
    for x in (-20, -14, -8, -2, 3.72):
        m.plate(x, 2.022, .034, .166, 3.412, .139, TEAL, .044, rim=BRONZE, rear=False)
        m.plate(x, 3.604, .029, .417, .301, .229, IRON, .044, rim=SALT, rear=False)
    for z in (-1, 5, 11, 17):
        m.mount((-13.984, 0, z), pi * .5)
        m.plate(0, 1.809, .006, 4.107, 2.957, .064, TEAL, .029, .547, rear=False)
        m.plate(0, 1.787, .034, 3.841, 2.646, .05, INK, .019, .499, rear=False)
        m.face([(1.842 * cos(i * pi / 12), 2.212 + 1.175 * sin(i * pi / 12), .062)
                for i in range(13)], INK, .83)
        m.arc(0, 2.258, .068, 1.862, 1.156, 0, 180, .171, .162,
              BRONZE, GILT, 14, rear=False)
        for y in (.735, 1.088, 1.441, 1.794, 2.147, 2.5, 2.853):
            m.plate(0, y, .071, 3.41 if y < 2.6 else 2.86, .149, .093,
                    IRON, .037, rim=SALT, rear=False)
        for s in (-1, 1):
            m.plate(s * 1.78, 1.374, .061, .21, 2.195, .151,
                    TEAL, .037, rim=BRONZE, rear=False)
            m.plate(s * .826, 1.74, .109, .131, 2.733, .113,
                    BRONZE, .039, rim=GILT, rear=False)
    # Rolled edge on the return ramp, kept inside the existing parapet
    # width. There is no extra leg in the passage below the incline.
    m.mount((-10.247, 0, -4), pi * .5)
    m.trace([(x, x * 2 / 7 - .176) for x in (4.386, 13.937)],
            .036, .195, .188, TEAL, GILT)
    for x in (4.674, 6.448, 8.222, 9.996, 11.77, 13.544):
        h = x * 2 / 7 - .182
        m.plate(x, h, .034, .219, .329, .235, IRON, .043, rim=BRONZE, turn=.2783)
        m.stud(x, h, .152, .061)
    m.mount((-10.004, 0, -4), pi * .5)
    m.plate(7.5, .899, .011, 12.934, .145, .126, TEAL, .034, rim=BRONZE)
    return m


def clerestory() -> Mesh:
    """A glazed ventilator sails above each bank of service windows."""
    m = Mesh()
    m.mount((-20.886, 0, 0), pi * .5)
    # Lower doors are a pair of stamped enamel plates on the original
    # blind. The existing glass, lamp and brass horizontals are visible.
    for s in (-1, 1):
        x = .624 * s
        m.plate(x, 5.766, -.009, 1.108, .861, .153, TEAL,
                .057, .113, rim=BRONZE, rear=False)
        m.plate(x, 5.767, .074, .852, .623, .071, IRON,
                .026, rim=GLAZE, rear=False)
        m.stud(x - s * .262, 5.758, .11, .061)
        m.plate(s * 1.39, 7.651, .038, .27, .433, .22,
                TEAL, .062, rim=GILT)
        m.plate(s * 1.401, 4.829, .015, .306, .559, .232,
                IRON, .053, rim=BRONZE)
    m.plate(0, 6.453, .066, 2.687, .087, .196, IRON, .024, rim=SALT)
    m.plate(0, 7.40, .018, 2.661, .142, .169, TEAL, .049, rim=BRONZE)
    # Open fan vents under the two tilted sheaves. Project the diagonal
    # braces from their own bearings rather than a free-standing crest.
    m.mount((-16.477, 0, 0), pi * .5)
    for s in (-1, 1):
        m.trace([(s * 1.837, 11.451), (s * 1.837, 10.467), (s * 1.382, 9.347)],
                -.05, .147, .274, IRON, GILT)
        m.plate(s * 1.291, 10.70, -.091, .988, .142, .146, TEAL, .039)
        m.plate(s * 1.544, 10.978, -.091, .482, .142, .146, TEAL, .039)
        m.plate(s * 1.752, 9.76, .026, .51, .745, .238,
                TEAL, .061, rim=BRONZE)
    m.plate(0, 9.877, -.267, 2.961, .532, .143, GLASS, .059, rim=BRONZE)
    m.plate(0, 9.889, -.153, .145, .951, .235, IRON, .041, rim=SALT)
    return m


def armrest(m: Mesh, center: V3, yaw: float, run: float, rise: float,
            detailed=False):
    """Follow the actual inclined 0.8 m rail without lifting the sightline."""
    m.mount(center, yaw)
    length = hypot(run, rise)
    u, v = run / length, rise / length
    x, y, z = m.frame
    m.frame = (tuple(u * i + v * j for i, j in zip(x, y)),
               tuple(u * j - v * i for i, j in zip(x, y)), z)
    # At a right-angle joint the return sits beneath the main coping.
    lap = .016 if not rise and abs(yaw) == pi * .5 else 0
    m.plate(0, .726 - lap, .022, length - .097, .113, .203, TEAL, .031, rim=GILT)
    m.plate(0, .152 - lap, .018, length - .09, .127, .172, IRON, .034, rim=BRONZE)
    if detailed:
        m.plate(0, -.193, .011, length - .121, .171, .21 if rise else .192, TEAL, .044, rim=SALT)
    count = max(2, round(length / (1.36 if detailed else 1.82)))
    width = (length - .291) / count
    for i in range(count + 1):
        x = (i - count * .5) * width
        m.plate(x, .406 - lap, .067, .127, .765, .157, TEAL, .036, rim=BRONZE)
        m.stud(x, .581, .146, .052, GILT, sides=5)
        if i < count:
            if detailed:
                m.trace([(x + .097, .209), (x + width * .62, .589),
                         (x + width - .095, .589)], .096, .094, .104, IRON, GILT)
                m.plate(x + width * .5, .417, .067, width - .276, .343, .059,
                        GLASS, .025, .068, rim=TEAL, rear=False)
            else:
                m.plate(x + width * .5, .423, .074, width - .442, .271, .047,
                        IRON, .02, rim=GLAZE, rear=False)


def ramp_bearing(m: Mesh, x: float, y: float):
    """Leave the centre open around VoiceStand's matching 124 mm boss.
    At the gallery cutoff the bronze bed remains behind the sleeve.
    """
    m.plate(x, y + .006, .026, .551, .328, .392, BRONZE, .039, .049, rim=GILT)
    for s in (-1, 1):
        m.plate(x + .201*s, y, .216, .095, .188, .045, TEAL, .012, .026,
                rim=GLAZE, rear=False)
        m.stud(x + .201*s, y, .237, .029, BRONZE)
    previous = []
    for radius, z, coat, ao in (
        (.151, .178, IRON, .53), (.151, .229, IRON, .88),
        (.143, .245, BRONZE, .98), (.131, .245, GILT, .96),
        (.126, .239, INK, .63), (.126, .205, TEAL, .72),
    ):
        ring = [(x + radius*cos(k*pi/6), y + radius*sin(k*pi/6), z) for k in range(12)]
        if previous:
            m.band(previous, ring, coat, .78*ao, ao)
        previous = ring


def ledger() -> Mesh:
    """Banked ramp, arch braces and the tower clock's supporting yoke."""
    m = Mesh()
    armrest(m, (4.05, 2.78, 19.5), -pi * .5, 8, -4.44, detailed=True)
    armrest(m, (4.05, 5, 14.25), -pi * .5, 2.5, 0, detailed=True)
    # The rising ironwork rests directly on the posts beneath the ramp.
    m.mount((3.976, 0, 0), -pi * .5)
    for i in range(4):
        x, y = 15.8 + i * 1.97, 4.426 - i * 1.08
        m.plate(x, y * .48, .042, .258, y - .27, .241, TEAL, .053, rim=BRONZE)
        m.plate(x, y * .48, .151, .089, y - .46, .094, GLAZE, .03, rim=SALT)
        m.plate(x, .279, .025, .491, .528, .351, TEAL, .071, .079, rim=BRONZE)
        m.plate(x, .493, .038, .534, .123, .396, BRONZE, .035, rim=GILT)
        m.plate(x, .505, .237, .458, .068, .023, TEAL, .008, .021,
                rim=GILT, rear=False)
        for sign in (-1, 1):
            m.stud(x + .155*sign, .505, .247, .022, SALT)
        ramp_bearing(m, x, y - .196)
        if i < 3:
            m.plate(x + .588, y - .472, .014, .196, .475, .237,
                    TEAL, .043, rim=BRONZE)
            m.trace([(x, y - 1.648), (x + .229, y - .857), (x + .54, y - .625),
                     (x + 1.758, y - 1.121), (x + 1.97, y - 1.692)],
                    .054, .144, .193, IRON, SALT)
    # The entry clock and ranks of bronze reeds sit on a cast console.
    m.mount((0, 0, 26.495), pi)
    for s in (-1, 1):
        x = s * 3.596
        m.plate(x, .66, -.209, 2.492, 1.155, .271, TEAL, .062, .18, rim=BRONZE)
        m.plate(x, .666, -.044, 2.261, .681, .142, IRON, .049, .131, rim=GLAZE)
        m.plate(x, 1.205, -.096, 2.701, .198, .329, BRONZE, .057, rim=GILT)
        for k in (-.83, -.415, 0, .415, .83):
            m.plate(x + k, .659, .032, .168, .503, .145, BRONZE, .048, rim=GILT)
        x = s * 1.866
        for y in (3.712, 5.543, 7.12):
            m.plate(x, y, .131, .578, .324, .531, TEAL, .082, rim=GILT)
            m.stud(x, y, .397, .1)
        # Deepening the recess beside the clock keeps its dial clear.
        m.trace([(x, 4.179), (s * 1.773, 4.987), (s * 1.765, 5.539),
                 (s * 1.753, 6.131), (s * 1.295, 7.029), (s * .468, 7.649)],
                .179, .172, .175, TEAL, SALT)
        m.trace([(s * .428, 3.787), (s * 1.047, 3.75), (x, 3.418)],
                .145, .154, .265, IRON, BRONZE)
        m.plate(x, 2.016, .106, .469, 2.554, .454, IRON, .058, rim=BRONZE)
        m.plate(x, 2.012, .322, .208, 2.026, .132, GLAZE, .049, rim=GILT)
    m.plate(0, 7.777, .132, .773, .873, .342, BRONZE, .087, .176,
            turn=pi / 4, rim=GILT)
    m.stud(0, 7.768, .304, .257, GLASS, 8)
    # Ribbed returns above the lamp line. Leave the eastern door open.
    for wall in (-1, 1):
        m.mount((6.792 * wall, 0, 19.156), -.5 * pi * wall)
        m.plate(0, 6.197, -.079, 11.745, .355, .304, TEAL, .079, rim=BRONZE)
        for x in (-5.67, -1.89, 1.89, 5.67):
            m.plate(x, 6.193, .031, .693, .91, .329, IRON, .077, .164, rim=SALT)
            m.stud(x, 6.209, .196, .141)
        for x in (-3.78, 0, 3.78):
            m.arc(x, 6.342, -.19, 1.788, 1.479, 0, 180,
                  .135, .231, IRON, GILT, steps=8)
    return m


def winders() -> Mesh:
    """Fixed landings only. No parts travel with the folding stair or lift."""
    m = Mesh()
    armrest(m, (4.5, 5, 7.05), 0, 5, 0, detailed=True)
    armrest(m, (2.05, 5, 8.5), pi * .5, 3, 0)
    armrest(m, (6.95, 3.75, 0), pi * .5, 14, -2.5)
    armrest(m, (0, 1.25, -6.95), pi, 14, -2.5)
    armrest(m, (-6.95, 0, 0), -pi * .5, 14, 0)
    armrest(m, (0, 0, 6.95), 0, 14, 0)
    armrest(m, (6.95, -1.25, 0), pi * .5, 14, -2.5)
    return m


def landing() -> Mesh:
    """Recessed guide pins, passage liners and folded lift-door cheeks."""
    m = Mesh()
    m.mount((0, -5, 9.849), pi)
    for s in (-1, 1):
        m.plate(s * 4.679, .139, .078, 3.965, .177, .279, TEAL, .053, rim=GILT)
        m.plate(s * 4.679, 4.121, .067, 3.977, .194, .323, TEAL, .052, rim=SALT)
        # The lift mechanism has two return lines running under the clock
        # house. Keep the junctions away from the centre of the lift.
        for rise, width in ((0, .188), (.34, .119)):
            m.trace([(s * 6.366, 3.53 + rise), (s * (7.128 + rise), 3.53 + rise),
                     (s * (7.427 + rise), 3.211 + rise), (s * (7.57 + rise), 1.859 + rise),
                     (s * (7.869 + rise), 1.477 + rise), (s * 10.04, 1.477 + rise)],
                    -.029, width, .249, IRON, BRONZE)
        for x in (8.254, 9.693):
            m.plate(s * x, 1.639, .003, .166, .746, .361, TEAL, .042, rim=GILT)
            m.stud(s * x, 1.652, .184, .061)
        x = s * 8.895
        m.plate(x, 1.647, .036, 1.063, 1.335, .41, IRON, .083, .182, rim=BRONZE)
        m.plate(x, 1.643, .24, .822, 1.092, .151, TEAL, .048, .107, rim=SALT)
        for h in (1.349, 1.542, 1.735, 1.928):
            m.plate(x, h, .339, .569, .107, .076, IRON, .028, rim=GLAZE)
        for j in (3.16, 4.17, 5.18, 6.19):
            x = s * j
            m.plate(x, .637, .09, .57, .756, .253, TEAL, .064, .102, rim=BRONZE)
            m.plate(x, 3.719, .124, .634, .634, .247, TEAL, .073, .161, rim=SALT)
            m.stud(x, 3.716, .248, .134)
            for k in (-1, 1):
                m.plate(x + .238 * k, 2.214, .074, .091, 2.518, .188,
                        IRON, .028, rim=BRONZE)
            m.trace([(x - .249, 1.017), (x, .463), (x + .249, 1.017)],
                    .213, .092, .101, BRONZE, GILT)
    for h in (-5, 0):
        m.mount((0, h, 9.849), pi)
        for s in (-1, 1):
            for y in (.151, 1.508, 3.217):
                m.plate(s * 2.612, y, .098, .424, .194, .311, TEAL, .055, rim=GILT)
            # A double arc above the candle, outside the shaft opening.
            m.trace([(s * 2.577, 2.804), (s * 2.238, 3.235),
                     (s * 1.488, 3.417), (s * .13, 3.651)],
                    .065, .119, .229, TEAL, SALT)
        m.plate(0, 3.599, .083, .456, .352, .211, BRONZE, .054, .069, rim=GILT)
        m.stud(0, 3.609, .189, .092)

    # Split cast frames around the brake and return lever. Their five
    # existing lamps and moving handles remain unobstructed.
    for x, y, z in ((-9.89, -5, -2.68), (-2.33, 0, 11.58)):
        m.mount((x, y, z), pi * .5)
        # A stamped backplate leaves the original five status lamps proud
        # of the recess by 38 mm. The lever is further out on its own base.
        m.plate(0, 1.845, .088, 1.257, .847, .059, IRON, .021, .116,
                rim=GLAZE, rear=False)
        m.plate(0, 1.944, .111, .886, .207, .046, INK, .018,
                rim=BRONZE, rear=False)
        m.arc(0, 2.231, .004, .534, .257, 0, 180, .106, .132,
              BRONZE, SALT, steps=8)
        for s in (-1, 1):
            m.plate(s * .519, 1.914, .128, .093, .563, .117, TEAL, .025, rim=GILT)
            m.stud(s * .519, 2.102, .187, .044)
            m.plate(s * .862, 1.419, .024, .163, 1.736, .293,
                    TEAL, .046, rim=SALT)
            for k in (.613, 1.807):
                m.plate(s * .747, k, .106, .254, .223, .177,
                        BRONZE, .038, rim=GILT)
                m.stud(s * .749, k, .195, .063, SALT)
        m.arc(0, 2.012, .024, .838, .907, 0, 180, .126, .199, TEAL, SALT, 10)
        m.plate(0, 2.851, .107, .371, .278, .211, GLAZE, .048, rim=BRONZE)
        m.stud(0, 2.852, .213, .087)
    m.mount((0, 0, 12.663), pi)
    for s in (-1, 1):
        x = s * 1.818
        m.plate(x, 1.69, -.019, .327, 3.376, .205, IRON, .058, rim=BRONZE)
        for h in (.626, 1.608, 2.587, 3.285):
            m.plate(x, h, .104, .318, .133, .137, TEAL, .035, rim=GILT)
    return m


# Volumes reserved by the original D54 geometry. A purely visual mesh must
# not cover an opening which still admits an actor or a shot. Coordinates
# are local for the repeated bridge and window, world space otherwise.
OPENINGS = {
    "Hoppers": (
        ("through passage", (-12, 0, 31), (-8, 3.4, 57)),
        ("north window", (-4.9, 1.12, 38), (-4.02, 3, 41)),
        ("south window", (-4.9, 1.12, 47), (-4.02, 3, 50)),
        ("track", (-4.2, 0, 31), (0, 4, 57)),
    ),
    "FanTruss": (("contact wires", (-30, 0, -1), (30, 7.4, 1)),),
    "Ledger": (("upper exit", (4.3, 5.05, 13.1), (6.4, 7.45, 15.5)),),
    "Winders": (("open well", (-6.72, -5, -6.72), (6.72, 6, 6.72)),),
    "Landing": (
        ("lift car", (-1.58, -5.32, 10.59), (1.58, 3.39, 12.68)),
        ("upper landing", (-1.58, 0, 9.4), (1.58, 3.08, 10.4)),
        ("lower landing", (-1.58, -5, 9.4), (1.58, -1.92, 10.4)),
    ),
    "Coping": (("yard ramp", (.8, 4, 21.9), (5.2, 6.15, 22.95)),),
    "Arcade": (("gallery", (-20.5, 4.12, -22), (-15.17, 6.7, 22)),),
    "Clerestory": (("service windows", (-20.5, 4.12, -2), (-15.17, 6.7, 2)),),
}


def check_openings(name: str, mesh: Mesh) -> None:
    """Conservatively check each triangle's bounds, including long rails."""
    for index in range(0, len(mesh.indices), 3):
        a, b, c = (mesh.points[i] for i in mesh.indices[index:index + 3])
        for label, low, high in OPENINGS[name]:
            for axis in range(3):
                if max(a[axis], b[axis], c[axis]) <= low[axis]:
                    break
                if min(a[axis], b[axis], c[axis]) >= high[axis]:
                    break
            else:
                raise ValueError(f"{name} triangle {index // 3} enters {label} near {a}")


def bake(chapter: int, pieces: tuple[tuple[str, Mesh, int], ...], check: bool = False) -> None:
    triangles, memory = 0, 0
    assert 1 <= len(pieces) <= 3
    pending = []
    for name, mesh, copies in pieces:
        check_openings(name, mesh)
        count = len(mesh.indices) // 3
        triangles += copies * count
        raw = mesh.text().encode("ascii")
        memory += len(raw)
        path = ROOT / (name + ".tres")
        if not path.exists() or path.read_bytes() != raw:
            if check:
                raise SystemExit(f"{name} differs from its source, run line_fittings.py")
            pending.append((path, raw))
        print(f"  {name}: {len(mesh.points)} vertices, {count} triangles x {copies}")
    print(f"M{chapter}: {len(pieces)} batches, {triangles} triangles, {memory / 1024:.1f} KiB")
    if triangles > 12_000 or memory > 1_500_000:
        raise ValueError(f"M{chapter}: casting budget exceeded")
    for path, raw in pending:
        path.write_bytes(raw)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Only verify existing baked resources")
    args = parser.parse_args()
    if not args.check:
        ROOT.mkdir(parents=True, exist_ok=True)
    bake(3, (("Hoppers", sorting_office(), 1), ("FanTruss", truss(), 4)), args.check)
    bake(4, (("Ledger", ledger(), 1), ("Winders", winders(), 1),
             ("Landing", landing(), 1)), args.check)
    bake(5, (("Coping", coping(), 1), ("Arcade", arcade(), 1),
             ("Clerestory", clerestory(), 7)), args.check)
    print("FITTINGS_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

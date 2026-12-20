"""Station hardware. Moving meshes are expressed in the real machine's local space."""

from math import sin, cos, pi
import numpy as np

import hall_form as f
from hall_form import X, Y, Z, V, rot, TAU
from hall_landing import landing
from hall_parts import lamp, rim, collar

TRACK = "5bcbc9:12"
UP = "fbe9a1:13"
DOWN = "fbe9a1:14"


def truss(m, start, end, height=0.58, half_bays=10, c=f.IRON, slim=0.06):
    start, end = V(start), V(end)
    for y in [-1, 1]:
        m.beam(
            start + y * Y * height * 0.5,
            end + y * Y * height * 0.5,
            slim * 1.8,
            slim,
            c,
        )
    for i in range(half_bays):
        a = start + (end - start) * i / half_bays
        b = start + (end - start) * (i + 1) / half_bays
        if i % 2 == 0:
            m.beam(
                a - Y * height * 0.5, b + Y * height * 0.5, slim, slim, f.WORN, False
            )
        else:
            m.beam(
                a + Y * height * 0.5, b - Y * height * 0.5, slim, slim, f.WORN, False
            )


def arrow(m, center, way, scale, c):
    pos = V(center)
    d = V((cos(way), sin(way), 0)) * scale
    side = V((-sin(way), cos(way), 0)) * scale
    for dx in [-0.13, 0.22]:
        for s in [-1, 1]:
            a = pos + d * (dx - 0.17) + s * 0.27 * side
            b = pos + d * (dx + 0.11)
            m.beam(a, b, 0.089 * scale, 0.087 * scale, c)


def indication(m, center, way, c, scale=1.0, n=16):
    origin = V(center)
    rim(m, origin, Z, 0.13, scale * 0.74, f.GRATE, n)
    for s in [-1, 1]:
        m.box(
            origin + s * 0.78 * X * scale + Z * 0.05,
            (0.10 * scale, 0.84 * scale, 0.14),
            f.COPPER,
        )
        for y in [-0.3, 0.3]:
            m.fastener(
                origin + s * 0.78 * X * scale + Y * y * scale + Z * 0.136,
                Z,
                0.05 * scale,
            )
    m.arch(origin + Z * 0.102, 0.67 * scale, 0.084 * scale, 0.134, f.BRASS, n, (0, TAU))
    for a in [0, pi]:
        m.arch(
            origin + Z * 0.106,
            0.541 * scale,
            0.048 * scale,
            0.10,
            c,
            n // 2,
            (a + 0.135, a + pi - 0.135),
        )
    # A finished branch has a closed cyan ring and an unlit arrow. The
    # outstanding route keeps the lit chevrons at walking eye level.
    front = {UP: "995523:21", DOWN: "995523:22"}.get(c, c)
    arrow(m, origin + Z * 0.127, way, scale, front)


def deck(m):
    # The zero is the same hinge as MaintDeck. No detached copies of the floor.
    for s in [-1, 1]:
        z = s * 1.90
        m.box((-5.25, 0.51, z), (10.5, 0.072, 0.227), f.COPPER)
        m.box((-5.25, 0.564, z), (10.5, 0.049, 0.126), TRACK)
        for dz in [-0.1, 0.1]:
            m.box((-5.25, 0.325, z + dz), (10.5, 0.106, 0.068), f.IRON)
            m.box((-5.25, 0.338, z + dz * 1.39), (10.5, 0.051, 0.026), TRACK)
        m.box((-5.25, 0.013, z * 0.82), (10.5, 0.026, 0.11), f.HEMATITE)
        m.box((-5.25, 0.028, z * 0.82), (10.5, 0.012, 0.068), TRACK)
        for x in np.linspace(-10.34, -0.21, 12):
            m.box((x, 0.129, z), (0.12, 0.89, 0.258), f.GRATE)
            m.fastener((x, 0.295, z + s * 0.146), Z * s, 0.059, f.BRASS)
            m.fastener((x, 0.295, z - s * 0.146), -Z * s, 0.059, f.BRASS)
        truss(m, (-10.4, -0.23, z), (-0.05, -0.23, z), 0.42, 16, f.HEMATITE)
        for x in [-9.70, -6.75, -3.81, -0.83]:
            m.box((x, 0.53, z), (0.42, 0.091, 0.20), f.HEMATITE)
            m.box((x, 0.60, z), (0.27, 0.047, 0.122), f.MILK)
        # Inlaid chevrons climb the slope. Keep clear of the sightline.
        for x in np.arange(-10.1, -0.8, 1.99):
            m.beam(
                (x - 0.25, 0.026, 0.56 * s), (x + 0.05, 0.026, 0), 0.16, 0.033, TRACK
            )
    for x in np.linspace(-10.44, -0.07, 20):
        m.box((x, 0.009, 0), (0.044, 0.018, 3.09), f.WORN)
    for x in [-10.49, -0.02]:
        m.band((x, 0.095, -1.98), (x, 0.095, 1.98), 0.091, f.BRASS, n=8)


def pistons(m):
    for s in [-1, 1]:
        z = s * 1.82
        rim(m, (0, 0.50, z), Y, 1, 0.102, f.WORN, 10)
        rim(m, (0, 0.26, z), Y, 0.52, 0.19, f.HEMATITE, 10)
        for y in [0.105, 0.37, 0.52, 0.95]:
            rim(m, (0, y, z), Y, 0.061, 0.221, f.BRASS, 10)
        rim(m, (0, 0.44, z), Y, 0.068, 0.198, TRACK, 10)


def lift(m):
    for s in [-1, 1]:
        z = 22.0 + s * 2.16
        for x in [31.72, 31.42]:
            m.box((x, 2.47, z), (0.22, 4.94, 0.148), f.SLATE)
        m.box((31.52, 2.54, z), (0.15, 5.08, 0.27), f.COPPER)
        m.box((31.411, 2.60, z), (0.113, 4.58, 0.09), TRACK)
        for y in [0.23, 1.0, 1.77, 2.54, 3.31, 4.08, 4.85]:
            m.box((31.6, y, z), (0.86, 0.16, 0.36), f.GRATE)
            m.fastener((31.17, y, z), -X, 0.082, f.BRASS)
        for y in [0.48, 4.43]:
            rim(m, (31.49, y, z), Z, 0.36, 0.38, f.IRON, 12)
            rim(m, (31.49, y, z + s * 0.209), Z, 0.095, 0.257, f.COPPER, 12)
            rim(m, (31.49, y, z + s * 0.277), Z, 0.095, 0.145, TRACK, 10)
        lamp(m, (31.79, 5.63, z + s * 0.22), 0.132, TRACK)
    m.box((31.917, 2.37, 22), (0.086, 4.65, 4.0), f.SLATE)
    for y in np.arange(0.33, 4.5, 0.33):
        m.box((31.837, y, 22), (0.128, 0.15, 3.72), f.GRATE)
    m.at((31.728, 2.58, 22), rot(-pi * 0.5))
    indication(m, (0, 0, 0), pi * 0.5, TRACK, 1.19)
    m.at()
    for z in [18.42, 25.17, 31.2, 37.2, 40.33, 6.6]:
        m.box((31.872, 2.13, z), (0.26, 4.26, 0.26), f.IRON)
        m.box((31.77, 0.189, z), (0.46, 0.37, 0.52), f.HEMATITE)
        m.beam((31.65, 3.33, z), (30.8, 4.81, z), 0.118, 0.15, f.IRON)
        lamp(m, (31.40, 3.69, z + 0.38), 0.106)
    for z, end in [(0.0, 19.88), (24.12, 42.7)]:
        length = end - z
        centre = (z + end) * 0.5
        m.box((31.77, 4.66, centre), (0.51, 0.13, length), f.HEMATITE)
        m.box((31.69, 0.315, centre), (0.33, 0.64, length), f.GRATE)
        truss(m, (31.69, 4.22, z), (31.69, 4.22, end), 0.62, 18, f.WORN)
        for y in [1.2, 1.37]:
            m.band(
                (31.77, y, z),
                (31.77, y, end),
                0.071,
                f.COPPER if y > 1.3 else f.WORN,
                7,
                ends=False,
            )


def _wheel_turn(m, center, n, profile, solid=False, dial_face=None):
    """Turn a section about local Z. Each finish covers the preceding interval."""
    angles = np.arange(n + 1) * TAU / n
    unit = np.outer(np.cos(angles), X) + np.outer(np.sin(angles), Y)
    length = 0.0
    radius = max(p[0] for p in profile)
    for (r, z, _), (rr, zz, finish) in zip(profile, profile[1:]):
        a = center + unit * r + Z * z
        b = center + unit * rr + Z * zz
        ds = np.hypot(rr - r, zz - z)
        # Continuous along the arc, with a crisp normal break at a machined edge.
        normal = (unit * (zz - z) - Z * (rr - r)) / ds
        for j in range(n):
            k = j + 1
            x, y = angles[j] * radius, angles[k] * radius
            m.face(
                (a[j], a[k], b[k], b[j]), finish,
                (normal[j], normal[k], normal[k], normal[j]),
                uv=((x, length), (y, length), (y, length + ds), (x, length + ds)),
            )
        length += ds
    if solid:
        r, z, finish = profile[0]
        m.face((center + unit[:n] * r + Z * z)[::-1], finish)
        if dial_face is None:
            m.face(b[:n], profile[-1][2])
        else:
            # The enamel shader follows the circular scale in local metres.
            m.face(b[:n], dial_face, uv=unit[:n, :2] * profile[-1][0])


def handwheel(m):
    # Local dimensions match the animated valve, including the crank throw.
    _wheel_turn(m, f.ORIGIN, 72, [
        (0.519, -0.028, f.COPPER),
        (0.571, -0.028, f.RUST),
        (0.581, -0.022, f.COPPER),
        (0.584, -0.012, f.COPPER),
        (0.584, 0.069, f.COPPER),
        (0.581, 0.080, f.COPPER),
        (0.572, 0.088, f.BRASS),
        (0.566, 0.0975, f.GILT),
        (0.538, 0.0975, f.GILT),
        (0.532, 0.088, f.BRASS),
        (0.519, 0.088, f.COPPER),
        (0.509, 0.081, f.BRASS),
        (0.506, 0.069, f.COPPER),
        (0.506, -0.012, f.RUST),
        (0.509, -0.022, f.RUST),
        (0.519, -0.028, f.COPPER),
    ])
    for q in range(8):
        t = q * TAU / 8
        u = X * cos(t) + Y * sin(t)
        v = -X * sin(t) + Y * cos(t)
        # Ribbed cast spokes taper toward the outer clamping shoes.
        section = [
            (-0.023, 0.003), (0.023, 0.003), (0.031, 0.011), (0.031, 0.050),
            (0.021, 0.060), (0.013, 0.060), (0.008, 0.073), (-0.008, 0.073),
            (-0.013, 0.060), (-0.021, 0.060), (-0.031, 0.050), (-0.031, 0.011),
        ]
        near = [u * 0.068 + v * w * 1.45 + Z * z for w, z in section]
        far = [u * 0.52 + v * w + Z * z for w, z in section]
        for j in range(len(section)):
            k = (j + 1) % len(section)
            m.face((near[j], near[k], far[k], far[j]), f.BRASS if 5 <= j <= 7 else f.RUST)
        # The crest of each shoe stands proud of the inlay. The front bevel
        # follows the clipped corners, keeping the silhouette below 612 mm.
        footprint = [
            (-0.062, -0.045), (-0.043, -0.063), (0.043, -0.063), (0.062, -0.045),
            (0.062, 0.045), (0.043, 0.063), (-0.043, 0.063), (-0.062, 0.045),
        ]
        center = u * 0.55
        border = [u * x + v * y for x, y in footprint]
        bottom = [center + p + Z * -0.0585 for p in border]
        side = [center + p + Z * 0.087 for p in border]
        top = [center + p * 0.82 + Z * 0.103 for p in border]
        for j in range(8):
            k = (j + 1) % 8
            m.face((bottom[j], bottom[k], side[k], side[j]), f.SLATE)
            m.face((side[j], side[k], top[k], top[j]), f.WORN)
        m.face(bottom[::-1], f.SLATE)
        m.face(top, f.SLATE)
        if q:
            _wheel_turn(m, center, 12, [
                (0.043, 0.102, f.GRATE), (0.043, 0.106, f.GRATE),
                (0.039, 0.110, f.BRASS), (0.026, 0.110, f.COAL),
            ])
            hexagon = [X * cos(a) + Y * sin(a) for a in t + np.arange(6) * TAU / 6]
            base = [center + p * 0.032 + Z * 0.108 for p in hexagon]
            edge = [center + p * 0.032 + Z * 0.119 for p in hexagon]
            cap = [center + p * 0.027 + Z * 0.124 for p in hexagon]
            for j in range(6):
                k = (j + 1) % 6
                m.face((base[j], base[k], edge[k], edge[j]), f.BRASS)
                m.face((edge[j], edge[k], cap[k], cap[j]), f.GILT)
            m.face(cap, f.GILT)

    # Stepped bearing, dark oil seal and porcelain centre button.
    _wheel_turn(m, f.ORIGIN, 40, [
        (0.108, -0.003, f.COAL), (0.108, 0.0355, f.COAL),
        (0.140, 0.0355, f.COAL), (0.151, 0.044, f.WORN),
        (0.151, 0.083, f.COAL), (0.142, 0.0945, f.WORN),
        (0.130, 0.0945, f.COAL), (0.130, 0.119, f.BRASS),
        (0.125, 0.128, f.GILT), (0.118, 0.1325, f.GILT),
        (0.092, 0.1325, f.BRASS), (0.085, 0.127, f.RUST),
        (0.085, 0.148, f.GRATE), (0.077, 0.1555, f.WORN),
        (0.050, 0.1555, f.GRATE), (0.045, 0.161, f.BRASS),
        (0.045, 0.177, f.MILK), (0.040, 0.184, f.MILK),
        (0.031, 0.1875, f.MILK),
    ], solid=True)
    # Rolled collars protect the waisted copper grip.
    _wheel_turn(m, X * 0.546, 24, [
        (0.068, 0.093, f.WORN), (0.068, 0.119, f.WORN),
        (0.060, 0.129, f.BRASS), (0.048, 0.129, f.GRATE),
        (0.048, 0.154, f.GRATE), (0.066, 0.161, f.WORN),
        (0.075, 0.168, f.GILT), (0.075, 0.183, f.COPPER),
        (0.070, 0.192, f.BRASS), (0.063, 0.220, f.COPPER),
        (0.063, 0.253, f.COPPER), (0.070, 0.282, f.COPPER),
        (0.075, 0.292, f.BRASS), (0.075, 0.305, f.COPPER),
        (0.068, 0.312, f.GILT), (0.068, 0.321, f.WORN),
        (0.059, 0.331, f.WORN), (0.034, 0.331, f.WORN),
        (0.029, 0.325, f.GRATE), (0.023, 0.325, f.BRASS),
    ], solid=True)


def _valve_foot(m, kind):
    """Cast the valve base against the inherited 2.0 x 1.8 m stone plinth."""
    def press(at, axis, layers, finish):
        # A section gives the axial position, width, height, corner cut and
        # the metal on the return. A reversed step makes a recessed socket.
        across = np.cross(axis, X)
        previous = None
        for level, width, height, cut, color in layers:
            u, v = width * 0.5, height * 0.5
            center = V(at) + axis * level
            ring = [
                center + X * a + across * b
                for a, b in (
                    (u, v - cut), (u - cut, v), (-u + cut, v), (-u, v - cut),
                    (-u, -v + cut), (-u + cut, -v), (u - cut, -v), (u, -v + cut),
                )
            ]
            if previous is None:
                m.face(ring[::-1], color)
            else:
                for i in range(8):
                    j = (i + 1) % 8
                    m.face((previous[i], previous[j], ring[j], ring[i]), color)
            previous = ring
        m.face(ring, finish)

    # The end shoes carry the inspection rail. Its return shades the lenses
    # without obscuring the amber-to-cyan signal from the approach.
    press((0, 0.1675, 0), Z, [
        (0.878, 2.000, 0.344, 0.051, f.GRATE),
        (0.914, 2.000, 0.344, 0.051, f.SLATE),
        (0.934, 1.960, 0.304, 0.039, f.IRON),
    ], f.SLATE)
    press((0, 0.149, 0), Z, [
        (0.926, 1.662, 0.189, 0.044, f.COAL),
        (0.954, 1.662, 0.189, 0.044, f.GRATE),
        (0.972, 1.622, 0.149, 0.032, f.WORN),
        (0.972, 1.586, 0.113, 0.025, f.BRASS),
        (0.948, 1.558, 0.085, 0.018, f.COAL),
    ], f.SOOT)
    # Dedicated indicators can sit below the approach signs in luminance.
    lens = "ffd097:26" if kind == UP else "ffd097:27"
    for i in range(-2, 3):
        press((i * 0.304, 0.149, 0), Z, [
            (0.945, 0.276, 0.070, 0.018, f.GRATE),
            (0.954, 0.250, 0.050, 0.012, f.COPPER),
        ], lens)

    # The deck has a rolled perimeter and a shallow, replaceable tread.
    press(f.ORIGIN, Y, [
        (0.289, 2.018, 1.838, 0.050, f.COAL),
        (0.307, 2.060, 1.880, 0.064, f.GRATE),
        (0.351, 2.060, 1.880, 0.064, f.SLATE),
        (0.3745, 2.013, 1.833, 0.050, f.WORN),
    ], f.IRON)
    press((0, 0, 0.535), Y, [
        (0.372, 1.356, 0.454, 0.091, f.GRATE),
        (0.385, 1.324, 0.422, 0.081, f.WORN),
        (0.385, 1.272, 0.370, 0.066, f.SLATE),
        (0.379, 1.252, 0.350, 0.060, f.GRATE),
    ], f.COAL)
    for i in range(-2, 3):
        press((i * 0.236, 0, 0.535), Y, [
            (0.377, 0.186, 0.288, 0.035, f.SLATE),
            (0.389, 0.158, 0.260, 0.026, f.IRON),
        ], f.GRATE)

    # A stepped seat reaches the lowest existing pipe flange. The outboard
    # pads close the gaps below the two support legs without moving either.
    press((0, 0, -0.28), Y, [
        (0.370, 1.050, 0.930, 0.135, f.COAL),
        (0.391, 1.050, 0.930, 0.135, f.GRATE),
        (0.399, 1.025, 0.905, 0.128, f.COPPER),
        (0.415, 1.025, 0.905, 0.128, f.HEMATITE),
        (0.430, 0.990, 0.870, 0.118, f.RUST),
    ], f.HEMATITE)
    m.band((0, 0.427, -0.3), (0, 0.451, -0.3), 0.412, f.WORN, 20, 0.377)
    for s in (-1, 1):
        x = s * 0.901
        m.band((x, 0.149, 0.930), (x, 0.149, 0.951), 0.059, f.COAL, 8, 0.051)
        m.fastener((x, 0.149, 0.951), Z, 0.036, f.BRASS)
        press((s * 0.716, 0, -0.36), Y, [
            (0.370, 0.187, 0.248, 0.033, f.COAL),
            (0.399, 0.187, 0.248, 0.033, f.GRATE),
            (0.424, 0.156, 0.217, 0.024, f.WORN),
        ], f.SLATE)
        x = s * 0.886
        press((x, 0, 0), Y, [
            (0.371, 0.146, 1.790, 0.040, f.GRATE),
            (0.389, 0.146, 1.790, 0.040, f.COAL),
            (0.403, 0.100, 1.744, 0.027, f.COPPER),
        ], f.BRASS)
        for end in (-1, 1):
            z = end * 0.709
            m.band((x, 0.377, z), (x, 0.43284, z), 0.071, f.SLATE, 8, 0.062)
            m.fastener((x, 0.43284, z), Y, 0.056, f.GILT)
            m.fastener((s * 0.395, 0.43, -0.28 + end * 0.328), Y, 0.045, f.WORN)


def _valve_flange(m, origin, side):
    # Turn the two pipe unions outwards. The flared copper sleeve sits on
    # the existing foot, and the steel band encloses the old 420 mm flange.
    m.at(origin + V((0, 1.3, -0.3)), rot(side * pi * 0.5))
    _wheel_turn(m, f.ORIGIN, 18, [
        (0.292, 0.647, f.GRATE), (0.318, 0.666, f.BRASS),
        (0.318, 0.767, f.COPPER), (0.291, 0.788, f.RUST),
        (0.291, 0.815, f.RUBBER), (0.413, 0.815, f.IRON),
        (0.436, 0.829, f.WORN), (0.436, 0.850, f.GRATE),
        (0.431, 0.854, f.BRASS), (0.431, 0.915, f.BRASS),
        (0.436, 0.920, f.GILT), (0.436, 0.967, f.GRATE),
        (0.425, 0.980, f.WORN), (0.388, 0.980, f.GRATE),
        (0.374, 0.992, f.COPPER),
    ], solid=True)
    for t in np.arange(6) * TAU / 6:
        m.fastener((0.3 * sin(t), 0.3 * cos(t), 0.992), Z, 0.044)
    m.at(origin)


def _valve_gauge(m):
    # The needle swings at z=-40 mm. Set the enamel at -78 mm and roll
    # the lip forward outside its sweep, with a black seal inside the rim.
    dial = V((0.66, 2.23, 0.0))
    _wheel_turn(m, dial, 32, [
        (0.247, -0.313, f.COAL), (0.271, -0.294, f.IRON),
        (0.271, -0.132, f.SLATE), (0.290, -0.114, f.COPPER),
        (0.290, -0.077, f.BRASS), (0.284, -0.065, f.GILT),
        (0.278, -0.054, f.GILT), (0.251, -0.054, f.BRASS),
        (0.244, -0.061, f.COPPER), (0.238, -0.071, f.GRATE),
        (0.230, -0.078, f.COAL), (0.224, -0.078, f.BRASS),
    ], solid=True, dial_face="dfc398:15")
    for t in pi * 0.5 + np.arange(3) * TAU / 3:
        seat = dial + 0.264 * (X * cos(t) + Y * sin(t)) - Z * 0.054
        m.fastener(seat, Z, 0.011, f.COAL)
    _wheel_turn(m, dial, 14, [
        (0.053, -0.080, f.COAL), (0.053, -0.071, f.GRATE),
        (0.047, -0.065, f.BRASS),
    ], solid=True)

    # Match the exact 1.22 pi to -0.22 pi sweep in pressure_hall.gd.
    # Raised, tapered enamel strokes keep the quarter marks legible at 50 px.
    for j, t in enumerate(np.linspace(-0.22 * pi, 1.22 * pi, 21)):
        radial = X * cos(t) + Y * sin(t)
        tangent = Y * cos(t) - X * sin(t)
        start, width = (0.144, 0.0125) if j % 5 == 0 else (0.179, 0.007)
        ink = "9a321e:2" if j < 4 else f.SOOT
        heel = dial + radial * start
        toe = dial + radial * 0.220
        foot = [heel - tangent * width * 0.79, toe - tangent * width,
                toe + tangent * width, heel + tangent * width * 0.79]
        base = [p - Z * 0.078 for p in foot]
        mid = (heel + toe) * 0.5
        top = [mid + (p - mid) * 0.87 - Z * 0.068 for p in foot]
        for k in range(4):
            nxt = (k + 1) % 4
            m.face((base[k], base[nxt], top[nxt], top[k]), ink)
        m.face(top, ink)


def _valve_bearing(m):
    # Stationary gland, annular oil seal and spindle. Both ends are buried
    # or seated against solid faces. The wheel hub starts at local z=247 mm.
    axis = V((0, 1.5, 0))
    _wheel_turn(m, axis, 18, [
        (0.206, -0.112, f.COAL), (0.206, 0.081, f.GRATE),
        (0.193, 0.095, f.WORN), (0.159, 0.095, f.BRASS),
        (0.148, 0.085, f.COPPER), (0.121, 0.085, f.COAL),
        (0.121, 0.131, f.COPPER), (0.107, 0.148, f.BRASS),
        (0.086, 0.148, f.GILT), (0.086, 0.247, f.COPPER),
    ])
    for t in pi * 0.125 + np.arange(4) * pi * 0.5:
        seat = axis + 0.176 * (X * cos(t) + Y * sin(t)) + Z * 0.095
        m.fastener(seat, Z, 0.013, f.GRATE)


def valve(m):
    for origin, kind in [(V((27, 5, 9.9)), UP), (V((4.5, 0.0, 1.6)), DOWN)]:
        m.at(origin)
        _valve_foot(m, kind)
        for y in [0.5, 1.14, 1.55, 1.9, 2.42, 2.62]:
            rim(m, (0, y, -0.3), Y, 0.104, 0.36, f.BRASS, 14)
        rim(m, (0, 2.18, -0.3), Y, 0.39, 0.337, f.MILK, 14, False)
        rim(m, (0, 0.79, -0.3), Y, 0.42, 0.334, f.TEAL, 14, False)
        rim(m, (0, 2.35, -0.3), Y, 0.044, 0.344, kind, 14, False)
        for s in [-1, 1]:
            _valve_flange(m, origin, s)
            m.beam(
                (s * 0.716, 0.4, -0.36), (s * 0.716, 0.99, -0.36), 0.12, 0.14, f.GRATE
            )
        # A mechanical pressure gauge offset so the inherited amber bulb stays clear.
        m.band((0.15, 2.23, -0.3), (0.57, 2.23, -0.3), 0.067, f.COPPER, 8)
        _valve_gauge(m)
        _valve_bearing(m)


def needle(m):
    m.box((0.065, 0, 0), (0.224, 0.019, 0.024), f.RUST)
    rim(m, (0, 0, 0.019), Z, 0.033, 0.033, f.COAL, 8)


def skirts(m):
    # A short dark chamber only visible after the maintenance door lifts.
    m.at((18, 0, 14))
    for s in [-1, 1]:
        m.box((s * 1.387, 1.6, 3.255), (0.382, 3.2, 0.552), f.GRATE)
        m.box((s * 2.96, 1.78, 0), (0.19, 3.56, 5.94), f.SLATE)
        for z in [-2.5, 0.25, 2.49]:
            m.box((s * 2.73, 1.64, z), (0.23, 3.42, 0.23), f.IRON)
    m.box((0, 3.59, 0), (6.22, 0.47, 6.41), f.COAL)
    m.box((0, 1.78, -2.94), (5.98, 3.56, 0.13), f.GRATE)
    m.box((0, 3.29, 3.245), (2.41, 0.19, 0.57), f.IRON)
    for z in np.linspace(2.8, -2.8, 8):
        m.box((0, 3.31, z), (5.62, 0.189, 0.125), f.WORN)
    landing(m)


ROUTE_BATCHES = {
    "Platform": deck,
    "Drives": pistons,
    "Lift": lift,
    "Wheel": handwheel,
    "Valves": valve,
    "Needle": needle,
    "Inner": skirts,
}


def ceramic(m, at, along, r, signal, n=12, length=1.1):
    # Glazed barrel, old iron banding and two brass lip seals.
    o = V(at)
    rim(m, o, along, length, r * 1.13, f.MILK, n, False)
    for sign in [-1, 1]:
        k = o + along * (length * 0.5 * sign)
        rim(m, k, along, r * 0.23, r * 1.24, f.SLATE, n)
        rim(
            m,
            k + along * (r * 0.12 * sign),
            along,
            r * 0.06,
            r * 1.21,
            f.BRASS,
            n,
            False,
        )
        rim(
            m,
            k - along * (r * 0.21 * sign),
            along,
            r * 0.13,
            r * 1.15,
            f.TEAL,
            n,
            False,
        )
    rim(m, o, along, length * 0.11, r * 1.15, f.ENAMEL, n, False)
    rim(m, o, along, length * 0.043, r * 1.16, signal, n, False)


def cradle(m, pos, axis, size, channel):
    collar(m, pos, axis, size, f.IRON, 12)
    rim(m, pos, axis, size * 0.11, size * 1.18, channel, 12, False)


def coolant(m, nodes, r, signal, n=12, shade=f.COPPER, bend=1.45):
    m.conduit(nodes, r, shade, n, bend, 5)
    for a, b in zip(nodes, nodes[1:]):
        a, b = V(a), V(b)
        length = np.linalg.norm(b - a)
        d = (b - a) / length
        if length > 5.4:
            ceramic(m, (a + b) * 0.5, d, r, signal, n, length=min(2.04, r * 2.92))
        elif length > 1.81:
            cradle(m, (a + b) * 0.5, d, r, signal)
        if length > 8.0:
            for q in [0.22, 0.78]:
                cradle(m, a + d * length * q, d, r, signal)


def branches(m):
    # Near supply trunks are on the far halves of the existing cover pillars.
    # The two pipes meet only at the furnace. All crossing arcs pass above a player.
    coolant(
        m,
        [
            (7.92, 0.01, 34.39),
            (7.92, 6.72, 34.39),
            (7.92, 6.72, 24.31),
            (5.08, 6.72, 24.31),
            (5.08, 6.72, 1.1),
            (5.08, 4.72, 1.1),
        ],
        0.52,
        f.BLUE,
        14,
        bend=1.85,
    )
    coolant(
        m,
        [
            (26.02, 0.0, 34.42),
            (26.02, 8.61, 34.42),
            (26.02, 8.61, 28.61),
            (39.49, 8.61, 28.61),
            (39.49, 12.0, 28.61),
            (39.49, 12.0, 10.40),
        ],
        0.49,
        f.AQUA,
        14,
        bend=1.84,
    )
    for x, r, code in [(7.92, 0.52, f.BLUE), (26.02, 0.49, f.AQUA)]:
        for y, h, rr in [
            (0.19, 0.38, r * 1.28),
            (0.47, 0.26, r * 1.09),
            (1.44, 0.08, r * 1.09),
            (4.26, 0.19, r * 1.16),
        ]:
            rim(m, (x, y, 34.39), Y, h, rr, f.IRON, 16)
        for y in [1.38, 2.13]:
            rim(m, (x, y, 34.39), Y, 0.04, r * 1.15, f.BRASS, 16)
        for s in [-1, 1]:
            m.box((x + s * r * 0.87, 0.92, 34.55), (0.19, 1.84, 0.42), f.IRON)
            m.box((x + s * r * 0.87, 1.05, 34.84), (0.083, 0.82, 0.095), code)
    # This header initially crossed the player's eye-to-gauge ray.
    # Run it up over the valve, then around the back of the service platform.
    m.conduit(
        [
            (39.49, 12.0, 10.4),
            (39.49, 8.52, 10.4),
            (34.8, 8.52, 10.4),
            (34.8, 8.52, 8.62),
            (25.0, 8.52, 8.62),
            (25.0, 8.52, 13.55),
            (23.4, 8.52, 13.55),
            (21.14, 8.03, 13.55),
        ],
        0.336,
        "ba6945:16",
        14,
        1.03,
        5,
    )
    m.conduit(
        [(27.0, 7.12, 9.56), (27.0, 8.54, 9.56), (27.0, 8.54, 8.59)],
        0.207,
        f.TEAL,
        12,
        0.46,
        4,
    )
    for center, axis in [
        ((29.4, 8.52, 8.62), X),
        ((37.8, 8.52, 10.4), X),
        ((25.0, 8.52, 11.5), Z),
    ]:
        ceramic(m, center, axis, 0.336, f.AQUA, 12, 1.51)
    for x in [31.0, 33.13]:
        collar(m, (x, 8.52, 8.62), X, 0.336, f.BRASS, 12)
    # Tie the high header's return into a cast flanged elbow on the east wall.
    rim(m, (39.49, 12.0, 10.4), Y, 1.24, 0.531, f.IRON, 11)
    for y in [11.44, 12.33]:
        rim(m, (39.49, y, 10.4), Y, 0.131, 0.58, f.BRASS, 11)
    rim(m, (27.0, 8.52, 8.62), X, 0.28, 0.39, f.IRON, 12)
    m.band((27.0, 8.52, 9.56), (27.0, 8.56, 9.56), 0.263, f.BRASS, n=12)
    # Drop headers follow the existing low coolant line.
    for y, d, x, z, length, signal in [
        (3.4, X, 4.5, 0.60, 8.0, f.BLUE),
        (3.4, Z, 12.5, 0.60, 12.4, f.BLUE),
        (3.4, X, 12.5, 13.0, 2.0, f.BLUE),
    ]:
        p = V((x, y, z))
        m.band(p, p + d * length, 0.333, "ba6945:23", 12)
        for pos in [0.026, 0.974]:
            rim(m, p + d * (length * pos), d, 0.16, 0.408, f.IRON, 12)
        if length > 4.1:
            ceramic(m, p + d * (length * 0.53), d, 0.331, signal, 12, length=1.04)
    # The outer pump-house transfer joints feed the left side of the tower.
    coolant(
        m,
        [
            (2.8, 4.87, 12.7),
            (2.8, 5.78, 12.7),
            (10.8, 5.78, 12.7),
            (10.8, 4.85, 12.7),
            (13.48, 4.85, 12.7),
        ],
        0.43,
        f.BLUE,
        12,
        bend=0.61,
    )
    coolant(
        m,
        [(12.5, 3.4, 12.7), (12.5, 8.2, 12.7), (13.96, 8.2, 12.7)],
        0.24,
        f.BLUE,
        10,
        bend=0.73,
    )
    # Lower and upper flared inlet stacks; the last 40cm share the valve body.
    for base, high, signal in [
        ((4.5, 0.0, 1.6), False, f.BLUE),
        ((27.0, 5.0, 9.90), True, f.AQUA),
    ]:
        m.at(base)
        for x in [-0.38, 0.38]:
            m.band((x, 0.55, -0.46), (x, 2.33, -0.46), 0.045, f.COPPER, 7)
        m.at()


def tunnel(m):
    # Outside wall is at x=-6, ceiling y=3.60. Lateral clearance remains 4.1m.
    for x, y, r in [
        (-5.72, 1.13, 0.258),
        (-5.76, 1.68, 0.16),
        (-1.18, 2.04, 0.125),
        (-4.81, 3.27, 0.24),
        (-2.85, 3.28, 0.25),
    ]:
        # The east wall has two openings. Terminate its tube inside the
        # jambs instead of crossing the player's face in the pump doorway.
        start, stop = (9.99, 38.01) if x > -2 else (5.0, 42.0)
        m.band(
            (x, y, start),
            (x, y, stop),
            r,
            f.COPPER if r > 0.19 else f.TEAL,
            10,
            ends=False,
        )
        for z in np.arange(6.0, 41.0, 5.25):
            if not start < z < stop:
                continue
            rim(m, (x, y, z), Z, 0.152, r * 1.27, f.IRON, 8)
            if r > 0.245:
                rim(m, (x, y, z + 0.09), Z, 0.07, r * 1.23, f.MILK, 10)
    for x in [-5.86, -1.14]:
        m.box((x, 0.135, 23.6), (0.26, 0.27, 29.9), f.GRATE)
        m.box((x, 0.245, 23.6), (0.295, 0.05, 28.1), f.BRASS)
    for x in [-4.88, -2.12]:
        m.box((x, 0.006, 23.50), (0.102, 0.012, 36.5), f.HEMATITE)
        m.box((x, 0.016, 23.50), (0.036, 0.017, 36.5), f.BRASS)
    for i, z in enumerate(np.arange(5.1, 42.0, 4.085)):
        m.box((-3.5, 3.503, z), (5.02, 0.185, 0.147), f.SLATE)
        for s in [-1, 1]:
            x = -3.5 + s * 2.365
            if s < 0 or 10.0 < z < 38.0:
                m.box((x, 1.68, z), (0.26, 3.36, 0.24), f.SLATE)
                m.box((x - s * 0.134, 1.51, z), (0.035, 2.84, 0.11), f.WORN)
                m.box((x - s * 0.111, 0.317, z), (0.14, 0.615, 0.36), f.HEMATITE)
            m.beam((x, 2.19, z), (x - s * 0.98, 3.44, z), 0.14, 0.155, f.IRON)
            m.beam(
                (x, 2.43, z + 0.093),
                (x - s * 0.81, 3.44, z + 0.093),
                0.08,
                0.071,
                f.BRASS,
            )
        if i % 2 == 0:
            m.box((-3.53, 3.216, z), (0.92, 0.31, 0.43), f.GRATE)
            m.box((-3.53, 3.019, z), (0.77, 0.091, 0.28), f.SIGNAL)
        else:
            lamp(m, (-5.59, 2.13, z), 0.127, n=6)
        for s in [-1, 1]:
            for w in [-0.26, 0.26]:
                m.beam(
                    (-3.5 + s * 0.22, 0.0164, z + w + 0.069),
                    (-3.50, 0.0164, z + w - 0.086),
                    0.054,
                    0.019,
                    f.SKY,
                )
    # The player sees this signal before the wall opening on their right.
    m.at((-3.48, 1.85, 5.07))
    indication(m, (0, 0, 0), 0, DOWN, 1.21)
    for x in [-1.22, 1.22]:
        m.box((x, -0.01, 0.0), (0.22, 3.62, 0.24), f.IRON)
        lamp(m, (x, 0.16, 0.156), 0.139)
    m.at((-0.994, 0.0, 7.99), rot(-pi * 0.5))
    for x in [-2.01, 2.01]:
        m.box((x, 1.58, 0.0), (0.168, 3.16, 0.21), f.COPPER)
    m.box((0.0, 3.23, 0.11), (4.25, 0.102, 0.11), f.SIGNAL)
    # Signal unlit on other side of the steam line when this route is complete.
    m.at((-5.93, 1.67, 39.34), rot(pi * 0.5))
    indication(m, (0, 0, 0.31), 0, DOWN, 0.89)


def branch_symbol(m, center, route, scale=1.0):
    """Use the same tunnel mouth and stair profile on the approach and at the turn."""
    origin = V(center)
    glass = "a1ffff:21" if route == UP else "a1ffff:22"

    def bar(a, b, w=0.087):
        p, q = V((*a, 0)), V((*b, 0))
        direction = f.norm(q - p)
        across = np.cross(Z, direction) * w * 0.5
        p = p - direction * 0.028
        q = q + direction * 0.028
        m.face([origin + v * scale for v in (p - across, q - across, q + across, p + across)], glass, axis=Z)

    if route == DOWN:
        m.arch(origin + Y * (0.014 * scale), 0.302 * scale, 0.092 * scale, 0.014, glass, 10)
        for side in [-1, 1]:
            bar((side * 0.302, 0.015), (side * 0.302, -0.229))
            bar((side * 0.07, -0.083), (side * 0.181, -0.325), 0.065)
    else:
        steps = [(-0.354, -0.275), (-0.159, -0.275), (-0.159, -0.066),
                 (0.049, -0.066), (0.049, 0.143), (0.257, 0.143),
                 (0.257, 0.345), (0.37, 0.345)]
        for a, b in zip(steps, steps[1:]):
            bar(a, b, 0.106)


def fork_sign(m, route):
    """One broad arrow outboard, the destination pictogram inboard."""
    side = 1 if route == UP else -1
    glass = "a1ffff:21" if route == UP else "a1ffff:22"
    check = "b3bfac:30" if route == UP else "b3bfac:31"
    m.box((0, 0, 0.05), (2.68, 1.18, 0.174), f.IRON)
    m.box((0, 0, 0.147), (2.582, 1.073, 0.038), f.COPPER)
    m.box((0, 0, 0.17), (2.49, 0.997, 0.026), f.SOOT)
    for edge in [-1, 1]:
        m.box((0, edge * 0.585, 0.092), (2.76, 0.061, 0.197), f.WORN)
        for x in [-1.29, 1.29]:
            m.fastener((x, edge * 0.431, 0.168), Z, 0.047)
    m.box((-0.108 * side, 0, 0.192), (0.024, 0.78, 0.018), f.BRASS)
    branch_symbol(m, (-0.668 * side, 0, 0.2), route, 1.1)
    # The lower passage runs left at floor level. Only the upper route
    # climbs. Keep the shaft thick enough to survive a mobile downsample.
    d = V((0.865, 0.502, 0.0)) if route == UP else -X
    across = np.cross(Z, d)
    origin = V((0.551 * side, 0, 0.205))
    for shape in [
        ((-0.578, -0.098), (0.124, -0.098), (0.124, 0.098), (-0.578, 0.098)),
        ((0.104, -0.355), (0.577, 0), (0.104, 0.355)),
    ]:
        m.face([origin + x * d + y * across for x, y in shape], glass, axis=Z)
    # Recessed confirmation in the lower corner of the face.
    for a, b in [((-0.17, 0), (-0.035, -0.126)), ((-0.035, -0.126), (0.171, 0.105))]:
        center = V((side * 0.99, -0.293, 0.199))
        m.beam(center + V((*a, 0)), center + V((*b, 0)), 0.063, 0.031, check)


def tracks(m):
    # Twin inset cable ducts end at the fork on the starting plinth.
    for side in [-1, 1]:
        for z in [44.17 if side < 0 else 49.74]:
            m.box((20, 2.008, z), (12, 0.018, 0.083), f.HEMATITE)
        x = 20 + side * 3.61
        m.box((x, 2.013, 46.99), (0.312, 0.028, 6.01), f.SLATE)
        for dx in [-0.111, 0.111]:
            m.box((x + dx, 2.029, 46.98), (0.044, 0.019, 5.93), f.COPPER)
        for z in np.arange(44.32, 49.8, 0.237):
            m.box((x, 2.035, z), (0.17, 0.023, 0.127), f.GRATE)
        for a, b, c, diam in [
            (x, x, f.COPPER, 0.067),
            (x + side * 0.197, x + side * 0.197, f.RUST, 0.095),
        ]:
            m.band((a, 0.042, 38.64), (b, 2.043, 44.04), diam, c, 8)
        for z in np.arange(38.69, 43.9, 0.44):
            y = (z - 38.60) * 2.0 / 5.4
            m.box((x, y + 0.046, z), (0.68, 0.065, 0.076), f.WORN)
        for x1 in [16.47 if side < 0 else 23.54]:
            for z in np.arange(29.5, 38.5, 1.77):
                m.box((x1, 0.013, z), (0.081, 0.025, 1.62), f.COPPER)
    for i, x in enumerate(np.arange(26.11, 31.97, 0.33)):
        y = 2.0 + (x - 26.0) * 0.5
        m.box((x, y + 0.008, 46.0), (0.058, 0.041, 5.91), f.WORN if i % 3 else f.BRASS)
    for z in [43.29, 48.71]:
        m.band((26, 2.065, z), (32.0, 5.065, z), 0.063, f.COPPER, 8)
        m.band((26, 2.052, z + 0.12), (32.0, 5.052, z + 0.12), 0.048, f.TEAL, 8)
        for i in range(6):
            m.box((26.54 + i, 2.31 + i * 0.5, z), (0.138, 0.078, 0.49), f.SLATE)
    # Keep the hanging sign faces below the phone's swap and reload row.
    # Anchor to the old joists, well clear of the lower approach.
    for pin, mount, rotation, route in [
        ((16.49, 4.87, 40.41), (12.389, 6.65, 40.92), 0.409, DOWN),
        ((23.21, 4.87, 40.41), (26.36, 6.18, 42.767), -0.39, UP),
    ]:
        m.at()
        origin, bracket = V(pin), V(mount)
        tip = origin + Y * 1.048
        m.beam(bracket, tip, 0.115, 0.115, f.WORN, False)
        m.beam(bracket - Y * 0.72, tip, 0.184, 0.169, f.HEMATITE, False)
        m.beam(bracket - Y * 0.63, origin + Y * 0.71, 0.093, 0.089, f.BRASS, False)
        m.box(bracket - Y * 0.47, (0.41, 0.92, 0.33), f.SLATE)
        m.box(bracket - Y * 0.143, (0.462, 0.117, 0.363), f.COPPER)
        m.box(tip, (0.411, 0.141, 0.27), f.BRASS)
        m.at(origin, rot(rotation))
        m.box((0, 0.733, 0), (0.255, 0.66, 0.142), f.IRON)
        for dx in [-0.26, 0.26]:
            m.beam((dx, 0.742, 0.033), (dx * 0.58, 1.082, 0.033), 0.08, 0.08, f.COPPER)
        m.at(origin + Y * 0.036, rot(rotation) * 0.86)
        fork_sign(m, route)
    # A continuous strip crosses the floor to the low service tunnel.
    m.at()
    for z in [38.78, 40.26]:
        for x in np.arange(1.1, 15.55, 1.63):
            m.box((x, 0.016, z), (1.56, 0.032, 0.086), f.BRASS)
            m.box((x, 0.034, z), (0.635, 0.019, 0.052), f.BLUE)
    for k, x in enumerate([2.8, 6.6, 10.1, 13.89]):
        for sign in [-1, 1]:
            m.beam(
                (x + 0.23, 0.02, 39.51 + sign * 0.391),
                (x - 0.12, 0.02, 39.51),
                0.099,
                0.022,
                f.MILK,
            )
    m.at((0.06, 0.0, 39.5), rot(pi * 0.5))
    for side in [-1, 1]:
        m.box((side * 1.66, 1.63, 0.012), (0.29, 3.26, 0.181), f.IRON)
        m.box((side * 1.527, 1.61, 0.13), (0.077, 3.22, 0.094), f.COPPER)
        lamp(m, (side * 1.74, 2.3, 0.258), 0.145, f.SIGNAL)
        for y in [0.23, 0.56, 2.9]:
            m.box((side * 1.714, y, 0.095), (0.395, 0.119, 0.326), f.BRASS)
    m.box((0, 3.352, 0.057), (3.83, 0.309, 0.19), f.SLATE)
    m.box((0, 3.233, 0.147), (3.02, 0.103, 0.114), f.SIGNAL)
    # Confirm the same silhouettes at the actual route entrances.
    m.box((0, 4.16, 0.081), (1.35, 1.27, 0.154), f.COPPER)
    m.box((0, 4.16, 0.18), (1.22, 1.14, 0.106), f.GRATE)
    branch_symbol(m, (0, 4.16, 0.25), DOWN, 1.42)
    m.at((27.74, 4.30, 43.34), rot(-0.99) * 0.86)
    m.box((0, -0.74, 0), (0.164, 1.77, 0.153), f.IRON)
    m.box((0, 0.17, 0.081), (1.18, 1.11, 0.154), f.COPPER)
    m.box((0, 0.17, 0.18), (1.08, 1.01, 0.106), f.GRATE)
    branch_symbol(m, (0, 0.17, 0.25), UP, 1.19)
    m.at()
    for x in [-0.5, -0.7]:
        m.box((x, 0.022, 39.53), (0.114, 0.047, 2.94), f.WORN)


ROUTE_BATCHES.update({"Branches": branches, "Tunnel": tunnel, "Tracks": tracks})

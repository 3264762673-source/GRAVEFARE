"""Fabricate the Grey Line's rear compartment. All measurements in metres.

Build in the repository root using Python 3.13, NumPy and embreex.
Run this script, then game Godot --headless --path . --script
res://tools/field/seat_mesh.gd. No geometry generation on the device.
"""

from math import sin, cos, pi
from pathlib import Path
import sys

import numpy as np

import hall_form as form
from hall_form import Surface, X, Y, Z, norm

form.BAKE = Path("tmp/answer/seat/mesh")
form.BAKE.mkdir(exist_ok=True, parents=True)

# Millimetre-scale leather piping and buckles need short occlusion probes.
visibility = form.visibility
form.visibility = lambda xyz, ns, tri, rays: visibility(xyz * 4.0, ns, tri, rays)

IRON = "324752"
RUST = "85503a"
NIGHT = "15262d"
SEAM = "1e1918"
BRASS = "d19850:1"
GILT = "edbf76:1"
COPPER = "9f5331:1"
BRONZE = "94572d:1"
WOOD = "864224:2"
DARKWOOD = "412521:2"
TEAL = "194757:3"
BLUE = "345369:3"
CREAM = "e4c883:3"
HIDE = "294049:4"
HIDE_DEEP = "132934:4"
OCHRE = "c67a33:5"
STRAP = "603125:5"
HEM = "f1c387:5"
FILAMENT = "ffe19c:6"
DAY = "9eeeff:7"
RED = "ff4330:8"
TICKET = "f3d092:9"
STITCH = "a8936c"
GLASS = "6b9aae:10"
v = np.asarray


def rounded(w, h, radius, n=4):
    """Outline of an upholstered panel and its outward normals in the XY plane."""
    verts, normals = [], []
    for k, (i, j) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)]):
        for t in np.linspace(k * pi / 2, (k + 1) * pi / 2, n + 1):
            d = v([cos(t), sin(t), 0])
            verts.append(
                v([i * (w / 2 - radius), j * (h / 2 - radius), 0]) + d * radius
            )
            normals.append(d)
    return np.array(verts), np.array(normals)


def lip(b, p, w, h, radius, depth, trim, color, n=4):
    """Rebated edge with a real bevel, around a window, cushion or brass plaque."""
    ring, ns = rounded(w, h, radius, n)
    a = ring + p + Z * depth
    c = ring + p - Z * depth
    d = a - ns * trim
    e = c - ns * trim
    for j in range(len(a)):
        i = j - 1
        b.face([a[i], a[j], d[j], d[i]], color)
        b.face([a[j], a[i], c[i], c[j]], color, [ns[j], ns[i], ns[i], ns[j]])
        b.face([d[i], d[j], e[j], e[i]], color, [-ns[i], -ns[j], -ns[j], -ns[i]])
        b.face([c[j], c[i], e[i], e[j]], color)


def pillow(b, p, w, h, d, radius, color, seam=None, n=4, wrinkle=0.0):
    ring, ns = rounded(w, h, radius, n)
    p = v(p)
    last = last_n = None
    roll = min(radius * 0.65, d * 0.46)
    for t in [-pi / 2, -0.62, -0.07, 0.07, 0.62, pi / 2]:
        pos = (
            p
            + ring
            + ns * roll * (cos(t) - 1)
            + Z * (np.sign(t) * (d * 0.5 - roll) + roll * sin(t))
        )
        pos[:, 2] += wrinkle * np.sin(ring[:, 1] * 40 + ring[:, 0] * 22)
        normal = ns * cos(t) + Z * sin(t)
        if last is None:
            b.face(pos[::-1], color, normal[::-1])
        else:
            for j in range(len(pos)):
                i = j - 1
                b.face(
                    [last[i], last[j], pos[j], pos[i]],
                    color,
                    [last_n[i], last_n[j], normal[j], normal[i]],
                )
        last, last_n = pos, normal
    # Split the front into radial patches to retain a soft contact falloff at corners.
    middle = p + Z * (d * 0.54)
    for j in range(len(pos)):
        i = j - 1
        b.face([pos[i], pos[j], middle], color, [normal[i], normal[j], Z])
    if seam:
        lip(
            b,
            p + Z * (d * 0.514),
            w - 2 * roll,
            h - 2 * roll,
            radius - roll,
            0.0018,
            0.004,
            seam,
            n,
        )


def wing(b, p, r):
    """Cast diamond and three tapered bars per side."""
    p = v(p)
    for j in (1, -1):
        for i in range(3):
            y = (0.35 - 0.31 * i) * r
            x = j * r * (2.35 - i * 0.42)
            b.face(
                [
                    p + [0, y, 0],
                    p + [x, y + 0.33 * r, 0],
                    p + [x - 0.21 * j * r, y + 0.05 * r, 0],
                    p + [0, y - 0.18 * r, 0],
                ],
                GILT,
                axis=Z,
            )
    for scale, col, depth in [
        (1.18, SEAM, 0.001),
        (1.05, BRASS, 0.002),
        (0.73, TEAL, 0.003),
        (0.27, GILT, 0.004),
    ]:
        x = 0.71 * r * scale
        y = r * scale
        b.face(
            [
                p + [-x, 0, depth],
                p + [0, -y, depth],
                p + [x, 0, depth],
                p + [0, y, depth],
            ],
            col,
        )


def bench():
    b = Surface("Bench")
    b.box((0, 0.26, 0.345), (1.262, 0.12, 0.542), IRON)
    b.box((0, 0.267, 0.622), (1.25, 0.035, 0.024), BRONZE)
    for x in [-0.59, 0.59]:
        b.box((x, 0.12, 0.32), (0.072, 0.235, 0.38), NIGHT)
        b.box((x, 0.025, 0.32), (0.122, 0.05, 0.47), BRONZE)
        b.conduit(
            [(x, 0.255, 0.22), (x, 0.71, 0.17), (x, 0.688, 0.528), (x, 0.27, 0.572)],
            0.031,
            BRONZE,
            10,
            0.051,
            3,
        )
        b.box((x, 0.696, 0.369), (0.066, 0.058, 0.361), WOOD)
        b.band((x, 0.653, 0.536), (x, 0.653, 0.586), 0.038, BRASS, n=12)
        b.fastener((x, 0.653, 0.588), Z, 0.016, IRON)
    for x in [-0.293, 0.293]:
        # Raised back with a stitched perimeter and brass piping.
        b.at((x, 0.704, 0.169), np.array([X, [0, 0.985, -0.172], [0, 0.172, 0.985]]).T)
        pillow(b, (0, 0, 0), 0.567, 0.556, 0.116, 0.066, HIDE, BRONZE, 6)
        # Nautical leather head pad, marked with the two copper wings.
        pillow(
            b, (0, 0.168, 0.057), 0.363, 0.111, 0.045, 0.039, "3e5662:4", HIDE_DEEP, 4
        )
        wing(b, (0, 0.165, 0.084), 0.0265)
        for i in [-1, 1]:
            b.fastener((0.201 * i, 0.174, 0.062), Z, 0.0085, BRONZE, 7)
        b.at((x, 0.399, 0.391), np.stack([X, -Z, Y]).T)
        pillow(b, (0, 0, 0), 0.568, 0.476, 0.125, 0.056, HIDE, BRONZE, 5)
        b.at((x, 0.37, 0.629))
        lip(b, (0, 0, 0), 0.412, 0.033, 0.015, 0.004, 0.006, BRONZE, 2)
        for i in (-1, 1):
            b.fastener((i * 0.235, -0.091, -0.002), Z, 0.009, BRASS)
    b.bake(48)


def bay():
    b = Surface("Bay")
    b.box((0, 0.49, 0), (1.60, 1.0, 0.146), TEAL)
    for j in (-1, 1):
        b.box((j * 0.7325, 1.524, 0), (0.135, 1.095, 0.146), TEAL)
        b.box((j * 0.753, 1.513, 0.077), (0.051, 1.18, 0.016), DARKWOOD)
        for y in (0.88, 1.07, 1.49, 1.94, 2.17):
            b.fastener((j * 0.753, y, 0.087), Z, 0.01, BRONZE)
        b.box((j * 0.647, 0.63, 0.103), (0.09, 0.66, 0.119), DARKWOOD)
        b.box((j * 0.668, 0.649, 0.166), (0.009, 0.538, 0.019), BRONZE)
    b.box((0, 2.223, 0), (1.6, 0.32, 0.146), DARKWOOD)
    b.box((0, 2.302, 0.036), (1.60, 0.056, 0.149), BRONZE)
    b.box((0, 2.329, 0.081), (1.60, 0.022, 0.087), BRASS)
    for off, color in [(0, DARKWOOD), (0.024, BRASS), (0.041, NIGHT)]:
        lip(
            b,
            (0, 1.537, 0.057 - 0.56 * off),
            1.414 - off * 2,
            1.178 - off * 2,
            0.143 - off,
            0.046,
            0.042 if not off else 0.025,
            color,
            n=6,
        )
    b.box((0, 0.986, 0.12), (1.451, 0.051, 0.162), WOOD)
    b.box((0, 0.991, 0.207), (1.41, 0.012, 0.017), BRASS)
    b.box((0, 1.816, 0.037), (1.337, 0.042, 0.071), TEAL)
    b.box((0, 1.816, 0.077), (1.34, 0.012, 0.012), BRASS)
    for x in (-0.32, 0.32):
        b.box((x, 1.958, 0.027), (0.022, 0.234, 0.047), BRONZE)
    for x in np.linspace(-0.576, 0.576, 9):
        b.fastener((x, 0.971, 0.207), Z, 0.0078, BRASS)
    wing(b, (0, 2.188, 0.085), 0.074)
    b.bake(32)


def satchel():
    b = Surface("Satchel")
    pillow(
        b, (0, 0.132, 0), 0.353, 0.254, 0.141, 0.041, OCHRE, STRAP, n=6, wrinkle=0.003
    )
    pillow(
        b, (0, 0.105, 0.078), 0.322, 0.174, 0.081, 0.034, "a8642c:5", BRONZE, 5, 0.005
    )
    b.conduit(
        [(-0.081, 0.264, 0), (-0.065, 0.331, 0), (0.063, 0.331, 0), (0.082, 0.264, 0)],
        0.012,
        STRAP,
        8,
        0.035,
        5,
    )
    for x in (-0.081, 0.081):
        b.box((x, 0.277, 0), (0.039, 0.014, 0.036), BRASS)

    # A cut flap rolls across the top and drapes over the front pocket.
    def q(a, t):
        x = a * 0.18
        if t < 0.42:
            y = 0.264 + 0.025 * sin(t / 0.42 * pi * 0.88)
            z = -0.08 + 0.15 * t / 0.42
        else:
            y = (
                0.273
                - 0.123 * (t - 0.42) / 0.58
                - 0.016 * (1.0 - a * a) * (t - 0.42) / 0.58
            )
            z = 0.07 + 0.064 * sin(min(1.0, (t - 0.42) / 0.37) * pi * 0.5)
        return np.array(
            [x, y + 0.006 * sin(8 * a + t * 2), z + 0.004 * cos(11 * a + 8 * t)]
        )

    def strip(a):
        return [q(a, t) for t in np.linspace(0, 1, 14)]

    for a in np.arange(-1, 1, 0.1):
        path = strip(a)
        other = strip(a + 0.1)
        for j in range(1, len(path)):
            b.face([path[j - 1], path[j], other[j], other[j - 1]], "e69b43:5")
    for a in (-1, 1):
        b.conduit(strip(a), 0.0035, STRAP, 5, 0.004, 1)
    b.conduit([q(a, 1) for a in np.linspace(-1, 1, 28)], 0.003, STRAP, 5, 0.005, 1)
    for i in range(28):
        a = (i - 14) / 14
        b.beam(
            q(a, 1) + [0, 0.006, 0.001],
            q(a + 0.041, 1) + [0, 0.006, 0.001],
            0.0018,
            0.0017,
            HEM,
        )
    for sign in (-1, 1):
        x = sign * 0.109
        b.box((x, 0.180, 0.139), (0.036, 0.116, 0.014), STRAP)
        b.box((x, 0.079, 0.125), (0.033, 0.078, 0.012), STRAP)
        b.box((x, 0.126, 0.132), (0.041, 0.034, 0.012), BRONZE)
        lip(b, (x, 0.124, 0.15), 0.048, 0.056, 0.009, 0.005, 0.006, GILT, n=3)
        b.box((x, 0.121, 0.152), (0.004, 0.037, 0.01), BRASS)
        b.fastener((x, 0.218, 0.149), Z, 0.006, BRASS)
        b.fastener((x, 0.067, 0.134), Z, 0.005, BRASS)
        b.band((sign * 0.172, 0.196, 0), (sign * 0.204, 0.196, 0), 0.018, BRASS, 10)
    b.band((0, 0.176, 0.135), (0, 0.176, 0.146), 0.031, TEAL, 16)
    wing(b, (0, 0.176, 0.149), 0.0175)
    b.bake(52)


def arm():
    b = Surface("Reach")
    cuff = "426b76:5"
    leather = "b16a35:5"
    fingers = "b16a35:14"
    # Origin follows the centre of the handle. Knitted glove with a bent thumb.
    pillow(b, (0.006, 0.017, -0.018), 0.106, 0.071, 0.05, 0.024, leather, None, 4)
    b.band((0.012, 0.016, -0.011), (0.109, 0.012, 0.029), 0.038, leather, 12, 0.033)
    for i in range(4):
        x = (i - 1.5) * 0.0204
        y = 0.037 - 0.005 * (i - 2) ** 2
        b.conduit(
            [
                (x, y, -0.021),
                (x, y, 0.024),
                (x - 0.004, -0.007, 0.025),
                (x - 0.006, -0.017, 0.008),
            ],
            0.0115,
            fingers,
            9,
            0.016,
            4,
        )
        b.band((x - 0.012, -0.019, 0.007), (x, -0.016, 0.006), 0.009, fingers, 7)
    b.conduit(
        [
            (0.043, 0.017, -0.018),
            (0.059, -0.004, 0.024),
            (0.042, -0.016, 0.043),
            (0.012, -0.015, 0.036),
        ],
        0.014,
        leather,
        10,
        0.022,
        5,
    )
    b.band((0.012, -0.015, 0.036), (0.004, -0.013, 0.035), 0.013, leather, 9, 0.005)
    axis = v([1.0, 0.14, 0.52])

    def here(t):
        return v([0.087, 0.011, 0.02]) + t * axis

    rings = [
        (-0.007, 0.036, CREAM),
        (0.001, 0.044, cuff),
        (0.032, 0.046, cuff),
        (0.036, 0.047, BRONZE),
        (0.045, 0.068, cuff),
        (0.072, 0.075, cuff),
        (0.082, 0.069, cuff),
        (0.115, 0.078, cuff),
        (0.127, 0.072, cuff),
        (0.155, 0.079, cuff),
        (0.32, 0.096, cuff),
        (0.455, 0.107, cuff),
        (0.55, 0.108, cuff),
    ]
    for (a, r, c), (a2, r2, _) in zip(rings, rings[1:]):
        b.band(here(a), here(a2), r, c, 14, r2, False)
    for i in range(4):
        b.band(
            here(0.002 + i * 0.008),
            here(0.005 + i * 0.008),
            0.047,
            "627f7e:5" if i != 1 else CREAM,
            12,
            0.047,
            False,
        )
    b.band(here(0.201), here(0.225), 0.089, DARKWOOD, 14, ends=False)
    b.band(here(0.203), here(0.207), 0.090, BRASS, 14, ends=False)
    b.band(here(0.224), here(0.227), 0.090, BRASS, 14, ends=False)
    b.bake(28)


def strap():
    b = Surface("Strap")
    # Closed cloth ribbon. The strap is pinned at both lugs and deformed
    # around its rest curve in bag-local space by the case material.
    points = np.array(
        [
            (-0.19, 0.194, 0),
            (-0.23, 0.12, 0.055),
            (-0.21, 0.043, 0.141),
            (-0.052, 0.023, 0.163),
            (0.127, 0.016, 0.173),
            (0.222, 0.055, 0.131),
            (0.229, 0.174, 0.048),
            (0.193, 0.196, 0.001),
        ]
    )
    path = []
    for i in range(len(points) - 1):
        a, b0, d, e = (
            points[max(0, i - 1)],
            points[i],
            points[i + 1],
            points[min(len(points) - 1, i + 2)],
        )
        for t in np.linspace(0, 1, 9, endpoint=False):
            path.append(
                0.5
                * (
                    2 * b0
                    + (-a + d) * t
                    + (2 * a - 5 * b0 + 4 * d - e) * t * t
                    + (-a + 3 * b0 - 3 * d + e) * t * t * t
                )
            )
    path.append(points[-1])

    def row(i, s):
        n = norm(path[min(i + 1, len(path) - 1)] - path[max(0, i - 1)])
        u = norm(np.cross(n, Z if abs(n[2]) < 0.88 else X))
        return path[i] + s * u

    for j in range(1, len(path)):
        for a, d, c in [
            (-0.016, -0.014, BRASS),
            (-0.014, 0.014, STRAP),
            (0.014, 0.016, BRASS),
        ]:
            b.face([row(j - 1, a), row(j - 1, d), row(j, d), row(j, a)], c)
    b.bake(16)


def paper():
    b = Surface("Ticket")
    # Follow the same curvature as the punch marks. A single wide quad
    # would cut across the raised ink at the apex of the flutter.
    for i in range(12):
        left = -0.079 + i * 0.158 / 12
        right = left + 0.158 / 12
        b.face(
            [
                (left, -0.043, 0),
                (right, -0.043, 0),
                (right, 0.043, 0),
                (left, 0.043, 0),
            ],
            TICKET,
            axis=Z,
        )
    b.box((-0.068, 0.0, 0.001), (0.013, 0.086, 0.0004), BLUE)
    b.box((0.041, 0.0, 0.001), (0.003, 0.086, 0.0004), RUST)
    wing(b, (-0.02, 0.01, 0.0015), 0.016)
    for y, w in [(-0.012, 0.069), (-0.018, 0.069), (-0.025, 0.046)]:
        for j in range(4):
            b.box(
                (-0.018 + (j - 1.5) * w * 0.25, y, 0.0015),
                (w * 0.25, 0.002, 0.0003),
                STRAP,
            )
    for i in range(8):
        b.box((0.048, (i - 3.5) * 0.010, 0.001), (0.002, 0.004, 0.0002), BRONZE)
    for x, z in [
        (0.056, 0.021),
        (0.063, 0.021),
        (0.070, 0.021),
        (0.07, 0.014),
        (0.067, 0.007),
        (0.064, 0.0),
        (0.061, -0.007),
        (0.058, -0.014),
    ]:
        b.band((x, z, 0.001), (x, z, 0.0017), 0.0031, NIGHT, 8)
    b.bake(0)


def door():
    b = Surface("Door")
    b.box((0, 0.516, 0), (0.659, 1.01, 0.076), TEAL)
    b.box((0, 2.01, 0), (0.659, 0.198, 0.076), TEAL)
    for s in (-1, 1):
        b.box((0.292 * s, 1.47, 0), (0.076, 0.90, 0.076), TEAL)
        b.box((0.316 * s, 1.05, 0.042), (0.012, 2.10, 0.007), BRASS)
    lip(b, (0, 1.47, 0.041), 0.594, 0.96, 0.078, 0.022, 0.044, WOOD)
    lip(b, (0, 1.47, 0.065), 0.54, 0.92, 0.053, 0.014, 0.021, BRASS)
    lip(b, (0, 0.674, 0.041), 0.526, 0.532, 0.023, 0.014, 0.011, BRONZE)
    wing(b, (0, 0.684, 0.065), 0.077)
    for i in range(8):
        b.box((0, 0.091 + 0.027 * i, 0.041), (0.43, 0.014, 0.021), IRON)
    b.conduit(
        [
            (-0.203, 0.837, 0.045),
            (-0.203, 0.837, 0.114),
            (0.203, 0.837, 0.114),
            (0.203, 0.837, 0.045),
        ],
        0.015,
        BRASS,
        10,
        0.052,
        4,
    )
    b.bake(24)


LIGHTS = (-5.55, -1.611, 0.0, 1.611, 3.17, 4.87)


def bloom():
    b = Surface("Motes")
    # Exactly one transparent batch for the soft haloes of the opal domes.
    uv = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    for x in LIGHTS:
        for z in (0.397, 1.43):
            b.face([(x + 0.51 * i, 2.11 + 0.51 * j, z) for i, j in uv], FILAMENT, uv=uv)
    b.bake(0)


def coach():
    b = Surface("Saloon")
    # Oak boards, longitudinal luggage racks and a cast-iron door frame.
    for i in range(16):
        b.box(
            (0.0, -0.024, (i + 0.5) * 0.18),
            (13.0, 0.046, 0.178),
            DARKWOOD if i % 2 else WOOD,
        )
    b.box((0, 2.431, 1.39), (13.0, 0.136, 2.98), DARKWOOD)
    b.box((0, -0.09, 1.39), (13.0, 0.11, 2.98), SEAM)
    b.box((0, 1.223, 2.94), (12.73, 2.53, 0.18), TEAL)
    for y in (0.14, 0.88, 2.21):
        b.box((0, y, 2.829), (12.73, 0.105, 0.046), DARKWOOD)
        b.box((0, y + 0.029, 2.802), (12.73, 0.016, 0.021), BRASS)
    for x in [-6, -4.8, -3.2, -1.6, 0, 1.6, 3.2, 4.8, 6]:
        b.box((x, 1.04, 2.795), (0.062, 2.18, 0.052), BRONZE)
        b.box((x, 1.51, 2.808), (1.15, 0.92, 0.034), DARKWOOD)
        b.box((x, 1.51, 2.778), (1.06, 0.84, 0.031), NIGHT)
    for j in [-6.35, 6.35]:
        b.box((j, 1.22, 1.45), (0.1, 2.44, 3.2), BLUE)
        for i in range(13):
            b.box((j * 0.983, 1.04, 0.09 + i * 0.224), (0.044, 2.18, 0.031), BRONZE)
        b.box((j * 0.965, 1.103, 1.56), (0.22, 2.21, 1.07), TEAL)
        for z in (0.98, 2.14):
            b.box((j * 0.954, 1.09, z), (0.134, 2.21, 0.124), DARKWOOD)
            b.box((j * 0.938, 1.09, z), (0.12, 2.23, 0.04), BRONZE)
        for y in (0.14, 0.88, 2.1):
            b.box((j * 0.942, y, 1.56), (0.064, 0.049, 1.06), BRASS)
        for col, radius, off in [
            (BRASS, 0.431, 0.944),
            (NIGHT, 0.404, 0.932),
            (GLASS, 0.362, 0.92),
        ]:
            b.band(
                (j * off, 1.47, 1.56), (j * off - 0.093, 1.47, 1.56), radius, col, 24
            )
        b.box((j * 0.894, 1.47, 1.56), (0.037, 0.068, 0.843), BRONZE)
        b.box((j * 0.904, 0.545, 1.56), (0.036, 0.069, 0.616), BRASS)
        for i in range(4):
            b.box((j * 0.932, 0.222 + 0.051 * i, 1.56), (0.048, 0.033, 0.67), IRON)
        b.box((j * 0.937, 2.22, 1.56), (0.131, 0.081, 0.521), FILAMENT)
        b.box((j * 0.94, 1.19, 0.0), (0.69, 2.38, 0.15), NIGHT)
    for x in [-5.38, -4.34, -3.24, -1.60, 0.0, 1.6, 3.2, 4.8, 6.25]:
        b.box((x, 2.33, 1.46), (0.08, 0.14, 2.96), TEAL)
        b.box((x, 2.261, 1.46), (0.045, 0.023, 3.0), BRASS)
    for x in [-3.95, -2.39, 2.39, 3.95]:
        b.box((x, 1.132, 0.0), (0.23, 2.26, 0.21), NIGHT)
        b.box((x, 1.07, 0.124), (0.08, 2.13, 0.04), BRONZE)
        b.conduit(
            [(x, 0.45, 0.121), (x, 0.45, 0.42), (x, 2.236, 0.42), (x, 2.236, 0.11)],
            0.023,
            BRASS,
            10,
            0.137,
            3,
        )
        for y in [0.65, 1.646, 1.698, 2.048]:
            b.band((x, y, 0.42), (x, y + 0.033, 0.42), 0.036, COPPER, 10)
        for z in (0.72, 1.82):
            b.band((x, 0, z), (x, 2.32, z), 0.019, BRASS, 9)
            for t in [0.0, 0.762, 2.21]:
                b.band((x, t, z), (x, t + 0.085, z), 0.032, BRONZE, 10)
    for x in (-3.17, 3.17):
        b.box((x, 2.245, 0.0), (1.53, 0.28, 0.212), TEAL)
        b.box((x, 2.157, 0.14), (1.52, 0.048, 0.055), BRONZE)
        b.box((x, 2.245, 0.129), (0.336, 0.046, 0.044), DAY)
        b.box((x, 0.026, 0.113), (1.57, 0.048, 0.19), BRONZE)
        for j in (-1, 1):
            b.box((x + j * 0.722, 1.063, 0.0), (0.12, 2.124, 0.11), TEAL)
    for x in LIGHTS:
        y = 2.251
        for z in (0.397, 1.43):
            for d, r, r2, c in [
                (0.0, 0.128, 0.181, TEAL),
                (0.042, 0.157, 0.157, BRASS),
                (0.064, 0.151, 0.164, BRONZE),
                (0.085, 0.14, 0.118, FILAMENT),
                (0.127, 0.118, 0.06, FILAMENT),
            ]:
                b.band((x, y - d, z), (x, y - d - 0.042, z), r, c, 16, r2)
    for x in [-1.6, 0, 1.6, 4.79, -4.78]:
        b.box((x, 2.062, 0.275), (1.565, 0.028, 0.025), BRASS)
        for z in (0.2, 0.275, 0.347, 0.419, 0.491):
            b.band((x - 0.8, 2.055, z), (x + 0.8, 2.055, z), 0.012, BRONZE, 8)
        for dx in (-0.688, 0.688):
            b.conduit(
                [(x + dx, 2.051, 0.08), (x + dx, 2.051, 0.527), (x + dx, 2.32, 0.527)],
                0.015,
                BRASS,
                8,
                0.083,
                3,
            )
    for z in (0.882, 1.946):
        b.band((-6.4, 2.103, z), (6.4, 2.103, z), 0.022, BRASS, 12)
        for x in [-4.79, -3.2, -1.6, 0.0, 1.6, 3.2, 4.8, 6.4]:
            b.band((x, 2.06, z), (x, 2.304, z), 0.025, TEAL, 8)
    b.bake(26)


def straps():
    b = Surface("Loops")
    for x in [-4.69, -3.13, -1.49, -0.756, -0.13, 0.756, 1.49, 2.22, 3.14, 4.69]:
        b.box((x, 0.0, 0), (0.071, 0.068, 0.062), BRONZE)
        b.box((x, -0.091, 0), (0.036, 0.177, 0.017), STRAP)
        b.fastener((x, -0.065, 0.011), Z, 0.012, BRASS)
        b.conduit(
            [
                (x, -0.151, 0),
                (x - 0.105, -0.293, 0),
                (x + 0.105, -0.293, 0),
                (x, -0.151, 0),
            ],
            0.013,
            CREAM,
            7,
            0.042,
            3,
        )
        b.box((x, -0.156, 0.0), (0.064, 0.038, 0.032), BRASS)
    b.bake(12)


def viaduct():
    b = Surface("Viaduct")
    # The station is on a quay above the harbour. Cast arches register
    # the train's deceleration on the foreground parallax plane.
    b.box((0, -0.14, -2.66), (67, 0.22, 5.2), IRON)
    for n in range(-9, 10):
        x = 3.58 * n - 1.74
        b.box((x, 1.866, -3.5), (0.33, 3.82, 0.46), TEAL)
        b.box((x, 0.274, -3.5), (0.55, 0.634, 0.68), IRON)
        b.box((x, 0.548, -3.5), (0.65, 0.102, 0.72), BRASS)
        b.box((x, 2.67, -3.51), (0.57, 0.28, 0.57), BRONZE)
        b.arch((x + 1.79, 2.74, -3.52), 1.79, 0.245, 0.43, IRON, n=14, height=1.54)
        b.arch((x + 1.79, 2.74, -3.266), 1.79, 0.06, 0.06, BRASS, n=14, height=1.54)
        b.box((x, 2.04, -3.231), (0.185, 0.46, 0.151), BRONZE)
        b.box((x, 2.05, -3.153), (0.151, 0.337, 0.053), FILAMENT if n % 2 == 0 else DAY)
        b.box((x + 1.79, 0.60, -4.71), (3.61, 0.061, 0.075), BRONZE)
        b.box((x + 1.79, 0.314, -4.71), (3.61, 0.044, 0.054), IRON)
        for i in range(3):
            b.box((x + 0.32 + i * 1.22, 0.29, -4.71), (0.058, 0.65, 0.074), IRON)
        for j in range(2):
            b.box((x + 1.82, 4.39 + j * 0.2, -3.54), (3.7, 0.11, 0.11), BRONZE)
    # The dark steps mentioned on the radio and their return strip lights.
    for i in range(17):
        b.box((2.73 + i * 0.26, 0.09 + i * 0.174, -4.128), (0.28, 0.185, 1.57), BLUE)
        b.box(
            (2.73 + i * 0.26, 0.09 + i * 0.174, -3.331), (0.24, 0.031, 0.032), FILAMENT
        )
    b.beam((2.54, 0.89, -3.24), (7.04, 3.87, -3.24), 0.05, 0.06, BRASS)
    b.bake(12)


def harbour():
    b = Surface("Harbour")
    b.face(
        [(-370, -160, -72), (370, -160, -72), (370, 160, -72), (-370, 160, -72)],
        "89b2df:11",
    )
    b.face(
        [(-370, -1.75, 0), (370, -1.75, 0), (370, -1.75, -72), (-370, -1.75, -72)],
        "144069:12",
    )
    rng = np.random.default_rng(37)
    for z, near, step, col in [
        (-48, 69, 5.2, "667788"),
        (-37, 57, 4.3, "4e6974"),
        (-28, 52, 4.0, "455762"),
    ]:
        for x in np.arange(-near, near, step):
            y = 2.34 + rng.random() * 5.71
            if -8 < x < 19:
                y -= 3.3
            y = max(0.29, y)
            z0 = z + rng.random() * 3
            b.box((x, (y - 2.3) * 0.5, z0), (step * 0.87, y + 2.3, 2.75), col)
            b.box((x, y, z0), (step, 0.36, 3.1), BLUE)
            b.box((x, y + 0.58, z0), (0.61, 1.18, 0.79), IRON)
            for a in [-1, -0.5, 0, 0.5, 1]:
                for j in range(2 if y > 1.34 else 1):
                    if rng.random() < 0.64:
                        b.box(
                            (x + a * step * 0.28, y - 0.61 - j * 1.4, z0 + 1.405),
                            (0.244, 0.35, 0.052),
                            FILAMENT,
                        )
            if rng.random() < 0.45:
                b.band((x + 0.7, y, z0), (x + 0.7, y + 2.92, z0), 0.27, col, 6, 0.18)
                b.box((x + 0.7, y + 2.97, z0), (0.17, 0.15, 0.16), RED)
    # Freight bridge across the estuary, then crane arms and tension lines.
    for i in range(10):
        x = 12.9 * (i - 5)
        b.arch((x, -2.73, -18.31), 6.39, 0.28, 0.72, IRON, 17, height=3.27)
        b.box((x, 0.758, -18.31), (12.94, 0.44, 0.78), IRON)
        b.box((x, 1.15, -18.31), (12.94, 0.043, 0.36), BLUE)
        b.box((x + 6.45, -0.88, -18.31), (0.81, 3.60, 0.93), IRON)
        for j in range(5):
            b.box((x - 5.3 + j * 2.61, 1.03, -18.31), (0.062, 0.51, 0.06), IRON)
            b.box((x - 5.3 + j * 2.61, 0.73, -17.89), (0.18, 0.18, 0.065), FILAMENT)
    for x, z, h in [
        (-22, -19.52, 9.35),
        (-9.43, -16.32, 7.44),
        (-6.08, -21.44, 6.21),
        (12.14, -21.42, 5.53),
        (18.55, -22.63, 8.84),
        (31, -17.51, 8.04),
    ]:
        for s in (-1, 1):
            b.beam((x + 0.98 * s, -2, z), (x + 0.29 * s, h, z), 0.21, 0.26, IRON)
        b.box((x - 0.18, h - 1.38, z), (2.65, 0.24, 1.18), TEAL)
        b.box((x - 0.63, h - 0.812, z), (0.88, 1.26, 0.98), BLUE)
        b.box((x - 0.61, h - 0.71, z + 0.49), (0.62, 0.27, 0.103), FILAMENT)
        for dy in (-0.13, 0.18):
            b.beam(
                (x - 2, h - 1 + dy, z), (x + 5.15, h + 0.18 + dy, z), 0.111, 0.16, IRON
            )
        b.beam((x - 2, h - 0.96, z), (x, h + 1.15, z), 0.055, 0.065, IRON)
        b.beam((x + 5.09, h + 0.33, z), (x, h + 1.15, z), 0.052, 0.06, IRON)
        b.box((x, h + 1.14, z), (0.19, 0.24, 0.148), RED)
        b.box((x + 4.47, h - 1.24, z), (0.034, 2.6, 0.045), IRON)
        b.box((x + 4.47, h - 2.68, z), (0.21, 0.31, 0.28), BRONZE)
    # Landfall clock tower and two chimneys behind the bridge.
    for x, z, h in [(-12.0, -27.0, 12.1), (-15.5, -31, 8.05), (16.64, -30, 10.64)]:
        b.band((x, 1.0, z), (x, h, z), 1.86, BLUE, 12, 1.082)
        b.band((x, h - 0.66, z), (x, h + 0.337, z), 1.342, IRON, 12)
        b.band((x, h + 0.337, z), (x, h + 2.631, z), 1.333, TEAL, 12, 0.12)
        b.band((x, h - 0.41, z + 1.21), (x, h - 0.41, z + 1.31), 0.414, FILAMENT, 18)
        b.box((x, h + 2.49, z), (0.05, 1.543, 0.05), IRON)
        b.box((x, h + 3.27, z), (0.153, 0.16, 0.164), RED)
    b.bake(0)


def ghost():
    b = Surface("Reflection")
    dark = "142531"
    # Only the reflection is visible. Shoulders and a cast collar sit at the
    # depth of the virtual image, so the mark moves correctly with the eye.
    for j in (-1, 1):
        # Rounded shoulder castings and the two steam couplings.
        p = (j * 0.313, 0.006, -0.162)
        for a, d, r, r2, c in [
            (-0.11, -0.073, 0.132, 0.174, BRONZE),
            (-0.073, -0.047, 0.174, 0.182, BRASS),
            (-0.047, 0.047, 0.182, 0.172, "713928"),
            (0.047, 0.133, 0.172, 0.138, "79422d"),
            (0.133, 0.179, 0.138, 0.071, "924b30"),
            (0.179, 0.19, 0.071, 0.019, "9e6038"),
        ]:
            b.band(p + a * Y, p + d * Y, r, c, 17, r2, False)
        a = (j * 0.216, 0.074, -0.244)
        end = (j * 0.27, 0.232, -0.27)
        b.band(a, end, 0.043, dark, 9)
        b.band(end, end + 0.035 * Y, 0.058, BRONZE, 10)
        b.band(end + 0.031 * Y, end + 0.039 * Y, 0.055, BRASS, 10)
    # The reflected face remains unreadable. The same pair of porcelain lights
    # used on Seven's brow is the only accent above the collar.
    pillow(b, (0, 0.028, -0.131), 0.525, 0.437, 0.249, 0.165, dark, None, 7)
    b.band((0, 0.042, -0.093), (0, 0.215, -0.103), 0.096, dark, 14, 0.106)
    for y, d, r, r2, color in [
        (0.167, 0.215, 0.071, 0.104, dark),
        (0.215, 0.298, 0.104, 0.101, "342f2d"),
        (0.298, 0.362, 0.101, 0.062, dark),
        (0.362, 0.371, 0.062, 0.02, BRONZE),
    ]:
        b.band((0, y, -0.074), (0, d, -0.074), r, color, 14, r2, False)
    for j in (-1, 1):
        b.beam(
            (j * 0.006, 0.281, 0.032), (j * 0.093, 0.298, 0.009), 0.029, 0.011, BRONZE
        )
        b.beam((j * 0.004, 0.277, 0.035), (j * 0.082, 0.284, 0.018), 0.012, 0.012, DAY)
        b.beam(
            (j * 0.073, 0.231, -0.004), (j * 0.091, 0.267, 0.009), 0.037, 0.026, IRON
        )
    b.beam((0, 0.281, 0.041), (0, 0.37, 0.004), 0.021, 0.021, BRONZE)
    b.arch(
        (0, 0.22, 0.019),
        0.212,
        0.04,
        0.058,
        BRASS,
        n=21,
        sweep=(pi, 2 * pi),
        height=0.148,
    )
    b.arch(
        (0, 0.214, 0.013),
        0.189,
        0.046,
        0.051,
        IRON,
        n=20,
        sweep=(pi, 2 * pi),
        height=0.137,
    )
    b.arch(
        (0, 0.21, 0.013),
        0.16,
        0.022,
        0.046,
        BRONZE,
        n=19,
        sweep=(pi, 2 * pi),
        height=0.128,
    )
    wing(b, (0, -0.052, 0.021), 0.077)
    b.band((0, -0.052, 0.027), (0, -0.052, 0.033), 0.012, DAY, 16)
    b.bake(18)


if __name__ == "__main__":
    for fn in [
        bench,
        bay,
        satchel,
        arm,
        strap,
        paper,
        bloom,
        coach,
        door,
        straps,
        viaduct,
        harbour,
        ghost,
    ]:
        if len(sys.argv) == 1 or fn.__name__ in sys.argv:
            fn()

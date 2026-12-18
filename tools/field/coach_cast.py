"""Build the passengers of the rear coach in one indexed draw.

Use the same NumPy and embreex environment as seat_build.py. Follow with
Godot --headless --path . --script res://tools/field/seat_mesh.gd -- riders.
The rig's joint selector lives above the finish id in the UV2.y channel.
"""

from math import cos, sin, pi
from pathlib import Path

import numpy as np

import hall_form as form
from hall_form import Surface, Y

form.BAKE = Path("tmp/answer/riders/mesh")
form.BAKE.mkdir(parents=True, exist_ok=True)
ao = form.visibility
form.visibility = lambda p, n, tri, rays: ao(4.0 * p, n, tri, rays)

NIGHT = "17212e"
TAR = "1d1a22"
BRASS = "e0a250:1"
HEM = "91724d"
COPPER = "c57943:1"
TEAL = "327e84"
NAVY = "163b50"
STORM = "405569"
BOOT = "402623"
LEATHER = "79422b"
KNIT = "d34325"
MILK = "f4e0b4"
SKIN = "df9569"
LENS = "397e8d:2"
LAMP = "ffde91:3"


class Carving(Surface):
    joint = 0

    def face(self, *args, **kwargs):
        count = len(self.data)
        super().face(*args, **kwargs)
        for i in range(count, len(self.data)):
            v = self.data[i]
            self.data[i] = v[:9] + (self.joint * 8.0 + v[9],) + v[10:]

    def turn(self, profile, cloth, n=12, shift=(0, 0, 0)):
        # A stack of elliptical cross sections with a moving centre line.
        # Each row is height, half-width, depth, longitudinal offset.
        steps = np.arange(n + 1) * (2 * pi / n)
        rings, wraps = [], []
        for i, (h, x, z, off) in enumerate(profile):
            xx, zz = np.cos(steps), np.sin(steps)
            a = np.column_stack((x * xx, np.full(n + 1, h), z * zz + off)) + shift
            rings.append(a)
            lo, hi = profile[max(0, i - 1)], profile[min(len(profile) - 1, i + 1)]
            tang = np.column_stack((-x * zz, np.zeros(n + 1), z * xx))
            step = np.column_stack(
                (
                    (hi[1] - lo[1]) * xx,
                    np.full(n + 1, hi[0] - lo[0]),
                    (hi[2] - lo[2]) * zz + hi[3] - lo[3],
                )
            )
            cross = np.cross(step, tang)
            wraps.append(
                cross / np.maximum(1e-8, np.linalg.norm(cross, axis=1)[:, None])
            )
        for j in range(1, len(profile)):
            row, nxt = rings[j - 1], rings[j]
            r, s = wraps[j - 1], wraps[j]
            for i in range(n):
                self.face(
                    (row[i], nxt[i], nxt[i + 1], row[i + 1]),
                    cloth,
                    (r[i], s[i], s[i + 1], r[i + 1]),
                )
        self.face(rings[0][:-1], cloth, axis=-Y)
        self.face(rings[-1][:-1], cloth, axis=Y)

    def round(self, center, radii, colour, n=10, bands=5):
        x, y, z = radii
        self.turn(
            [
                (y * sin(a), x * cos(a), z * cos(a), 0)
                for a in np.linspace(-1.47, 1.47, bands + 1)
            ],
            colour,
            n,
            center,
        )

    def cuff(self, a, b, r, colour, band, m=0.79):
        a, b = np.array(a), np.array(b)
        v = b - a
        self.band(a, b, r, colour, n=9, r2=r * m)
        self.band(a + v * 0.77, a + v * 0.91, r * (m + 0.09), band, n=9, ends=False)

    def lens(self, x, y, z, r, mount, glass):
        self.band((x, y, z - 0.022), (x, y, z + 0.002), r, mount, n=12)
        self.band((x, y, z + 0.002), (x, y, z + 0.006), r * 0.85, glass, n=12)
        self.band(
            (x - r * 0.28, y + r * 0.34, z + 0.006),
            (x - r * 0.28, y + r * 0.34, z + 0.008),
            r * 0.17,
            MILK,
            n=6,
        )


def legs(b, child):
    size = 0.85 if child else 1
    for side in (-1, 1):
        b.joint = (1 if side == -1 else 2) if child else 6
        foot = 0.158 if child else 0.015
        x = (0.087 if child else 0.109) * side
        knee = (x, 0.522, 0.69 if child else 0.761)
        b.band(
            (x * 0.88, 0.532, 0.347),
            knee,
            0.094 * size,
            STORM if child else NIGHT,
            10,
            0.082 * size,
        )
        b.round(
            knee,
            (0.082 * size, 0.084 * size, 0.092 * size),
            STORM if child else NIGHT,
            8,
            4,
        )
        z = knee[2] + 0.008
        b.band(
            knee,
            (x, foot + 0.094, z + 0.035),
            0.077 * size,
            NIGHT,
            n=9,
            r2=0.057 * size,
        )
        b.band(
            (x, foot + 0.056, z + 0.034),
            (x, foot + 0.225, z + 0.017),
            0.059 * size,
            LEATHER,
            n=9,
            r2=0.074 * size,
        )
        b.band(
            (x, foot + 0.19, z + 0.019),
            (x, foot + 0.231, z + 0.017),
            0.076 * size,
            TEAL if child else BOOT,
            n=9,
        )
        b.box((x, foot + 0.198, z + 0.09 * size), (0.048, 0.021, 0.009), BRASS)
        b.round(
            (x, foot + 0.062, z + 0.094),
            (0.076 * size, 0.066, 0.135 * size),
            BOOT,
            10,
            4,
        )
        b.round(
            (x, foot + 0.017, z + 0.094), (0.078 * size, 0.022, 0.14 * size), TAR, 8, 3
        )


def child(b):
    b.at((1.307, 0, 0))
    legs(b, True)
    b.joint = 3
    b.turn(
        [
            (0.51, 0.166, 0.126, 0.403),
            (0.57, 0.187, 0.133, 0.402),
            (0.71, 0.138, 0.113, 0.406),
            (0.826, 0.168, 0.123, 0.415),
            (0.881, 0.154, 0.106, 0.408),
            (0.904, 0.071, 0.071, 0.405),
        ],
        TEAL,
    )
    b.turn([(0.51, 0.169, 0.128, 0.403), (0.536, 0.18, 0.135, 0.403)], NAVY)
    # The same ochre book bag rests on the knees after the insert.
    b.joint = 11
    b.turn(
        [
            (0.567, 0.123, 0.069, 0.625),
            (0.595, 0.152, 0.085, 0.617),
            (0.826, 0.145, 0.084, 0.568),
            (0.854, 0.116, 0.059, 0.56),
        ],
        "af5e28",
    )
    b.turn(
        [
            (0.736, 0.148, 0.096, 0.598),
            (0.825, 0.155, 0.092, 0.57),
            (0.864, 0.131, 0.054, 0.545),
        ],
        "e69837",
    )
    for i in [-1, 1]:
        b.beam(
            (0.094 * i, 0.844, 0.64), (0.094 * i, 0.678, 0.697), 0.024, 0.011, LEATHER
        )
        b.box((0.094 * i, 0.726, 0.694), (0.036, 0.026, 0.014), BRASS)
    b.lens(0, 0.773, 0.688, 0.029, BRASS, TEAL)
    b.conduit(
        [
            (-0.054, 0.849, 0.56),
            (-0.043, 0.897, 0.544),
            (0.044, 0.897, 0.544),
            (0.055, 0.849, 0.56),
        ],
        0.012,
        BOOT,
        7,
        0.027,
        2,
    )
    b.joint = 3
    # Near glove supports the bag. The other arm lifts at the elbow.
    for side in [-1, 1]:
        elbow = (0.19 * side, 0.697, 0.518)
        b.round((side * 0.151, 0.822, 0.423), (0.064, 0.074, 0.073), TEAL, 9, 4)
        b.cuff((0.151 * side, 0.82, 0.432), elbow, 0.063, TEAL, NAVY)
        b.round(elbow, (0.053, 0.059, 0.053), TEAL, 9, 4)
        if side == -1:
            b.cuff(elbow, (-0.103, 0.706, 0.721), 0.054, TEAL, "e2ad50")
            b.round((-0.066, 0.713, 0.721), (0.065, 0.047, 0.046), LEATHER, 8, 4)
            b.band((-0.111, 0.733, 0.717), (-0.073, 0.77, 0.709), 0.021, BOOT, n=7)
        else:
            b.joint = 5
            amber = "d48540"
            b.cuff(elbow, (0.22, 0.897, 0.636), 0.053, TEAL, "e2ad50")
            b.round((0.22, 0.936, 0.64), (0.049, 0.06, 0.035), amber, 8, 4)
            for i in range(4):
                dx = (i - 1.5) * 0.021
                knuckle = (0.217 + 1.27 * dx, 0.993 - 0.004 * abs(i - 1.4), 0.641)
                digit = (0.218 + 1.34 * dx, 1.023 - 0.009 * abs(i - 1.4), 0.653)
                b.band((0.22 + dx, 0.95, 0.641), knuckle, 0.012, amber, 7, 0.011)
                b.band(knuckle, digit, 0.011, amber, 7, 0.01)
                b.round(digit, (0.010, 0.012, 0.010), amber, 6, 3)
            b.band((0.201, 0.921, 0.649), (0.152, 0.968, 0.661), 0.018, amber, n=7)
    # Wrapped scarf and swinging tails.
    b.joint = 3
    b.turn(
        [
            (0.824, 0.128, 0.109, 0.435),
            (0.849, 0.159, 0.129, 0.43),
            (0.909, 0.133, 0.122, 0.41),
            (0.944, 0.135, 0.118, 0.409),
        ],
        KNIT,
    )
    b.turn([(0.87, 0.162, 0.14, 0.429), (0.887, 0.145, 0.137, 0.423)], "ff7443")
    b.joint = 4
    b.turn(
        [
            (0.901, 0.06, 0.068, 0.431),
            (0.916, 0.091, 0.11, 0.426),
            (0.974, 0.113, 0.125, 0.416),
            (1.061, 0.116, 0.119, 0.409),
            (1.123, 0.078, 0.087, 0.412),
        ],
        SKIN,
    )
    for side in [-1, 1]:
        b.round((side * 0.108, 0.966, 0.407), (0.036, 0.072, 0.091), BOOT, 8, 4)
        b.band(
            (side * 0.092, 0.934, 0.39),
            (side * 0.135, 0.835, 0.384),
            0.043,
            "462728",
            8,
            0.024,
        )
        b.band(
            (side * 0.133, 0.85, 0.39), (side * 0.14, 0.825, 0.378), 0.031, BRASS, n=8
        )
        b.lens(side * 0.055, 1.014, 0.535, 0.048, COPPER, "254358:2")
    # Side creases on the insulated cap and bronze clasps on the knit.
    for i in [-1, 1]:
        b.band((i * 0.092, 1.077, 0.522), (i * 0.048, 1.164, 0.485), 0.004, HEM, n=5)
        b.band((i * 0.08, 0.914, 0.521), (i * 0.085, 0.948, 0.523), 0.008, BRASS, n=6)
    b.box((0, 1.018, 0.545), (0.026, 0.014, 0.014), BRASS)
    b.round((0, 0.974, 0.54), (0.016, 0.016, 0.019), "df8159", 7, 3)
    b.turn(
        [
            (0.915, 0.099, 0.11, 0.435),
            (0.942, 0.121, 0.132, 0.423),
            (0.963, 0.104, 0.12, 0.441),
        ],
        KNIT,
    )
    b.turn(
        [
            (1.037, 0.134, 0.145, 0.409),
            (1.085, 0.144, 0.15, 0.411),
            (1.149, 0.114, 0.115, 0.415),
            (1.197, 0.036, 0.042, 0.404),
        ],
        "d67b26",
        14,
    )
    b.turn([(1.042, 0.138, 0.149, 0.416), (1.077, 0.146, 0.153, 0.412)], "f2b44b", 14)
    b.round((-0.006, 1.209, 0.4), (0.044, 0.049, 0.045), "ffde80", 9, 4)
    b.lens(0, 1.09, 0.567, 0.028, BRASS, NAVY)
    for i in [-1, 1]:
        b.beam(
            (0.009 * i, 1.087, 0.574), (0.061 * i, 1.112, 0.554), 0.008, 0.006, BRASS
        )
    b.box((0, 1.089, 0.574), (0.012, 0.022, 0.005), MILK)


def worker(b, x, far=False):
    b.at((x, 0, 0))
    legs(b, False)
    b.joint = 9 if far else 7
    coat = "945638" if far else "334656"
    facings = "e0a63a" if far else "59888c"
    b.turn(
        [
            (0.5, 0.201, 0.158, 0.42),
            (0.58, 0.229, 0.166, 0.42),
            (0.791, 0.18, 0.137, 0.433),
            (0.984, 0.224, 0.158, 0.448),
            (1.032, 0.208, 0.143, 0.442),
            (1.08, 0.096, 0.08, 0.435),
        ],
        coat,
    )
    b.turn([(0.62, 0.221, 0.167, 0.424), (0.663, 0.206, 0.171, 0.429)], BOOT)
    b.box((0, 0.642, 0.608), (0.098, 0.055, 0.025), BRASS)
    if far:
        b.beam((-0.18, 1.026, 0.524), (0.104, 0.675, 0.59), 0.034, 0.019, LEATHER)
    for side in [-1, 1]:
        b.round((side * 0.191, 0.975, 0.434), (0.089, 0.086, 0.099), coat, 9, 4)
        b.cuff(
            (0.199 * side, 0.967, 0.443),
            (0.235 * side, 0.746, 0.529),
            0.082,
            coat,
            facings,
            0.9,
        )
        b.round((0.235 * side, 0.74, 0.531), (0.073, 0.076, 0.08), coat, 9, 4)
        b.cuff(
            (0.235 * side, 0.74, 0.531),
            (0.051 * side, 0.679, 0.756),
            0.076,
            coat,
            facings,
        )
        b.round((0.038 * side, 0.687, 0.778), (0.069, 0.057, 0.069), BOOT, 8, 4)
        b.box((0.115 * side, 0.926, 0.584), (0.078, 0.059, 0.025), NAVY)
        b.box((0.115 * side, 0.941, 0.601), (0.077, 0.012, 0.007), BRASS)
    if not far:
        # Foreman's half cape, folded waterproof yoke and two web straps.
        b.turn(
            [
                (0.928, 0.24, 0.169, 0.442),
                (0.973, 0.252, 0.163, 0.445),
                (1.061, 0.194, 0.136, 0.442),
                (1.091, 0.132, 0.119, 0.448),
            ],
            "5d7880",
        )
        b.turn([(0.924, 0.241, 0.17, 0.442), (0.951, 0.248, 0.171, 0.443)], HEM)
        for sig in [-1.0, 1.0]:
            b.beam(
                (sig * 0.151, 1.04, 0.536),
                (sig * 0.123, 0.7, 0.57),
                0.035,
                0.021,
                LEATHER,
            )
            b.box((sig * 0.126, 0.853, 0.589), (0.068, 0.063, 0.013), BOOT)
            b.box((sig * 0.126, 0.852, 0.6), (0.048, 0.034, 0.009), BRASS)
            for k in range(2):
                y = 0.945 - k * 0.055
                b.band(
                    (sig * 0.245, y, 0.434),
                    (sig * 0.244, y - 0.028, 0.443),
                    0.072,
                    HEM,
                    n=9,
                )
    b.band((0, 0.019, 0.834), (0, 0.759, 0.758), 0.018, COPPER, n=8)
    b.band((-0.092, 0.753, 0.759), (0.09, 0.753, 0.759), 0.023, HEM, n=8)
    b.turn(
        [
            (1.012, 0.143, 0.124, 0.443),
            (1.069, 0.168, 0.132, 0.449),
            (1.116, 0.144, 0.121, 0.45),
        ],
        facings,
    )
    b.joint = 10 if far else 8
    b.turn(
        [
            (1.056, 0.085, 0.085, 0.441),
            (1.117, 0.111, 0.121, 0.443),
            (1.229, 0.118, 0.124, 0.437),
            (1.295, 0.098, 0.107, 0.436),
        ],
        "915642",
        12,
    )
    b.turn(
        [
            (1.053, 0.058, 0.07, 0.503),
            (1.086, 0.103, 0.122, 0.471),
            (1.138, 0.123, 0.129, 0.46),
            (1.171, 0.119, 0.119, 0.45),
        ],
        NIGHT,
    )
    b.lens(0, 1.113, 0.595, 0.047, COPPER, TAR)
    for row in range(-2, 3):
        b.box(
            (0, 1.113 + 0.011 * row, 0.603),
            (0.058 - 0.003 * row * row, 0.004, 0.005),
            HEM,
        )
    for side in [-1, 1]:
        b.band(
            (0.115 * side, 1.119, 0.474), (0.126 * side, 1.183, 0.458), 0.033, HEM, n=8
        )
        b.band(
            (0.109 * side, 1.101, 0.481), (0.116 * side, 1.122, 0.478), 0.04, NIGHT, n=8
        )
    for side in [-1, 1]:
        b.lens(side * 0.056, 1.194, 0.556, 0.048, HEM, LENS)
        b.round((0.122 * side, 1.15, 0.438), (0.036, 0.079, 0.069), TAR, 8, 4)
        b.band(
            (0.112 * side, 1.168, 0.436),
            (0.163 * side, 1.168, 0.436),
            0.053,
            COPPER,
            n=10,
        )
        b.band(
            (0.164 * side, 1.168, 0.436), (0.166 * side, 1.168, 0.436), 0.036, NAVY, n=9
        )
    b.turn(
        [
            (1.224, 0.146, 0.159, 0.431),
            (1.282, 0.144, 0.154, 0.426),
            (1.345, 0.098, 0.104, 0.417),
            (1.363, 0.025, 0.04, 0.414),
        ],
        facings,
        12,
    )
    b.turn([(1.215, 0.173, 0.191, 0.454), (1.228, 0.176, 0.19, 0.454)], HEM, 14)
    b.turn([(1.247, 0.149, 0.163, 0.433), (1.279, 0.15, 0.16, 0.428)], NIGHT, 14)
    b.lens(0, 1.292, 0.589, 0.043, BRASS, LAMP)


if __name__ == "__main__":
    mesh = Carving("Passengers")
    child(mesh)
    worker(mesh, 1.893)
    worker(mesh, 4.567, True)
    count = mesh.bake(32)
    if count > 13500:
        raise ValueError(f"coach triangle budget exceeded by {count - 13500}")

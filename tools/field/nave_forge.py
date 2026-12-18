"""Build Grey Line's glazed iron vault and the warning bell.

Lengths are metres. Each shape contributes local positions, smooth/flat normals,
albedo, a material selector and a wear mask. No mesh code runs on the client.
Use with nave_pack.gd. Geometry and its glass grid share the same bay dimensions.
"""

from math import sin, cos, pi, tau
from pathlib import Path
from struct import pack

import numpy as np

WORK = Path("tmp/answer/nave")
WORK.mkdir(exist_ok=True, parents=True)
DARK = "162532"
RIB = "314557"
PAINT = "3e5e68"
BRASS = "b28250"
COPPER = "ad5734"
GILT = "efbc6f"
SHADOW = "171a24"
CLAY = "824a36"
BONE = "d9d7bf"
SHADE = "364153"
GLAZE = "a7deeb"
STEAM = "c8f4ff"
WOOD = "422f29"
SKIN = "855527"
SKIRT = "68422f"
HONEY = "ffc774"
Z = np.array((0.0, 0, 1))
Y = np.array((0.0, 1, 0))
X = np.array((1.0, 0, 0))
points = []
indices = []
v = np.asarray


def rgb(c):
    return [int(c[i : i + 2], 16) / 255.0 for i in (0, 2, 4)]


def unit(x):
    return x / np.linalg.norm(x)


def face(q, c, mode=0, edge=0, normals=None):
    k = len(points)
    if normals is None:
        n = unit(np.cross(v(q[1]) - q[0], v(q[2]) - q[0]))
        normals = [n] * len(q)
    color = rgb(c)
    points.extend((*p, *n, *color, mode, edge) for p, n in zip(q, normals))
    for j in range(2, len(q)):
        indices.extend((k, k + j, k + j - 1))


def finish(name):
    a = np.asarray(points, dtype="<f4")
    assert np.isfinite(a).all()
    with (WORK / (name + ".meshbin")).open("wb") as f:
        f.write(pack("<II", len(points), len(indices)))
        f.write(a.tobytes())
        f.write(np.asarray(indices, dtype="<i4").tobytes())
    print(name, len(points), len(indices) // 3)
    points.clear()
    indices.clear()


def beam(a, b, w, d, c, axis=Z, mode=0, ends=True):
    """Extrude a square section along a structural line."""
    a, b = v(a), v(b)
    n = unit(b - a)
    u = unit(np.cross(n, axis))
    r = np.cross(n, u)
    ring = [
        (w * i * u + d * j * r) / 2 for i, j in ((1, -1), (1, 1), (-1, 1), (-1, -1))
    ]
    for j in range(4):
        p, q = ring[j - 1], ring[j]
        face([a + p, a + q, b + q, b + p], c, mode, 0.15 if j in (1, 3) else 0.0)
    if ends:
        face([a + p for p in ring[::-1]], c, mode)
        face([b + p for p in ring], c, mode)


def box(x, y, z, w, h, d, c, mode=0):
    beam((x, y - h / 2, z), (x, y + h / 2, z), w, d, c, mode=mode)


def tube(a, b, radius, c, n=10, mode=0, ends=True):
    a, b = v(a), v(b)
    d = unit(b - a)
    right = unit(np.cross(d, Y if abs(d[1]) < 0.98 else X))
    up = np.cross(d, right)
    side = [cos(tau * i / n) * right + sin(tau * i / n) * up for i in range(n)]
    for i in range(n):
        p, q = side[i - 1], side[i]
        face(
            [a + radius * p, a + radius * q, b + radius * q, b + radius * p],
            c,
            mode,
            0,
            [p, q, q, p],
        )
    if ends:
        face([a + radius * p for p in side[::-1]], c, mode)
        face([b + radius * p for p in side], c, mode)


def wheel(x, y, z, radius, thickness, d, c, n=32, angle=tau, start=0.0):
    def pos(i):
        t = start + i * angle / n
        return x + radius * cos(t), y + radius * sin(t), z

    for i in range(n):
        beam(pos(i), pos(i + 1), thickness, d, c, ends=False)


def arch(t, z, extra=0):
    return 30 + (11.96 + extra) * cos(t), 10.35 + (6.4 + extra) * sin(t), z


def roof():
    # Six and a half spans, pitched north lights on a barrel vault.
    for i in range(32):
        a, b = i * pi / 32, (i + 1) * pi / 32
        face(
            [arch(a, 6), arch(a, 45), arch(b, 45), arch(b, 6)],
            GLAZE if i not in (14, 17) else RIB,
            2 if i not in (14, 17) else 0,
        )
        x, y, _ = arch(a, 0, -0.07)
        beam((x, y, 6), (x, y, 45), 0.10, 0.13, RIB if i % 4 else DARK, Y, ends=False)
    for z in (6.3, 12, 18, 24, 30, 36, 42, 44.72):
        for i in range(20):
            a, b = i * pi / 20, (i + 1) * pi / 20
            beam(arch(a, z, -0.24), arch(b, z, -0.24), 0.43, 0.24, DARK, ends=False)
            beam(arch(a, z, -0.46), arch(b, z, -0.46), 0.08, 0.42, PAINT, ends=False)
            if i % 2 == 0:
                x, y, _ = arch(a, z, -0.38)
                box(x, y, z, 0.30, 0.26, 0.54, BRASS)
        for x in [18.45, 41.55]:
            box(x, 7.84, z, 0.6, 5.15, 0.7, DARK)
            box(x, 8.10, z, 0.77, 4.32, 0.29, PAINT)
            for y in (5.69, 9.9):
                box(x, y, z, 0.9, 0.21, 0.96, BRASS)
            sign = 1 if x < 30 else -1
            beam((x, 7.95, z), (x + sign * 4.1, 14.87, z), 0.235, 0.18, RIB)
            beam((x, 7.01, z), (x + sign * 4.16, 14.35, z), 0.09, 0.22, BRASS)
            beam((x, 9.20, z), (x + sign * 2.1, 9.2, z), 0.19, 0.3, DARK)
        if z not in (6.3, 44.72):
            beam((18.2, 10.21, z), (41.8, 10.21, z), 0.17, 0.17, DARK)
            for sign in (-1, 1):
                beam((30, 15.61, z), (30 + sign * 7.25, 10.22, z), 0.17, 0.16, PAINT)
                beam((30, 10.28, z), (30 + sign * 6, 14.94, z), 0.085, 0.09, RIB)
            for x, h in ((24, 14.95), (30, 16.34), (36, 14.95)):
                beam((x, 10.12, z), (x, h, z), 0.115, 0.125, RIB)
                box(x, 10.19, z, 0.39, 0.44, 0.25, BRASS)
    for z in [6.01, 44.99]:
        for i in range(32):
            a, b = i * pi / 32, (i + 1) * pi / 32
            u, t = arch(a, z), arch(b, z)
            face([(u[0], 5.29, z), (t[0], 5.29, z), t, u], "4a3731", 5)
        if z > 25:
            continue
        for x in [20.5, 24, 36, 39.5]:
            box(x, 9.0, 6.12, 0.6, 7.2, 0.51, RIB)
            box(x, 8.72, 6.41, 0.22, 6.8, 0.09, BRASS)
            box(x, 9.12, 6.471, 0.1, 2.3, 0.08, HONEY, 3)
        # The overhead dial at the exit repeats the transit authority mark.
        face(
            [
                (30 + 5.07 * cos(tau * i / 60), 10.65 + 5.07 * sin(tau * i / 60), 6.16)
                for i in range(60)
            ],
            "a3d6dc",
            2,
        )
        for r, t, d, col in [
            (5.05, 0.41, 0.29, DARK),
            (4.86, 0.16, 0.38, BRASS),
            (4.3, 0.1, 0.26, RIB),
            (3.2, 0.15, 0.20, RIB),
            (2.6, 0.11, 0.32, BRASS),
        ]:
            wheel(30, 10.65, 6.36, r, t, d, col, 44)
        for i in range(36):
            a = tau * i / 36

            def p(r):
                return (30 + r * cos(a), 10.65 + r * sin(a), 6.29)

            beam(
                p(1.2 if i % 3 == 0 else 3.25),
                p(5.13),
                0.14 if i % 3 == 0 else 0.065,
                0.25,
                DARK,
            )
            beam(p(4.49), p(4.78), 0.12, 0.48, GILT)
        tube((30, 10.65, 6.2), (30, 10.65, 6.7), 1.41, DARK, 24)
        tube((30, 10.65, 6.67), (30, 10.65, 6.76), 1.12, BRASS, 24)
    finish("Ribs")


def clerestory(side):
    x = 30 + 11.98 * side
    for z in range(6, 45, 3):
        face(
            [(x, 5.35, z), (x, 10.62, z), (x, 10.62, z + 3), (x, 5.35, z + 3)],
            STEAM if side > 0 else "61919c",
            4,
        )
        box(x - side * 0.10, 8.31, z, 0.27, 5.01, 0.14, DARK)
        for zz in [z + 0.1, z + 1.44, z + 2.8]:
            box(x - side * 0.8, 5.99, zz, 0.09, 0.96, 0.09, RIB)
    for y, w, h, c, depth in [
        (5.38, 1.25, 0.27, DARK, 0.6),
        (5.45, 1.17, 0.12, BRASS, 0.63),
        (5.92, 0.12, 0.055, PAINT, 0.8),
        (6.4, 0.12, 0.09, BRASS, 0.8),
        (10.31, 0.64, 0.34, RIB, 0.21),
        (9.31, 0.17, 0.15, PAINT, 0.085),
        (7.12, 0.1, 0.11, DARK, 0.08),
    ]:
        box(x - side * depth, y, 25.5, w, h, 39.1, c)
    # Long exposed supply and return sleeves, with couplings every other bay.
    for y, r, c in [(5.03, 0.18, COPPER), (4.72, 0.095, PAINT)]:
        xf = x - side * 0.31
        tube((xf, y, 6.1), (xf, y, 44.85), r, c, 10)
        for z in range(7, 45, 3):
            tube((xf, y, z - 0.11), (xf, y, z + 0.11), r * 1.23, BRASS, 10)
    for z in [12, 18, 24, 30, 36, 42]:
        x1 = x - side * 0.45
        box(x1, 5.52, z, 1.16, 0.94, 0.68, RIB)
        box(x1, 5.42, z, 1.26, 0.134, 0.82, BRASS)
        tube((x1, 5.9, z), (x1, 7.03, z), 0.12, COPPER)
        for j in range(5):
            tube((x1, 6.03 + j * 0.17, z), (x1, 6.12 + j * 0.17, z), 0.216, BONE, 9)
    finish("East" if side > 0 else "West")


def hangers():
    for x in (25.5, 34.5):
        for z in (7.5, 16.5, 25.5, 34.5, 43.5):
            beam((x, 5.3, z), (x, 15.84, z), 0.064, 0.064, DARK)
            tube((x, 5.11, z), (x, 5.47, z), 0.17, BRASS, 8)
            beam((x, 9.37, z), (x, 10.14, z - 1.42), 0.063, 0.068, RIB)
    # Free standing pillars in the nave are topped with deep tied trusses.
    for x in (22.5, 37.5):
        for z in (28.5, 34.5):
            box(x, 7.78, z, 1.08, 5.0, 1.16, DARK)
            box(x, 7.65, z, 1.33, 5.23, 0.65, PAINT)
            for y in (5.52, 5.93, 9.94):
                box(x, y, z, 1.78, 0.23, 1.62, BRASS)
            box(x, 10.23, z, 1.78, 0.38, 3.5, RIB)
            box(x, 7.68, z + 0.606, 0.18, 2.64, 0.19, GLAZE, 3)
    finish("Hangers")


if __name__ == "__main__":
    roof()
    for sign in [-1, 1]:
        clerestory(sign)
    hangers()


def frame():
    # The old lower timbers and their foundations are left in place.
    for sign in (-1, 1):
        x = 30 + sign * 3.1
        box(x, 6.70, 8, 0.64, 3.42, 0.74, PAINT)
        box(x, 6.63, 8.426, 0.33, 3.27, 0.16, DARK)
        for y in (1.68, 3.6, 4.99, 5.27, 6.78, 8.34):
            box(x, y, 8, 0.84, 0.21, 0.91, BRASS)
            for k in (-1, 1):
                tube((x + k * 0.28, y, 8.43), (x + k * 0.28, y, 8.51), 0.056, DARK, 6)
        beam((x, 7.38, 8), (x + sign * 2.92, 5.48, 8), 0.30, 0.35, PAINT)
        beam((x, 8.68, 8), (30 + 2.12 * sign, 10.38, 8), 0.32, 0.56, PAINT)
        tube((x, 8.52, 7.63), (x, 8.52, 8.52), 0.64, DARK, 24)
        tube((x, 8.52, 8.52), (x, 8.52, 8.68), 0.49, BRASS, 24)
        tube((x, 8.52, 8.68), (x, 8.52, 8.8), 0.225, HONEY, 12, 3)
        # Tension cables tie each curved leg into a brass footplate.
        for j in (-1, 1):
            tube(
                (x + j * 0.21, 8.02, 7.55), (x + j * 0.29, 1.08, 7.55), 0.048, COPPER, 7
            )
    box(30, 10.21, 8, 4.9, 0.52, 0.72, RIB)
    box(30, 10.21, 8.38, 4.9, 0.112, 0.12, BRASS)
    tube((26.83, 8.52, 8), (33.17, 8.52, 8), 0.18, DARK, 16)
    finish("Stock")


def bell():
    # Cylindrical profile, including the return lip and the hollow interior.
    profile = [
        (0.06, -0.32, PAINT),
        (0.86, -0.32, SKIN),
        (1.17, -0.47, SKIN),
        (1.30, -0.67, SKIN),
        (1.36, -0.70, GILT),
        (1.37, -0.775, GILT),
        (1.32, -0.84, SKIRT),
        (1.35, -1.02, SKIN),
        (1.40, -1.07, BRASS),
        (1.41, -1.13, BRASS),
        (1.37, -1.16, SKIN),
        (1.40, -1.56, SKIN),
        (1.45, -1.94, SKIN),
        (1.54, -2.35, SKIN),
        (1.63, -2.62, SKIN),
        (1.70, -2.66, BRASS),
        (1.71, -2.74, BRASS),
        (1.67, -2.79, SKIRT),
        (1.78, -3.015, SKIN),
        (1.93, -3.19, BRASS),
        (2.09, -3.26, BRASS),
        (2.1, -3.39, SKIRT),
        (2.22, -3.48, GILT),
        (2.25, -3.59, GILT),
        (2.10, -3.62, SKIRT),
        (1.87, -3.51, SKIRT),
        (1.39, -2.74, "392823"),
        (1.21, -1.26, "2b211c"),
        (0.89, -0.72, DARK),
        (0.02, -0.64, DARK),
    ]
    N = 64
    for j in range(len(profile) - 1):
        r0, y0, c0 = profile[j]
        r1, y1, c1 = profile[j + 1]

        def p(i, r, y):
            return r * sin(tau * i / N), y, r * cos(tau * i / N)

        def normal(i):
            return unit(v(p(i, y0 - y1, r1 - r0)))

        for i in range(N):
            na, nb = normal(i), normal(i + 1)
            face(
                [p(i, r0, y0), p(i, r1, y1), p(i + 1, r1, y1), p(i + 1, r0, y0)],
                c0,
                6,
                int(c0 in (BRASS, GILT)),
                [na, na, nb, nb],
            )
    for i in range(32):
        a = tau * i / 32
        p = v((sin(a), 0, cos(a)))
        tube(p * 1.777 - Y * 3.07, p * 1.862 - Y * 3.07, 0.052, BRASS, 6)
    box(0, 0, 0, 3.76, 0.46, 0.60, WOOD)
    for x in (-1.8, -0.56, 0.56, 1.8):
        box(x, 0, 0, 0.18, 0.55, 0.72, BRASS)
        tube((x, 0, 0.33), (x, 0, 0.42), 0.09, DARK, 7)
    # The operator's broken-wing seal is cast into the curved skirt.
    for sign in (-1, 1):
        z = 1.55 * sign
        wheel(0, -1.87, z, 0.546, 0.075, 0.10, BRASS, 4)
        for i in range(2):
            for d in (-1, 1):
                beam(
                    (d * 0.44, -1.96 - i * 0.18, z),
                    (d * 1.04, -1.63 - i * 0.18, sign * 1.06),
                    0.09,
                    0.10,
                    GILT,
                )
        wheel(0, -1.87, z, 0.32, 0.098, 0.11, GILT, 4)
        tube((0, -1.87, z - 0.1), (0, -1.87, z + 0.1), 0.124, GLAZE, 8, 3)
    finish("Casting")


if __name__ == "__main__":
    frame()
    bell()

"""Greyport's tide recorder, pipe racks, and lined canal. See nave_pack.gd."""

from math import cos, sin, pi

import numpy as np
import nave_forge as forge

from nave_forge import (
    DARK,
    RIB,
    PAINT,
    SHADOW,
    BRASS,
    GILT,
    CLAY,
    COPPER,
    BONE,
    box,
    beam,
    tube,
    finish,
)


def swing(first, quarter_turn):
    # All four visible faces fit inside a shallow reveal in the existing brickwork.
    a = quarter_turn * pi / 2
    basis = np.array([[cos(a), 0.0, sin(a)], [0, 1, 0], [-sin(a), 0.0, cos(a)]])
    for i in range(first, len(forge.points)):
        p = forge.points[i]
        forge.points[i] = (*basis.dot(p[:3]), *basis.dot(p[3:6]), *p[6:])


def vertical(x, z, lo, hi, radius, color, n=8, mode=0):
    tube((x, lo, z), (x, hi, z), radius, color, n, mode, False)


def guilloche(x, y, z):
    # Water levels are not an interaction prompt. Nails hold each brass tab in place.
    box(x, y, z, 0.62, 0.082, 0.022, BRASS)
    for s in [-1, 1]:
        tube((x + 0.267 * s, y, z), (x + 0.267 * s, y, z + 0.022), 0.0165, DARK, 5)


def gauge():
    z = 1.515
    box(0, 2.21, z, 1.07, 2.6, 0.069, DARK)
    box(0, 2.21, z + 0.03, 0.96, 2.51, 0.042, PAINT)
    box(0, 2.18, z + 0.055, 0.75, 2.17, 0.018, SHADOW)
    for s in [-1, 1]:
        box(0.458 * s, 2.18, z + 0.061, 0.022, 2.31, 0.028, BRASS)
        beam((0.56 * s, 3.49, z), (0, 3.98, z), 0.098, 0.132, BRASS)
        box(0.298 * s, 3.10, z + 0.075, 0.051, 0.104, 0.024, CLAY)
    for y in [1.24, 1.45, 1.63, 1.80]:
        guilloche(0, y, z + 0.065)
    for i in range(11):
        box(
            0.02,
            1.89 + 0.064 * i,
            z + 0.063,
            0.29 if i % 5 == 0 else 0.158,
            0.013,
            0.016,
            BONE,
        )
    for r, d, c in ((0.41, 0.105, DARK), (0.356, 0.09, BRASS), (0.315, 0.038, BONE)):
        tube((0, 2.97, z), (0, 2.97, z + 0.122 + 0.07 * (0.4 - r)), r, c, 20)
    for i in range(11):
        a = (-0.21 + 0.142 * i) * pi
        beam(
            (0.267 * cos(a), 2.97 + 0.267 * sin(a), z + 0.135),
            (0.309 * cos(a), 2.97 + 0.309 * sin(a), z + 0.135),
            0.021,
            0.012,
            CLAY if i < 3 else SHADOW,
        )
    beam((-0.08, 2.904, z + 0.15), (0.194, 3.159, z + 0.15), 0.033, 0.016, "842d21")
    tube((0, 2.97, z + 0.14), (0, 2.97, z + 0.17), 0.046, DARK, 8)
    for x in [-0.739, 0.739]:
        vertical(x, 1.54, 0.22, 3.64, 0.084, BRASS)
        for i in range(4):
            vertical(x, 1.54, 1.29 + i * 0.366, 1.34 + i * 0.366, 0.123, PAINT)
    box(0, 1.063, 1.587, 1.75, 0.089, 0.26, RIB)


def pipe_cabinet():
    for j, x in enumerate([-0.64, -0.254, 0.288, 0.647]):
        r = [0.078, 0.157, 0.109, 0.045][j]
        z = 1.54 if j != 1 else 1.515
        vertical(x, z, 0.33, 5.28, r, [BRASS, PAINT, COPPER, DARK][j])
        for y in [0.71, 1.22, 2.7, 3.63, 4.15]:
            vertical(x, z, y, y + 0.115, r + 0.049, DARK)
            vertical(x, z, y + 0.071, y + 0.097, r + 0.054, BRASS)
        if j in (1, 2):
            vertical(x, z, 2.32, 3.165, r + 0.019, "8fa6ae")
            for i in range(5):
                vertical(x, z, 2.4 + i * 0.146, 2.466 + i * 0.146, r + 0.046, BONE)
    for y in [0.6, 1.29, 3.49]:
        box(0, y, 1.557, 1.82, 0.127, 0.205, RIB)
        box(0, y + 0.062, 1.67, 1.79, 0.028, 0.04, BRASS)
    box(0, 1.85, 1.65, 1.10, 0.527, 0.115, PAINT)
    for i in range(5):
        box(0, 1.68 + i * 0.079, 1.71, 0.91, 0.035, 0.048, DARK)


def substation():
    for y, width, d, c in [
        (0.28, 0.55, 3.10, RIB),
        (0.63, 0.085, 3.20, BRASS),
        (0.83, 0.191, 3.17, DARK),
        (4.96, 0.278, 3.17, PAINT),
        (5.172, 0.117, 3.27, BRASS),
        (5.382, 0.296, 3.35, DARK),
    ]:
        box(0, y, 0, d, width, d, c)
    for a in range(4):
        k = len(forge.points)
        box(0, 4.956, 1.598, 2.47, 0.126, 0.043, DARK)
        for x in [-1.352, 1.352]:
            box(x, 2.824, 1.581, 0.182, 4.24, 0.135, DARK)
            box(x, 2.98, 1.662, 0.038, 3.52, 0.045, BRASS)
            for y in [1.015, 3.11, 4.681]:
                box(x, y, 1.633, 0.256, 0.153, 0.151, PAINT)
                box(x, y, 1.708, 0.059, 0.059, 0.031, GILT)
        if a == 0:
            gauge()
        elif a == 1:
            pipe_cabinet()
        else:
            vertical(-0.51, 1.512, 0.55, 5.25, 0.077, PAINT)
            vertical(-0.28, 1.511, 0.55, 5.25, 0.059, COPPER)
            for h in [1.14, 1.63, 2.32, 3.06]:
                box(-0.39, h, 1.54, 0.39, 0.068, 0.16, BRASS)
        swing(k, a)
    finish("TidePost")


def lip(x, y, z, width, height, depth, color, mode=0):
    """A cast plate against the west wall. Its front faces east."""
    bevel = min(0.026, min(width, height, depth) * 0.19)
    outer = min(0.046, min(height, depth) * 0.34)
    front = x + width * 0.5

    def ring(axial, inset):
        u, v = height * 0.5 - inset, depth * 0.5 - inset
        cut = outer - 0.58 * inset
        return [
            (axial, y + a, z + b)
            for a, b in (
                (u, v - cut), (u - cut, v), (-u + cut, v), (-u, v - cut),
                (-u, -v + cut), (-u + cut, -v), (u - cut, -v), (u, -v + cut)
            )
        ]

    back = ring(x - width * 0.5, 0)
    shoulder = ring(front - bevel, 0)
    nose = ring(front, bevel)
    forge.face(nose, color, mode)
    forge.face(back[::-1], color, mode)
    for i in range(8):
        j = (i + 1) % 8
        forge.face([back[i], back[j], shoulder[j], shoulder[i]], color, mode)
        forge.face([shoulder[i], shoulder[j], nose[j], nose[i]], color, mode, 0.9)


def ferrule(x, y, z):
    """Turned insulator on the raised feed, closed back onto the stem."""
    radius = 0.157
    vertical(x, z, y + 0.014, y + 0.067, radius, "acb4a8", 8)
    for side in [-1, 1]:
        angle = np.arange(8) * (side * pi / 4)
        level = y + 0.0405 + side * 0.0265
        ring = [(x + radius * cos(a), level, z + radius * sin(a)) for a in angle]
        end = [(x + 0.086 * cos(a), level + side * 0.014, z + 0.086 * sin(a)) for a in angle]
        for i in range(8):
            forge.face([ring[i - 1], end[i - 1], end[i], ring[i]], RIB, 0, 0.55)


def tie_plate(z):
    for s in [-1, 1]:
        axis = z + s * 1.351
        for y in [0.563, 2.551]:
            lip(6.152, y, axis, 0.18, 0.178, 0.206, DARK)
            tube((6.24, y, axis), (6.271, y, axis), 0.049, BRASS, 6)
            tube((6.27, y, axis), (6.277, y, axis), 0.023, SHADOW, 6)


def service_plate(x, y, z):
    """A pressed iron cover and captive hex stop, all in the original envelope."""
    def rim(axial, inset):
        height, width = 0.2215 - inset, 0.137 - inset
        cut = 0.046 - inset * 0.58
        return [
            (x + axial, y + a, z + b)
            for a, b in (
                (height, width - cut), (height - cut, width),
                (-height + cut, width), (-height, width - cut),
                (-height, -width + cut), (-height + cut, -width),
                (height - cut, -width), (height, -width + cut),
            )
        ]

    def slot(axial, h, w):
        return [(x + axial, y + a, z + b) for a, b in ((h, w), (-h, w), (-h, -w), (h, -w))]

    def stud(axial, radius):
        return [
            (x + axial, y - 0.052 + radius * cos(a), z + radius * sin(a))
            for a in np.arange(6) * pi / 3
        ]

    # Thin copper returns at the two ends tie the cover to the horizontal rails.
    back = rim(-0.0395, 0)
    shoulder = rim(0.0105, 0)
    nose = rim(0.0305, 0.020)
    forge.face(back[::-1], DARK)
    for i in range(8):
        j = (i + 1) % 8
        forge.face([back[i], back[j], shoulder[j], shoulder[i]], DARK)
        trim = COPPER if i in (3, 7) else PAINT
        forge.face([shoulder[i], shoulder[j], nose[j], nose[i]], trim, edge=0.82)

    # The iron slopes up to the aperture. Its brass lining then drops 21 mm
    # to the recessed bed. The stop sits low so the service slot reads above it.
    lip = slot(0.0395, 0.147, 0.075)
    well = slot(0.0185, 0.123, 0.053)
    for i in range(4):
        j = (i + 1) % 4
        a, b = nose[2 * i : 2 * i + 2]
        forge.face([a, b, lip[i]], RIB)
        forge.face([b, nose[2 * j], lip[j], lip[i]], RIB)
        forge.face([lip[i], lip[j], well[j], well[i]], BRASS, edge=0.63)

    seat, head = stud(0.0185, 0.046), stud(0.0385, 0.035)
    # Join the four bed corners to the six flats without a hidden back cap.
    for i, j in ((0, 1), (2, 4)):
        a, b, c = well[i], well[i + 1], well[(i + 2) % 4]
        p, q, r, s = (seat[k % 6] for k in range(j, j + 4))
        forge.face([a, b, q, p], SHADOW)
        forge.face([b, c, r], SHADOW)
        forge.face([b, r, q], SHADOW)
        forge.face([c, s, r], SHADOW)
    for i in range(6):
        j = (i + 1) % 6
        forge.face([seat[i], seat[j], head[j], head[i]], COPPER, edge=0.7)
    forge.face(head, GILT)


def gallery():
    # Suspend conduit under the roof beams, above the playable and enemy volumes.
    for x, r, c in [
        (6.371, 0.194, PAINT),
        (6.759, 0.094, COPPER),
        (14.683, 0.099, BRASS),
    ]:
        tube((x, 3.32, 17.93), (x, 3.32, 41.8), r, c, 10)
        for z in np.arange(18.0, 42, 3.0):
            tube((x, 3.32, z), (x, 3.32, z + 0.129), r + 0.04, DARK, 8, ends=False)
            tube(
                (x, 3.32, z + 0.012),
                (x, 3.32, z + 0.084),
                r + 0.043,
                BRASS,
                8,
                ends=False,
            )
    for z in np.arange(19.5, 42, 3.0):
        for y, h, d, c in [(0.33, 0.212, 0.21, RIB), (2.827, 0.141, 0.196, BRASS)]:
            lip(6.123, y, z, 0.193, h, 2.97, c)
        for s in [-1, 1]:
            lip(6.128, 1.67, z + s * 1.351, 0.162, 2.69, 0.135, PAINT)
            lip(6.20, 1.56, z + s * 1.351, 0.042, 1.89, 0.061, BRASS)
        tie_plate(z)
        if z == 34.5 or z == 25.5:
            continue
        for i in range(3):
            x = 6.086
            zd = z - 0.603 + 0.61 * i
            vertical(x, zd, 0.36, 2.78, 0.086, PAINT if i == 1 else COPPER)
            for j in range(4):
                y = 1.847 + j * 0.146
                ferrule(x, y, zd)
        for h in [0.819, 1.415, 2.512]:
            lip(6.159, h, z, 0.118, 0.128, 1.78, RIB)
        for i in range(4):
            service_plate(6.181, 1.09, z + 0.87 - i * 0.582)
    for z in (18.101, 24.142, 30.066, 35.943, 41.634):
        for y, c, w in [(3.184, DARK, 0.179), (3.12, BRASS, 0.037)]:
            box(10.43, y, z, 8.83, 0.087, w, c)
        for x in [6.246, 14.72]:
            s = 1 if x < 9 else -1
            box(x, 3.112, z, 0.141, 1.535, 0.191, RIB)
            box(x, 2.505, z, 0.183, 0.396, 0.256, PAINT)
            box(x, 2.438, z, 0.214, 0.067, 0.28, BRASS)
            box(x, 3.559, z, 0.54, 0.158, 0.392, DARK)
            box(x + s * 1.27, 3.424, z, 0.22, 0.51, 0.211, PAINT)
            beam((x, 2.31, z), (x + s * 1.41, 3.24, z), 0.127, 0.19, PAINT)
            beam(
                (x, 2.59, z + 0.037),
                (x + s * 1.07, 3.24, z + 0.037),
                0.047,
                0.219,
                BRASS,
            )
        for x in [7.506, 13.034]:
            box(x, 3.042, z, 0.981, 0.177, 0.235, DARK)
            for offset in [-0.32, 0.0, 0.32]:
                box(x + offset, 3.025, z, 0.029, 0.138, 0.279, RIB)
            box(x, 3.026, z, 0.743, 0.089, 0.257, "966739", 3)
    finish("Subway")


def lock():
    for z in [20.806, 27.196]:
        for s in [-1, 1]:
            x = 30 + s * 6.75
            box(x, 1.063, z, 10.428, 0.081, 0.437, PAINT)
            box(x, 1.088, z, 10.466, 0.054, 0.479, BRASS)
            for i in range(6):
                at = 30 + s * (2.471 + 1.663 * i)
                box(at, 0.481, z, 0.146, 1.153, 0.468, DARK)
                for d in [-1, 1]:
                    side = z + 0.222 * d
                    box(at, 0.897, side, 0.27, 0.153, 0.083, BRASS)
                    box(at, 0.897, side + 0.037 * d, 0.09, 0.086, 0.048, DARK)
                if i == 5:
                    continue
                for y in (0.153, 0.694):
                    box(at + s * 0.814, y, z, 1.62, 0.089, 0.429, RIB)
                for d in [-1, 1]:
                    beam(
                        (at, 0.163, z + d * 0.212),
                        (at + s * 1.628, 0.709, z + d * 0.212),
                        0.078,
                        0.05,
                        PAINT,
                    )
            for i in range(2):
                y = -0.4 - i * 0.713
                inner = z + 0.428 * (1 if z < 24 else -1)
                tube(
                    (30 + s * 2.309, y, inner),
                    (30 + s * 11.88, y, inner),
                    0.171,
                    PAINT if i else COPPER,
                )
                for j in range(7):
                    at = 30 + s * (2.356 + j * 1.421)
                    tube(
                        (at - 0.105, y, inner),
                        (at + 0.105, y, inner),
                        0.221,
                        BRASS if j % 2 else RIB,
                        8,
                        ends=False,
                    )
            for y, c in [(0.371, PAINT), (1.056, DARK), (1.499, BRASS), (1.599, RIB)]:
                box(30 + 1.804 * s, y, z, 0.649, 0.09, 0.649, c)
    finish("Lock")


if __name__ == "__main__":
    substation()
    gallery()
    lock()

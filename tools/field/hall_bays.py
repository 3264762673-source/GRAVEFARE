"""The derelict hydraulic hall. Glazing, piers and crane frames have no physics."""

from math import cos, pi, sin
import numpy as np

import hall_form as f
from hall_form import X, Y, Z, TAU, V, rot
from hall_parts import arched_window, rim, lamp
from hall_routes import truss

PILLARS = ((8, 34), (26, 34), (6, 21), (26, 17.5), (12, 41))
GLASS = "9ebfda:17"
CLEAR = "f3c18a:17"


def pier_lantern(m):
    """Turned rain hood, prismatic jar and replaceable safety cage."""
    o = V((0, 5.48, 1.36))
    # The feet of the keeper rods land on the two brass returns. Roll the
    # outer lips past the glass to catch a thin skylight from either route.
    return_metal = "a46338:29"
    profile = [
        (-0.310, 0.093, f.GRATE),
        (-0.287, 0.132, f.IRON),
        (-0.263, 0.193, f.HEMATITE),
        (-0.243, 0.220, f.BRASS),
        (-0.213, 0.220, f.GRATE),
        (-0.196, 0.183, return_metal),
        (-0.184, 0.166, f.COAL),
        (0.184, 0.166, "ffc277:28"),
        (0.203, 0.258, return_metal),
        (0.217, 0.272, f.COPPER),
        (0.240, 0.272, f.GRATE),
        (0.254, 0.250, f.WORN),
        (0.302, 0.123, f.HEMATITE),
        (0.324, 0.112, f.BRASS),
        (0.362, 0.112, f.GRATE),
    ]
    sides = 12
    for (y, radius, _), (y2, radius2, paint) in zip(profile, profile[1:]):
        m.band(o + y * Y, o + y2 * Y, radius, paint, sides, radius2, ends=False)
    for (y, radius, _), axis in [(profile[0], -Y), (profile[-1], Y)]:
        m.face(
            [o + y * Y + radius * (cos(t) * X + sin(t) * Z)
             for t in np.arange(sides) * TAU / sides],
            f.GRATE, axis=axis,
        )
    # Avoid subpixel wire mesh at phone resolution. Six uprights sit outside
    # the jar, held by one dark hoop with a copper crimp underneath.
    for i in range(6):
        p = o + 0.193 * (rot(i * TAU / 6) @ Z)
        m.band(p - 0.210 * Y, p + 0.200 * Y, 0.013, f.GRATE, 5, ends=False)
    rim(m, o - 0.048 * Y, Y, 0.030, 0.205, f.COAL, sides, False)
    rim(m, o - 0.067 * Y, Y, 0.009, 0.205, f.COPPER, sides, False)


# Align each header with a sill or a rib. The iron plinths leave the
# corners of the cover unchanged at player eye height.
def piers(m):
    for j, (x, z) in enumerate(PILLARS):
        m.at((x, 0, z))
        for y, w, h, c in [
            (0.18, 1.62, 0.36, f.GRATE),
            (0.45, 1.67, 0.17, f.IRON),
            (0.605, 1.54, 0.143, f.COPPER),
            (0.91, 1.48, 0.54, f.SLATE),
            (1.21, 1.59, 0.12, f.IRON),
            (1.32, 1.54, 0.057, f.BRASS),
            (3.62, 1.53, 0.125, f.WORN),
            (3.76, 1.64, 0.18, f.HEMATITE),
            (4.08, 1.51, 0.46, f.GRATE),
            (4.36, 1.55, 0.084, f.COPPER),
            (7.29, 1.62, 0.22, f.HEMATITE),
            (7.53, 1.79, 0.158, f.BRASS),
            (9.45, 1.84, 0.48, f.SLATE),
            (9.77, 2.05, 0.22, f.COPPER),
            (9.95, 2.29, 0.155, f.WORN),
            (14.41, 1.78, 0.36, f.GRATE),
        ]:
            m.box((0, y, 0), (w, h, w), c)
        for i in range(4):
            m.at((x, 0, z), rot(pi * i * 0.5))
            m.box((0.644, 8.62, 0.663), (0.23, 14.74, 0.222), f.HEMATITE)
            m.box((0.651, 8.62, 0.787), (0.061, 14.74, 0.029), f.BRASS)
            # Narrow copper webs over each face of the clerestory support.
            m.box((0, 11.84, 0.711), (0.22, 8.29, 0.126), f.COPPER)
            m.box((0, 5.73, 0.711), (0.31, 2.62, 0.118), f.SLATE)
            for side in [-1, 1]:
                m.beam(
                    (side * 0.41, 7.53, 0.786),
                    (side * 0.66, 9.31, 0.996),
                    0.16,
                    0.106,
                    f.COPPER,
                    False,
                )
                m.beam(
                    (side * 0.16, 4.37, 0.741),
                    (side * 0.48, 7.21, 0.741),
                    0.09,
                    0.08,
                    f.COPPER,
                    False,
                )
            if not (i == 0 and j <= 1):
                m.box((0, 2.39, 0.719), (0.53, 1.31, 0.08), f.SLATE)
                m.box((0, 2.38, 0.781), (0.37, 1.121, 0.05), f.HEMATITE)
                m.box((0, 2.42, 0.824), (0.118, 0.79, 0.045), f.BRASS)
                m.fastener((0, 2.18, 0.855), Z, 0.079, f.IRON)
            if i == j % 2 or i == 1 + 2 * (j % 2):
                m.box((0, 5.83, 1.039), (0.182, 0.145, 0.78), f.IRON)
                m.beam((0, 6.25, 0.735), (0, 5.84, 1.38), 0.073, 0.073, f.BRASS)
                pier_lantern(m)


def glass(m):
    # Warm side receives sun from behind a broken steam main. Grey return
    # windows to the north keep the amber route bezels legible.
    for origin, angle, bays, c in [
        ((0.052, 0, 50.0), pi * 0.5, 6, GLASS),
        ((39.95, 0, 0.0), -pi * 0.5, 6, CLEAR),
        ((0.0, 0, 0.054), 0.0, 5, GLASS),
        ((40.0, 0, 49.95), pi, 5, GLASS),
    ]:
        m.at(origin, rot(angle))
        length = 50 if bays == 6 else 40
        m.box((0.5 * length, 7.63, 0.136), (length, 0.37, 0.34), f.SLATE)
        m.box((0.5 * length, 7.89, 0.206), (length, 0.08, 0.36), f.WORN)
        m.box((0.5 * length, 14.88, 0.226), (length, 0.34, 0.43), f.IRON)
        m.box((0.5 * length, 14.65, 0.226), (length, 0.089, 0.49), f.COPPER)
        for i in range(bays):
            x = length * 0.5 + (i + 0.5 - bays * 0.5) * 8
            arched_window(m, (x, 8, 0), 4.45, 6.29, c, f.SLATE, 10)
            m.box((x, 8, 0.303), (5.86, 0.27, 0.62), f.HEMATITE)
            m.box((x, 8.14, 0.305), (5.94, 0.075, 0.68), f.WORN)
            # Buried end posts on each side of the bay.
            for side in [-1, 1]:
                xx = x + side * 3.575
                m.box((xx, 11.72, 0.22), (0.24, 8.56, 0.456), f.SLATE)
                m.box((xx, 11.72, 0.47), (0.113, 8.56, 0.076), f.COPPER)
                for h in [8.04, 12.05, 14.99]:
                    m.box((xx, h, 0.30), (0.47, 0.215, 0.59), f.WORN)
                m.beam(
                    (xx, 12.07, 0.485),
                    (xx - side * 2.221, 14.72, 0.485),
                    0.22,
                    0.19,
                    f.HEMATITE,
                    False,
                )


def arcade(m):
    # Elliptical rising arches keep the cross-hall pressure mains clear.
    for x0, x1, z in [
        (0.0, 8.0, 34.0),
        (8.0, 26.0, 34.0),
        (26.0, 40.0, 34.0),
        (0.55, 6.0, 21.0),
        (26.0, 39.86, 17.5),
        (0.0, 12.0, 41.0),
        (12.0, 39.5, 41.0),
        (0.33, 39.7, 5.0),
    ]:
        r = (x1 - x0) * 0.5
        rise = min(5.52, r * 0.64)
        m.at(((x0 + x1) * 0.5, 14.72 - rise, z))
        count = max(10, int(r * 1.62))
        m.arch((0, 0, 0), r, 0.59, 0.424, f.SLATE, count, height=rise)
        for s in [-1, 1]:
            m.arch(
                (0, 0, 0.26 * s),
                r - 0.246,
                0.132,
                0.135,
                f.COPPER,
                count,
                height=rise - 0.246,
            )
        m.arch((0, 0, 0), r + 0.28, 0.112, 0.651, f.WORN, count, height=rise + 0.28)
        for t in np.linspace(0.23, pi - 0.23, max(4, count // 2)):
            x = (r + 0.24) * cos(t)
            y = (rise + 0.24) * sin(t)
            top = 15.74 - (14.72 - rise)
            m.box((x, 0.5 * (top + y), 0), (0.136, top - y, 0.228), f.IRON)
            m.box((x, y, 0), (0.27, 0.33, 0.69), f.COPPER)
        truss(
            m, (-r, rise + 0.75, 0), (r, rise + 0.75, 0), 0.88, count, f.HEMATITE, 0.124
        )
    m.at()
    # The locomotive tracks run lengthwise. Spaces between them are wired glass.
    for x in [1.96, 7.99, 13.36, 23.4, 26.0, 33.14, 38.36]:
        truss(m, (x, 15.41, 0), (x, 15.41, 50), 0.91, 40, f.IRON, 0.096)
        m.box((x, 14.91, 25), (0.412, 0.151, 50), f.COPPER)
    for x in [5, 29.7]:
        for z in [10, 26, 42]:
            m.box((x, 15.956, z), (3.82, 0.052, 12.15), GLASS)
            for j in range(8):
                m.box((x, 15.89, z + 1.5 * (j - 3.5)), (4.0, 0.095, 0.098), f.GRATE)
            for xx in [-1.81, 0, 1.81]:
                m.box((x + xx, 15.89, z), (0.164, 0.161, 12.2), f.SLATE)


def cog(m, pos, r):
    o = V(pos)
    rim(m, o, Z, 0.31, r, f.GRATE, 14)
    rim(m, o + Z * 0.186, Z, 0.127, r * 0.86, f.RUST, 14)
    m.arch(o + Z * 0.26, r * 0.782, 0.045, 0.065, f.BRASS, 14, (0, TAU))
    for a in np.arange(4) * pi * 0.25:
        d = (X * cos(a) + Y * sin(a)) * r * 0.75
        m.beam(o + Z * 0.267 - d, o + Z * 0.267 + d, 0.08, 0.08, f.IRON)
    rim(m, o + Z * 0.34, Z, 0.22, r * 0.31, f.BRASS, 8)
    m.fastener(o + Z * 0.47, Z, 0.113, f.IRON)


def derricks(m):
    for x, y, z, s in [(6.0, 9.22, 21.0, 1), (26.0, 9.43, 17.5, -1)]:
        m.at((x, y, z))
        span = 5.18 if s == 1 else 3.68
        tip = V((s * span, 1.69, 1.85))
        base = V((s * 0.06, 0.0, 1.85))
        # Counterbalanced double beam with a chain return and cantilever.
        truss(m, base, tip, 0.64, 9, f.HEMATITE, 0.111)
        truss(m, base - Z * 0.93, tip - Z * 0.93, 0.64, 9, f.IRON, 0.103)
        truss(m, (0, -1.14, 0.34), tip - Z * 0.38, 0.31, 7, f.SLATE, 0.093)
        for u in np.linspace(0, 1, 6):
            end = base * (1 - u) + tip * u
            m.beam(end - Z * 0.95, end, 0.13, 0.13, f.BRASS)
        for a, b in [
            ((0.0, -2.16, 0.721), base),
            ((0.0, -1.12, 0.736), base - Y * 0.427),
            ((0.0, -1.12, 0.736), base - X * 1.298 * s),
            ((0.0, 2.91, 0.73), base),
            (base, base - X * 1.298 * s),
        ]:
            m.beam(a, b, 0.321, 0.241, f.HEMATITE)
        for u in [0.086, 0.954]:
            m.beam((0.0, 2.91, 1.36), tip - Z * u, 0.068, 0.074, f.COPPER)
            m.beam(
                (0.0, 2.91, 1.36), base - X * 1.298 * s - Z * u, 0.069, 0.069, f.WORN
            )
        for p, scale in [
            (base, 0.64),
            (tip, 0.52),
            (base - X * 1.298 * s, 0.34),
            ((0.0, 2.91, 1.34), 0.35),
        ]:
            cog(m, p, scale)
        for a in [base, tip, base - X * 1.298 * s]:
            m.band(a - Z, a, 0.232, f.IRON, 9)
        hanger = tip - Z * 0.42
        reach = 2.21 if s == 1 else 1.54
        # Tag the suspension islands for rigid pendulum motion in the shared
        # vertex stage. The iron frame and the winch axle stay still.
        first_link = len(m.data)
        hook = hanger - Y * reach
        for t in [-1, 1]:
            m.beam(hanger + X * t * 0.28, hook + X * t * 0.206, 0.046, 0.047, f.COPPER)
            for d in np.arange(0.22, reach, 0.24):
                m.box(
                    hanger
                    + d * (hook - hanger) / reach
                    + X * t * (0.28 - 0.074 * d / reach),
                    (0.089, 0.13, 0.083),
                    f.WORN,
                    ends=False,
                )
        cog(m, hook, 0.248)
        seat = hook - Y * 0.88
        for t in [0, TAU / 3, 2 * TAU / 3]:
            m.beam(
                hook,
                seat + (0.657 if s == 1 else 0.419) * (X * cos(t) + Z * sin(t)),
                0.05,
                0.056,
                f.IRON,
            )
        r = 0.69 if s == 1 else 0.453
        m.band(seat - Y * r * 1.56, seat, r * 0.72, f.HEMATITE, 12, r)
        for yy, rad, c in [
            (0, 1.04, f.BRASS),
            (-0.39, 0.99, f.IRON),
            (-1.35, 0.854, f.COPPER),
        ]:
            rim(m, seat + Y * r * yy, Y, r * 0.119, r * rad, c, 12)
        for index in range(first_link, len(m.data)):
            row = list(m.data[index])
            row[9] += 32.0 if s == 1 else 64.0
            m.data[index] = tuple(row)
        lamp(m, base - X * 1.31 * s - Y * 0.66, 0.166, n=6)


BAY_BATCHES = {
    "Piers": piers,
    "Clerestory": glass,
    "Arcade": arcade,
    "Derricks": derricks,
}

"""Finish the two pressure stations and the opening catwalk in the foundry.

Use python3 -B tools/field/pressure_trim.py to bake the local ArrayMeshes.
Repeat with --check to verify the checked-in resources and motion envelopes.
"""

from __future__ import annotations

import argparse
from math import cos, dist, pi, sin

if __package__:
    from .line_fittings import BRONZE, GLAZE, IRON, ROOT, SALT, TEAL
    from .mail_coach import HIDE
    from .mail_satchel import Satchel, covers
else:
    from line_fittings import BRONZE, GLAZE, IRON, ROOT, SALT, TEAL
    from mail_coach import HIDE
    from mail_satchel import Satchel, covers


def flange(m, side):
    """Turn the old pressure union around its X axis and retain the bolt circle."""
    m.mount((0, 1.3, -0.3), side * pi / 2)
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (0.801, 0.399, 0.49),
            (0.818, 0.441, 0.82),
            (0.840, 0.451, 1.15),
            (0.968, 0.451, 1.02),
            (0.986, 0.446, 1.15),
            (0.999, 0.427, 1.12),
            (1.001, 0.365, 0.94),
            (0.993, 0.357, 0.56),
        ],
        28,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (0.852, 0.449, 0.55),
            (0.861, 0.458, 1.17),
            (0.869, 0.460, 1.04),
            (0.933, 0.460, 0.94),
            (0.945, 0.454, 1.15),
            (0.950, 0.448, 0.68),
        ],
        24,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        TEAL,
        [
            (0.879, 0.458, 0.68),
            (0.885, 0.466, 1.12),
            (0.918, 0.466, 0.94),
            (0.923, 0.460, 0.56),
        ],
        24,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (0.992, 0.419, 0.58),
            (1.006, 0.412, 1.15),
            (1.008, 0.403, 1.11),
            (1.000, 0.398, 0.69),
        ],
        24,
        closed=False,
    )
    m.bearing(0, 0, 1.021, 0.194, IRON, 22)
    m.turn(
        0,
        0,
        1.034,
        TEAL,
        [
            (-0.014, 0.151, 0.61),
            (0.013, 0.149, 1.11),
            (0.020, 0.127, 1.04),
            (0.020, 0.087, 0.84),
            (0.002, 0.081, 0.57),
        ],
        18,
        closed=False,
    )
    for i in range(6):
        a = i * pi / 3.0
        x, y = 0.30 * sin(a), 0.30 * cos(a)
        m.turn(
            x,
            y,
            0.995,
            BRONZE,
            [
                (-0.009, 0.059, 0.5),
                (0.012, 0.058, 1.18),
                (0.013, 0.046, 1.02),
                (0.001, 0.042, 0.65),
            ],
            10,
            closed=False,
        )
        # The original 44 mm bolt ends at x=1.01488 in this local frame.
        m.pin(x, y, 1.020, 0.041, SALT)


def saddle(m, side):
    """Support the half-ring from behind the turning handwheel."""
    x = 0.703 * side
    m.mount((0, 0, 0))
    m.turn(
        x,
        1.727,
        0,
        TEAL,
        [
            (0.011, 0.104, 0.59),
            (0.127, 0.114, 0.98),
            (0.146, 0.109, 1.17),
            (0.157, 0.094, 1.12),
            (0.160, 0.074, 0.92),
            (0.152, 0.062, 0.59),
        ],
        16,
        closed=False,
    )
    m.turn(
        x,
        1.727,
        0,
        BRONZE,
        [
            (0.147, 0.092, 0.66),
            (0.163, 0.089, 1.16),
            (0.171, 0.077, 1.08),
            (0.171, 0.063, 0.91),
            (0.161, 0.057, 0.51),
        ],
        16,
        closed=False,
    )
    m.pad(x, 0.668, 0.111, 0.174, 0.427, 0.063, IRON, 0.067, 0.021, 2, 2)
    m.pad(x, 0.673, 0.143, 0.111, 0.382, 0.031, BRONZE, 0.054, 0.014, 2, 2)
    m.pad(x, 0.694, 0.158, 0.076, 0.289, 0.018, TEAL, 0.034, 0.008, 2, 2)
    for y in (0.570, 0.796):
        m.pin(x, y, 0.168, 0.021, SALT)


def bezel(m):
    """PressureHall owns the enamel, moving needle and angled status reader."""
    m.mount((0.66, 2.23, 0))
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (-0.295, 0.270, 0.58),
            (-0.275, 0.284, 1.11),
            (-0.139, 0.284, 0.98),
            (-0.127, 0.296, 1.06),
            (-0.107, 0.308, 1.14),
            (-0.071, 0.308, 0.94),
            (-0.056, 0.299, 1.16),
            (-0.049, 0.286, 1.07),
            (-0.051, 0.277, 0.66),
        ],
        32,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (-0.062, 0.288, 0.58),
            (-0.045, 0.283, 1.11),
            (-0.041, 0.271, 1.09),
            (-0.050, 0.258, 0.78),
            (-0.063, 0.253, 0.51),
        ],
        32,
        closed=False,
    )
    for i in range(6):
        a = pi / 2 + i * pi / 3
        m.pin(0.271 * cos(a), 0.271 * sin(a), -0.040, 0.011, SALT)


def sleeve(m, x, y, z, radius, coat, span=0.134, across=False):
    """A split ferrule with a shallow rolled edge at each end."""
    half = span / 2
    m.turn(
        x,
        y,
        z,
        coat,
        [
            (-half, radius * 0.89, 0.58),
            (-half * 0.92, radius * 0.98, 1.13),
            (-half * 0.72, radius, 1.08),
            (half * 0.72, radius, 0.99),
            (half * 0.92, radius * 0.98, 1.15),
            (half, radius * 0.89, 0.61),
        ],
        16,
        across,
        False,
    )


def riser(m, high):
    """The gallery feed and pump elbow have different heights and setbacks."""
    y, z = (3.52, -1.28) if high else (3.40, -1.00)
    m.mount((0, 0, -0.34 if high else -0.573), tilt=-pi / 2)
    if high:
        sleeve(m, 0, 0, 2.803, 0.243, IRON, 0.204)
        sleeve(m, 0, 0, 2.988, 0.253, BRONZE, 0.093)
        sleeve(m, 0, 0, 3.547, 0.278, IRON, 0.115)
    else:
        sleeve(m, 0, 0, 2.920, 0.286, IRON, 0.203)
        sleeve(m, 0, 0, 2.920, 0.307, BRONZE, 0.067)
        sleeve(m, 0, 0, 3.142, 0.251, BRONZE, 0.108)
    m.mount((0, 0, 0))
    sleeve(
        m,
        0.0 if high else 0.335,
        y,
        z,
        0.414 if high else 0.427,
        IRON,
        0.378 if high else 0.485,
        True,
    )
    if not high:
        # Extend the clamp beyond the elbow so it reads on approach.
        sleeve(m, 0.526, y, z, 0.439, BRONZE, 0.108, True)
        m.pad(0.526, y, z + 0.427, 0.106, 0.243, 0.055, TEAL, 0.035, 0.015, 1, 2)
        for at in (-0.073, 0.073):
            m.pin(0.526, y + at, z + 0.456, 0.025, SALT)
    # Keep the luminous stripe in the middle of the ceramic sleeve clear.
    center, half = (2.40, 0.755) if high else (4.24, 0.520)
    for s in (-1, 1):
        x = center + s * half
        sleeve(m, x, y, z, 0.433, IRON, 0.172, True)
        sleeve(m, x, y, z, 0.445, BRONZE, 0.058, True)
        m.pad(x, y, z + 0.422, 0.109, 0.201, 0.055, TEAL, 0.040, 0.021, 2, 2)
        for level in (-0.054, 0.054):
            m.pin(x, y + level, z + 0.451, 0.021, SALT)


def pump_lamp(m, side):
    """Shade the pump-room lamps without replacing their live blue glass."""
    x = 1.76 * side
    m.mount((x, 2.55, -1.173), tilt=-pi / 2)
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (0.165, 0.165, 0.52),
            (0.172, 0.210, 0.74),
            (0.181, 0.248, 1.04),
            (0.195, 0.254, 1.12),
            (0.219, 0.234, 0.98),
            (0.256, 0.182, 1.09),
            (0.280, 0.131, 0.72),
            (0.289, 0.090, 0.58),
        ],
        20,
    )
    sleeve(m, 0, 0, 0.193, 0.265, BRONZE, 0.041)
    m.turn(
        0,
        0,
        0,
        TEAL,
        [
            (-0.303, 0.105, 0.61),
            (-0.277, 0.143, 0.83),
            (-0.228, 0.209, 1.11),
            (-0.188, 0.217, 0.93),
            (-0.169, 0.205, 1.14),
            (-0.166, 0.164, 0.68),
        ],
        16,
        closed=False,
    )
    sleeve(m, 0, 0, -0.205, 0.227, BRONZE, 0.044)
    m.mount((x, 2.55, -1.173))
    for edge in (-1, 1):
        m.pad(edge * 0.181, 0, 0.082, 0.028, 0.401, 0.038, GLAZE, 0.012, 0.008, 1, 2)
    m.pad(0, 0, -0.181, 0.498, 0.739, 0.102, IRON, 0.088, 0.029, 2, 2)


def pistons(m, side):
    """Banded columns and the guard around four existing sight glasses."""
    x = side * 3.18
    m.mount((0, 0, 0))
    m.lip(x - 0.030, 2.11, -1.254, (0.66, 0.302), 0.047, 0.096, 0.151, IRON)
    m.lip(x - 0.030, 2.11, -1.128, (0.632, 0.277), 0.033, 0.031, 0.035, BRONZE)
    for dx in (-0.407, 0.407):
        m.pin(x - 0.030 + dx, 2.11, -1.105, 0.027)
    for y in (0.97, 1.68, 2.76, 3.86):
        m.pad(x, y, -1.2245, 1.672, 0.162, 0.214, IRON, 0.044, 0.029, 2, 2)
        m.pad(x, y, -1.118, 1.545, 0.092, 0.043, GLAZE, 0.034, 0.015, 1, 2)
        for dx in (-0.62, 0.62):
            m.pin(x + dx, y, -1.096, 0.041, SALT)


def socket(m, x):
    """The old bolt head still projects through the centre of each washer."""
    m.pad(x, 1.066, 0.151, 0.218, 0.272, 0.058, TEAL, 0.046, 0.021, 1, 1)
    m.turn(
        x,
        1.075,
        0.176,
        BRONZE,
        [
            (-0.012, 0.085, 0.55),
            (0.009, 0.083, 1.13),
            (0.016, 0.061, 1.05),
            (0.001, 0.051, 0.54),
        ],
        8,
        closed=False,
    )


def handrail(m, origin, yaw, ends, posts, leg=False, bars=None):
    """Dress the solid guard from the approaching side. Leave its existing bolts proud."""

    def mount(tilt=0):
        # These runs use quarter turns. Snap the cardinal axes to keep the
        # same packed normals across Python's two floating-point sum methods.
        m.mount(origin, yaw, tilt)
        m.frame = tuple(tuple(round(axis) for axis in v) for v in m.frame)

    a, b = ends
    center = (a + b) / 2
    length = b - a
    mount(-pi / 2)
    m.pad(center, 0, 1.129, length, 0.291, 0.105, IRON, 0.043, 0.022, 2, 2)
    m.pad(center, 0, 1.177, length - 0.077, 0.204, 0.019, TEAL, 0.026, 0.008, 1, 2)
    mount()
    m.turn(
        0,
        1.085,
        0.141,
        BRONZE,
        [(a, 0.028, 0.6), (a + 0.047, 0.036, 1.09), (b - 0.047, 0.036, 1.04), (b, 0.028, 0.65)],
        10,
        True,
        False,
    )
    # Run both tubes into the uprights so the open ends never show.
    start, stop = bars if bars else (posts[0], posts[-1])
    for y, coat in ((0.741, IRON), (0.411, BRONZE)):
        m.turn(0, y, 0.116, coat, [(start, 0.036, 0.96), (stop, 0.036, 1.03)], 8, True, False)
    for x in posts:
        mount(-pi / 2)
        m.pad(x, 0, 1.183, 0.229, 0.367, 0.055, BRONZE, 0.041, 0.019, 1, 2)
        mount()
        socket(m, x)
        if leg:
            m.pad(x, 0.642, 0.152, 0.135, 0.654, 0.048, TEAL, 0.045, 0.017, 1, 2)


def landing(m):
    """The two side runs own the corner posts shared with the end returns."""
    for side in (-1, 1):
        handrail(
            m, (2.10 * side, 0, 0.495), -pi * side / 2, (-1.595, 1.595), (-1.525, 0, 1.525), True
        )
    handrail(m, (0, 0, -1.00), 0, (-1.908, 1.908), (0,), True, (-1.984, 1.984))
    handrail(m, (0, 0, 2.00), 0, (-5.50, -2.296), (-5.430, -3.760), bars=(-5.430, -2.090))
    handrail(m, (0, 0, 2.00), 0, (2.296, 4.990), (3.510, 4.920), bars=(2.100, 4.920))
    # The long guard across the aisle faces the valve.
    handrail(m, (0, 0, 5.20), pi, (-4.90, 5.50), [-4.83 + 1.71 * i for i in range(7)])
    m.mount((0, 0, 2.00))
    for x in (-2.09, 2.10):
        socket(m, x)
    # The entry turns back onto the outer gallery. Its two corner bolts
    # face the approaching player along X instead of along the aisle.
    for z in (2.02, 5.21):
        m.mount((4.90, 0, z), pi / 2)
        socket(m, 0)


def pressure(high):
    m = Satchel()
    for side in (-1, 1):
        flange(m, side)
        saddle(m, side)
        if not high:
            pump_lamp(m, side)
            pistons(m, side)
    bezel(m)
    riser(m, high)
    if high:
        landing(m)
    return m


def post(m, x, z):
    """A tapered stanchion with a ribbed foot and split rail socket."""
    m.mount((x, 0, z), tilt=-pi / 2)
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (0.004, 0.149, 0.52),
            (0.019, 0.158, 0.87),
            (0.059, 0.157, 1.1),
            (0.068, 0.151, 0.94),
            (0.191, 0.151, 0.98),
            (0.209, 0.147, 1.15),
            (0.223, 0.129, 1.08),
            (0.229, 0.111, 0.81),
        ],
        14,
        closed=False,
    )
    sleeve(m, 0, 0, 0.055, 0.161, BRONZE, 0.034)
    m.turn(
        0,
        0,
        0,
        TEAL,
        [
            (0.235, 0.091, 0.59),
            (0.297, 0.098, 1.09),
            (0.312, 0.091, 1.13),
            (0.416, 0.084, 0.94),
            (0.792, 0.072, 1.01),
            (0.844, 0.084, 0.64),
        ],
        12,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (0.778, 0.077, 0.55),
            (0.805, 0.094, 0.95),
            (0.817, 0.106, 1.17),
            (0.837, 0.109, 1.03),
            (0.867, 0.104, 0.94),
            (0.878, 0.099, 0.71),
        ],
        14,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [
            (1.007, 0.092, 0.6),
            (1.011, 0.108, 1.08),
            (1.026, 0.111, 1.15),
            (1.041, 0.098, 1.04),
            (1.054, 0.074, 0.97),
        ],
        14,
    )
    m.turn(0, 0, 1.055, TEAL, [(-0.003, 0.057, 0.61), (0.006, 0.051, 1.13)], 10)
    m.mount((x, 0, z))
    for s in (-1, 1):
        m.turn(
            0,
            0.946,
            s * 0.129,
            BRONZE,
            [
                (-0.030, 0.071, 0.55),
                (-0.016, 0.090, 1.12),
                (0.015, 0.091, 1.08),
                (0.029, 0.070, 0.72),
            ],
            14,
            closed=False,
        )


def binding(m, x, start, length, turns):
    """Wrap a single ridge helically around a leather grip in the foreground."""
    m.mount((x, 0.945, start))
    m.turn(
        0,
        0,
        0,
        HIDE,
        [
            (-0.033, 0.057, 0.49),
            (0.012, 0.072, 1.05),
            (length - 0.012, 0.072, 0.98),
            (length + 0.033, 0.057, 0.66),
        ],
        16,
        closed=False,
    )
    for z in (0, length):
        sleeve(m, 0, 0, z, 0.080, BRONZE, 0.060)
    steps = 12 * turns
    previous = []
    for i in range(steps + 1):
        theta = i * pi / 6
        depth = i * length / steps
        c, s = cos(theta), sin(theta)
        row = []
        for dz, r, slope, ao in (
            (-0.009, 0.070, -0.41, 0.63),
            (0, 0.078, 0, 1.06),
            (0.009, 0.070, 0.41, 0.74),
        ):
            # The section normal stays perpendicular to the wound seam.
            k = slope * length / (2 * pi * r * turns)
            row.append(
                m.smooth((r * c, r * s, depth + dz), (c + s * k, s - c * k, slope), BRONZE, ao)
            )
        if previous:
            for j in range(len(row) - 1):
                m.indices.extend(
                    (previous[j], row[j + 1], row[j], previous[j], previous[j + 1], row[j + 1])
                )
        previous = row


def walk():
    """Leave a clear bay around the regulator, dial and the actor's hand."""
    m = Satchel()
    for side in (-1, 1):
        x = side * 1.723
        for z in (-0.42, 2.48, 5.38):
            post(m, x, z)
        for a, b in [(-3.204, -0.532), (2.591, 5.269)]:
            m.mount((x, 0, 0))
            m.turn(
                0,
                0.945,
                0,
                IRON,
                [
                    (a, 0.056, 0.63),
                    (a + 0.078, 0.061, 0.96),
                    (b - 0.078, 0.061, 1.06),
                    (b, 0.056, 0.57),
                ],
                16,
                closed=False,
            )
            m.turn(
                0, 0.997, 0, BRONZE, [(a, 0.020, 0.97), (b - 0.055, 0.020, 1.11)], 10, closed=False
            )
            sleeve(m, 0, 0.568, a + 0.052, 0.046, BRONZE, 0.094)
            sleeve(m, 0, 0.568, b - 0.052, 0.046, BRONZE, 0.094)
        binding(m, x, -1.708, 0.876, 7)
    return m


def inspect(name, m):
    """Keep the whole sweep of each crank, spindle, needle and glass aperture."""
    if not 0 < len(m.indices) <= 12000 * 3:
        raise ValueError("One near batch exceeds its mobile triangle budget")
    if name == "PressureTrimUpper":
        # The landing camera in works_fittings.gd enters from the outer
        # gallery. On first approach the 8.5 m range has a 1 m margin.
        center = tuple((min(axis) + max(axis)) / 2 for axis in zip(*m.points))
        if dist(center, (7.03, 1.71, 3.61)) >= 7.5:
            raise ValueError("Rail fittings culled at the gallery entrance")
    # A short glass band in the ceramic barrel signals the active route.
    center_x, center_y, half = (
        (4.24, 3.40, 0.023) if name == "PressureTrimLower" else (2.40, 3.52, 0.033)
    )
    for i in range(0, len(m.indices), 3):
        tri = [m.points[j] for j in m.indices[i : i + 3]]
        xs, ys, zs = zip(*tri)
        if name == "WalkTrim":
            if min(map(abs, xs)) < 1.553 or max(map(abs, xs)) > 1.887:
                raise ValueError("Outside rail footprint")
            if min(ys) < 0.0 or max(ys) > 1.063 or min(zs) < -3.205 or max(zs) > 5.55:
                raise ValueError("Outside platform")
            if max(zs) > 0.30 and min(zs) < 2.27:
                raise ValueError("Hand or regulator overlap")
            for post_z in (-0.42, 2.48, 5.38):
                if min(zs) < post_z - 0.086 and max(zs) > post_z - 0.160:
                    if covers([(abs(x) - 1.723, y - 0.953) for x, y, z in tri], 0.043):
                        raise ValueError("Post indicator covered")
            continue
        # Six strips match the original high catwalk. No face enters the
        # aisle, and the south entry at x = -1.88 .. 1.88 stays open.
        if name == "PressureTrimUpper" and min(ys) >= 0.304 and max(ys) <= 1.212:
            clear_aisle = min(xs) >= 1.89 or max(xs) <= -1.89
            at_side = clear_aisle and max(map(abs, xs)) <= 2.31
            if at_side and min(zs) >= -1.16 and max(zs) <= 2.20:
                continue
            if min(xs) >= -1.990 and max(xs) <= 1.990 and min(zs) >= -1.20 and max(zs) <= -0.80:
                continue
            if min(xs) >= -5.55 and max(xs) <= 5.10 and min(zs) >= 5.00 and max(zs) <= 5.40:
                continue
            if (
                clear_aisle
                and min(xs) >= -5.55
                and max(xs) <= 5.10
                and min(zs) >= 1.80
                and max(zs) <= 2.20
            ):
                continue
        if min(ys) < 0.452 or max(ys) > 4.02 or max(zs) >= 0.176:
            raise ValueError("Across the rotating wheel or landing marker")
        if max(zs) > -0.143:
            if covers([(x, y - 1.5) for x, y, z in tri], 0.211, 0.211):
                raise ValueError("Spindle obstructed")
        if max(zs) > -0.078:
            if covers([(x - 0.66, y - 2.23) for x, y, z in tri], 0.235):
                raise ValueError("Gauge enamel obstructed")
        if max(zs) > -0.032 and covers([(x, y - 2.45) for x, y, z in tri], 0.593, 0.288):
            raise ValueError("Pressure reader obstructed")
        if covers([(x - center_x, y - center_y) for x, y, z in tri], half, 0.391):
            raise ValueError("Ceramic route indicator covered")
        if name == "PressureTrimLower":
            for side in (-1, 1):
                if max(zs) > -1.015 and covers(
                    [(x - 1.76 * side, y - 2.55) for x, y, z in tri], 0.161, 0.164
                ):
                    raise ValueError("Blue lamp masked")
                if max(zs) > -1.142 and covers(
                    [(x - 3.18 * side + 0.03, y - 2.11) for x, y, z in tri], 0.276, 0.108
                ):
                    raise ValueError("Piston glass masked")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for name, m in (
        ("PressureTrimUpper", pressure(True)),
        ("PressureTrimLower", pressure(False)),
        ("WalkTrim", walk()),
    ):
        inspect(name, m)
        path = ROOT / (name + ".tres")
        data = m.text().encode("ascii")
        if args.check:
            if not path.is_file() or path.read_bytes() != data:
                raise ValueError("Rebake " + path.name)
        elif not path.is_file() or path.read_bytes() != data:
            path.write_bytes(data)
        print(name, len(m.points), "vertices", len(m.indices) // 3, "triangles", len(data), "bytes")
    print("PRESSURE_TRIM_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

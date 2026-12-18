"""Bake the First Light overlook's pneumatic mail return and receiving tower.

Run python3 -B tools/field/wind_office.py to rebuild, then repeat with --check.
Only the opaque, indexed surfaces are published. Axes in the two wall frames
point towards the occupied platform. The morning sun shines from world +X.
"""

from __future__ import annotations

import argparse
from math import cos, sin, pi, sqrt
import struct

if __package__:
    from .mail_coach import (
        AMBER,
        BRONZE,
        GILT,
        GLASS,
        GLAZE,
        INK,
        IRON,
        IVORY,
        ROOT,
        SALT,
        TEAL,
        Foundry,
        cross,
        sub,
        unit,
    )
else:
    from mail_coach import (
        AMBER,
        BRONZE,
        GILT,
        GLASS,
        GLAZE,
        INK,
        IRON,
        IVORY,
        ROOT,
        SALT,
        TEAL,
        Foundry,
        cross,
        sub,
        unit,
    )


class Mill(Foundry):
    """Store shaped webs and rolled sections in the existing livery mesh."""

    def moulding(self, x, y, width, profile):
        """Running cornice with a rolled nose. Back and ends enter the pier."""
        for a, b in zip(profile, profile[1:]):
            y0, z0, paint, ao0 = a
            y1, z1, _, ao1 = b
            left, right = x - width / 2, x + width / 2
            self.face(
                [(left, y + y0, z0), (right, y + y0, z0), (right, y + y1, z1), (left, y + y1, z1)],
                paint,
                (ao0, ao0, ao1, ao1),
            )

    def reveal(self, x, floor, spring, rx, rise, depth, coat, light, steps=12):
        """Blind fanlight glass. Darken the corners under the iron shoe."""
        self.face(
            [
                (x - rx, floor, depth),
                (x + rx, floor, depth),
                (x + rx, spring, depth),
                (x - rx, spring, depth),
            ],
            coat,
            (0.58, 0.51, light, light),
        )
        self.face(
            [
                (x + rx * cos(i * pi / steps), spring + rise * sin(i * pi / steps), depth)
                for i in range(steps + 1)
            ],
            coat,
            light,
        )

    def trim(self, x, y, z, w, h, d, paint, bevel=0.0, *, rim=None, ao=1.0):
        self.plate(x, y, z, w, h, d, paint, bevel, rear=False, rim=rim, ao=ao)


def fanlight(m, x, half, spring, rise, made_of, splits=3):
    """Paired cobalt lancets and a sunburst over the pneumatic counter."""
    base = 4.914
    m.reveal(x, base - 0.08, spring, half + 0.15, rise + 0.14, 0.017, INK, 0.54)
    m.reveal(x, base, spring, half, rise, 0.036, made_of, 1.07)
    m.arc(
        x, spring, 0.079, half + 0.049, rise + 0.042, 0, 180, 0.171, 0.138, IRON, BRONZE, 12, rear=False
    )
    m.arc(x, spring, 0.109, half - 0.081, rise - 0.07, 0, 180, 0.049, 0.062, TEAL, GILT, 12, rear=False)
    for s in (-1, 1):
        m.trim(
            x + s * (half + 0.048),
            (base + spring) / 2,
            0.081,
            0.172,
            spring - base + 0.036,
            0.154,
            TEAL,
            0.032,
            rim=BRONZE,
        )
    for j in range(1, splits):
        pane = x + half * (2 * j / splits - 1)
        m.trim(pane, 0.5 * (base + spring), 0.058, 0.049, spring - base, 0.066, BRONZE)
    for j in range(1, 6):
        a = j * pi / 6
        m.trace(
            [
                (x + 0.108 * cos(a), spring + 0.108 * sin(a)),
                (x + (half - 0.078) * cos(a), spring + (rise - 0.069) * sin(a)),
            ],
            0.061,
            0.042,
            0.054,
            IRON,
            GLAZE,
            rear=False,
        )
    m.trim(x, spring, 0.09, 2 * half + 0.12, 0.105, 0.124, TEAL, 0.017, rim=GILT)
    m.stud(x, spring + 0.016, 0.146, 0.121, BRONZE, 12)
    m.trim(x, base, 0.103, 2 * half + 0.27, 0.129, 0.155, BRONZE, 0.03, rim=GILT)
    m.plate(
        x, spring + rise + 0.065, 0.12, 0.306, 0.394, 0.164, BRONZE, 0.045, 0.035, rim=GILT, rear=False
    )
    m.stud(x, spring + rise + 0.057, 0.204, 0.059, SALT)


def masonry(m):
    # The two bookend piers are inset from the veranda and gallery returns.
    for x in (-3.584, -1.415, 1.415, 3.584):
        m.trim(x, 6.13, 0.051, 0.26, 4.244, 0.174, IRON, 0.037, rim=TEAL)
        m.trim(x, 6.202, 0.143, 0.11, 3.287, 0.081, BRONZE, 0.021, rim=GILT)
        for y, h, w in ((4.396, 0.697, 0.477), (7.708, 0.372, 0.428)):
            m.plate(x, y, 0.089, w, h, 0.232, TEAL, 0.055, 0.057, rim=BRONZE, rear=False)
            m.stud(x, y, 0.204, 0.062, GILT)
        m.trim(x, 7.958, 0.127, 0.563, 0.167, 0.23, BRONZE, 0.029, rim=GILT)
    for x, w in ((-2.5, 1.86), (0, 2.54), (2.5, 1.86)):
        m.trim(x, 4.474, 0.04, w, 0.794, 0.104, TEAL, 0.034, rim=BRONZE)
        m.plate(x, 4.464, 0.093, w - 0.24, 0.443, 0.042, INK, 0.018, 0.103, rim=IRON, rear=False)
        for j in (-1, 0, 1):
            m.trim(x, 4.468 + 0.108 * j, 0.117, w - 0.514, 0.047, 0.056, IRON)
    m.moulding(
        0,
        4,
        7.614,
        [
            (0.002, 0.193, INK, 0.46),
            (0.126, 0.179, IRON, 0.99),
            (0.167, 0.128, TEAL, 0.87),
            (0.209, 0.112, INK, 0.62),
            (0.223, 0.033, INK, 0.38),
        ],
    )
    # The returning packets run below the drip edge of the collector canopy.
    m.plate(0, 8.074, -0.831, 7.907, 0.301, 2.259, IRON, 0.055, rim=GLAZE)
    m.moulding(
        0,
        8,
        7.783,
        [
            (-0.147, 0.019, INK, 0.41),
            (-0.094, 0.319, TEAL, 0.84),
            (-0.016, 0.395, BRONZE, 1.16),
            (0.068, 0.383, TEAL, 0.87),
            (0.089, 0.327, TEAL, 0.77),
            (0.187, 0.332, GILT, 0.97),
            (0.216, 0.389, BRONZE, 1.06),
            (0.26, 0.32, IRON, 0.95),
            (0.276, -0.021, INK, 0.71),
        ],
    )
    m.plate(0, 8.368, -0.878, 7.724, 0.264, 1.898, TEAL, 0.047, rim=BRONZE)
    # A low half-round dormer sits against the storage roof.
    m.reveal(0, 8.375, 8.49, 2.309, 0.943, 0.078, TEAL, 0.88)
    m.reveal(0, 8.405, 8.49, 2.082, 0.753, 0.098, GLASS, 1.0)
    m.arc(0, 8.49, -0.932, 2.304, 0.968, 0, 180, 0.165, 2.126, IRON, BRONZE, 16)
    m.arc(0, 8.49, 0.153, 2.113, 0.786, 0, 180, 0.11, 0.124, TEAL, GILT, 16, False)
    for j in range(-4, 5):
        u = j * 0.2
        height = 0.776 * sqrt(1 - u * u)
        m.trim(u * 2.113, 8.47 + height * 0.5, 0.139, 0.065, height + 0.084, 0.077, IRON)
    m.trim(0, 8.48, 0.134, 7.577, 0.089, 0.223, BRONZE, 0.021, rim=GILT)
    for side in (-1, 1):
        for x in (2.619, 3.353):
            m.plate(side * x, 8.499, -0.457, 0.253, 0.612, 0.417, IRON, 0.041, 0.058, rim=BRONZE)
            m.plate(side * x, 8.779, -0.432, 0.281, 0.095, 0.49, BRONZE, 0.035)


def west():
    m = Mill()
    masonry(m)
    for side in (-1, 1):
        x = side * 2.5
        fanlight(m, x, 0.792, 6.57, 0.843, GLASS)
        m.trim(x, 5.974, 0.071, 1.515, 0.045, 0.072, TEAL)
        for offset in (-0.516, 0, 0.516):
            # Amber at the top of the panes. This is thermal glass, not a cue.
            m.trim(x + offset, 6.441, 0.043, 0.379, 0.091, 0.015, IVORY, ao=0.92)
    fanlight(m, 0, 1.142, 6.531, 1.041, GLAZE, 4)
    # The large shoulder and pressure hatch read across the whole platform.
    m.pad(0, 5.732, 0.092, 2.078, 1.526, 0.129, TEAL, 0.239, 0.041, 2, 2)
    m.pad(0, 5.722, 0.158, 1.819, 1.233, 0.048, IRON, 0.195, 0.017, 2, 1)
    m.bearing(0, 5.788, 0.194, 0.703, BRONZE, 24)
    m.turn(0, 5.788, 0.193, INK, [(-0.01, 0.537, 0.35), (0.045, 0.527, 0.61)], 24)
    m.turn(0, 5.788, 0.231, TEAL, [(0, 0.466, 0.68), (0.025, 0.447, 1.08)], 24)
    # Secured, inset slot. The packet and its lock are added at close range.
    m.pad(0, 5.812, 0.262, 0.702, 0.186, 0.056, BRONZE, 0.071, 0.015, 2, 1)
    m.trim(0, 5.815, 0.285, 0.573, 0.069, 0.021, INK)
    for side in (-1, 1):
        m.trim(side * 0.813, 5.815, 0.173, 0.154, 0.523, 0.08, BRONZE, 0.028, rim=GILT)
        m.stud(side * 0.813, 5.815, 0.214, 0.061, SALT)
    return m


def return_slot():
    """Thin drop flaps, rolled capsules and bronze latches disappear first."""
    m = Mill()
    for j in range(12):
        angle = (j + 0.5) * pi / 6
        x = 0.616 * cos(angle)
        y = 5.788 + 0.616 * sin(angle)
        m.stud(x, y, 0.298, 0.036, SALT)
        m.plate(x, y, 0.299, 0.108, 0.011, 0.012, INK, turn=angle + pi / 2, rear=False, ao=0.73)
    m.turn(
        0,
        5.788,
        0.248,
        GILT,
        [
            (-0.014, 0.486, 0.38),
            (0.002, 0.49, 0.89),
            (0.011, 0.477, 1.14),
            (0.012, 0.462, 0.93),
            (0.006, 0.448, 0.61),
        ],
        28,
        closed=False,
    )
    m.turn(
        0,
        5.93,
        0.291,
        TEAL,
        [
            (-0.391, 0.009, 0.62),
            (-0.362, 0.038, 0.95),
            (-0.315, 0.038, 0.84),
            (-0.29, 0.026, 0.93),
            (0.29, 0.026, 0.91),
            (0.315, 0.038, 0.84),
            (0.362, 0.038, 0.95),
            (0.391, 0.009, 0.62),
        ],
        10,
        across=True,
    )
    for s in (-1, 1):
        m.pad(s * 0.333, 5.904, 0.278, 0.089, 0.156, 0.049, GILT, 0.032, 0.014, 2, 1)
        m.screw(s * 0.168, 5.651, 0.258, 0.026, SALT)
        for height in (5.208, 6.268):
            m.screw(s * 0.718, height, 0.18, 0.045, BRONZE)
        # Three deflectors over each side pocket point towards the receiver.
        for k in range(3):
            m.plate(
                s * (0.986 + k * 0.08),
                5.784,
                0.126,
                0.039,
                0.267,
                0.106,
                BRONZE,
                0.009,
                turn=-s * 0.214,
                rear=False,
            )
    m.trim(0, 5.831, 0.293, 0.487, 0.018, 0.012, IVORY, 0.004)
    m.plate(0, 5.497, 0.258, 0.176, 0.154, 0.023, INK, 0.009, 0.026, rear=False)
    m.trace([(-0.083, 5.542), (0, 5.478), (0.083, 5.542)], 0.271, 0.018, 0.014, GILT)
    for x in (-2.5, 2.5):
        for j in (-1, 1):
            m.pad(x + j * 0.509, 4.918, 0.181, 0.109, 0.172, 0.051, IRON, 0.037, 0.009, 1, 1)
            m.screw(x + j * 0.509, 4.925, 0.2077, 0.026, SALT)
        for d in (-0.523, 0.523):
            m.trim(x + d, 5.469, 0.062, 0.23, 0.06, 0.067, IVORY)
    return m


def parapet(m):
    """The long silhouette shares the east-facing bay's draw call.

    At the culling distance the casing and rolled bronze edge still catch
    the sun. Only shallow panels, bolt heads and tie-downs can disappear.
    """
    m.trim(0, 4.533, 0.025, 7.023, 0.873, 0.067, IRON, 0.022)
    m.moulding(
        0,
        4,
        7.041,
        [
            (0.006, 0.14, INK, 0.55),
            (0.089, 0.137, TEAL, 0.94),
            (0.175, 0.10, BRONZE, 1.05),
            (0.201, 0.082, TEAL, 0.92),
            (0.227, 0.013, INK, 0.63),
        ],
    )
    # Fit the flat top to the existing one-metre cover. The rolled guard
    # laps both faces and never exceeds the height of the other cappings.
    m.moulding(
        0,
        4,
        7.023,
        [
            (0.83, 0.022, INK, 0.27),
            (0.878, 0.127, TEAL, 0.88),
            (0.939, 0.148, BRONZE, 1.05),
            (0.976, 0.116, TEAL, 0.71),
            (1.011, 0.129, SALT, 1.08),
            (1.035, 0.073, IRON, 0.97),
            (1.038, -0.367, IRON, 0.86),
            (1.018, -0.427, TEAL, 0.93),
            (0.919, -0.429, INK, 0.56),
        ],
    )
    for index in range(5):
        x = (index - 2) * 1.382
        m.plate(x, 4.557, 0.059, 1.213, 0.537, 0.055, INK, 0.019, 0.104, rim=BRONZE, rear=False)
    for index in range(6):
        x = (index - 2.5) * 1.382
        m.plate(x, 4.537, 0.083, 0.157, 0.767, 0.169, TEAL, 0.045, 0.029, rim=BRONZE, rear=False)
        m.plate(x, 4.974, -0.139, 0.207, 0.139, 0.604, TEAL, 0.024, 0.035, rim=BRONZE)


def rail():
    """Local +X runs south, with the front above the east wall's inner face."""
    m = Mill()
    for index in range(5):
        x = (index - 2) * 1.382
        m.pad(x, 4.566, 0.085, 1.071, 0.437, 0.042, TEAL, 0.151, 0.022, 2, 1)
        m.plate(x, 4.572, 0.106, 0.882, 0.233, 0.023, IRON, 0.012, 0.081, rim=BRONZE, rear=False)
        m.trim(x, 4.583, 0.114, 0.658, 0.067, 0.028, INK, 0.011)
        m.trim(x, 4.571, 0.127, 0.585, 0.022, 0.008, IVORY)
        for s in (-1, 1):
            m.stud(x + s * 0.473, 4.572, 0.106, 0.035, BRONZE)
    for index in range(6):
        x = (index - 2.5) * 1.382
        m.trim(x, 4.55, 0.161, 0.107, 0.373, 0.042, IRON, 0.024, rim=SALT)
        m.stud(x, 4.722, 0.181, 0.042)
        m.stud(x, 4.351, 0.181, 0.042)
        m.trim(x, 4.974, 0.164, 0.083, 0.067, 0.024, GILT, 0.014)
        m.mount((x, 5.039, -0.144), 0, -pi / 2)
        m.plate(0, 0, 0.001, 0.081, 0.439, 0.013, BRONZE, 0.005, 0.017, rear=False)
        for end in (-1, 1):
            m.stud(0, end * 0.154, 0.007, 0.023, SALT, 6)
        m.mount((0, 0, 0))
    return m


def east():
    """Side of the power hall facing the return. Leave the sunrise open."""
    m = Mill()
    # The warm upper panes continue the existing illuminated plenum.
    for side in (-1, 1):
        x = side * 0.899
        m.plate(x, 5.885, 0.049, 1.547, 3.446, 0.166, TEAL, 0.05, 0.213, rim=BRONZE, rear=False)
        m.plate(x, 6.275, 0.13, 1.368, 2.382, 0.143, INK, 0.038, 0.226, rim=IRON, rear=False)
        m.plate(x, 6.531, 0.204, 1.12, 1.398, 0.081, GLAZE, 0.022, 0.173, rim=BRONZE, rear=False, ao=0.84)
        for col in (-1, 1):
            m.trim(x + col * 0.179, 6.511, 0.25, 0.068, 1.317, 0.066, BRONZE)
        m.trim(x, 6.874, 0.258, 1.098, 0.069, 0.094, IRON, 0.021, rim=GILT)
        for j in range(3):
            m.trim(x, 5.298 + j * 0.174, 0.232, 1.066, 0.121, 0.17, IRON, 0.037, rim=SALT)
        m.trim(x, 4.667, 0.151, 1.291, 0.155, 0.111, BRONZE, 0.033, rim=GILT)
    for x in (-1.806, 0.0, 1.806):
        m.trim(x, 5.732, 0.132, 0.234, 4.412, 0.28, BRONZE, 0.058, rim=TEAL)
        for y in (4.297, 5.613, 7.471):
            m.trim(x, y, 0.164, 0.344, 0.143, 0.316, TEAL, 0.036, rim=BRONZE)
    # A continuous rim joins the roof to the south return, below the sun.
    m.trim(0, 7.878, 0.185, 3.966, 0.289, 0.511, IRON, 0.064, rim=BRONZE)
    m.plate(0, 8.066, -0.713, 4.311, 0.174, 2.341, TEAL, 0.038, rim=GILT)
    m.mount((-1.5, 0, 14.4))
    parapet(m)
    return m


def reservoir():
    """Two depths behind the western window: gas holder and carrier pipes.

    The upper machinery is an old riveted standpipe. The awning at the
    player's height hides its feet from the platform, but an ascending cut
    can still reveal the supports.
    """
    m = Mill()
    m.mount((0, 0, 0), tilt=-pi / 2)

    def vessel(x, z, section, finish, sides=12):
        m.turn(x, -z, 0, finish, section, sides=sides, phase=pi / sides, closed=False)

    vessel(
        0,
        0,
        [
            (0.1, 3.1, 0.65),
            (8.58, 2.46, 0.61),
            (9.01, 2.68, 0.67),
            (9.74, 2.63, 0.71),
            (10.26, 3.29, 0.86),
            (11.354, 3.122, 0.74),
        ],
        IRON,
    )
    vessel(
        0,
        0,
        [
            (11.287, 2.08, 0.56),
            (12.896, 3.04, 0.68),
            (15.527, 3.12, 0.94),
            (15.934, 3.348, 0.74),
            (16.429, 3.29, 0.91),
        ],
        TEAL,
    )
    for y, radius in ((10.819, 3.549), (13.168, 3.187), (15.574, 3.281)):
        vessel(
            0,
            0,
            [(y - 0.13, radius - 0.13, 0.66), (y, radius, 0.93), (y + 0.173, radius - 0.026, 0.92)],
            BRONZE,
        )
    vessel(
        0,
        0,
        [
            (16.192, 3.29, 0.75),
            (16.397, 3.68, 0.85),
            (16.671, 3.68, 0.91),
            (17.349, 2.292, 0.69),
            (17.959, 0.922, 0.66),
            (18.443, 0.801, 0.83),
            (18.675, 0.985, 0.94),
            (19.677, 0.264, 0.81),
        ],
        IRON,
    )
    vessel(
        0,
        0,
        [(19.456, 0.253, 0.63), (20.147, 0.204, 0.78), (20.227, 0.101, 0.96), (21.784, 0.046, 0.76)],
        BRONZE,
        8,
    )
    for j in range(12):
        a = (j + 0.5) * pi / 6
        x, z = 3.048 * sin(a), 3.048 * cos(a)
        m.mount((x, 0, z), a)
        m.trim(0, 13.498, 0.028, 0.157, 5.168, 0.207, IRON)
        m.trim(0, 11.691, -0.446, 1.309, 0.723, 0.257, GLAZE, ao=0.69)
        if j in (0, 1, 10, 11):
            m.trim(0, 11.754, -0.301, 0.392, 0.391, 0.101, AMBER, ao=0.57)
    # The smaller return pipe passes behind the vessel and emerges through
    # an offset pump on the far shore. Its line remains below the needle.
    for x, z, top, r in (
        (12.7, -1.2, 16.89, 1.39),
        (15.97, -3.24, 19.13, 0.93),
        (-7.37, -5.8, 14.77, 0.971),
    ):
        m.mount((x, 0, z), tilt=-pi / 2)
        vessel(
            0,
            0,
            [
                (0.15, 1.45 * r, 0.52),
                (8.11, 1.37 * r, 0.78),
                (10.427, r, 0.89),
                (top - 0.786, 0.69 * r, 0.78),
                (top - 0.644, 0.97 * r, 0.7),
                (top, r * 0.878, 0.81),
            ],
            IRON,
            8,
        )
        vessel(
            0,
            0,
            [
                (top - 2.211, 0.83 * r, 0.68),
                (top - 2.016, 0.92 * r, 0.87),
                (top - 1.863, 0.83 * r, 0.8),
            ],
            BRONZE,
            8,
        )
    m.mount((0, 0, -1.21))
    m.plate(7.57, 12.529, 0, 10.04, 0.338, 1.056, IRON)
    m.plate(7.57, 13.939, 0, 10.04, 0.195, 0.995, BRONZE)
    for i in range(7):
        x = 3.162 + i * 1.408
        m.trace([(x - 0.64, 12.62), (x, 13.887), (x + 0.64, 12.62)], 0.354, 0.136, 0.283, IRON)
    for x in (4.58, 10.126):
        m.plate(x, 6.511, 0, 0.409, 12.718, 0.871, IRON)
    # One parabolic carrier line outlines the closed loop from the spire.
    m.trace(
        [(12.659 * f, 19.372 - 2.784 * f - 6.51 * f * (1 - f)) for f in [i / 10 for i in range(11)]],
        0.086,
        0.089,
        0.098,
        IRON,
    )
    return m


# Distance culling is authored on the scene instances. Their near pieces
# have disjoint ranges, so the two small-scale detail passes never overlap.
CASTINGS = (
    ("WindHall", west, (4.0, 3.99, 9.56, -2.0, 0.401)),
    ("WindHatch", return_slot, (3.16, 4.8, 6.44, 0.02, 0.34)),
    ("WindReservoir", reservoir, (17.3, 0.08, 21.81, -7.12, 3.58)),
    ("WindRail", rail, (3.57, 4.0, 5.07, -0.45, 0.212)),
    ("WindReturn", east, (5.071, 3.52, 8.17, -1.89, 14.614)),
)


def normal(packed):
    x, y = (v / 32767.5 - 1 for v in packed)
    z = 1 - abs(x) - abs(y)
    if z < 0:
        x, y = ((1 - abs(y)) * (1 if x >= 0 else -1), (1 - abs(x)) * (1 if y >= 0 else -1))
    return unit((x, y, z))


def verify(name, m, bounds):
    w, low, high, back, front = bounds
    for x, y, z in m.points:
        if abs(x) >= w or not (low < y < high and back < z < front):
            raise ValueError(f"{name}: outside the architectural boundary")
        if name == "WindReturn" and z > 0.46:
            if abs(x + 1.5) > 3.57 or not (4.0 < y < 5.07 and 13.95 < z < 14.612):
                raise ValueError("Rail casing extends beyond its parapet")
            continue
        if name in ("WindHall", "WindHatch", "WindReturn") and y < 7.4 and z >= 0.34:
            raise ValueError(f"{name}: intrudes into the player camera")
    normals = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    passes = list(struct.iter_unpack("<ff", m.attributes))
    for paint, shade in passes:
        if paint < INK or paint > AMBER or not 0.25 <= shade <= 1.201:
            raise ValueError(f"{name}: invalid enamel or occlusion")
    for i in range(0, len(m.indices), 3):
        a, b, c = m.indices[i : i + 3]
        face = unit(cross(sub(m.points[c], m.points[a]), sub(m.points[b], m.points[a])))
        for j in (a, b, c):
            dot = sum(u * v for u, v in zip(face, normals[j]))
            if dot <= 0.1 or passes[a][0] != passes[j][0]:
                raise ValueError(f"{name}: invalid bevel on triangle {i // 3}")


def bake(check=False):
    count = 0
    size = 0
    pending = []
    for name, make, bounds in CASTINGS:
        m = make()
        verify(name, m, bounds)
        triangles = len(m.indices) // 3
        count += triangles
        target = ROOT / (name + ".tres")
        raw = m.text().encode("ascii")
        size += len(raw)
        print(f"{name} vertices={len(m.points)} triangles={triangles}")
        if not target.exists() or target.read_bytes() != raw:
            pending.append((target, raw))
    if count > 11000 or size > 730000:
        raise ValueError("Overlook scenery exceeds the mobile budget")
    for target, raw in pending:
        if check:
            raise SystemExit(f"{target.name} differs from source. Run wind_office.py")
        target.write_bytes(raw)
    print(f"WIND_OFFICE_BAKE_RESULT triangles={count} bytes={size} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    bake(parser.parse_args().check)

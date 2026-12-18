"""Dress the sliding postmarks and the powered mail cart.

    python3 -B tools/field/mail_gear.py
    python3 -B tools/field/mail_gear.py --check

MailDie is in Clasp space. The repeated steel wheel is centred on the
original axle with +Z facing out. Fixed ironwork stays in LetterBox space.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .line_fittings import BRONZE, GILT, INK, IRON, ROOT, SALT, TEAL
    from .mail_coach import HIDE, RED
    from .mail_satchel import Satchel, covers
else:
    from line_fittings import BRONZE, GILT, INK, IRON, ROOT, SALT, TEAL
    from mail_coach import HIDE, RED
    from mail_satchel import Satchel, covers


def die():
    """Linear guide, folded lip and a recessed socket around the live lens."""
    m = Satchel()
    m.mount((0, 0, 0), tilt=-pi / 2)
    m.pad(0, 0, 0.007, 0.218, 1.847, 0.114, IRON, 0.045, 0.026, 2, 3)
    m.pad(0, 0, 0.063, 0.161, 1.805, 0.036, BRONZE, 0.055, 0.014, 2, 2)
    m.pad(0, 0, 0.081, 0.130, 1.783, 0.020, TEAL, 0.054, 0.008, 2, 2)
    m.pad(0, 0, 0.090, 0.067, 1.629, 0.009, INK, 0.031, 0.004, 2, 2)
    m.pad(0, 0, 0.095, 0.039, 1.586, 0.011, SALT, 0.018, 0.005, 2, 2)
    for row in (-0.791, -0.341, 0.341, 0.791):
        m.pad(0, row, 0.078, 0.229, 0.065, 0.056, BRONZE, 0.023, 0.018, 1, 2)
        for x in (-0.070, 0.070):
            m.pin(x, row, 0.106, 0.014, SALT)
    # Transverse crown and its two pivot pins.
    m.pad(0, -0.986, 0.141, 0.239, 0.213, 0.036, TEAL, 0.039, 0.016, 2, 2)
    m.turn(
        0,
        -0.986,
        0.157,
        BRONZE,
        [(-0.124, 0.028, 0.7), (-0.106, 0.037, 1.08), (0.106, 0.037, 1.08), (0.124, 0.028, 0.7)],
        12,
        True,
        False,
    )
    for side in (-1, 1):
        m.pad(0.073 * side, -0.986, 0.163, 0.053, 0.176, 0.049, IRON, 0.023, 0.014, 1, 2)
        m.mount((0, 0, 0), side * pi / 2)
        m.pad(0, 0, 0.104, 1.802, 0.084, 0.025, BRONZE, 0.031, 0.012, 2, 2)
        m.pad(0, 0, 0.117, 1.749, 0.052, 0.011, IRON, 0.021, 0.005, 2, 2)
        at = -side * 0.992
        m.pad(at, 0, 0.123, 0.223, 0.256, 0.028, TEAL, 0.047, 0.012, 2, 2)
        m.turn(
            at, 0, 0.134, BRONZE, [(0, 0.068, 0.55), (0.006, 0.067, 1.12), (0.009, 0.057, 1)], 12
        )
        m.pin(at, 0, 0.143, 0.035, SALT)
        m.mount((0, 0, 0), tilt=-pi / 2)
    m.mount((0, 0, 0))
    m.lip(0, 0, 1.068, (0.184, 0.206), 0.043, 0.045, 0.068, IRON, steps=3)
    m.lip(0, 0, 1.133, (0.221, 0.241), 0.033, 0.013, 0.012, BRONZE)
    for s in (-1, 1):
        for end in (-1, 1):
            m.pin(s * 0.100, end * 0.106, 1.137, 0.012, SALT)
    m.turn(
        0,
        0.012,
        1.134,
        BRONZE,
        [
            (-0.024, 0.103, 0.6),
            (0.007, 0.103, 0.92),
            (0.019, 0.095, 1.19),
            (0.021, 0.086, 1.0),
            (0.018, 0.076, 0.7),
            (0.008, 0.073, 0.6),
        ],
        22,
        closed=False,
    )
    m.turn(
        0,
        0.012,
        1.151,
        RED,
        [(-0.006, 0.078, 0.7), (0.002, 0.074, 1.12), (0.003, 0.062, 1.03), (-0.004, 0.057, 0.6)],
        20,
        closed=False,
    )
    return m


def wheel():
    """One flanged tyre, a dished web and six inspection plugs."""
    m = Satchel()
    m.mount((0, 0, 0))
    m.turn(
        0,
        0,
        0,
        IRON,
        [
            (0.022, 0.412, 0.54),
            (0.142, 0.420, 0.83),
            (0.158, 0.415, 1.16),
            (0.166, 0.402, 1.08),
            (0.166, 0.359, 0.85),
            (0.159, 0.349, 0.61),
        ],
        28,
        closed=False,
    )
    m.turn(
        0,
        0,
        0,
        TEAL,
        [
            (0.148, 0.362, 0.49),
            (0.158, 0.354, 0.77),
            (0.161, 0.259, 0.93),
            (0.183, 0.205, 0.78),
            (0.188, 0.090, 0.61),
        ],
        24,
    )
    m.turn(
        0,
        0,
        0,
        BRONZE,
        [(0.1575, 0.331, 0.6), (0.167, 0.324, 1.09), (0.160, 0.313, 0.88)],
        24,
        closed=False,
    )
    for k in range(6):
        a = k * pi / 3
        m.turn(
            0.263 * cos(a),
            0.263 * sin(a),
            0.165,
            SALT,
            [(-0.007, 0.029, 0.58), (0.009, 0.020, 1.05)],
            6,
        )
    return m


def axle_boxes(m, side):
    """The bearing housings are stationary. The tyre and plugs rotate behind them."""
    for middle in (2.7 * side, -0.5 * side):
        for offset in (-0.80, 0.80):
            x = middle + offset
            m.pad(x, -1.066, 1.321, 0.277, 0.496, 0.058, IRON, 0.099, 0.024, 2, 2)
            m.pad(x, -1.015, 1.352, 0.185, 0.257, 0.036, TEAL, 0.062, 0.013, 1, 1)
            m.turn(
                x,
                -1.220,
                1.366,
                BRONZE,
                [
                    (-0.029, 0.163, 0.43),
                    (0.011, 0.163, 0.91),
                    (0.026, 0.150, 1.17),
                    (0.026, 0.129, 0.96),
                    (0.005, 0.118, 0.52),
                ],
                16,
                closed=False,
            )
            m.turn(
                x,
                -1.220,
                1.339,
                IRON,
                [(-0.012, 0.130, 0.57), (0.047, 0.128, 0.71), (0.063, 0.099, 1.05)],
                16,
            )
            m.pin(x, -1.220, 1.405, 0.055, SALT)
        # A three-leaf spring pack arcs toward its pair of axle boxes.
        for row in range(3):
            length = 0.73 - row * 0.105
            curve = []
            for i in range(-3, 4):
                u = i * length / 3
                curve.append((middle + u, -0.946 - 0.053 * row - 0.293 * u * u))
            m.trace(curve, 1.322, 0.043, 0.058, IRON, SALT if row == 0 else IRON, rear=False)
        m.pad(middle, -0.973, 1.346, 0.192, 0.349, 0.075, BRONZE, 0.043, 0.027, 2, 2)
        m.pad(middle, -0.964, 1.383, 0.109, 0.219, 0.037, TEAL, 0.049, 0.016, 1, 2)
        m.pin(middle, -1.008, 1.403, 0.032)


def rail_hinges(m):
    for x in (-1.930, 1.930):
        m.pad(x, -0.481, 1.321, 0.222, 0.470, 0.060, IRON, 0.046, 0.020, 2, 2)
        m.pad(x, -0.476, 1.351, 0.181, 0.437, 0.039, BRONZE, 0.038, 0.016, 1, 2)
        m.pad(x, -0.469, 1.369, 0.144, 0.382, 0.022, TEAL, 0.044, 0.009, 2, 2)
        m.turn(
            x,
            -0.520,
            1.378,
            IRON,
            [(-0.115, 0.038, 0.55), (-0.099, 0.052, 1.17), (0.099, 0.052, 1), (0.115, 0.038, 0.55)],
            12,
            True,
            False,
        )
        for side in (-1, 1):
            m.turn(
                x + side * 0.067,
                -0.520,
                1.378,
                BRONZE,
                [
                    (-0.028, 0.046, 0.69),
                    (-0.020, 0.057, 1.14),
                    (0.020, 0.057, 1.06),
                    (0.028, 0.046, 0.74),
                ],
                10,
                True,
                False,
            )
        m.pin(x, -0.350, 1.381, 0.028, GILT)
        m.pin(x, -0.631, 1.382, 0.021, SALT)


def louvres(m, side):
    """Press-formed vent blades in a copper frame on the locomotive cab."""
    at = 3.250 * side
    m.lip(at, 0.365, 1.317, (1.650, 0.775), 0.087, 0.118, 0.101, IRON, steps=3)
    m.lip(at, 0.365, 1.385, (1.608, 0.736), 0.079, 0.052, 0.067, BRONZE, steps=3)
    m.lip(at, 0.365, 1.430, (1.591, 0.724), 0.068, 0.021, 0.038, TEAL, steps=1)
    for sign in (-1, 1):
        for end in (-1, 1):
            m.pin(at + 0.819 * sign, 0.365 + 0.391 * end, 1.450, 0.031, SALT)
        m.pad(at + 0.899 * sign, 0.365, 1.420, 0.078, 0.523, 0.041, TEAL, 0.036, 0.017, 1, 2)
    for y in (0.107, 0.278, 0.449, 0.620):
        m.pad(at, y, 1.474, 1.558, 0.091, 0.068, IRON, 0.039, 0.025, 2, 2)
        m.pad(at, y + 0.007, 1.506, 1.533, 0.059, 0.029, BRONZE, 0.024, 0.013, 1, 2)
        m.plate(at, y + 0.005, 1.519, 1.439, 0.029, 0.009, TEAL, 0.004, 0.010, rear=False)
    # Gasket outside the express indicator leaves the active bar in view.
    m.lip(at, -0.515, 1.337, (1.591, 0.099), 0.024, 0.054, 0.077, IRON, steps=1)
    for x in (at - 0.927, at + 0.927):
        m.pad(x, -0.427, 1.354, 0.148, 0.629, 0.078, TEAL, 0.061, 0.024, 1, 2)
        for y in (-0.228, -0.604):
            m.pin(x, y, 1.396, 0.037)


def bulkhead(m):
    """Rear air intakes under the two live crossing indicators."""
    m.mount((0, 0, 0))
    for side in (-1, 1):
        x = side * 0.825
        m.pad(x, 0.314, -2.046, 0.786, 0.697, 0.064, IRON, 0.071, 0.028, 2, 2)
        m.lip(x, 0.314, -2.035, (0.605, 0.501), 0.039, 0.053, 0.055, BRONZE, steps=1)
        m.lip(0.81 * side, 0.750, -2.041, (0.60, 0.082), 0.012, 0.034, 0.051, TEAL, steps=1)
        for y in (0.130, 0.253, 0.376, 0.499):
            m.pad(x, y, -2.001, 0.594, 0.059, 0.034, BRONZE, 0.023, 0.014, 1, 1)
            m.plate(x, y, -1.983, 0.529, 0.026, 0.008, TEAL, 0.003, rear=False)
        for y in (0.065, 0.561):
            m.pin(x + side * 0.324, y, -1.978, 0.019, SALT)
    # Curved eave and a pedestal below the blinking sphere.
    m.pad(0, 1.028, -2.095, 2.579, 0.137, 0.074, TEAL, 0.051, 0.028, 2, 2)
    m.turn(
        0,
        1.068,
        -2.057,
        BRONZE,
        [(-1.249, 0.025, 0.62), (-1.225, 0.032, 1.08), (1.225, 0.032, 1.08), (1.249, 0.025, 0.62)],
        12,
        True,
        False,
    )
    m.mount((0, 0, -3.689), tilt=-pi / 2)
    m.pad(0, 0, 1.219, 0.494, 0.513, 0.321, IRON, 0.065, 0.032, 2, 2)
    m.turn(
        0,
        0,
        1.373,
        BRONZE,
        [
            (-0.011, 0.222, 0.46),
            (0.020, 0.215, 1.06),
            (0.042, 0.187, 1.16),
            (0.050, 0.128, 0.83),
            (0.075, 0.108, 0.68),
        ],
        16,
    )


def bumpers(m):
    """Lipped housings preserve the striped reflectors and old centre bolts."""
    m.mount((0, 0, 0))
    for side in (-1, 1):
        x = side * 1.193
        m.pad(x, -0.736, 2.251, 0.232, 0.306, 0.069, IRON, 0.065, 0.029, 2, 2)
        m.turn(
            x,
            -0.729,
            2.285,
            BRONZE,
            [
                (-0.018, 0.095, 0.54),
                (0.008, 0.095, 0.94),
                (0.015, 0.085, 1.12),
                (0.015, 0.074, 1.03),
                (0.003, 0.068, 0.68),
            ],
            14,
            closed=False,
        )
        x = side * 0.856
        m.lip(x, -0.716, 2.161, (0.386, 0.172), 0.021, 0.043, 0.110, IRON, steps=1)
        m.lip(x, -0.716, 2.266, (0.393, 0.174), 0.025, 0.011, 0.012, BRONZE, steps=1)
        m.turn(
            side * 0.908,
            -0.379,
            1.955,
            HIDE,
            [(-0.148, 0.032, 0.6), (-0.138, 0.051, 1.0), (0.138, 0.051, 1.0), (0.148, 0.032, 0.6)],
            12,
            True,
            False,
        )


def gear():
    m = Satchel()
    for side in (-1, 1):
        # Preserve each part's original Z on both sides of the train.
        m.mount((0, 0, 0), side * pi / 2)
        axle_boxes(m, side)
        rail_hinges(m)
        louvres(m, side)
    bulkhead(m)
    bumpers(m)
    return m


def inspect(name, m):
    """Check the full closure stroke, suspension, rail lights and wheel wells."""
    if name == "MailWheel":
        for x, y, z in m.points:
            if hypot(x, y) > 0.420001 or not 0.02 <= z <= 0.189:
                raise ValueError("Wheel reaches the ground or the fixed bearings")
        return
    for i in range(0, len(m.indices), 3):
        tri = [m.points[j] for j in m.indices[i : i + 3]]
        xs, ys, zs = zip(*tri)
        if name == "MailDie":
            # The opposite die centre is 324 mm away at full closure.
            x = max(map(abs, xs))
            if x > 0.156 or (x > 0.138 and min(ys) < -0.097):
                raise ValueError("A pivot reaches the opposite die or the runner")
            if min(ys) < -0.150 or (min(zs) < 0.854 and min(ys) < -0.084):
                raise ValueError("Guide hanging below the original press")
            if max(zs) > 1.128 and covers([(x, y - 0.012) for x, y, z in tri], 0.052):
                raise ValueError("Live die lens obstructed")
            continue
        above_tyres = min(ys) < -0.8 and min(zs) < 1.721
        if max(map(abs, xs)) > 1.530 or (above_tyres and min(map(abs, xs)) < 1.290):
            raise ValueError("Outside cart trim or inside a running wheel")
        if min(ys) < -1.395 or max(ys) > 1.449 or min(zs) < -4.259 or max(zs) > 2.307:
            raise ValueError("Fixed castings exceed the carriage")
        if max(zs) > -2.000:
            for side in (-1, 1):
                if covers([(x - 0.81 * side, y - 0.750) for x, y, z in tri], 0.286, 0.028):
                    raise ValueError("Crossing light obstructed")
        if covers([(z, y + 0.2065) for x, y, z in tri], 2.096, 0.022):
            raise ValueError("Rail lamp obstructed")
        if covers([(z + 3.25, y + 0.515) for x, y, z in tri], 0.781, 0.039):
            raise ValueError("Cab lamp obstructed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    parts = (("MailDie", die(), 2), ("MailWheel", wheel(), 8), ("MailGear", gear(), 1))
    total = sum(len(m.indices) // 3 * count for name, m, count in parts)
    if total > 24000:
        raise ValueError("Unexpected cost for close-up mail gear")
    for name, m, count in parts:
        inspect(name, m)
        dest = ROOT / (name + ".tres")
        data = m.text().encode("ascii")
        if args.check:
            if not dest.is_file() or dest.read_bytes() != data:
                raise ValueError("Rebake " + dest.name)
        elif not dest.is_file() or dest.read_bytes() != data:
            dest.write_bytes(data)
        print(name, count, "x", len(m.indices) // 3, "triangles", len(data), "bytes")
    print("MAIL_GEAR_BAKE_RESULT triangles=%d failures=0" % total)


if __name__ == "__main__":
    main()

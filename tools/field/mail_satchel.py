"""Bake the travelling registered post case, its holsters and two corded sacks.

    python3 -B tools/field/mail_satchel.py
    python3 -B tools/field/mail_satchel.py --check

All coordinates are metres in LetterBox space. The two dies, signal glass
and folded white letters are the existing moving cart's own surfaces.
This one-surface casting is limited to close views on either quality tier.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .line_fittings import BRONZE, GILT, INK, IRON, ROOT, SALT, TEAL, cross, sub, unit
    from .mail_coach import Foundry, HIDE, IVORY, RED
else:
    from line_fittings import BRONZE, GILT, INK, IRON, ROOT, SALT, TEAL, cross, sub, unit
    from mail_coach import Foundry, HIDE, IVORY, RED


class Satchel(Foundry):
    """Round the edge of a hollow frame without filling its centre."""

    def lip(self, x, y, back, aperture, radius, width, depth, coat, turn=0.0, steps=2):
        c, s = cos(turn), sin(turn)
        w, h = aperture
        fillet = min(width * 0.28, depth * 0.39)
        shape = []
        for i, (dx, dy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            a, b = dx * (w * 0.5 - radius), dy * (h * 0.5 - radius)
            for j in range(steps + 1):
                angle = turn + (i + j / steps) * pi * 0.5
                shape.append((x + c * a - s * b, y + s * a + c * b, cos(angle), sin(angle)))
        prev = []
        for bonus, z, angle, ao in (
            (width, 0, 0, 0.47),
            (width, depth - fillet, 0, 0.79),
            (width - 0.29 * fillet, depth - 0.29 * fillet, pi / 4, 1.17),
            (width - fillet, depth, pi / 2, 0.99),
            (fillet, depth, pi / 2, 0.93),
            (0.29 * fillet, depth - 0.29 * fillet, 0.75 * pi, 1.12),
            (0, depth - fillet, pi, 0.78),
            (0, 0, pi, 0.46),
        ):
            ring = [
                self.smooth(
                    (px + (radius + bonus) * nx, py + (radius + bonus) * ny, back + z),
                    (nx * cos(angle), ny * cos(angle), sin(angle)),
                    coat,
                    ao,
                )
                for px, py, nx, ny in shape
            ]
            if prev:
                self.join(prev, ring)
            prev = ring

    def pin(self, x, y, z, r, coat=GILT):
        self.turn(
            x,
            y,
            z,
            coat,
            [(-0.22 * r, r, 0.45), (0.12 * r, 0.99 * r, 1.11), (0.35 * r, 0.74 * r, 1.04)],
            6,
            phase=0.34,
        )


def envelope(m, z, back=False):
    """A folded leather pocket, crimped corner stays and a rim around the wax."""
    y, h, w = (-0.079, 0.486, 0.854) if back else (0.1, 0.450, 0.848)
    m.lip(0, y, z - 0.034, (w + 0.069, h + 0.069), 0.032, 0.039, 0.041, HIDE, steps=1)
    m.lip(0, y, z - 0.009, (w, h), 0.016, 0.036, 0.027, BRONZE)
    for sign in (-1, 1):
        # Raised corner plates support the fasteners outside the paper.
        for end in (-1, 1):
            x, yy = sign * (w * 0.5 + 0.036), y + end * (h * 0.5 + 0.021)
            m.pad(x, yy, z + 0.011, 0.069, 0.073, 0.022, TEAL, 0.031, 0.009, 1, 1)
            m.pin(x, yy, z + 0.022, 0.018, SALT)
    # This fluted ring surrounds the original red seal. Its small radius
    # leaves the full wax stamp and its folded paper visible.
    at = -0.125 if back else 0.057
    inside = 0.066
    m.turn(
        0,
        at,
        z - 0.003,
        RED,
        [
            (-0.012, 0.092, 0.62),
            (0.003, 0.091, 1.05),
            (0.009, 0.087, 1.15),
            (0.011, 0.076, 0.91),
            (0.009, 0.069, 1.10),
            (-0.003, inside, 0.56),
        ],
        16,
        closed=False,
    )
    m.turn(
        0,
        at,
        z - 0.003,
        BRONZE,
        [(0.009, 0.086, 0.70), (0.014, 0.083, 1.19), (0.010, 0.078, 0.94)],
        14,
        closed=False,
    )
    for side in (-1, 1):
        m.plate(
            0.049 * side,
            at - 0.103,
            z - 0.004,
            0.038,
            0.087,
            0.007,
            RED,
            0.002,
            turn=0.317 * side,
            rear=False,
        )


def holster(m, sign):
    """Match the two oblique signal windows, including their original cant."""
    x, y = sign * 0.820, 0.137
    # Both windows on one side of LetterPress lean in the same direction.
    # The mount handles the half-turn on the other flank.
    t = -0.31
    m.lip(x, y, 0.708, (0.165, 0.440), 0.011, 0.064, 0.044, HIDE, t, 1)
    m.lip(x, y, 0.745, (0.160, 0.432), 0.007, 0.026, 0.035, BRONZE, t, 1)
    for i in (-1, 1):
        # The binding catches the light beside the glass.
        dx = i * 0.128
        m.plate(
            x + cos(t) * dx,
            y + sin(t) * dx,
            0.755,
            0.014,
            0.415,
            0.013,
            BRONZE,
            0.005,
            turn=t,
            rear=False,
        )
        for j in (-1, 1):
            dy = j * 0.188
            m.pin(x + cos(t) * dx - sin(t) * dy, y + sin(t) * dx + cos(t) * dy, 0.760, 0.012, SALT)
    for j in (-1, 1):
        # Copper clasps on the short edges leave the coloured diagonal intact.
        dy = j * 0.262
        m.pad(
            x - sin(t) * dy,
            y + cos(t) * dy,
            0.752,
            0.147,
            0.036,
            0.024,
            IRON,
            0.015,
            0.008,
            1,
            2,
            t,
        )
        m.pin(x - sin(t) * dy, y + cos(t) * dy, 0.764, 0.013)


def flank(m, side):
    m.mount((0, 0, 0), side * pi * 0.5)
    # The visible side of the central filing case. Below the raised
    # brass lid, the side panel and a pair of vertical corner leathers.
    m.pad(0, -0.009, 0.688, 2.526, 0.754, 0.036, TEAL, 0.112, 0.017, 2, 2)
    for sign in (-1, 1):
        m.pad(1.161 * sign, -0.011, 0.706, 0.146, 0.721, 0.054, HIDE, 0.051, 0.020, 2)
        m.pad(1.161 * sign, 0.006, 0.728, 0.095, 0.568, 0.036, BRONZE, 0.038, 0.012, 2, 2)
        m.pad(1.161 * sign, 0.006, 0.747, 0.064, 0.409, 0.018, TEAL, 0.029, 0.007, 2, 2)
        for y in (-0.231, 0.241):
            m.pin(1.161 * sign, y, 0.747, 0.022, SALT)
    m.pad(0, 0.307, 0.724, 2.672, 0.157, 0.038, IRON, 0.045, 0.018, 2, 2)
    m.pad(0, 0.318, 0.736, 2.643, 0.106, 0.016, TEAL, 0.036, 0.007, 2, 2)
    m.turn(
        0,
        0.369,
        0.733,
        BRONZE,
        [(-1.313, 0.010, 0.61), (-1.29, 0.016, 1.12), (1.29, 0.016, 1.12), (1.313, 0.010, 0.61)],
        12,
        across=True,
        closed=False,
    )
    # Rolled upper edge of the two runners. All static metal ends outside
    # the moving seal footprint x <= .628, including its .013 m bounce.
    m.pad(0, 0.456, 0.664, 2.479, 0.168, 0.038, INK, 0.034, 0.014, 2, 2)
    m.pad(0, 0.468, 0.682, 2.461, 0.140, 0.034, BRONZE, 0.028, 0.013, 2)
    m.pad(0, 0.469, 0.699, 2.431, 0.112, 0.027, HIDE, 0.031, 0.010, 2, 2)
    m.pad(0, 0.475, 0.713, 2.372, 0.067, 0.011, TEAL, 0.027, 0.005, 2, 2)
    for x in (-1.171, -0.638, -0.234, 0.234, 0.638, 1.171):
        m.pad(x, 0.467, 0.713, 0.061, 0.123, 0.028, IRON, 0.022, 0.008, 1, 2)
        m.pin(x, 0.477, 0.728, 0.016)
    for sign in (-1, 1):
        holster(m, sign)
    envelope(m, 0.755)


def heel(m):
    m.mount((0, 0, 0))
    envelope(m, 1.303, True)
    m.pad(0, 0.305, 1.319, 1.482, 0.158, 0.051, TEAL, 0.044, 0.018, 3)
    m.pad(0, 0.308, 1.341, 1.410, 0.101, 0.029, BRONZE, 0.031, 0.011, 2, 2)
    m.pad(0, 0.308, 1.356, 1.361, 0.070, 0.023, IRON, 0.032, 0.010, 2, 2)
    for s in (-1, 1):
        x = 0.609 * s
        m.pad(x, -0.046, 1.304, 0.113, 0.818, 0.076, TEAL, 0.043, 0.018, 2, 2)
        for at in (-0.294, 0.164, 0.305):
            m.pin(x, at, 1.342 if at < 0.25 else 1.369, 0.023)


def hood(m, sign):
    """Canvas stretched over an existing sack. Pleats converge on the cord."""
    phase = 2.329 if sign < 0 else -0.821
    m.mount((0.908 * sign, 0, 1.627))
    rows = [
        (0.978, -0.518, 0.014, HIDE),
        (1.063, -0.485, 0.018, HIDE),
        (1.064, -0.443, 0.026, HIDE),
        (1.051, -0.366, 0.035, IVORY),
        (1.068, -0.197, 0.033, IVORY),
        (1.015, -0.110, 0.041, IVORY),
        (0.956, -0.051, 0.044, IVORY),
        (0.833, 0.016, 0.079, IVORY),
        (0.716, 0.064, 0.073, IVORY),
        (0.548, 0.130, 0.049, IVORY),
        (0.486, 0.152, 0.035, IVORY),
        (0.484, 0.191, 0.028, IVORY),
        (0.643, 0.225, 0.058, IVORY),
        (0.711, 0.258, 0.116, IVORY),
        (0.706, 0.309, 0.128, IVORY),
        (0.693, 0.320, 0.128, HIDE),
        (0.652, 0.330, 0.121, HIDE),
        (0.577, 0.331, 0.118, HIDE),
        (0.488, 0.317, 0.112, HIDE),
        (0.316, 0.226, 0.067, INK),
    ]
    # Map to the same creases as the underlying 16-sided sack but insert
    # a support vertex between each pair so the outer seam can roll over.
    source_rows = (
        2,
        3,
        3.1,
        3.4,
        4,
        4.5,
        5,
        5.6,
        6,
        6.9,
        7.7,
        9,
        10.4,
        11,
        12,
        12.1,
        12.35,
        12.6,
        13,
        14,
    )
    rings = []
    sides = 32
    for row, (radius, altitude, fluting, _) in enumerate(rows):
        points = []
        for i in range(sides):
            a = (i + 0.38) * 2 * pi / sides
            f = cos(a * 7 + phase * 0.41) + 0.61 * cos(a * 4 - 0.28 * source_rows[row] + phase)
            up = max(0.0, min(1.0, (altitude + 0.35) * 1.42))
            r = radius * (1 + fluting * f)
            # Leave the mouth irregular and follow the folded ticket.
            sag = max(altitude - 0.198, 0) * (0.242 * cos(a * 3 + phase) - 0.133)
            raised = sin(a * 3 + phase) * 0.004 + sin(a * 5 - 0.24 * row) * 0.003
            pt = (
                0.19 * r * cos(a) + 0.017 * up * sin(phase),
                altitude + sag + raised,
                -0.249 * r * sin(a) - 0.033 * up * cos(phase),
            )
            points.append((pt, 0.80 + 0.117 * f + 0.041 * cos(a * 3)))
        rings.append(points)
    last_coat = -1
    prev = []
    for row in range(1, len(rings)):
        coat = rows[row][-1]
        # The individual facets do not share indices across cloth seams.
        for k in range(row - 1 if last_coat != coat else row, row + 1):
            loop = []
            for i, (p, ao) in enumerate(rings[k]):
                down = rings[max(0, k - 1)][i][0]
                up = rings[min(len(rows) - 1, k + 1)][i][0]
                left = rings[k][i - 1][0]
                right = rings[k][(i + 1) % sides][0]
                n = unit(cross(sub(right, left), sub(up, down)))
                loop.append(m.smooth(p, n, coat, ao if coat != HIDE else ao + 0.067))
            if k == row:
                m.join(prev, loop)
            prev = loop
        last_coat = coat
    # Wind a doubled cord around the waist of the open sack.
    m.mount((0.908 * sign + 0.011 * sin(phase), 0.168, 1.627 - 0.023 * cos(phase)), tilt=-pi / 2)
    m.turn(
        0,
        0,
        0,
        HIDE,
        [(-0.026, 0.118, 0.6), (-0.021, 0.125, 0.98), (0.021, 0.125, 0.97), (0.026, 0.118, 0.64)],
        18,
        closed=False,
    )
    for y in (-0.013, 0.013):
        m.turn(
            0,
            0,
            y,
            BRONZE,
            [(-0.009, 0.125, 0.7), (0, 0.131, 1.15), (0.009, 0.125, 0.84)],
            14,
            closed=False,
        )


def satchel():
    m = Satchel()
    for side in (-1, 1):
        flank(m, side)
        hood(m, side)
    heel(m)
    return m


def covers(points, a, b=None):
    """Test a projected triangle against a rectangle or a disc of radius a."""
    # Edge axes catch a triangle spanning an opening without any vertices
    # inside. For a disc also check the radii from its centre to the corners.
    normals = list(points) if b is None else [(1, 0), (0, 1)]
    for i, (x, y) in enumerate(points):
        u, v = points[i - 1]
        normals.append((y - v, u - x))
    for x, y in normals:
        r = hypot(x, y) * a if b is None else abs(x) * a + abs(y) * b
        projected = [px * x + py * y for px, py in points]
        if min(projected) > r or max(projected) < -r:
            return False
    return True


def inspect(m):
    """Keep existing signal faces, die travel and the lead seal open."""
    if len(m.indices) % 3 or not 0 < len(m.indices) <= 3 * 12000:
        raise ValueError("Unexpected primitive count for the travelling case")
    for x, y, z in m.points:
        if abs(x) > 1.135 or not -0.53 <= y <= 0.541 or not -1.35 <= z <= 1.915:
            raise ValueError("Detail extends beyond the bench or the upper lamp")
    # The shaft sits above y=.58. The die is wider and lower at its
    # projecting end. This limit includes the full suspension offset.
    for base in range(0, len(m.indices), 3):
        tri = [m.points[k] for k in m.indices[base : base + 3]]
        xs, ys, zs = zip(*tri)
        if (
            min(xs) < 0.636
            and max(xs) > -0.636
            and min(zs) < 1.16
            and max(zs) > 0.853
            and max(ys) > 0.49
        ):
            raise ValueError("Die stroke obstructed")
        if max(zs) > 1.322:
            if covers([(x, y + 0.393) for x, y, z in tri], 0.416, 0.0245):
                raise ValueError("Rear speed lamp obstructed")
        if max(zs) > 1.301:
            if covers([(x, y + 0.125) for x, y, z in tri], 0.063):
                raise ValueError("Rear wax seal obstructed")
        if max(map(abs, xs)) > 0.758:
            if covers([(z, y - 0.057) for x, y, z in tri], 0.063):
                raise ValueError("Side wax seal obstructed")
        if max(map(abs, xs)) < 0.773:
            continue
        # World yaw is opposite for the two flanks. LetterPress vertices
        # on the left lean towards positive Z, those on the right towards -Z.
        c, s = cos(0.31), sin(0.31) if xs[0] > 0 else -sin(0.31)
        for side in (-1, 1):
            local = [(z - side * 0.820, y - 0.137) for x, y, z in tri]
            window = [(c * u + s * v, c * v - s * u) for u, v in local]
            if covers(window, 0.075, 0.211):
                raise ValueError("One of the oblique signal windows is covered")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    m = satchel()
    inspect(m)
    dest = ROOT / "Satchel.tres"
    data = m.text().encode("ascii")
    if args.check:
        if not dest.is_file() or dest.read_bytes() != data:
            raise ValueError("Rebake Satchel.tres")
    elif not dest.is_file() or dest.read_bytes() != data:
        dest.write_bytes(data)
    print(
        "Satchel:", len(m.points), "vertices", len(m.indices) // 3, "triangles", len(data), "bytes"
    )
    print("MAIL_SATCHEL_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

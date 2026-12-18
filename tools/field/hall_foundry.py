"""Sculpt the Grey Line foundry in metres. See hall_form.py for the bake steps."""

from math import pi, sin, cos
import random
import argparse
import numpy as np

import hall_form as f
from hall_parts import arched_window, collar, lamp, rim
from hall_routes import ROUTE_BATCHES, _wheel_turn
from hall_bays import BAY_BATCHES
from hall_service import SERVICE_BATCHES
from hall_form import X, Y, Z, TAU, V, Surface, rot, norm

CENTER = V([18.0, 0.0, 14.0])
rng = random.Random(3706)


def cast_base(m):
    for j in range(4):
        m.at(CENTER, rot(j * pi / 2))
        # Armoured skirt has exactly the footprint of the collision shell.
        for s in [-1, 1]:
            m.box((s * 2.4, 1.65, 3.512), (2.30, 3.30, 0.082), f.HEMATITE)
            m.box((s * 3.17, 1.77, 3.63), (0.54, 3.54, 0.30), f.SLATE)
            for y, h in [
                (0.16, 0.32),
                (0.45, 0.12),
                (1.04, 0.1),
                (2.9, 0.16),
                (3.16, 0.28),
            ]:
                m.box((s * 3.17, y, 3.69), (0.73, h, 0.33), f.WORN)
            for x in [1.39, 2.75]:
                m.box((s * x, 1.6, 3.59), (0.115, 3.3, 0.20), f.SLATE)
                for y in [0.34, 0.62, 2.65, 3.03]:
                    m.fastener(V((s * x, y, 3.69)), Z, 0.053)
            m.box((s * 2.08, 0.115, 3.625), (1.38, 0.23, 0.26), f.GRATE)
            for y in [0.30, 0.40]:
                m.box((s * 2.08, y, 3.58), (1.38, 0.055, 0.09), f.RUST)
            for y in np.arange(0.68, 1.99, 0.145):
                m.box((s * 2.08, y, 3.601), (1.12, 0.097, 0.1), f.GRATE)
            lamp(m, (s * 2.08, 2.42, 3.76), 0.151, f.FLOOD if j == 0 else f.LAMP)
        m.box((0, 3.31, 3.64), (7.04, 0.25, 0.32), f.COAL)
        m.box((0, 3.39, 3.80), (7.12, 0.05, 0.08), f.BRASS)
        if j:
            m.box((0, 1.68, 3.52), (2.54, 3.38, 0.08), f.GRATE)
            arched_window(m, (0, 0.52, 3.61), 1.8, 2.19, n=8)
            m.box((0, 0.24, 3.72), (2.44, 0.46, 0.31), f.IRON)
        else:
            for s in [-1, 1]:
                m.box((s * 1.3, 1.61, 3.695), (0.17, 3.22, 0.29), f.WORN)
                m.box((s * 1.252, 1.60, 3.84), (0.042, 3.12, 0.019), f.LOCK)
                for y in [0.17, 2.98]:
                    m.box((s * 1.32, y, 3.73), (0.27, 0.31, 0.31), f.HEMATITE)
                    m.fastener(V((s * 1.32, y, 3.89)), Z, 0.076, f.BRASS)
            m.box((0, 3.16, 3.69), (2.57, 0.14, 0.18), f.WORN)
            m.box((0, 3.157, 3.79), (2.40, 0.06, 0.024), f.LOCK)
        for x in [-2.8, -1.5, 0, 1.5, 2.8]:
            m.beam(
                (x, 2.94, 3.63),
                (x, 3.80, max(3.93, 5.1 - 0.15 * x * x)),
                0.13,
                0.2,
                f.WORN,
            )


def _gate_plate(m, x, y, width, height, start, front, lip, metal, edge):
    """Clip the corners and press a sloping border onto the front of a plate."""
    def loop(z, inset):
        w, h = 0.5 * width - inset, 0.5 * height - inset
        trim = 2.0 * lip - 0.5 * inset
        return [
            (x + a, y + b, z) for a, b in (
                (w, h - trim), (w - trim, h), (trim - w, h), (-w, h - trim),
                (-w, trim - h), (trim - w, -h), (w - trim, -h), (w, trim - h),
            )
        ]

    back, shoulder, face = loop(start, 0), loop(front - lip, 0), loop(front, lip)
    m.face(back[::-1], metal)
    for a, b, finish in ((back, shoulder, metal), (shoulder, face, edge)):
        for i in range(8):
            m.face((a[i - 1], a[i], b[i], b[i - 1]), finish)
    m.face(face, metal)


def _gate_crest(m):
    # Fold the diamond as one continuous strip. Its wings pass below the
    # raised lip so that the joins do not fight for the same depth.
    directions = V([(0.194, 0, 0), (0, 0.319, 0), (-0.194, 0, 0), (0, -0.319, 0)])
    for sign in (-1, 1):
        for i in range(3):
            start = V([sign * (0.112 + i * 0.024), 0.042 - i * 0.064, 0])
            end = V([sign * (0.369 - i * 0.036), 0.149 - i * 0.111, 0])
            # The shallow ridge catches both grazing views.
            normal = norm(np.cross(Z, end - start))
            span = end - start
            cross_section = [
                (-0.022, 0.351), (-0.022, 0.375), (-0.015, 0.384),
                (0.009, 0.384), (0.019, 0.376), (0.019, 0.351),
            ]
            lower = V([start + normal * x + Z * z for x, z in cross_section])
            outer = lower + span
            for j in range(len(lower)):
                c = f.BRASS if j in (1, 5) else f.GILT
                m.face((lower[j], lower[j - 1], outer[j - 1], outer[j]), c)
            m.face(lower, f.BRASS, axis=-span)
            m.face(outer, f.BRASS, axis=span)
    profile = [
        (1.09, 0.352, f.HEMATITE), (1.09, 0.383, f.COPPER),
        (1.01, 0.399, f.GILT), (0.84, 0.399, f.BRASS),
        (0.77, 0.387, f.GILT), (0.77, 0.352, f.COPPER),
        (1.09, 0.352, f.HEMATITE),
    ]
    for (k, z, _), (kk, zz, finish) in zip(profile, profile[1:]):
        a, b = directions * k + Z * z, directions * kk + Z * zz
        for j in range(4):
            m.face((a[j - 1], a[j], b[j], b[j - 1]), finish)
    _gate_plate(m, 0, 0, 0.111, 0.174, 0.354, 0.387, 0.015, f.GRATE, f.BRASS)
    _gate_plate(m, 0, 0, 0.061, 0.114, 0.383, 0.392, 0.004, "47899d:6", f.MILK)


def _gate_lock(m):
    # The centre pad seats the original inlaid crest. The red and blue
    # glass sits behind the polished lip, with room for the two catches.
    _wheel_turn(m, f.ORIGIN, 48, [
        (0.642, 0.230, f.GRATE),
        (0.670, 0.252, f.IRON),
        (0.670, 0.311, "425160"),
        (0.652, 0.329, f.WORN),
        (0.620, 0.329, "65727b"),
        (0.610, 0.320, f.GRATE),
        (0.590, 0.320, f.COAL),
        (0.590, 0.350, f.RUST),
        (0.575, 0.378, f.COPPER),
        (0.559, 0.386, f.GILT),
        (0.533, 0.386, f.BRASS),
        (0.516, 0.373, f.COPPER),
        (0.503, 0.345, f.HEMATITE),
        (0.488, 0.345, f.GRATE),
        (0.470, 0.333, f.WORN),
        (0.428, 0.333, f.COAL),
        (0.410, 0.348, f.BRASS),
        (0.400, 0.358, f.IRON),
        (0.372, 0.358, "435568"),
    ], solid=True)
    for half in (0.0, pi):
        m.arch((0, 0, 0.342), 0.45, 0.042, 0.024, f.LOCK, 24,
               (half + 0.17, half + pi - 0.17))
        for t, side in [(half + 0.17, -1), (half + pi - 0.17, 1)]:
            u = cos(t) * X + sin(t) * Y
            m.face([r * u + z * Z for r, z in (
                (0.429, 0.330), (0.471, 0.330), (0.471, 0.354), (0.429, 0.354),
            )], f.COPPER, axis=side * np.cross(Z, u))
    _gate_crest(m)
    for sign in (-1, 1):
        _gate_plate(m, sign * 0.456, 0, 0.098, 0.127, 0.320, 0.381, 0.012, f.IRON, f.WORN)
        m.fastener((sign * 0.456, 0, 0.381), Z, 0.027, f.BRASS)
    for i in range(12):
        angle = (i + 0.5) * TAU / 12
        radial = cos(angle) * X + sin(angle) * Y
        m.fastener(0.637 * radial + 0.329 * Z, Z, 0.021, f.COPPER)


def gate(m):
    m.box((0, 0, 0.17), (2.384, 3.185, 0.055), "617684")
    for i in range(-3, 4):
        y = 0.42 * i
        # Cool scoured lower courses, soot under the hot overhang. Leave
        # the baked contact term intact at each seat and inside the groove.
        plate = "748894" if i < 0 else ("657888" if i == 0 else "596976")
        _gate_plate(m, 0, y, 2.30, 0.392, 0.168, 0.238, 0.021, plate, "8196a0")
        for s in [-1, 1]:
            x = s * 0.91
            m.band((x, y, 0.235), (x, y, 0.248), 0.083, "39454e", 10, r2=0.071)
            m.fastener((x, y, 0.248), Z, 0.055, f.WORN)
    for s in [-1, 1]:
        _gate_plate(m, s * 1.05, 0, 0.15, 3.18, 0.18, 0.30, 0.021, f.HEMATITE, f.RUST)
        _gate_plate(m, s * 1.06, 0, 0.08, 3.18, 0.289, 0.339, 0.012, f.COPPER, f.BRASS)
        for t in [-1, 1]:
            m.beam(
                (s * 1.0, t * 1.32, 0.267), (0, t * 0.11, 0.267), 0.084, 0.067, f.WORN
            )
    _gate_lock(m)
    # Seat the fourteen warning bars in the bottom shoe. Keep the ends
    # inside the original door silhouette throughout its travel.
    _gate_plate(m, 0, -1.47, 1.96, 0.224, 0.174, 0.272, 0.012, f.GRATE, f.WORN)
    origin, basis = m.origin, m.basis
    tilt = 0.56
    slope = V([(cos(tilt), sin(tilt), 0), (-sin(tilt), cos(tilt), 0), (0, 0, 1)])
    for i in range(14):
        m.at(origin + basis @ V([(i - 6.5) * 0.14, -1.47, 0]), basis @ slope)
        paint = f.BRASS if i % 2 else f.COAL
        edge = f.GILT if i % 2 else f.IRON
        _gate_plate(m, 0, 0, 0.07, 0.19, 0.264, 0.306, 0.008, paint, edge)
    m.at(origin, basis)


def bodypoint(angle, y, r):
    # Pull the east face in just above the high valve's landing.
    x = r * sin(angle)
    # Taper the section instead of clipping it. Nested shells retain distinct
    # radii here, preventing co-planar plates on the catwalk side.
    if x > 0 and y < 11.24:
        taper = min(1.0, (11.24 - y) / (11.24 - 7.12))
        x *= 1.0 - 0.35 * taper * max(0.0, (sin(angle) - 0.10) / 0.90) ** 1.18
    return np.array((x, y, r * cos(angle)))


def segment(m, a, b, y, top, r, upper, c, inset=0.0, lips=True):
    points = [
        bodypoint(a, y, r),
        bodypoint(b, y, r),
        bodypoint(b, top, upper),
        bodypoint(a, top, upper),
    ]
    w = (b - a) * 0.5 * (r + upper)
    m.face(points, c, uv=((0, y), (w, y), (w, top), (0, top)))
    if inset > 0.0:
        small = [
            bodypoint(a, y, r - inset),
            bodypoint(b, y, r - inset),
            bodypoint(b, top, upper - inset),
            bodypoint(a, top, upper - inset),
        ]
        for j in range(4 if lips else 1):
            k = (j + 1) % 4
            if (
                np.linalg.norm(points[k] - small[k]) > 0.0001
                and np.linalg.norm(points[j] - small[j]) > 0.0001
            ):
                m.face(
                    (points[j], small[j], small[k], points[k]),
                    f.HEMATITE if j == 0 else f.GRATE,
                )


def shell(m):
    m.at(CENTER)
    # The furnace is a segmented bell carried in a riveted square yoke.
    loft = [
        (3.34, 3.8),
        (3.67, 4.86),
        (4.22, 4.96),
        (6.48, 4.95),
        (7.12, 4.92),
        (9.16, 4.1),
        (11.24, 3.14),
        (11.54, 3.10),
        (12.66, 3.05),
        (13.18, 2.52),
    ]
    nn = 24
    for j in range(nn):
        a, b = TAU * j / nn, TAU * (j + 1) / nn
        for k, ((y, r), (top, ur)) in enumerate(zip(loft, loft[1:])):
            segment(
                m, a, b, y, top, r - 0.12, ur - 0.12, f.FIRE if 1 <= k <= 6 else f.COAL
            )
            side = 0.019 if j % 4 in [1, 2] and 2 <= k <= 5 else 0.004
            dr = rng.uniform(-0.036, 0.037)
            metal = rng.choice([f.IRON, f.IRON, f.SLATE, f.HEMATITE, f.WORN])
            segment(
                m,
                a + side,
                b - side,
                y + 0.02,
                top - 0.02,
                r + dr,
                ur + dr,
                metal,
                0.13,
            )
            if 2 <= k <= 5:
                # Vertical cast-on fins, separated by a longitudinal hot seam.
                if j % 4 == 1:
                    segment(
                        m,
                        b - 0.113,
                        b - 0.063,
                        y + 0.016,
                        top - 0.016,
                        r + 0.075,
                        ur + 0.075,
                        f.WORN,
                        0.14,
                    )
                if j % 4 == 2:
                    segment(
                        m,
                        a + 0.063,
                        a + 0.113,
                        y + 0.016,
                        top - 0.016,
                        r + 0.075,
                        ur + 0.075,
                        f.WORN,
                        0.14,
                    )
                if j % 4 == 0:
                    segment(
                        m,
                        a - 0.014,
                        a + 0.014,
                        y,
                        top,
                        r + 0.095,
                        ur + 0.095,
                        f.HEMATITE,
                        0.15,
                    )
        for y, r, h in [
            (3.71, 5.06, 0.19),
            (4.25, 5.10, 0.13),
            (6.55, 5.19, 0.24),
            (7.12, 5.17, 0.28),
            (9.16, 4.34, 0.18),
            (11.27, 3.54, 0.29),
            (11.55, 3.69, 0.18),
            (12.66, 3.22, 0.23),
        ]:
            segment(m, a, b, y - h * 0.5, y + h * 0.5, r, r, f.SLATE, 0.35)
            if y in (3.71, 6.55, 7.12, 11.27, 11.55):
                segment(
                    m,
                    a,
                    b,
                    y - h * 0.5,
                    y - h * 0.5 + 0.044,
                    r + 0.04,
                    r + 0.04,
                    f.BRASS,
                    0.0,
                )
            if not (0.9 < a < 2.35 and y < 8.0):
                p = bodypoint((a + b) * 0.5, y, r - 0.04)
                m.fastener(p, norm(p - y * Y), 0.074, f.COPPER, 5)
    # An unbroken, readable core opening at the south face.
    for t in [0, -pi * 0.5, pi]:
        m.at(CENTER, rot(t))
        m.box((0, 5.37, 4.896), (3, 2.72, 0.47), f.COAL)
        arched_window(m, (0, 4.14, 5.16), 2.74, 2.46, iron=f.HEMATITE, n=18)
        for s in [-1, 1]:
            m.box((s * 1.62, 5.13, 4.84), (0.31, 2.70, 0.47), f.IRON)
            for y in [4.38, 4.75, 5.15, 5.59, 5.99, 6.33]:
                m.fastener((s * 1.62, y, 5.10), Z, 0.067, f.BRASS)
        m.box((0, 4.05, 5.17), (3.7, 0.14, 0.60), f.WORN)
        for x in np.arange(-1.8, 1.85, 0.36):
            m.box((x, 4.31, 5.46), (0.039, 0.49, 0.039), f.GRATE)
        for y in [4.17, 4.57]:
            m.box((0, y, 5.46), (3.74, 0.038, 0.045), f.GRATE)
    m.at(CENTER)
    for s in [-1, 1]:
        for y in [3.6, 7.5]:
            p = V((s * 3.5, y, 4.75))
            axis = norm(s * X * 0.7 + Z)
            m.band(p - 1.75 * axis, p, 0.225, f.COPPER)
            collar(m, p - 0.32 * axis, axis, 0.24, glaze=True)
            rim(m, p - 0.085 * axis, axis, 0.18, 0.36, f.IRON)
            rim(m, p + 0.018 * axis, axis, 0.035, 0.245, f.COAL)
            rim(m, p + 0.046 * axis, axis, 0.025, 0.121, f.FIRE)
            m.beam(p - 1.2 * axis - Y * 0.91, p - 0.61 * axis, 0.12, 0.11, f.GRATE)


def stack(m):
    m.at(CENTER)
    for j in range(16):
        x = TAU * j / 16.0
        axis = V((sin(x), 0, cos(x)))
        r = 2.26 + (0.94 if j % 2 else -0.18)
        top = 13.15 + (1.89 if j % 3 else 1.29)
        m.band(axis * r + Y * 11.75, axis * r + Y * top, 0.28, f.COPPER, 9, ends=False)
        for y in [12.84, top - 0.28]:
            rim(m, axis * r + Y * y, Y, 0.15, 0.371, f.IRON, 9)
        if j % 2 == 0:
            m.band(
                axis * r + Y * top,
                axis * r + Y * 16.2,
                0.335,
                f.HEMATITE,
                9,
                ends=False,
            )
        else:
            m.conduit(
                (
                    axis * r + Y * (top - 0.25),
                    axis * r + Y * (top + 0.52),
                    axis * (r - 1.41) + Y * (top + 0.52),
                    axis * (r - 1.41) + Y * 16.1,
                ),
                0.285,
                f.HEMATITE,
                9,
                0.61,
                4,
            )
    rim(m, (0, 14, 0), Y, 4.0, 1.87, f.COAL, 18, False)
    for j in range(20):
        a, b = j * TAU / 20, (j + 1) * TAU / 20
        for y in [11.68, 12.27]:
            segment(m, a, b, y, y + 0.055, 3.73, 3.73, f.WORN)
        m.box(bodypoint(a, 11.95, 3.71), (0.04, 0.78, 0.04), f.GRATE)
        if j % 4 == 2:
            lamp(m, bodypoint(a, 12.53, 3.74), 0.103, n=6)


GROUPS = {
    **ROUTE_BATCHES,
    **BAY_BATCHES,
    **SERVICE_BATCHES,
    "Skirt": cast_base,
    "Kiln": shell,
    "Crown": stack,
    "Latch": gate,
}

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--rays", type=int, default=12)
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    f.BAKE.mkdir(parents=True, exist_ok=True)
    n = 0
    for name, func in GROUPS.items():
        if args.names and name not in args.names:
            continue
        part = Surface(name)
        func(part)
        n += part.bake(args.rays)
    print("triangles", n)

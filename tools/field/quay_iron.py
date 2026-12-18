"""Build the elevated quay from the same iron profiles used on the train line."""

import math

import numpy as np
from nave_forge import (
    BRASS,
    DARK,
    GILT,
    PAINT,
    RIB,
    SHADOW,
    COPPER,
    box,
    beam,
    tube,
    wheel,
    finish,
)


def rise(x, z, bottom, top, radius, colour, n=14, mode=0):
    tube((x, bottom, z), (x, top, z), radius, colour, n, mode)


def wire(a, b, dip, thickness):
    def at(t):
        return (
            (1 - t) * np.array(a)
            + t * np.array(b)
            - np.array([0, 4 * dip * t * (1 - t), 0])
        )

    for i in range(21):
        tube(at(i / 21), at((i + 1) / 21), thickness, SHADOW, 5, ends=False)


def lamp(x, y, z, h):
    rise(x, z, y, y + h, h * 0.236, "ffdb9b", 12, 3)
    for v in [y, y + h]:
        rise(x, z, v - 0.052, v + 0.052, 0.34 * h, DARK)
        rise(x, z, v - 0.027, v, 0.354 * h, BRASS)
    for i in range(6):
        a = math.pi * i / 3
        rise(
            x + 0.24 * h * math.cos(a),
            z + 0.24 * h * math.sin(a),
            y,
            y + h,
            0.015,
            RIB,
            5,
        )


def stage():
    # The quay is high above the rail bridge; keep the clock visible between the uprights.
    z = -9.386
    box(0, 0, z, 23, 0.234, 0.518, DARK)
    box(0, 0.116, z, 23, 0.034, 0.591, BRASS)
    for h, r, c in (
        (0.263, 0.044, RIB),
        (0.82, 0.041, PAINT),
        (0.904, 0.067, DARK),
        (0.938, 0.044, BRASS),
    ):
        tube((-11, h, z), (11, h, z), r, c, 10)
    for x in np.arange(-10.58, 11, 1.83):
        box(x, 0.554, z, 0.108, 0.92, 0.152, RIB)
        box(x, 0.624, z + 0.077, 0.031, 0.432, 0.042, BRASS)
        for y in [0.122, 0.898]:
            box(x, y, z, 0.177, 0.197, 0.192, DARK)
            box(x, y + 0.05, z, 0.192, 0.046, 0.211, COPPER)
            tube((x, y, z + 0.084), (x, y, z + 0.114), 0.024, GILT, 6)
        box(x, 1.02, z, 0.139, 0.08, 0.148, GILT)
        for i in range(5):
            box(x + 0.305 * (i + 1), 0.527, z, 0.025, 0.572, 0.036, DARK)
        beam((x, 0.309, z + 0.029), (x + 0.91, 0.82, z + 0.029), 0.039, 0.032, PAINT)
        beam(
            (x + 0.91, 0.82, z + 0.029),
            (x + 1.83, 0.309, z + 0.029),
            0.039,
            0.032,
            PAINT,
        )
        wheel(x + 0.914, 0.63, z + 0.05, 0.114, 0.029, 0.04, BRASS, 4)
    for x in [-4.2, 4.47, 8.28]:
        rise(x, z, 0, 1.322, 0.163, RIB)
        rise(x, z, 0.43, 1.166, 0.185, PAINT)
        for y in [0, 0.193, 0.78, 1.19]:
            rise(x, z, y, y + 0.105, 0.215, DARK)
            rise(x, z, y + 0.021, y + 0.069, 0.222, BRASS)
        lamp(x, 1.36, z, 0.563)
        rise(x, z, 1.973, 2.082, 0.076, GILT)
    for x, s in [(-3.123, 1), (5.062, -1)]:
        t = -6.496
        box(x, 3, t, 0.622, 6.4, 0.557, DARK)
        box(x, 2.71, t + 0.298, 0.313, 5.26, 0.097, RIB)
        for d in [-1, 1]:
            box(x + 0.286 * d, 3, t + 0.28, 0.055, 6, 0.136, BRASS)
            for y in [0.747, 1.81, 3.1]:
                box(x + 0.28 * d, y, t + 0.343, 0.116, 0.196, 0.05, PAINT)
                tube(
                    (x + 0.28 * d, y, t + 0.357),
                    (x + 0.28 * d, y, t + 0.397),
                    0.031,
                    BRASS,
                    6,
                )
        for h in [0.17, 0.39, 1.43, 3.314, 3.539]:
            box(x, h, t, 0.889, 0.096, 0.824, PAINT)
            box(x, h + 0.061, t, 0.914, 0.044, 0.849, BRASS)
        lamp(x + s * 0.359, 2.229, t + 0.256, 0.741)
        beam((x, 3.184, t), (x + s * 2.72, 4.6, t), 0.153, 0.244, RIB)
        beam((x, 3.295, t), (x + s * 2.56, 4.662, t), 0.061, 0.252, BRASS)
        for j in range(3):
            at = x + s * (0.11 + j * 0.143)
            rise(at, t - 0.532, 0, 5, 0.061, PAINT if j else COPPER)
            for y in [0.09, 0.71, 1.36, 2.79, 3.04, 3.63]:
                rise(at, t - 0.532, y, y + 0.129, 0.092, BRASS)
    wire((-3, 4.48, -6.77), (5, 4.62, -6.77), 0.647, 0.031)
    wire((-3, 4.296, -6.695), (5, 4.63, -6.717), 0.6, 0.014)
    wire((5.38, 3.697, -8.22), (-4.3, 5.674, -12.8), 0.988, 0.017)
    for x in [-3.13, 4.83]:
        for i in [0, 0.085]:
            wire((x, 2.18, -6.22 - i), (x * 0.834, 1.106, -9.39 - i), 0.315, 0.034)
    finish("Railings")


if __name__ == "__main__":
    stage()

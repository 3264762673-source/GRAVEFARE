"""The Grey Line transfer lift, batched with its floor, doors and contact rails."""

from math import cos, sin

import hall_form as f
from hall_form import Y, Z, V, TAU
from hall_parts import rim

FOOT = "459ca8:24"
HONEY = "ffc77c:25"


def footplate(m):
    m.box((0, 0.05, 0), (5.76, 0.044, 5.77), f.COAL)
    for i in range(-4, 5):
        for j in range(-2, 3):
            m.box(
                (i * 0.63, 0.075, j * 1.14),
                (0.625, 0.018, 1.127),
                f.IRON if abs(i) < 3 else f.GRATE,
            )
    # The outer row of lenses marks the radius of the unchanged cylinder.
    m.at((18, 0, 14), V(((1, 0, 0), (0, 0, -1), (0, 1, 0))))
    m.arch((0, 0, -0.087), 2, 0.183, 0.014, f.COAL, 64, (0, TAU))
    for r in (1.92, 2.08):
        m.arch((0, 0, -0.095), r, 0.018, 0.014, f.BRASS, 64, (0, TAU))
    for k in range(16):
        start = k * TAU / 16
        m.arch(
            (0, 0, -0.096),
            2,
            0.044,
            0.01,
            FOOT,
            4,
            (start + 0.032, start + TAU / 16 - 0.032),
        )
        m.box((2 * cos(start), 2 * sin(start), -0.095), (0.032, 0.032, 0.018), f.GILT)
    m.at((18, 0, 14))
    for s in (-1, 1):
        for z in (0, 0.47, 0.94):
            m.beam(
                (s * 0.46, 0.104, z + 0.178), (0, 0.104, z - 0.127), 0.094, 0.022, FOOT
            )
        for i in range(6):
            z = 1.35 + i * 0.35
            m.box((s * 0.81, 0.095, z), (0.11, 0.035, 0.31), f.COAL)
            m.box((s * 0.81, 0.116, z), (0.045, 0.012, 0.209), FOOT)
        m.box((s * 1.512, 0.097, 0), (0.049, 0.02, 5.69), f.BRASS)
        for j in range(26):
            m.box((s * 2.31, 0.092, (j - 12.5) * 0.212), (0.462, 0.018, 0.067), f.GRATE)


def hallmark(m, center):
    o = V(center)
    rim(m, o, Z, 0.082, 0.451, f.GRATE, 32)
    m.arch(o + Z * 0.048, 0.448, 0.057, 0.083, f.BRASS, 32, (0, TAU))
    m.arch(o + Z * 0.063, 0.368, 0.021, 0.035, FOOT, 28, (0, TAU))
    for s in (-1, 1):
        for t in [-1, 1]:
            m.beam(
                o + Z * 0.079 + Y * t * 0.306,
                o + Z * 0.079 + (s * 0.16, 0, 0),
                0.043,
                0.049,
                f.GILT,
            )
        for i in range(3):
            m.beam(
                o + (s * 0.456, 0.061 - i * 0.10, 0.058),
                o + (s * (0.985 - i * 0.167), 0.195 - i * 0.141, 0.058),
                0.062,
                0.065,
                f.GILT,
            )
    m.box(o + Z * 0.071, (0.08, 0.164, 0.071), FOOT)


def lift(m):
    # A pair of pocket gates, linked to the actual hatch position. Codes
    # 96 and 128 keep moving pieces and fixed hardware in one draw call.
    m.box((0, 1.65, -2.814), (5.81, 3.3, 0.077), f.HEMATITE)
    for sign in (-1, 1):
        for x in (0.274, 0.796, 1.318, 1.84, 2.362):
            m.box((sign * x, 1.69, -2.746), (0.501, 3.096, 0.106), f.TEAL)
            m.box((sign * x, 1.705, -2.686), (0.43, 1.835, 0.044), HONEY)
            for y in (0.765, 1.174, 2.186, 2.645):
                m.box((sign * x, y, -2.637), (0.51, 0.037, 0.085), f.BRASS)
            for i in range(3):
                m.box(
                    (sign * x, 0.25 + i * 0.116, -2.653), (0.349, 0.067, 0.06), f.GRATE
                )
        m.box((sign * 0.038, 1.635, -2.612), (0.072, 3.049, 0.14), f.BRASS)
        for y in (0.194, 0.685, 2.76, 3.08):
            m.box((sign * 1.415, y, -2.589), (2.708, 0.068, 0.111), f.COPPER)
        m.box((sign * 0.91, 1.745, -2.543), (0.187, 2.04, 0.148), f.HEMATITE)
        for t in (1.117, 2.287):
            m.fastener((sign * 0.91, t, -2.45), Z, 0.06)
        # The perforated shutters retract into their lateral recesses.
        offset = 96 if sign < 0 else 128

        def panel(color):
            rgb, _, code = color.partition(":")
            return f"{rgb}:{offset + int(code or 0)}"

        for i in range(6):
            m.box(
                (sign * (i + 0.5) * 0.223, 1.61, -1.788),
                (0.22, 3.11, 0.088),
                panel(f.SLATE),
            )
        for y in (0.12, 0.323, 1.063, 2.531, 3.09):
            m.box((sign * 0.681, y, -1.704), (1.321, 0.069, 0.101), panel(f.IRON))
        for i in range(8):
            m.box(
                (sign * 0.67, 1.232 + 0.154 * i, -1.704),
                (0.864, 0.083, 0.092),
                panel(f.GRATE),
            )
        for x in (0.059, 1.289):
            m.box((sign * x, 1.626, -1.677), (0.09, 3.123, 0.139), panel(f.BRASS))
            m.box((sign * x, 1.626, -1.599), (0.043, 2.793, 0.027), panel(FOOT))
        # Station trim around the opening.
        for x in (1.39, 2.437):
            m.box((sign * x, 1.626, -1.446), (0.224, 3.132, 0.294), f.GRATE)
            m.box((sign * x, 1.624, -1.283), (0.084, 3.123, 0.098), f.BRASS)
            for y in (0.239, 0.479, 2.811):
                m.box((sign * x, y, -1.231), (0.312, 0.116, 0.123), f.WORN)
                m.fastener((sign * x, y, -1.157), Z, 0.063)
        m.box((sign * 1.89, 1.62, -1.47), (0.914, 3.22, 0.212), f.HEMATITE)
        for y in (1.13, 1.76, 2.39):
            rim(m, (sign * 1.89, y, -1.335), Z, 0.151, 0.231, f.COAL, 16)
            rim(m, (sign * 1.89, y, -1.236), Z, 0.049, 0.16, HONEY, 16)
            m.arch((sign * 1.89, y, -1.227), 0.183, 0.046, 0.088, f.BRASS, 16, (0, TAU))
            for dx in [-0.05, 0.05]:
                m.box((sign * 1.89 + dx, y, -1.19), (0.019, 0.343, 0.024), f.GRATE)
    m.box((0, 2.87, -1.403), (2.697, 0.718, 0.176), f.COAL)
    for y in (2.53, 3.159):
        m.box((0, y, -1.308), (2.712, 0.053, 0.104), f.COPPER)
    hallmark(m, (0, 2.791, -1.228))
    # A distant target inside the cabin is visible through the smaller arc.
    m.arch((0, 2.133, -1.371), 1.252, 0.121, 0.214, f.WORN, 28, height=0.455)
    m.arch((0, 2.133, -1.317), 1.183, 0.031, 0.098, FOOT, 28, height=0.381)
    for sign in (-1, 1):
        m.box((sign * 1.252, 1.112, -1.371), (0.121, 2.042, 0.214), f.WORN)
        m.box((sign * 1.183, 1.112, -1.317), (0.031, 2.042, 0.098), FOOT)
    for k in range(4):
        m.box(
            (0, 0.117, -1.414 - k * 0.234),
            (2.633, 0.072, 0.104),
            f.BRASS if k == 0 else f.GRATE,
        )


def landing(m):
    footplate(m)
    lift(m)
    for side in (-1, 1):
        for x in (1.042, 1.97):
            m.box((side * x, 3.172, 0.65), (0.17, 0.088, 4.06), f.HEMATITE)
            m.box((side * x, 3.118, 0.65), (0.058, 0.04, 3.992), f.BRASS)
        for z in (-0.779, 0.997, 2.483):
            m.box((side * 2.57, 1.575, z), (0.259, 3.176, 0.377), f.GRATE)
            m.box((side * 2.412, 1.489, z), (0.108, 1.78, 0.194), HONEY)
            for y in (0.267, 0.588, 2.39, 2.846):
                m.box((side * 2.504, y, z), (0.409, 0.108, 0.465), f.COPPER)
            for offset in (-0.081, 0.081):
                m.box((side * 2.349, 1.489, z + offset), (0.049, 1.864, 0.038), f.GRATE)
        for y in (0.473, 0.731, 1.014):
            m.band(
                (side * 2.349, y, -1.25), (side * 2.349, y, 2.611), 0.041, f.BRASS, 8
            )
    for i in range(4):
        z = -0.638 + i * 0.985
        m.box((0, 3.157, z), (1.681, 0.118, 0.86), f.GRATE)
        m.box((0, 3.091, z), (1.43, 0.059, 0.66), HONEY)
        for j in range(-2, 3):
            m.box((j * 0.285, 3.034, z), (0.028, 0.063, 0.771), f.HEMATITE)

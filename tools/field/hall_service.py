"""Pump house, lock keeper's gallery and roller bearings for the tank lifts."""

from math import pi, cos, sin
import numpy as np
import hall_form as f
from hall_form import X, Y, Z, V, TAU, rot
from hall_parts import lamp, rim, collar, arched_window
from hall_routes import indication, UP, DOWN, truss

PUMP_GLASS = "577f8d:18"
LOW_RETURN = "285764:19"
UP_RETURN = "285764:20"


def porch(m, facing_out=True, panel=None):
    """Four metres of clear opening with a metal transom above the slab."""
    for x in [-2.084, 2.084]:
        m.box((x, 1.62, 0.058), (0.25, 3.24, 0.156), f.SLATE)
        m.box((x, 1.64, 0.166), (0.092, 2.58, 0.065), f.COPPER)
        for y in [0.22, 2.95]:
            m.box((x, y, 0.089), (0.354, 0.31, 0.243), f.IRON)
            m.box((x, y, 0.22), (0.338, 0.091, 0.071), f.BRASS)
            m.fastener((x, y, 0.273), Z, 0.05, f.GRATE)
        m.beam((x, 2.68, 0.133), (0.737 * x, 3.229, 0.133), 0.18, 0.152, f.HEMATITE)
    m.box((0, 3.313, 0.106), (4.65, 0.218, 0.261), f.IRON)
    m.box((0, 3.244, 0.239), (3.91, 0.068, 0.033), f.SKY if facing_out else f.BRASS)
    if panel:
        angle, signal = panel
        indication(m, (0, 3.82, 0.296), angle, signal, 0.68, 12)
        m.box((0, 3.77, 0.149), (0.788, 1.11, 0.258), f.GRATE)


def casing(m, anchor, scale=1.0):
    o = V(anchor)
    rim(m, o + Z * 0.037, Z, 0.088, scale, f.SOOT, 20)
    for r, d, c in [
        (0.95, 0.144, f.IRON),
        (0.838, 0.072, f.COPPER),
        (0.67, 0.04, f.WORN),
    ]:
        m.arch(o + Z * 0.116, r * scale, d * scale, 0.131, c, 20, (0, TAU))
    for i in range(8):
        t = i * pi * 0.25
        m.fastener(
            o + Z * 0.182 + 0.927 * scale * (X * cos(t) + Y * sin(t)), Z, 0.062, f.BRASS
        )
    for x in [-0.46, -0.22, 0, 0.22, 0.46]:
        h = (0.86**2 - x**2) ** 0.5
        m.box(o + Z * 0.244 + x * X * scale, (0.045, h * 2 * scale, 0.062), f.GRATE)
    for sign in [-1, 1]:
        m.box(
            o + Z * 0.256 + Y * 0.27 * scale * sign,
            (1.57 * scale, 0.061, 0.067),
            f.GRATE,
        )
    rim(m, o + Z * 0.275, Z, 0.06, 0.174 * scale, f.HEMATITE, 8)
    m.fastener(o + Z * 0.301, Z, 0.096, f.BRASS)


def rotor(m):
    # Two stamped impellers share a single mesh and bearing but turn at unequal speeds.
    for j in range(8):
        t = TAU * j / 8
        a = X * cos(t) + Y * sin(t)
        b = X * cos(t + 0.64) + Y * sin(t + 0.64)
        p = V((0, 0, 0))
        pts = [
            p + 0.096 * a,
            p + 0.74 * a + Z * 0.012,
            p + 0.761 * b - Y * 0.015 - Z * 0.028,
            p + 0.296 * b,
        ]
        m.face(pts, f.TEAL)
        m.face([pts[0], pts[1], pts[1] + 0.038 * b, pts[0] + 0.038 * b], f.BRASS)
    rim(m, (0, 0, 0), Z, 0.087, 0.225, f.IRON, 8)


def pump_room(m):
    m.at((9, 0, 7), rot(-pi * 0.5))
    porch(m, False, (0, LOW_RETURN))
    m.at((0, 0, 8), rot(pi * 0.5))
    porch(m, True)
    m.at((4.5, 0, 14), rot(pi))
    for x in [-2.23, 2.23]:
        casing(m, (x, 2, 0), 1.28)
        m.box((x, 3.41, 0.136), (3.41, 0.126, 0.20), f.IRON)
        m.box((x, 3.54, 0.127), (2.32, 0.131, 0.21), PUMP_GLASS)
    for x in [-4.12, 0.0, 4.12]:
        m.box((x, 2.23, 0.094), (0.469, 4.46, 0.229), f.GRATE)
        for y in [0.18, 1.52, 3.13, 4.15]:
            m.box((x, y, 0.19), (0.65, 0.202, 0.19), f.HEMATITE)
            m.fastener((x, y, 0.33), Z, 0.049, f.WORN)
        lamp(m, (x, 2.67, 0.321), 0.129, n=6)
    m.at((4.5, 0, 0))
    for x in [-3.18, 3.18]:
        # Four-piston water hammer suppressors, off centre to the valve wheel.
        m.box((x, 2.104, 0.133), (1.71, 4.21, 0.21), f.GRATE)
        m.box((x, 1.069, 0.224), (1.5, 1.78, 0.08), f.IRON)
        for xx in [-0.54, -0.177, 0.177, 0.54]:
            m.band(
                (x + xx, 0.93, 0.219),
                (x + xx, 3.84, 0.219),
                0.133,
                f.COPPER if abs(xx) > 0.51 else f.WORN,
                n=7,
            )
        for y in [0.97, 1.68, 2.76, 3.86]:
            m.box((x, y, 0.368), (1.65, 0.15, 0.17), f.HEMATITE)
            for xx in [-0.62, 0.62]:
                m.fastener((x + xx, y, 0.46), Z, 0.052)
        m.box((x, 2.11, 0.322), (0.894, 0.412, 0.22), f.SLATE)
        for xx in [-0.27, -0.11, 0.05, 0.21]:
            m.box((x + xx, 2.11, 0.441), (0.062, 0.213, 0.036), PUMP_GLASS)
        m.box((x, 0.333, 0.223), (1.955, 0.669, 0.365), f.IRON)
        m.box((x, 0.607, 0.238), (1.99, 0.08, 0.393), f.BRASS)
    for x in [-1.76, 1.76]:
        m.box((x, 2.16, 0.168), (0.31, 4.32, 0.37), f.HEMATITE)
        m.box((x, 2.16, 0.341), (0.084, 4.26, 0.098), f.COPPER)
        lamp(m, (x, 2.55, 0.427), 0.162, PUMP_GLASS)
        for y in [0.36, 1.35, 3.05, 3.76]:
            m.box((x, y, 0.256), (0.482, 0.092, 0.277), f.IRON)
    # Connect the low gauge riser to the actual z=0.60 header, keeping the bulb visible.
    m.conduit(
        [(0, 2.65, 1.027), (0, 3.41, 1.027), (0, 3.41, 0.60), (0.96, 3.41, 0.60)],
        0.227,
        f.TEAL,
        10,
        0.28,
        4,
    )
    rim(m, (0, 2.92, 1.027), Y, 0.151, 0.272, f.BRASS, 10)
    for s in [-1, 1]:
        m.band((s * 1.29, 0.042, 0.036), (s * 1.29, 0.042, 3.36), 0.055, f.COPPER, 7)
        m.band((s * 1.42, 0.038, 0.036), (s * 1.42, 0.038, 3.36), 0.046, f.TEAL, 7)
        for z in [0.94, 2.67, 3.33]:
            m.box((s * 1.36, 0.062, z), (0.44, 0.102, 0.17), f.GRATE)
    for s in [-1, 1]:
        x = 4.33 * s
        for z, width in [
            (2.48 if s == 1 else 3.0, 4.87 if s == 1 else 5.92),
            (11.59 if s == 1 else 12.1, 4.78 if s == 1 else 3.78),
        ]:
            for y in [0.21, 0.48, 1.439, 3.87]:
                rim(
                    m,
                    (x, y, z),
                    Z,
                    width,
                    0.111 if y < 1 else 0.089,
                    f.COPPER if y == 0.48 else f.TEAL,
                    7,
                )
            for zz in [-1.34, 0.0, 1.34]:
                m.box((x + s * 0.015, 2.16, z + zz), (0.216, 4.31, 0.247), f.IRON)
    for i, z in enumerate([1.14, 4.84, 9.88, 13.29]):
        truss(m, (-4.5, 4.21, z), (4.5, 4.21, z), 0.42, 10, f.IRON, 0.093)
        if i == 0:
            continue
        for x in [-3.39, 3.39]:
            m.beam(
                (x, 4.23, z),
                (4.37 * (1 if x > 0 else -1), 3.191, z),
                0.18,
                0.108,
                f.COPPER,
            )
        m.box((0, 3.903, z), (1.45, 0.22, 0.67), f.HEMATITE)
        m.box((0, 3.762, z), (1.24, 0.103, 0.46), f.SKY)
        for x in [-0.42, 0, 0.42]:
            m.box((x, 3.751, z), (0.044, 0.17, 0.52), f.GRATE)
    for x in [-2.49, 2.49]:
        rim(m, (x, 3.88, 7), Z, 14, 0.161, f.IRON, 8)
        for z in [2.71, 5.47, 8.32, 12.33]:
            collar(m, (x, 3.88, z), Z, 0.157, n=7)


def pump_roof(m):
    # Three pairs of outward-facing blue lantern lights reveal the bypass
    # from the hall. Sealed glass is opaque and built into the masonry.
    m.at((4.8, 0, 14.63))
    for x in [-3.04, 0, 3.04]:
        arched_window(m, (x, 0.94, 0), 2.02, 2.66, PUMP_GLASS, f.SLATE, 8)
        m.box((x, 0.898, 0.145), (2.46, 0.169, 0.385), f.IRON)
        m.box((x, 0.978, 0.188), (2.58, 0.056, 0.412), f.BRASS)
    for x in [-4.43, -1.51, 1.51, 4.43]:
        m.box((x, 2.15, 0.091), (0.299, 4.30, 0.204), f.SLATE)
        m.box((x, 0.34, 0.16), (0.45, 0.69, 0.299), f.IRON)
        for y in [0.84, 1.69, 3.08, 4.35]:
            m.box((x, y, 0.138), (0.408, 0.115, 0.271), f.COPPER)
        m.beam((x, 3.47, 0.098), (x, 4.36, 0.744), 0.11, 0.15, f.HEMATITE)
    for y, thick, col in [
        (0.27, 0.528, f.IRON),
        (0.56, 0.083, f.COPPER),
        (3.96, 0.112, f.HEMATITE),
        (4.315, 0.586, f.GRATE),
        (4.78, 0.166, f.BRASS),
    ]:
        m.box((0, y, 0.119), (9.66, thick, 0.293), col)
    truss(m, (-4.8, 4.32, 0.491), (4.94, 4.32, 0.491), 0.47, 11, f.IRON, 0.069)
    # Sloping sheet steel canopy on the pump house. Cable tray and intake connections.
    for x in np.linspace(-4.75, 4.75, 12):
        m.beam((x, 4.82, 0.704), (x, 5.42, -1.76), 0.1, 0.151, f.COPPER, False)
    m.beam((0, 4.792, 0.726), (0, 5.411, -1.944), 9.56, 0.086, f.SLATE, True)
    for x in [-4.41, 4.41]:
        lamp(m, (x, 2.95, 0.249), 0.159, n=6)
    m.at((9.61, 0, 7), rot(pi * 0.5))
    porch(m, True, (-pi * 0.5, DOWN))
    for x in [-4.48, 4.426]:
        arched_window(m, (x, 1.082, 0.034), 2.23, 2.47, PUMP_GLASS, f.SLATE, 9)
        m.box((x, 0.95, 0.17), (2.677, 0.243, 0.36), f.HEMATITE)
        for s in [-1, 1]:
            m.box((x + 2 * s, 2.1, 0.08), (0.23, 4.23, 0.19), f.IRON)
            m.box((x + 2 * s, 2.11, 0.167), (0.089, 4.22, 0.122), f.COPPER)
    m.box((-0.26, 4.754, 0.099), (14.58, 0.188, 0.344), f.HEMATITE)
    truss(m, (-7.65, 4.56, 0.252), (6.99, 4.56, 0.252), 0.384, 16, f.SLATE, 0.096)
    # The lamp on the corner is visible from both sides of the cover column.
    m.at((9.68, 0, 14.67), rot(pi * 0.25))
    m.box((0, 4.72, 0.438), (0.196, 0.113, 1.18), f.HEMATITE)
    m.beam((0, 4.21, 0.091), (0, 4.72, 0.897), 0.089, 0.089, f.BRASS)
    lamp(m, (0, 4.36, 0.873), 0.195, n=7)
    indication(m, (0, 2.362, 0.07), -0.11 * pi, DOWN, 0.741)
    m.at()
    for z in [2.235, 6.91, 10.35]:
        m.box((4.23, 5.166, z), (8.43, 0.57, 0.281), f.GRATE)
        for x in [1.06, 2.72, 4.33, 6.13, 7.95]:
            m.box((x, 5.18, z), (0.246, 0.82, 0.38), f.HEMATITE)
    for x in [0.956, 1.439]:
        rim(m, (x, 5.472, 6.65), Z, 13.24, 0.145, f.COPPER, 8)


SERVICE_BATCHES = {"Pump": pump_room, "RoofPump": pump_roof, "Rotor": rotor}


def catwalk(m):
    # Keep the rail's solid silhouette to match ballistics and movement.
    for a, b in [
        ((31.9, 0.04), (31.9, 11.99)),
        ((31.9, 15.04), (31.9, 19.99)),
        ((31.9, 24.01), (31.9, 42.62)),
        ((21.5, 15.10), (31.9, 15.10)),
        ((21.5, 11.9), (24.98, 11.9)),
        ((29.03, 11.9), (31.99, 11.9)),
        ((25.0, 8.90), (29.0, 8.90)),
        ((24.90, 8.80), (24.90, 11.99)),
        ((29.10, 8.80), (29.10, 11.99)),
    ]:
        along_z = a[0] == b[0]
        length = b[1] - a[1] if along_z else b[0] - a[0]
        p = V((0.5 * (a[0] + b[0]), 5.0, 0.5 * (a[1] + b[1])))
        m.at(p, rot(-pi * 0.5 if along_z else 0))
        for y, h, w, c in [
            (0.137, 0.28, 0.263, f.SLATE),
            (0.278, 0.051, 0.266, f.COPPER),
            (0.96, 0.103, 0.259, f.IRON),
            (1.064, 0.122, 0.272, f.HEMATITE),
            (1.131, 0.064, 0.217, f.BRASS),
        ]:
            m.box((0, y, 0), (length, h, w), c)
        count = int(np.round(length / 1.67))
        for i, x in enumerate(
            np.linspace(-length * 0.5 + 0.07, length * 0.5 - 0.07, count + 1)
        ):
            m.box((x, 0.555, 0), (0.116, 1.134, 0.287), f.IRON)
            m.box((x, 1.076, 0), (0.188, 0.233, 0.351), f.SLATE)
            if i == 0 or i == count:
                m.box((x, 0.772, 0), (0.166, 0.126, 0.337), f.BRASS)
                m.box((x, 0.321, 0), (0.166, 0.132, 0.337), f.WORN)
            for side in [1, -1]:
                m.fastener((x, 1.075, 0.181 * side), side * Z, 0.049, f.BRASS)
        for side in [-1, 1]:
            for angle in [0, 1]:
                y = 0.411 + 0.33 * angle
                m.box((0, y, 0.116 * side), (length, 0.048, 0.043), f.WORN)
    m.at()
    for z in [12.252, 14.751]:
        m.box((26.74, 5.014, z), (10.51, 0.031, 0.29), f.HEMATITE)
        m.box((26.74, 5.037, z), (10.51, 0.016, 0.06), f.BRASS)
        truss(m, (21.45, 4.43, z), (32.0, 4.43, z), 0.683, 16, f.IRON, 0.098)
        for x in [23.0, 27.0, 31.0]:
            zz = 12.45 if z < 13 else 14.55
            m.box((x, 0.31, zz), (0.612, 0.621, 0.631), f.SLATE)
            for yy in [0.58, 1.43, 3.47, 4.44]:
                m.box((x, yy, zz), (0.647, 0.124, 0.629), f.HEMATITE)
            for s in [-1, 1]:
                m.box((x + 0.223 * s, 2.3, zz), (0.089, 4.54, 0.556), f.COPPER)
                m.beam((x, 3.36, zz), (x + 0.942 * s, 4.621, zz), 0.14, 0.144, f.WORN)
            if z > 13.0 and x != 27:
                lamp(m, (x, 3.78, 15.05), 0.14, n=6)
    for i, x in enumerate(np.arange(21.65, 32.11, 0.382)):
        m.box((x, 5.011, 13.5), (0.042, 0.026, 2.23), f.WORN if i % 4 else f.COPPER)
    for x in [25.25, 28.75]:
        m.box((x, 5.016, 10.88), (0.117, 0.031, 3.36), f.BRASS)
    m.box((31.23, 5.877, 15.12), (0.169, 1.744, 0.221), f.SLATE)
    m.box((31.23, 6.61, 15.12), (0.688, 0.466, 0.235), f.COPPER)
    indication(m, (31.23, 6.64, 15.25), pi, UP, 0.818, 14)


def floor_guide(m, center, axis, c):
    # A recessed arrow with two ribs, aligned with the corridor.
    o = V(center)
    side = V((-axis[2], 0, axis[0]))
    for d in [-0.108, 0.11]:
        for s in [1, -1]:
            m.beam(
                o + axis * (d - 0.161) + side * s * 0.308,
                o + axis * (d + 0.017),
                0.089,
                0.018,
                c,
            )


def gallery(m):
    # Three return signs are visible on the approach from either stair.
    for z in [22.0, 46.0]:
        m.at((39.871, 5.0, z), rot(-pi * 0.5))
        m.box((0, 1.391, 0.036), (1.034, 2.782, 0.184), f.SLATE)
        for x in [-0.461, 0.461]:
            m.box((x, 1.37, 0.122), (0.072, 2.77, 0.092), f.COPPER)
        m.box((0, 0.261, 0.112), (1.44, 0.53, 0.237), f.HEMATITE)
        m.box((0, 2.788, 0.171), (1.68, 0.212, 0.43), f.IRON)
        indication(m, (0, 1.638, 0.185), pi, UP, 1.042, 14)
        m.box((0, 2.766, 0.393), (1.02, 0.055, 0.031), f.SKY)
    m.at()
    for x in [33.08, 35.86]:
        m.box((x, 5.008, 28.7), (0.187, 0.015, 33.71), f.HEMATITE)
        m.box((x, 5.021, 28.7), (0.038, 0.013, 33.73), f.BRASS)
        for z in np.arange(12.63, 46, 2.11):
            m.box((x, 5.027, z), (0.241, 0.027, 0.062), f.IRON)
    for z in [44.1, 38.0, 31.0, 24.47, 17.4]:
        floor_guide(m, (33.61, 5.019, z), -Z, UP)
    floor_guide(m, (33.61, 5.019, 13.5), -X, UP)
    # Banded storage cradles share their footprint with the raised-deck cover.
    for z in [8.0, 30.0, 38.0]:
        m.at((38.0, 5.0, z))
        for y, h, c in [
            (0.112, 0.225, f.SLATE),
            (0.285, 0.062, f.COPPER),
            (1.29, 0.12, f.IRON),
            (1.521, 0.16, f.HEMATITE),
        ]:
            m.box((0, y, 0), (2.11, h, 1.68), c)
        for xx in [-0.937, 0.937]:
            m.box((xx, 0.834, 0), (0.183, 1.669, 1.693), f.IRON)
            for s in [-1, 1]:
                m.box((xx, 0.879, 0.851 * s), (0.071, 1.327, 0.042), f.COPPER)
                m.fastener((xx, 1.407, 0.875 * s), Z * s, 0.056, f.WORN)
            m.box((xx, 1.663, 0), (0.102, 0.044, 1.69), f.BRASS)
        for dz in [-0.67, -0.411, 0.411, 0.67]:
            m.box((0, 0.819, dz), (2.065, 1.643, 0.102), f.HEMATITE)
        for s in [-1, 1]:
            m.beam(
                (-0.82, 0.394, 0.828 * s),
                (0.844, 1.261, 0.828 * s),
                0.085,
                0.132,
                f.RUST,
            )
            m.box((0, 0.785, 0.851 * s), (0.57, 0.339, 0.087), f.SLATE)
            for xx in [-0.089, 0.089]:
                m.box((xx, 0.784, 0.897 * s), (0.083, 0.173, 0.029), f.MILK)
        m.box((-1.048, 0.801, 0), (0.112, 0.713, 0.68), f.IRON)
        m.box((-1.111, 0.801, 0), (0.052, 0.547, 0.53), f.TEAL)
    m.at()
    # Conduit and angle iron along the return wall.
    for y in [5.26, 5.54, 7.21]:
        rim(m, (39.83, y, 25.0), Z, 50.0, 0.128, f.HEMATITE if y < 5.5 else f.IRON, 8)
    for z in [1.1, 8.98, 17.1, 25.0, 33.0, 41.0, 49.0]:
        m.box((39.87, 6.251, z), (0.302, 2.52, 0.472), f.IRON)
        m.box((39.68, 6.19, z), (0.088, 2.38, 0.116), f.COPPER)
        for y in [5.281, 5.691, 7.186]:
            m.box((39.77, y, z), (0.327, 0.147, 0.558), f.HEMATITE)
        m.beam((39.81, 6.46, z), (38.99, 7.892, z), 0.154, 0.144, f.COPPER)
        lamp(m, (39.46, 6.604, z), 0.121, n=6)
    # Wing walls on the east incline. One meter spacing follows the floor slope.
    for z, s in [(43.0, 1), (49.0, -1)]:
        for y, c in [(2.363, f.GRATE), (3.127, f.IRON), (3.292, f.BRASS)]:
            m.beam(
                (26.0, y, z + 0.101 * s), (32.0, y + 3, z + 0.101 * s), 0.12, 0.092, c
            )
        for i in range(7):
            x = 26.0 + i
            low = 2.0 + i * 0.5
            h = 6.23 - low
            m.box((x, low + h * 0.5, z + 0.032 * s), (0.164, h, 0.159), f.IRON)
            m.box((x, low + 1.12, z + 0.126 * s), (0.209, 0.13, 0.146), f.HEMATITE)
            m.fastener((x, low + 1.123, z + 0.205 * s), s * Z, 0.046)
        m.box((29.0, 6.143, z - 0.197 * s), (6.0, 0.12, 0.518), f.COPPER)
    m.at((26.59, 0, 42.509), rot(pi))
    for x in np.linspace(-5.08, 0.33, 5):
        m.box((x, 3.0, 0), (0.223, 6.01, 0.188), f.IRON)
        m.box((x, 3.06, 0.111), (0.081, 6.11, 0.081), f.COPPER)
    m.at()


SERVICE_BATCHES.update({"Catwalk": catwalk, "Gallery": gallery})


def shutter(m, center, width, height, colour):
    # A sealed louver box. Keep the darkest part below the tide line.
    o = V(center)
    m.box(o, (width, height, 0.102), f.SLATE)
    m.box(o + Z * 0.058, (width - 0.16, height - 0.17, 0.026), f.GRATE)
    for s in [-1, 1]:
        m.box(
            o + s * X * (width * 0.5 - 0.03) + Z * 0.057,
            (0.116, height, 0.114),
            f.HEMATITE,
        )
        m.box(
            o + s * Y * (height * 0.5 - 0.016) + Z * 0.05,
            (width + 0.14, 0.115, 0.15),
            f.WORN,
        )
    for k, y in enumerate(np.linspace(-0.34 * height, 0.34 * height, 6)):
        m.box(o + Z * 0.086 + Y * y, (width - 0.28, 0.117, 0.045), f.IRON)
        if k == 4:
            m.box(o + Z * 0.084 + Y * (y - 0.097), (width - 0.48, 0.043, 0.023), colour)
    for x in [-0.287, 0, 0.287]:
        m.box(
            o + X * width * x + Z * 0.111,
            (0.064, height - 0.02, 0.067),
            f.COPPER if x else f.GRATE,
        )


def locks(m):
    # Drainage grilles along the wet wall, out of the southern tunnel mouth.
    m.at((0.027, 0, 24.0), rot(pi * 0.5))
    for y, r, c in [
        (4.824, 0.189, f.HEMATITE),
        (5.32, 0.115, f.WORN),
        (5.68, 0.116, f.TEAL),
    ]:
        rim(m, (0, y, 0.167), X, 46.74, r, c, 8)
    for i, x in enumerate([-12.0, -6.0, 0.0, 6.0, 12.0]):
        m.box((x, 3.836, 0.07), (0.37, 7.672, 0.221), f.SLATE)
        m.box((x, 3.872, 0.196), (0.094, 7.615, 0.069), f.COPPER)
        for y in [0.17, 1.158, 3.693, 6.152, 7.526]:
            m.box((x, y, 0.128), (0.56, 0.196, 0.251), f.HEMATITE)
        for y in [4.82, 5.32, 5.68]:
            rim(m, (x, y, 0.167), X, 0.192, 0.217 if y < 5.0 else 0.159, f.BRASS, 8)
        m.beam((x, 6.01, 0.158), (x, 7.677, 0.932), 0.159, 0.204, f.IRON)
        if i % 2 == 0:
            m.box((x, 3.67, 0.346), (0.26, 0.182, 0.564), f.IRON)
            lamp(m, (x, 3.331, 0.505), 0.162, n=6)
        if i < 4:
            shutter(m, (x + 3.0, 2.771, 0.046), 3.812, 1.706, PUMP_GLASS)
            m.box((x + 3.0, 0.229, 0.022), (5.91, 0.46, 0.168), f.GRATE)
            m.box((x + 3.0, 0.51, 0.074), (5.91, 0.069, 0.129), f.WORN)
    # Octagonal cast iron backplate on the closed return bulkhead.
    # Compress the relief against the wall so backing into it cannot bury the lens.
    m.at((20.0, 2.0, 49.98), rot(pi) @ np.diag((1.0, 1.0, 0.46)))
    m.box((0, 2.62, 0.09), (11.49, 5.24, 0.231), f.SLATE)
    for x in np.arange(-5.33, 5.39, 1.079):
        m.box((x, 2.662, 0.219), (0.096, 5.32, 0.087), f.HEMATITE)
    for y, c in [(0.19, f.GRATE), (0.52, f.WORN), (4.63, f.COPPER), (4.891, f.IRON)]:
        m.box((0, y, 0.154), (11.66, 0.134, 0.317), c)
    for s in [-1, 1]:
        for i in [0, 1]:
            m.beam(
                (s * 5.38, 1.023 + 2.02 * i, 0.251),
                (s * 2.24, 3.729 - 2.476 * i, 0.251),
                0.19,
                0.232,
                f.IRON,
            )
        m.box((s * 2.34, 2.41, 0.225), (0.29, 4.821, 0.221), f.COPPER)
        for yy in [0.841, 1.89, 3.0, 4.27]:
            m.box((s * 2.34, yy, 0.309), (0.53, 0.175, 0.237), f.IRON)
            m.fastener((s * 2.34, yy, 0.44), Z, 0.069, f.BRASS)
    origin = V((0, 2.65, 0.267))
    rim(m, origin, Z, 0.136, 1.624, f.GRATE, 8)
    m.arch(
        origin + Z * 0.077, 1.516, 0.093, 0.113, f.BRASS, 8, (pi * 0.125, pi * 2.125)
    )
    for j in range(8):
        theta = j * pi * 0.25
        d = X * cos(theta) + Y * sin(theta)
        m.beam(
            origin + Z * 0.112 + d * 0.77,
            origin + Z * 0.112 + d * 1.311,
            0.156,
            0.082,
            f.IRON,
        )
    # The operator's bell, cut directly into the blind casting.
    p = origin + Z * 0.122
    m.face(
        [
            p + V(q)
            for q in [
                (-0.741, -0.34, 0),
                (0.741, -0.34, 0),
                (0.49, 0.024, 0),
                (0.421, 0.56, 0),
                (0.193, 0.742, 0),
                (-0.193, 0.742, 0),
                (-0.421, 0.56, 0),
                (-0.49, 0.024, 0),
            ]
        ],
        f.BRASS,
    )
    m.box(p - Y * 0.45, (1.42, 0.096, 0.115), f.COPPER)
    rim(m, p - Y * 0.573, Z, 0.071, 0.16, f.BRASS, 10)
    for x in [11.0, 7.61]:
        shutter(m, (x, 1.34, 0.073), 2.62, 1.955, f.TEAL)
    m.at()
    for z in [4.8, 9.63, 27.68, 34.14, 39.14]:
        m.at((31.928, 0, z), rot(-pi * 0.5))
        shutter(m, (0, 2.48, 0.01), 2.43 if z > 38 else 3.468, 1.628, PUMP_GLASS)
    m.at()


SERVICE_BATCHES.update({"Lockside": locks})

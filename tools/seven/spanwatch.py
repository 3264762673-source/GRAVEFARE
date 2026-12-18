"""Build the two spans, the incomplete socket, receiver and pack fittings.

Run this file with NumPy, then tools/seven/spanwatch_pack.gd. The two
meshes share the live performer's Spine01 frame. The plate and the light are
separate so a cut can still frame the lamp when the actor turns away.
"""

from math import cos, sin, tau

import numpy as np

import air_chest
import helm as h

SHELL = h.Paint("174649", 0.33, 0.46, 0.12, 0.37)
NIGHT = h.Paint("102931", 0.43, 0.54, 0, 0.12)
SEAM = h.Paint("16202a", 0.18, 0.55)
STEEL = h.Paint("494050", 0.55, 0.43, 0, 0.34)
LIP = h.Paint("8f9198", 0.60, 0.34, 0.02, 0.47)
PIER = h.Paint("afad9f", 0.30, 0.35, 0.19, 0.27)
IVORY = h.Paint("e4d9bf", 0.19, 0.38, 0.35, 0.20)
AMBER = h.Paint("ffb465", 0.08, 0.26, 0.92)
GLOW = h.Paint("ffdc92", 0.03, 0.24, 1.04)
RUST = h.Paint("936f5d", 0.38, 0.57)
C = h.breast(-3, 135.5)
N = h.unit([-3 * 0.046, 0.29, 1.0])
U = h.unit(np.cross(h.Y, N))
V = np.cross(N, U)


def point(x, y, lift=0.0):
    """40 by 18 mark. A 1-unit mark length equals 1 cm alongside the bone."""
    x -= 20
    skirt = 0.035 * max(0, abs(x) - 11) ** 1.37
    return h.breast(x, 144 - y, lift + skirt)


def facing(x):
    return h.unit([0.046 * (x - 20), 0.29, 1.0])


def foundation(m):
    # Sweep a rolled box section. The mantle above it opens when Seven looks
    # down, so the upper lip turns back into the underlying suit.
    for s in (-1, 1):
        lower = [17.9, 17.7, 17.4, 16.9, 16.4, 15.1, 13.4, 10.6, 6.2, 4.2]
        upper = [1.5, 1.48, 1.44, 1.3, 1.0, 0.77, 0.56, 0.32, 0.47, 1.75]
        x = 20 + s * np.array([0, 3.4, 7.2, 10.6, 13.5, 16.2, 18.4, 20.1, 21.1, 21.2])
        rows = [
            [point(a, b + t * (c - b)) for a, b, c in zip(x, lower, upper)]
            for t in np.linspace(0, 1, 7)
        ]
        m.grid(rows, SHELL, h.Z)
        rim = np.array(rows[0] + [row[-1] for row in rows[1:-1]] + rows[-1][::-1])
        normals = np.array([facing(p[0] + 20) for p in rim])
        back = rim - 0.9 * normals
        m.grid([rim, back], STEEL, -h.Y)
        m.grid([back, back - 5.4 * normals], SEAM, -h.Y)
        m.strip(back, normals, 0.62, 0.16, STEEL, LIP)
        m.strip(rim, normals, 0.95, 0.45, STEEL, LIP)
        # One wide service hatch sits opposite two narrower inspection ports.
        side = 20 + s * 18.96
        for row in range(1 if s < 0 else 2):
            x0 = side - s * 1.75 * row
            y0 = 9.1 if s < 0 else 2.17
            m.strip(
                [point(x0, y0, 0.16), point(x0, y0 + 2.5, 0.16)],
                facing(x0),
                1.20,
                0.34,
                SEAM,
                LIP,
            )
        for x0, y0 in [
            (20 + s * 6.1, 16.2),
            (20 + s * 11.8, 2.42),
            (20 + s * 18.5, 12.34),
        ]:
            m.bead(point(x0, y0, 0.15), facing(x0), 0.36, LIP)
    # Short surface drains follow the difference in deck height.
    for i in range(4):
        x = 23 + i * 1.4
        m.strip(
            [point(x, 3.73, 0.11), point(x - 1.55, 6.8, 0.11)],
            facing(x),
            0.87,
            0.26,
            SEAM,
            STEEL,
        )
    for i in range(3):
        x = 8.53 + i * 1.34
        m.strip(
            [point(x + 0.42, 14.7, 0.15), point(x, 13.3, 0.15)],
            facing(x),
            0.76,
            0.18,
            STEEL,
            LIP,
        )


def girder(m, x0, x1, y, end):
    """Roll two parallel sections over the curved hull, then cut the inner end."""
    rows = []
    for t in np.linspace(0, 1, 5):
        a = x0 - (t * 3 if end < 0 else 0)
        b = x1 - (t * 3 if end > 0 else 0)
        rows.append([point(x, y + t * 3, 1.22) for x in np.linspace(a, b, 8)])
    m.grid(rows, IVORY, h.Z)
    # The three stacked cuts remain legible under sideways illumination.
    rim = np.array(
        rows[0]
        + [row[-1] for row in rows[1:-1]]
        + rows[-1][::-1]
        + [row[0] for row in rows[-2:0:-1]]
    )
    normals = np.array([facing(p[0] + 20) for p in rim])
    back = rim - normals * 1.68
    m.grid([rim, back], STEEL, h.Y)
    m.strip(
        np.vstack([rim, rim[0]]),
        np.vstack([normals, normals[0]]),
        0.34,
        0.16,
        PIER,
        LIP,
        ends=False,
    )


def bridge():
    m = h.Fitting()
    foundation(m)
    for path, width in [
        ([(5, 6), (5, 14)], 2.2),
        ([(5.54, 11.45), (10.5, 6.3)], 1.62),
        ([(34, 11.33), (34, 15.3)], 2.26),
    ]:
        vertices = [point(x, y, 0.25) for x, y in path]
        m.strip(vertices, facing(path[0][0]), width, 0.7, PIER, LIP)
    girder(m, 2, 15, 4, 1)
    girder(m, 22, 38, 10, -1)
    for x, y in [(5, 5.5), (34, 11.5)]:
        m.bead(point(x, y, 1.32), facing(x), 0.54, STEEL)
        m.bead(point(x, y, 1.61), facing(x), 0.26, LIP, 6)
    # Docking socket for the floating glass. The annulus contains the
    # radio shutters. Keep their running surface clear of the ivory spans.
    m.turn(
        C,
        N,
        [
            (4.85, -1.34, None),
            (4.85, 0.35, SEAM),
            (4.64, 0.64, LIP),
            (4.22, 0.64, STEEL),
            (4.10, 0.40, SEAM),
            (2.95, 0.40, NIGHT),
            (2.83, 0.54, LIP),
            (0, 0.54, SEAM),
        ],
        40,
    )
    for i in (0, 3, 6, 9):
        s = U * cos(tau * i / 12) + V * sin(tau * i / 12)
        m.bead(C + N * 0.64 + 4.39 * s, N, 0.22, PIER)
    # The lower closure is rolled inward. A fine nickel thread continues
    # around the corner of the service door and stops before the receiver.
    for path in [
        [(2.1, 11), (2.1, 13), (4.0, 14.7), (8.7, 15.8), (12.7, 16.1)],
        [(20.0, 16.78), (24, 16.5), (28, 16.2), (31.0, 15.6), (31.7, 14.1)],
        [(26.6, 8.46), (29, 5.1), (37, 5.1), (38.5, 6.6), (38.5, 8.46)],
    ]:
        points = [point(x, y, 0.13) for x, y in path]
        normals = [facing(x) for x, _ in path]
        m.strip(points, normals, 0.55, 0.2, SEAM, LIP)
    for x in (30.65, 32.4, 34.15):
        m.strip(
            [point(x - 0.33, 6.74, 0.04), point(x + 0.33, 6.74, 0.04)],
            facing(x),
            0.39,
            0.21,
            PIER,
            STEEL,
        )
    # The split casing holds an unpainted repair patch alongside the lens.
    for i in range(2):
        a, b = (3.71, 4.80) if i == 0 else (0.61, 1.27)
        m.turn(
            C,
            N,
            [
                (5.48, -0.8, None),
                (5.48, 0.36, STEEL),
                (5.27, 0.47, LIP),
                (5.05, 0.38, STEEL),
                (5.05, -0.86, SEAM),
            ],
            11,
            a,
            b,
        )
    m.save("Spine01", "Bridge")


def receiver():
    m = h.Fitting()
    m.turn(
        C,
        N,
        [
            (2.98, -0.92, None),
            (2.98, 1.18, SEAM),
            (2.74, 1.52, LIP),
            (2.44, 1.52, STEEL),
            (2.29, 1.42, SEAM),
            (2.11, 1.76, RUST),
            (1.88, 1.93, PIER),
            (1.76, 1.82, STEEL),
            (1.48, 2.27, AMBER),
            (1.04, 2.46, AMBER),
            (0, 2.46, GLOW),
        ],
        28,
    )
    for i in range(6):
        a = tau * i / 6
        s = U * cos(a) + V * sin(a)
        m.bead(C + 1.5 * N + 2.59 * s, N, 0.156, PIER)
    m.save("Spine01", "Rivet")
    # Transcribe this once onto Answer/Plate/Shutters. Its axes live in the
    # original clock's centimetre frame and its rest radius is 5.36 cm.
    bind = h.rest("Spine01")
    basis = np.column_stack([U, V, N]) * 0.7
    world = bind[:3, :3] @ basis
    offset = bind[:3, :3] @ (C - N * 0.12) + bind[:3, 3]
    print(
        "Shutters transform", ", ".join("%.8f" % x for x in [*world.flatten(), *offset])
    )


def hand_mark():
    """Small matching stamp on the presentation prop in the first-person rig."""
    m = h.Fitting()
    # The existing first-person enamel shader reads a tint index from U.
    ink, box, coat, porcelain, lamp = [
        h.Paint("ffffff", u, 0.54) for u in (0.03, 0.15, 0.32, 0.64, 0.95)
    ]

    def press(loop, back, top, colour, edge, ratio=0.93):
        p = [[-back, 138 + 3.48 * (9 - y), 4.33 * (x - 20) - 170] for x, y in loop]
        m.plate(p, -h.X, top - back, colour, edge, ink, ratio)

    press([(0, 6), (3, 1), (37, 1), (39, 5), (37, 17), (2, 17)], 36, 41, box, coat)
    press([(1, 6), (4, 2), (36, 2), (38, 5), (36, 16), (3, 16)], 40, 42, coat, ink)
    for outline in [
        [(2, 4), (15, 4), (12, 7), (2, 7)],
        [(22, 10), (37, 10), (37, 13), (19, 13)],
        [(4, 7), (6, 7), (6, 14), (4, 14)],
        [(6, 10), (9, 7), (11, 7), (6, 12)],
        [(32, 13), (34, 13), (34, 15.6), (32, 15.6)],
    ]:
        press(outline, 41.9, 46.0, porcelain, porcelain)
    center = np.array([-42, 139.74, -182.99])
    m.turn(
        center,
        -h.X,
        [
            (16, -1, None),
            (16, 2, box),
            (14, 4, porcelain),
            (11, 4, box),
            (8, 6, ink),
            (6.4, 7, lamp),
            (0, 7, lamp),
        ],
        10,
    )
    for start, end, top, colour in [
        (-259, 12, 39, coat),
        (-243, -187, 41, lamp),
        (-170, -111, 41, lamp),
        (-98, -9, 41, porcelain),
    ]:
        loop = [
            [-top, y, z]
            for y, z in [(169, start), (175, start), (175, end), (169, end)]
        ]
        m.plate(loop, -h.X, 2.35, colour, coat, ink, 0.95)
    m.save("Stamp", "Stamp", bind=np.diag([0.001, 0.001, 0.001, 1.0]))


if __name__ == "__main__":
    h.STAGE = h.ROOT / "tmp/seven/span/data"
    bridge()
    receiver()
    hand_mark()
    air_chest.bake(h.STAGE / "Bellows.bin")

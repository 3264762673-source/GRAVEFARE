"""Forge the four flooded maintenance masks in the Head bone's bind space.

Run from the project root with NumPy, then use --headless --script
res://tools/field/spanwatch_pack.gd in the imported project. No mesh or
skeleton is read or changed at runtime. All stations are in bone centimetres.
"""

from pathlib import Path
from math import cos, sin, pi
import struct

import numpy as np

OUT = Path(__file__).resolve().parents[2] / "tmp/seven/bestiary"
X, Y, Z = np.eye(3)
# Colour, roughness, surface. 0 metal, 1 enamel, 2 mineral, 3 signal glass, 4 lamp.
IRON = ("27323b", 0.48, 0)
LEAD = ("425368", 0.39, 0)
SEAL = ("141729", 0.71, 1)
BRONZE = ("bc7540", 0.36, 0)
COPPER = ("805037", 0.45, 0)
IVORY = ("dbc9a7", 0.42, 1)
OXIDE = ("b55530", 0.45, 1)
JADE = ("327d78", 0.32, 1)
AMBER = ("fb842a", 0.22, 3)
LIME = ("b6f261", 0.18, 3)
CALCITE = ("c3ac8b", 0.32, 2)
SILICA = ("68bcac", 0.28, 2)


def unit(v):
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    assert np.all(n > 1e-8)
    return v / n


class Mask:
    """Swept sections transported down a spine. Each part has its own pin."""

    def __init__(self, angle):
        self.vertices = []
        self.faces = []
        self.offset = 0
        c, s = cos(angle), sin(angle)
        # Tilt the pressure instrument up to meet the sloping cheek bones.
        self.basis = np.array([[1, 0, 0], [0, c, s], [0, -s, c]])

    def section(self, rows, paint, axis=Y, count=6, hinge=0, square=False, lens=False):
        rings = np.array(rows, dtype=float)
        n = len(rings)
        # A turned recess steps back into the seat. Its axis stays fixed
        # even where the profile reverses along the shaft.
        if np.all(rings[:, :2] == rings[0, :2]):
            tangent = np.tile(Z, (n, 1))
        else:
            tangent = unit(np.gradient(rings[:, :3], axis=0))
        up = []
        for t in tangent:
            axis = unit(axis - axis.dot(t) * t)
            up.append(axis)
        up = np.array(up)
        across = np.cross(tangent, up)
        theta = (np.arange(count) + (0.5 if square else 0)) * (2 * pi / count)
        u, v = np.cos(theta), np.sin(theta)
        if square:
            u, v = np.sign(u) * abs(u) ** 0.34, np.sign(v) * abs(v) ** 0.34
        points = (
            rings[:, None, :3]
            + (up * rings[:, 3:4])[:, None] * u[None, :, None]
            + (across * rings[:, 4:5])[:, None] * v[None, :, None]
        ).reshape(-1, 3)
        grid = np.arange(n * count).reshape(n, count)
        a = grid[:-1].flatten()
        b = np.roll(grid[:-1], -1, axis=1).flatten()
        cap = np.array([(0, j, j + 1) for j in range(1, count - 1)])
        tri = np.vstack(
            (
                np.stack((a, a + count, b), 1),
                np.stack((b, a + count, b + count), 1),
                cap,
                grid.size - cap - 1,
            )
        )
        # Smooth across the fillet while keeping a distinct rim on the front.
        corners = points[tri]
        normal = unit(np.cross(corners[:, 2] - corners[:, 0], corners[:, 1] - corners[:, 0]))
        smooth = np.zeros_like(points)
        for k in range(3):
            # Angle weights keep the start of a cap fan from pulling the
            # highlight sideways. They do not change the closed topology.
            edge_a = corners[:, (k + 1) % 3] - corners[:, k]
            edge_b = corners[:, (k + 2) % 3] - corners[:, k]
            weight = np.arctan2(
                np.linalg.norm(np.cross(edge_a, edge_b), axis=1),
                np.sum(edge_a * edge_b, axis=1),
            )
            np.add.at(smooth, tri[:, k], normal * (0.52 + 0.48 * weight[:, None]))
        smooth = unit(smooth)
        colors = [paint] * n if isinstance(paint, tuple) else paint
        assert len(colors) == n
        data = np.repeat(
            [
                [
                    *(v / 255 for v in bytes.fromhex(rgb)),
                    rough,
                    material,
                    hinge,
                    rings[0, 0],
                    float(rings[0, :3] @ self.basis[1]),
                ]
                for rgb, rough, material in colors
            ],
            count,
            0,
        )
        # Umber in the joints. Keep the glass clear.
        shade = np.tile(0.9 + 0.1 * u, n)
        data[:, :3] *= np.where(data[:, 4] == 3, 1.0, shade)[:, None]
        if lens:
            # The fixed gauge has no jaw pin. Its secondary UV instead
            # measures the distance from the centre of the sight glass.
            assert hinge == 0
            data[:, 4] = 4.0
            data[:, 6:8] = (points[:, :2] - rings[0, :2]) / rings[0, 3]
        self.vertices.append(np.column_stack((points @ self.basis.T, smooth @ self.basis.T, data)))
        self.faces.append(tri + self.offset)
        self.offset += grid.size

    def bolt(self, x, y, z, r, paint, count=6):
        self.section(
            [(x, y, z - r, r, r), (x, y, z, r, r), (x, y, z + r * 0.28, r * 0.74, r * 0.74)],
            [IRON, paint, paint],
            count=count,
        )

    def socket(self, x, y, z, r, paint, count=6):
        """A tapered captive fastener seated in a dark ring."""
        self.section(
            [
                (x, y, z - 1.38 * r, r, r),
                (x, y, z - 0.15 * r, r, r),
                (x, y, z + 0.03 * r, 0.82 * r, 0.82 * r),
                (x, y, z + 0.04 * r, 0.46 * r, 0.46 * r),
                (x, y, z - 0.18 * r, 0.38 * r, 0.38 * r),
            ],
            [IRON, COPPER, paint, paint, SEAL],
            count=count,
        )

    def rim(self, x, y, z, radius, width, start, stop, steps, paint):
        self.section(
            [
                (x + radius * cos(a), y + radius * sin(a), z, width, width)
                for a in np.linspace(start, stop, steps + 1)
            ],
            paint,
            Z,
            5,
        )

    def port(self, x, y, z, r, paint):
        """A broken bronze bezel and a heavy glass lamp sunk below the rim."""
        self.section(
            [
                (x, y, z - 0.95 * r, 0.96 * r, 0.96 * r),
                (x, y, z - 0.19 * r, r, r),
                (x, y, z - 0.012 * r, 0.91 * r, 0.91 * r),
                (x, y, z - 0.042 * r, 0.59 * r, 0.59 * r),
            ],
            [COPPER, LEAD, BRONZE, SEAL],
            count=12,
        )
        self.rim(x, y, z, 0.83 * r, 0.115 * r, -0.56, 5.17, 10, BRONZE)
        self.section(
            [
                (x, y, z - r * 0.19, r * 0.55, r * 0.55),
                (x, y, z + r * 0.08, r * 0.51, r * 0.51),
                (x, y, z + r * 0.22, r * 0.36, r * 0.36),
            ],
            [SEAL, paint, paint],
            count=12,
            lens=True,
        )

    def save(self, name):
        vertices = np.concatenate(self.vertices).astype("<f4")
        triangles = np.concatenate(self.faces).astype("<u4")
        assert 300 < len(triangles) <= 1000 and len(vertices) < 1600
        assert np.isfinite(vertices).all() and vertices.shape[1] == 14
        assert triangles.max() == len(vertices) - 1
        # Check final float32 facets, including the inside of the sockets.
        p = vertices[triangles, :3]
        facets = unit(np.cross(p[:, 2] - p[:, 0], p[:, 1] - p[:, 0]))
        assert np.allclose(np.linalg.norm(vertices[:, 3:6], axis=1), 1.0, atol=1e-5)
        assert (np.sum(facets[:, None] * vertices[triangles, 3:6], axis=2) > 0).all()
        # Every shell has closed sides and opposite half-edges at each join.
        edges = np.stack((triangles, np.roll(triangles, -1, axis=1)), axis=2).reshape(-1, 2)
        assert len(set(map(tuple, edges))) == len(edges)
        assert set(map(tuple, edges)) == set(map(tuple, edges[:, ::-1]))
        data = (
            struct.pack("<II", len(vertices), triangles.size)
            + vertices.tobytes()
            + triangles.tobytes()
        )
        (OUT / (name + ".bin")).write_bytes(data)
        print(name, len(vertices), "vertices", len(triangles), "triangles", flush=True)


def crook():
    """Platform runners. A single gauge, one half of a snapped porcelain brow."""
    m = Mask(0.52)
    for s in (-1, 1):

        def p(x, h, d, w, t):
            return (1.2 + s * x, h, d, w, t)

        m.section(
            [
                p(10.1, 7, -1, 1.9, 1.2),
                p(13.7, 4.5, 10, 5.1, 2.4),
                p(11.7, 4.1, 19, 5.8, 2.7),
                p(5, 4.8, 25, 4.5, 2.0),
                p(0.8, 3.8, 26, 2.9, 1.1),
            ],
            [IRON, COPPER, OXIDE, IVORY if s < 0 else LEAD, BRONZE],
            count=8,
            square=True,
        )
        # Split cheek clamps hold on by a single living hinge.
        m.section(
            [
                p(11, 2, 14, 1.7, 2.0),
                p(12.6, -2, 19, 2.7, 2.4),
                p(10.2, -7, 25, 2.6, 1.9),
                p(6.6, -16.8, 27, 0.3, 0.18),
            ],
            [COPPER, IRON, BRONZE, CALCITE],
            X,
            6,
            s * 0.8,
        )
        m.section(
            [p(3, -0.8, 26, 1.25, 0.87), p(7.8, 0.1, 23.3, 1.23, 0.85), p(12.3, 1, 20.2, 0.48, 0.55)],
            AMBER,
            Y,
            5,
        )
        m.bolt(*p(12.4, 6, 20.2, 1.5, BRONZE))
        m.socket(*p(5.1, 5.1, 27.45, 1.15, BRONZE))
    m.port(-9.7, 5.2, 24.4, 4.15, AMBER)
    # The runner has lost its right glass. The torn ring holds a blank plug.
    m.rim(11.4, 5.2, 25.45, 3.42, 0.52, -2.04, 1.98, 9, COPPER)
    m.socket(11.4, 5.2, 25.8, 2.87, LEAD, 8)
    m.section(
        [
            (-4, 6.0, 19, 4.0, 2.0),
            (-4.6, 12, 13, 3.7, 1.6),
            (-6.1, 19, 6, 2.3, 1.6),
            (-9, 27, 0, 0.25, 0.15),
        ],
        [IRON, OXIDE, CALCITE, IVORY],
        X,
        5,
    )
    # A bent tube at the exposed temple.
    m.section(
        [
            (11.8, 5, 19, 1.3, 1.3),
            (17, 6.4, 16, 1.75, 1.75),
            (18.6, 11, 6.1, 1.7, 1.7),
            (15, 11, 1, 1.35, 1.35),
            (9, 8.5, -2, 1.4, 1.4),
        ],
        [BRONZE, COPPER, IRON, BRONZE, COPPER],
        Y,
    )
    m.save("Crook")


def siphon():
    """Station cleaners. Twin check valves flank an exposed breathing slit."""
    m = Mask(0.64)
    for s in (-1, 1):

        def p(x, h, d, w, t):
            return (-0.7 + s * x, h, d, w, t)

        m.section(
            [
                p(11, 4, 0, 2, 2),
                p(14, 7, 12, 3, 3),
                p(10, 8, 21, 4.9, 2.9),
                p(5, 9, 25, 4.1, 2.7),
                p(1.0, 6.2, 27.6, 1.3, 1.4),
            ],
            [IRON, JADE, LEAD, JADE, SILICA],
            count=8,
            square=True,
        )
        m.port(*p(10.4, 5.3, 24.9, 4.7, LIME))
        m.section(
            [
                p(12, -1, 15, 2, 1.5),
                p(13, -3, 12, 2.7, 2.3),
                p(16.3, -3, 9, 2.5, 2.5),
                p(16, 4, 8, 1.75, 1.75),
                p(11, 6, 6, 1.3, 1.3),
            ],
            [COPPER, BRONZE, JADE, LEAD, IRON],
        )
        for k in range(2):
            m.section(
                [
                    p(10 + 1.5 * k, 3, 16 - k * 6, 1.3, 1),
                    p(14, 0.1, 20 - k * 6, 1.7, 1.8),
                    p(15.3, -7.2, 23.1 - k * 6, 1.7, 2.5),
                    p(16.8 + k, -18 + 3 * k, 25 - k * 5.8, 0.16, 0.18),
                ],
                [LEAD, JADE, SILICA, LIME],
                X,
                5,
                s * (1.45 - 0.49 * k),
            )
    m.section(
        [
            (-4, 8, 20, 2.4, 3.2),
            (-6.1, 14, 16, 2.4, 2.7),
            (-7.8, 20, 11, 1.9, 2.4),
            (-10.7, 25.3, 8.2, 0.24, 0.18),
        ],
        [JADE, BRONZE, SILICA, SILICA],
        X,
    )
    m.save("Siphon")


def bellows():
    """Boiler attendants. An off-centre wheel around an old pressure bell."""
    m = Mask(0.12)
    x, y = 1.9, 0.8
    m.section(
        [(x, y, 21, 13, 13), (x, y, 34, 15, 15), (x, y, 41, 10, 10), (x, y, 43.6, 9, 9)],
        [IRON, COPPER, LEAD, SEAL],
        count=14,
    )
    m.rim(x, y, 43.8, 9.8, 1.45, 0.12, 6.02, 13, BRONZE)
    m.port(x, y, 45.0, 7.9, AMBER)
    m.rim(x, y, 40.2, 16.8, 2.15, -0.44, 1.77, 6, OXIDE)
    m.rim(x, y, 40.2, 16.8, 2.15, 2.42, 5.21, 8, OXIDE)
    for k in range(3):
        angle = 2.0 * pi * k / 3 - 0.17
        m.section(
            [
                (x + cos(angle) * r, y + sin(angle) * r, z, w, w)
                for r, z, w in [(7.2, 42, 2.3), (13.5, 40, 1.9), (16.4, 40.2, 1.6)]
            ],
            [COPPER, BRONZE, OXIDE],
            Z,
            5,
            square=True,
        )
        m.bolt(x + 13.3 * cos(angle), y + 13.3 * sin(angle), 42.2, 1.45, BRONZE, 4)
    for s in (-1, 1):
        m.section(
            [
                (x + 12 * s, 0, 31, 4.1, 3.9),
                (x + 21 * s, -4, 24, 3.1, 3.4),
                (x + 23 * s, -15, 18, 2.9, 3),
                (x + 21 * s, -22, 15, 2.4, 2.3),
            ],
            [LEAD, COPPER, IRON, LEAD],
            Y,
        )
        for i in range(2):
            m.section(
                [
                    (x + (11 + i * 6) * s, -5.6, 28 - 4 * i, 2, 3),
                    (x + (12 + i * 8) * s, -12, 30 - 3 * i, 2.1, 3.2),
                    (x + (14 + i * 8) * s, -19 - 4 * i, 33 - 3 * i, 0.3, 0.36),
                ],
                [COPPER, CALCITE, AMBER],
                X,
                5,
                s * (0.72 + i * 0.4),
            )
    m.save("Bellows")


def lockjaw():
    """Lift keepers. Sheared porcelain cheeks and a broad broken locking collar."""
    m = Mask(0.5)
    for s in (-1, 1):

        def p(x, h, d, w, t):
            return (2.3 + s * x, h, d, w, t)

        m.section(
            [
                p(14.1, 6, -11, 2.1, 2.2),
                p(19, 5, 5, 5.6, 3.6),
                p(17, 6, 17, 7.3, 3.9),
                p(13, 7, 26.5, 6.4, 3.5),
                p(5.6, 5.1, 32.3, 5.3, 2.3),
                p(1.8, 3.4, 33.0, 3.0, 1.1),
            ],
            [IRON, LEAD, COPPER, IVORY if s < 0 else LEAD, LEAD, BRONZE],
            Y,
            8,
            square=True,
        )
        m.section(
            [
                p(13.8, 9, 24, 2.8, 2.2),
                p(14.6, 16, 20.4, 3.0, 2.5),
                p(12.5, 21.4, 15.6, 2.8, 2.4),
                p(5.0, 23, 14.3, 2.0, 1.8),
            ],
            [COPPER, BRONZE, LEAD, IVORY],
            X,
            6,
            square=True,
        )
        m.section(
            [
                p(13.1, 2.8, 19.6, 3.1, 4.6),
                p(13.6, -4.1, 26, 4.8, 5.7),
                p(10, -11, 31, 4.0, 4.5),
                p(8.4, -19, 35, 1.65, 2.35),
                p(6.7, -23.3 + 6 * (s > 0), 37.2, 0.27, 0.32),
            ],
            [IRON, LEAD, COPPER, CALCITE, IVORY],
            X,
            8,
            0.83 * s,
            square=True,
        )
        m.section(
            [p(2, -0.1, 34.7, 1.12, 1.1), p(7, 0.0, 33.0, 1.5, 1.5), p(14, 1.3, 28.1, 0.72, 0.72)],
            AMBER,
            Y,
            5,
        )
        m.socket(*p(5.7, 6.25, 34.7, 1.47, BRONZE), count=5)
        m.bolt(*p(15.6, 7.6, 27.6, 2.1, BRONZE))
        m.bolt(*p(12, 14.6, 22.4, 1.43, LEAD))
    m.port(14, 6.2, 32.2, 5.6, AMBER)
    # A channel of exposed oxide traces the fracture across the other temple.
    m.section(
        [
            (-5, 9.5, 31, 1.4, 2),
            (-9, 16, 24, 1.7, 2.2),
            (-8.5, 23, 19, 2.3, 2.3),
            (-9, 28, 11, 0.25, 0.3),
        ],
        [COPPER, OXIDE, CALCITE, IVORY],
        X,
        5,
    )
    m.save("Lockjaw")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for forge in (crook, siphon, bellows, lockjaw):
        forge()
    print("SPANWATCH_MASKS_RESULT masks=4 failures=0")

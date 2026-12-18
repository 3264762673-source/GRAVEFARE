"""Sculpt the two Greyline shell extensions. Requires NumPy.

Run from the project root, followed by Godot --script res://tools/field/deep_pack.gd.
Stations describe a centreline, two cross radii, pigment, and free-tip motion.
UV stores pigment and host hinge weight. UV2 stores type of tissue and flexion.
"""

from pathlib import Path
import struct

import numpy as np

OUT = Path(__file__).resolve().parents[2] / "tmp/answer/deep"
X, Y, Z = np.eye(3)


def unit(v):
    length = np.linalg.norm(v, axis=-1, keepdims=True)
    assert length.min() > 1e-9
    return v / length


class Surface:
    """Indexed, watertight sweeps with smooth bent normals and mirrored winding."""

    def __init__(self):
        self.parts = []
        self.facets = []
        self.count = 0

    def sweep(self, side, steps, guide, pivot, kind=0, n=8, bevel=0.72):
        rows = np.array(steps)
        along = unit(np.gradient(rows[:, :3], axis=0))
        # Parallel transport keeps the section stable even around a hooked tip.
        across = []
        for tangent in along:
            guide = unit(guide - tangent.dot(guide) * tangent)
            across.append(guide)
        across = np.array(across)
        meridian = np.cross(along, across)
        angle = np.arange(n) * (2 * np.pi / n)
        uv = np.stack([np.cos(angle), np.sin(angle)])
        u, v = np.sign(uv) * np.abs(uv) ** bevel
        rings = (
            rows[:, None, :3]
            + (across * rows[:, 3, None])[:, None, :] * u[None, :, None]
            + (meridian * rows[:, 4, None])[:, None, :] * v[None, :, None]
        )
        rings[:, :, 0] *= side
        # Clockwise triangles viewed from the outside. Cap both ends.
        ix = np.arange(len(rows) * n).reshape(-1, n)
        a = ix[:-1].ravel()
        b = np.roll(ix, -1, axis=1)[:-1].ravel()
        caps = np.array([(0, k, k + 1) for k in range(1, n - 1)])
        tri = np.vstack(
            [
                np.column_stack([a, a + n, b]),
                np.column_stack([b, a + n, b + n]),
                caps,
                ix.size - 1 - caps,
            ]
        )
        if side < 0:
            tri = tri[:, ::-1]
        pos = rings.reshape(-1, 3)
        a, b, c = pos[tri].transpose(1, 0, 2)
        normal = np.zeros_like(pos)
        face = unit(np.cross(c - a, b - a))
        for corner in tri.T:
            np.add.at(normal, corner, face)
        # Dark channels along the ridge break up broad pale rim lighting.
        tint = rows[:, 5, None] * (1.0 - 0.24 * v[None, :] ** 2)
        weight = np.repeat(np.broadcast_to(pivot, len(rows)), n)
        flex = np.repeat(rows[:, 6], n)
        self.parts.append(
            np.column_stack(
                [pos, unit(normal), tint.ravel(), weight, np.full(len(pos), kind), flex]
            )
        )
        self.facets.append(tri + self.count)
        self.count += len(pos)

    def ovum(self, side, center, size, pivot, kind, flex, n=8, latitudes=5):
        x, y, z = center
        w, h, d = size
        stations = [
            (
                x,
                y + h * np.sin(a),
                z,
                w * np.cos(a),
                d * np.cos(a),
                0.64 + 0.27 * np.sin(a),
                flex if kind == 2 else flex * (0.68 - 0.32 * np.sin(a)),
            )
            for a in np.linspace(-1.455, 1.455, latitudes)
        ]
        self.sweep(side, stations, X, pivot, kind=kind, n=n, bevel=1.0)

    def bake(self, stem, budget):
        src = np.vstack(self.parts)
        idx = np.vstack(self.facets)
        assert len(idx) <= budget
        assert np.isfinite(src).all() and idx.min() == 0 and idx.max() == len(src) - 1
        OUT.mkdir(parents=True, exist_ok=True)
        with (OUT / f"{stem}.meshbin").open("wb") as out:
            out.write(struct.pack("<II", len(src), idx.size))
            out.write(src.astype("<f4").tobytes())
            out.write(idx.astype("<i4").tobytes())
        print(stem, len(src), "vertices", len(idx), "triangles")


def breakwater():
    """Load-bearing shoulder arches. Scraped crowns, splintered left horn, curved spurs."""
    shell = Surface()
    for side in (-1, 1):
        # Thick, blunt rim under each arched prong, worn through to chalk at the front.
        shell.sweep(
            side,
            [
                (0.615, 0.028, -0.344, 0.025, 0.016, 0.93, 0.36),
                (0.626, 0.135, -0.273, 0.127, 0.048, 0.84, 0.30),
                (0.637, 0.176, -0.247, 0.164, 0.061, 0.38, 0.24),
                (0.638, 0.256, -0.188, 0.198, 0.089, 0.28, 0.20),
                (0.634, 0.349, -0.108, 0.226, 0.131, 0.34, 0.14),
                (0.624, 0.412, -0.034, 0.212, 0.156, 0.17, 0.10),
                (0.601, 0.521, 0.067, 0.206, 0.134, 0.26, 0.08),
                (0.570, 0.573, 0.173, 0.186, 0.128, 0.49, 0.04),
                (0.560, 0.580, 0.289, 0.108, 0.075, 0.24, 0.02),
                (0.510, 0.550, 0.326, 0.031, 0.034, 0.18, 0.00),
            ],
            X,
            0.83,
            n=12,
            bevel=0.62,
        )
        # Stepped lateral shingles shed brine away from the arm socket.
        for i in range(3):
            offset = np.array([-0.034 * i, -0.124 * i, 0.092 * i, 0, 0, 0, 0])
            shell.sweep(
                side,
                np.array(
                    [
                        (0.975, 0.014, -0.208, 0.010, 0.007, 1.0, 1.0),
                        (0.931, 0.142, -0.169, 0.045, 0.054, 0.84, 0.68),
                        (0.905, 0.204, -0.142, 0.071, 0.082, 0.48, 0.43),
                        (0.862, 0.257, -0.096, 0.087, 0.124, 0.20, 0.34),
                        (0.801, 0.322, -0.013, 0.112, 0.106, 0.33, 0.19),
                        (0.725, 0.367, 0.059, 0.119, 0.111, 0.58, 0.08),
                        (0.613, 0.386, 0.142, 0.039, 0.067, 0.14, 0.00),
                    ]
                )
                + offset,
                Z,
                0.85 - 0.17 * i,
                bevel=0.54,
            )
        # The rear spur is snapped on one side. The shoulder still reads at range.
        spur = [
            (0.523, 0.474, 0.091, 0.089, 0.119, 0.12, 0.00),
            (0.623, 0.537, 0.121, 0.157, 0.143, 0.29, 0.00),
            (0.722, 0.625, 0.146, 0.161, 0.139, 0.67, 0.08),
            (0.771, 0.691, 0.162, 0.139, 0.136, 0.20, 0.14),
            (0.844, 0.774, 0.167, 0.111, 0.099, 0.43, 0.29),
            (0.912, 0.853, 0.179, 0.078, 0.073, 0.87, 0.40),
            (0.953, 0.907, 0.262, 0.047, 0.042, 0.97, 0.71),
            (0.974, 0.976, 0.383, 0.004, 0.004, 0.99, 1.0),
        ]
        if side > 0:
            spur = spur[:5] + [(0.889, 0.837, 0.192, 0.063, 0.082, 0.98, 0.5)]
        shell.sweep(side, spur, Z, 1.0, kind=1, n=10)
        # Fork on the inner ridge, with air between tips.
        shell.sweep(
            side,
            [
                (0.426, 0.456, 0.134, 0.114, 0.104, 0.16, 0.00),
                (0.479, 0.586, 0.177, 0.099, 0.083, 0.33, 0.12),
                (0.493, 0.653, 0.223, 0.077, 0.059, 0.22, 0.28),
                (0.500, 0.737, 0.287, 0.051, 0.047, 0.92, 0.57),
                (0.456, 0.886, 0.394, 0.006, 0.004, 0.98, 1.0),
            ],
            X,
            0.82,
            kind=1,
        )
        # Cross braces along the keel form narrow salt-encrusted runnels.
        for i in (-1, 1):
            shell.sweep(
                side,
                [
                    (0.615 + 0.037 * i, 0.106, -0.313, 0.014, 0.018, 0.61, 0.39),
                    (0.626 + 0.096 * i, 0.201, -0.286, 0.018, 0.024, 0.85, 0.30),
                    (0.636 + 0.125 * i, 0.307, -0.230, 0.023, 0.028, 0.39, 0.24),
                    (0.639 + 0.138 * i, 0.393, -0.140, 0.026, 0.044, 0.45, 0.16),
                    (0.630 + 0.117 * i, 0.473, -0.084, 0.022, 0.031, 0.62, 0.09),
                    (0.602 + 0.098 * i, 0.564, 0.003, 0.014, 0.018, 0.25, 0.02),
                ],
                X,
                0.83,
                kind=1,
                n=6,
            )
        # Raised keel running from the mantle towards the front horn.
        shell.sweep(
            side,
            [
                (0.620, 0.046, -0.364, 0.018, 0.014, 0.92, 0.44),
                (0.631, 0.132, -0.339, 0.042, 0.039, 0.21, 0.36),
                (0.641, 0.238, -0.312, 0.056, 0.046, 0.36, 0.31),
                (0.662, 0.366, -0.251, 0.069, 0.061, 0.37, 0.24),
                (0.689, 0.436, -0.199, 0.077, 0.066, 0.63, 0.21),
                (0.723, 0.517, -0.101, 0.055, 0.065, 0.82, 0.13),
                (0.719, 0.579, -0.018, 0.047, 0.039, 0.11, 0.00),
            ],
            X,
            0.83,
            kind=1,
            n=8,
        )
    shell.bake("Breakwater", 2200)


def brood():
    """The rib carrier's stacked gills open over translucent resin bladders."""
    shell, film = Surface(), Surface()
    for side in (-1, 1):
        # Thin film hugs the existing three amber chambers and leaves the face clear.
        for center, size in [
            ((0.271, -0.07, -0.202), (0.156, 0.212, 0.151)),
            ((0.317, 0.002, 0.087), (0.153, 0.277, 0.222)),
            ((0.229, 0.072, 0.345), (0.172, 0.199, 0.173)),
        ]:
            film.ovum(side, center, size, 0.0, 0, 1.0, n=12, latitudes=8)

        # The lamellae wrap each flank, never cross the front of the belly.
        for i in range(3):
            offset = np.array([-0.034 * abs(i - 1), -0.114 * i, 0.071 * i, 0, 0, 0, 0])
            shell.sweep(
                side,
                np.array(
                    [
                        (0.289, 0.156, 0.254, 0.035, 0.049, 0.16, 0.00),
                        (0.386, 0.211, 0.192, 0.074, 0.091, 0.29, 0.09),
                        (0.444, 0.218, 0.116, 0.073, 0.116, 0.43, 0.19),
                        (0.488, 0.182, 0.063, 0.066, 0.093, 0.22, 0.33),
                        (0.512, 0.115, -0.016, 0.062, 0.089, 0.40, 0.53),
                        (0.537, 0.052, -0.077, 0.044, 0.047, 0.83, 0.75),
                        (0.565, -0.044, -0.126, 0.004, 0.006, 1.0, 1.0),
                    ]
                )
                + offset,
                Z,
                0.46,
                n=8,
                bevel=0.63,
            )

        # Bony ridges follow the top of the gland.
        shell.sweep(
            side,
            [
                (0.242, 0.201, 0.211, 0.049, 0.021, 0.16, 0.00),
                (0.307, 0.258, 0.148, 0.091, 0.073, 0.30, 0.09),
                (0.373, 0.302, 0.079, 0.092, 0.092, 0.56, 0.14),
                (0.413, 0.328, 0.036, 0.069, 0.071, 0.29, 0.24),
                (0.453, 0.369, 0.018, 0.046, 0.045, 0.74, 0.56),
                (0.469, 0.416, -0.016, 0.007, 0.007, 0.96, 1.0),
            ],
            X,
            0.32,
            kind=1,
        )
        # A knotted duct connects all three of the gland's beads of sap.
        shell.sweep(
            side,
            [
                (0.290, 0.175, 0.151, 0.050, 0.045, 0.10, 0.00),
                (0.356, 0.221, 0.037, 0.087, 0.078, 0.17, 0.06),
                (0.397, 0.207, -0.017, 0.082, 0.069, 0.36, 0.12),
                (0.423, 0.170, -0.079, 0.066, 0.049, 0.14, 0.18),
                (0.442, 0.104, -0.131, 0.041, 0.044, 0.58, 0.24),
                (0.451, 0.082, -0.153, 0.013, 0.012, 0.97, 0.26),
            ],
            X,
            0.38,
            kind=0,
        )
        for i in range(3):
            shell.ovum(
                side,
                (0.373 + 0.029 * i, 0.231 - 0.053 * i, -0.067 - 0.047 * i),
                (0.044 - 0.004 * i, 0.046 - 0.003 * i, 0.047 - 0.004 * i),
                0.38,
                2,
                0.12 + 0.06 * i,
                n=6,
            )
        # Hard pendulous valves and one drop of sap still caught in the lip.
        reach = 0.099 if side < 0 else 0.042
        shell.sweep(
            side,
            [
                (0.37, -0.131, -0.055, 0.043, 0.047, 0.18, 0.00),
                (0.422, -0.192, -0.081, 0.068, 0.064, 0.51, 0.14),
                (0.445, -0.257, -0.109, 0.055, 0.042, 0.77, 0.36),
                (0.433, -0.299, -0.125, 0.021, 0.028, 0.31, 0.54),
                (0.404, -0.327 - reach * 0.5, -0.141, 0.011, 0.015, 0.69, 0.81),
                (0.405, -0.339 - reach, -0.153, 0.007, 0.009, 0.92, 1.0),
            ],
            Z,
            0.38,
            kind=1,
        )
        shell.ovum(
            side, (0.405, -0.349 - reach, -0.153), (0.027, 0.044, 0.025), 0.38, 2, 1.0
        )
    shell.bake("Operculum", 1750)
    film.bake("Bladders", 1200)


if __name__ == "__main__":
    breakwater()
    brood()

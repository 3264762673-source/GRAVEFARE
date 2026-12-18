"""Bake the lesson's miniature winged-bell relief as one opaque OBJ.

All points are local to the existing first-person art. Closed bevels provide
the warm facets; the U coordinate selects pigments of the cuff's enamel.
"""

from math import dist
from pathlib import Path

DEST = Path(__file__).resolve().parents[2] / "assets/models/field_filigree/Wing.obj"
SHADE, PATINA, COPPER, BRASS, GLASS = 0.02, 0.08, 0.32, 0.65, 0.94


def sub(a, b):
    return tuple(i - j for i, j in zip(a, b, strict=True))


def cross(a, b):
    x, y, z = a
    i, j, k = b
    return y * k - z * j, z * i - x * k, x * j - y * i


def dot(a, b):
    return sum(i * j for i, j in zip(a, b, strict=True))


class Relief:
    def __init__(self):
        self.lines = ["# Winged bell / lesson only", "o Wing", "s off"]
        self.triangles = 0

    def solid(self, base, face, tint):
        count = len(base)
        corners = base + face
        center = [sum(axis) / len(corners) for axis in zip(*corners, strict=True)]
        triangles = []
        for i in range(1, count - 1):
            triangles.extend([(0, i, i + 1), (count, count + i, count + i + 1)])
        for i in range(count):
            j = (i + 1) % count
            triangles.extend([(i, j, i + count), (j, j + count, i + count)])
        edges = set()
        for i, j, k in triangles:
            a, b, c = corners[i], corners[j], corners[k]
            n = cross(sub(b, a), sub(c, a))
            length = dist(n, (0, 0, 0))
            assert length > 0.1
            if dot(n, sub(a, center)) < 0:
                j, k = k, j
                b, c = c, b
                n = [-x for x in n]
            edges.update(((i, j), (j, k), (k, i)))
            for x, y, z in (a, b, c):
                self.lines.append("v %.6f %.6f %.6f" % (x / 1000, y / 1000, z / 1000))
                self.lines.append("vt %.2f %.5f" % (tint, 0.45 + (y - z) / 1000))
            self.lines.append("vn %.6f %.6f %.6f" % tuple(x / length for x in n))
            slot = self.triangles * 3 + 1
            self.lines.append(
                "f "
                + " ".join(
                    f"{q}/{q}/{self.triangles + 1}" for q in range(slot, slot + 3)
                )
            )
            self.triangles += 1
        assert len(edges) == len(triangles) * 3
        assert all((j, i) in edges for i, j in edges)

    def plaque(self, loop, back, top, tint, bevel=0.9):
        # The symmetry axis is the clapper, just above the gauntlet.
        mid, height = [sum(axis) / len(loop) for axis in zip(*loop, strict=True)]
        base = [(-back, 138 + y, u - 170) for u, y in loop]
        face = [
            (-top, 138 + height + (y - height) * bevel, mid + (u - mid) * bevel - 170)
            for u, y in loop
        ]
        self.solid(base, face, tint)

    def strip(self, profile, start, end, tint):
        self.solid(
            [(x, y, start) for x, y in profile],
            [(x, y, end) for x, y in profile],
            tint,
        )

    def bell(self):
        # An enamel lozenge with separately bevelled shoulders and clapper.
        plaque = self.plaque
        plaque(
            [(-91, 9), (-74, 32), (74, 32), (84, 12), (74, -28), (-82, -28)],
            36,
            41,
            SHADE,
            0.95,
        )
        plaque([(-48, 9), (0, 33), (48, 9), (0, -32)], 40, 43, PATINA)
        for side in (-1, 1):
            for i in range(3):
                y = 13 - i * 10
                width = 79 - i * 12
                plaque(
                    [
                        (side * 20, y - 5),
                        (side * 18, y + 2),
                        (side * width, y + 12),
                        (side * (width - 14), y + 3),
                    ],
                    40,
                    46 - i * 0.5,
                    BRASS,
                    0.82,
                )
        plaque([(-16, -7), (-11, 11), (0, 18), (11, 11), (16, -7)], 41, 49, BRASS, 0.78)
        plaque([(-22, -15), (-17, -9), (17, -9), (22, -15)], 41, 49, BRASS)
        plaque([(-5, -20), (0, -16), (5, -20), (0, -26)], 41, 48, GLASS)
        plaque([(-5, 23), (0, 27), (5, 23), (0, 19)], 41, 47, BRASS)

    def border(self):
        # Scalloped copper edging and two quiet cyan enamel inlays.
        self.strip([(-29, 172), (-36, 166), (-42, 172), (-32, 182)], -260, 13, PATINA)
        self.strip([(-34, 171), (-39, 168), (-44, 173), (-38, 178)], -261, 12, COPPER)
        self.strip([(-16, 194), (-9, 191), (-9, 200), (-15, 200)], -263, -3, COPPER)
        for a, b in [(-242, -192), (-171, -121)]:
            self.strip([(-29, 176), (-37, 176), (-34, 182), (-28, 183)], a, b, GLASS)
        for a, b in [(-260, -250), (-93, -83), (-8, 2)]:
            self.strip([(-16, 193), (-16, 201), (13, 201), (13, 193)], a, b, BRASS)
        self.strip([(-40, 114), (-40, 103), (-46, 107), (-45, 112)], -261, -105, COPPER)
        # A single inset diamond punctuates the trailing corner.
        self.plaque([(92, 1), (123, 21), (162, 1), (123, -17)], 42, 48, PATINA)
        self.plaque([(101, 1), (123, 15), (153, 1), (123, -11)], 47, 51, BRASS)
        self.plaque([(109, 1), (123, 10), (143, 1), (123, -6)], 50, 52, SHADE)
        self.plaque([(118, 1), (124, 6), (132, 1), (124, -3)], 51, 54, GLASS)

    def save(self):
        assert self.triangles <= 420
        DEST.parent.mkdir(parents=True, exist_ok=True)
        DEST.write_text("\n".join(self.lines) + "\n", encoding="ascii")
        print(f"FIELD_GILT_BAKE surfaces=1 triangles={self.triangles}")


if __name__ == "__main__":
    model = Relief()
    model.bell()
    model.border()
    model.save()

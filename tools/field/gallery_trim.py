"""Build four small, one-surface Belfry ornaments. Coordinates in metres."""

from pathlib import Path

import numpy as np
import trimesh as tm

DEST = Path(__file__).resolve().parents[2] / "assets/models/FieldGallery"
IRON, COPPER, GOLD, GLASS = range(4)
parts = []


def box(pos, size, kind, angle=0, axis=(0, 0, 1)):
    shape = tm.creation.box(extents=size)
    shape.apply_transform(tm.transformations.rotation_matrix(angle, axis))
    shape.apply_translation(pos)
    parts.append((shape, kind))


def write(name):
    path = DEST / (name + ".obj")
    mesh = tm.util.concatenate([part for part, _ in parts])
    assert mesh.is_watertight and mesh.is_winding_consistent
    with path.open("w", encoding="ascii") as f:
        f.write("o " + name + "\n")
        for i in range(4):
            f.write(f"vt {i * 0.2 + 0.1:.2f} 0.5\n")
        for xyz in mesh.vertices:
            f.write("v %.7f %.7f %.7f\n" % tuple(xyz))
        for n in mesh.face_normals:
            f.write("vn %.6f %.6f %.6f\n" % tuple(n))
        j = 0
        for part, kind in parts:
            for _ in part.faces:
                face = mesh.faces[j]
                j += 1
                f.write("f " + " ".join(f"{v + 1}/{kind + 1}/{j}" for v in face) + "\n")
    check = tm.load_mesh(path)
    assert len(check.faces) == j and np.allclose(check.bounds, mesh.bounds)
    print(name, j, mesh.bounds.tolist())
    parts.clear()


def arch():
    # Keystone and tapered, stepped jambs around a three-metre mouth.
    for side in (-1, 1):

        def pier(x, y, z, w, h, d, kind):
            box((side * x, y, z), (w, h, d), kind)

        pier(1.434, 1.165, 0, 0.188, 2.33, 0.265, IRON)
        for x in (1.37, 1.5):
            pier(x, 1.23, 0, 0.045, 2.16, 0.31, COPPER)
        pier(1.435, 1.23, 0, 0.034, 2.16, 0.294, GLASS)
        for y, h in ((0.20, 0.4), (0.49, 0.096), (2.122, 0.082), (2.285, 0.15)):
            pier(1.435, y, 0, 0.248, h, 0.35, COPPER)
            pier(1.435, y + h * 0.32, 0, 0.26, 0.031, 0.37, GOLD)
        # A shallow pointed rib with an inset strip of hammered brass.
        for i in range(7):

            def point(t):
                return np.array([side * 1.43 * (1 - t**1.52), 2.34 + 0.997 * t, 0])

            a, b = point(i / 7), point((i + 1) / 7)
            delta = b - a
            center = (a + b) / 2
            angle = np.arctan2(delta[1], delta[0])
            for height, depth, mat in (
                (0.24, 0.265, IRON),
                (0.115, 0.30, COPPER),
                (0.024, 0.314, GOLD),
            ):
                box(center, (np.linalg.norm(delta) + 0.016, height, depth), mat, angle)
    box((0, 3.308, 0), (0.30, 0.30, 0.39), COPPER, np.pi / 4)
    box((0, 3.308, 0), (0.16, 0.16, 0.42), GLASS, np.pi / 4)
    write("arch")


def _cover(pos, size, clip, bevel, kind, angle=0.0):
    """Stamped back, clipped corners and a continuous raked front edge."""
    x, y, z = np.asarray(size) * 0.5
    assert 0 < bevel < min(x, y, 2 * z) and 0 < clip < min(x, y) - bevel
    vertices = []
    faces = []
    for depth, inset in ((-z, 0), (z - bevel, 0), (z, bevel)):
        u, v = x - inset, y - inset
        vertices.extend((a, b, depth) for a, b in (
            (-u + clip, -v), (u - clip, -v), (u, -v + clip), (u, v - clip),
            (u - clip, v), (-u + clip, v), (-u, v - clip), (-u, -v + clip)))
    for i in range(1, 7):
        faces.extend(((0, i + 1, i), (16, i + 16, i + 17)))
    for start in (0, 8):
        for i in range(8):
            a, b = start + i, start + (i + 1) % 8
            faces.extend(((a, b, b + 8), (a, b + 8, a + 8)))
    casting = tm.Trimesh(vertices, faces, process=False)
    casting.apply_transform(tm.transformations.rotation_matrix(angle, (0, 0, 1)))
    parts.append((casting.apply_translation(pos), kind))


def _flute(x, height, radius):
    # Both ends sit behind a band. Only the copper between the bands
    # catches the reflected windows. The pipe crosses the wall cleat.
    h = height / 2
    profile = [(0, -h), (radius - 0.012, -h), (radius, -h + 0.02),
               (radius, h - 0.02), (radius - 0.012, h), (0, h)]
    tube = tm.creation.revolve(profile, sections=12)
    tube.apply_transform(tm.transformations.rotation_matrix(-np.pi / 2, (1, 0, 0)))
    parts.append((tube.apply_translation((x, 0, 0.031)), COPPER))
    # Fold one narrow polished rib along the inward facet of each pipe.
    # Both ends disappear under the collars, leaving the dial unobstructed.
    angle = -np.sign(x) * np.pi / 12
    seat = radius * np.cos(angle)
    box((x + seat * np.sin(angle), 0, 0.031 + seat * np.cos(angle)),
        (0.014, height - 0.136, 0.008), GOLD, angle, (0, 1, 0))
    for side in (-1, 1):
        collar = tm.creation.cylinder(radius=radius + 0.009, height=0.04, sections=10)
        collar.apply_transform(tm.transformations.rotation_matrix(-np.pi / 2, (1, 0, 0)))
        parts.append((collar.apply_translation((x, side * (h - 0.067), 0.031)), GOLD))


def plaque(include_turn=True):
    # Keep the existing dial's 125 mm seating plane and the lamp centres.
    # The mounting web and both banks of flutes share the original surface.
    _cover((0, 0, -0.17), (2.17, 0.47, 0.39), 0.077, 0.028, IRON)
    for width, clip, b, kind, depth, z in (
            (1.47, 0.04, 0.023, IRON, 0.19, 0.0),
            (1.388, 0.038, 0.008, COPPER, 0.024, 0.098),
            (1.318, 0.038, 0.007, IRON, 0.020, 0.114)):
        _cover((0, 0, z), (width, width, depth), clip, b, kind, np.pi / 4)
    for side in (-1, 1):
        for i, radius in enumerate((0.053, 0.048, 0.043)):
            _flute((0.78 + i * 0.13) * side, 1.58 - i * 0.45, radius)
        for y in (-0.193, 0.193):
            _cover((0.886 * side, y, 0.084), (0.431, 0.090, 0.051),
                   0.017, 0.013, IRON)
            for x in (0.774, 1.036):
                nut = tm.creation.cylinder(radius=0.028, height=0.019, sections=6)
                parts.append((nut.apply_translation((side * x, y, 0.116)), COPPER))
        _cover((0, 0.81 * side, 0.122), (0.168, 0.168, 0.027),
               0.018, 0.009, COPPER, np.pi / 4)
        box((0, 0.81 * side, 0.14), (0.105, 0.105, 0.041), GLASS, np.pi / 4)
    write("plaque")
    if not include_turn:
        return
    for side in (-1, 1):
        for x in (-0.096, 0.096):
            box((x, 0.106 * side, 0), (0.285, 0.081, 0.031), GLASS, side * 0.925)
    write("turn")


def conduit():
    # Laid on the flagstone, clear of the carpet. Two real quarter-circle bends.
    pts = [(28.6, 40.42), (12.2, 40.42)]
    for t in np.linspace(0, np.pi / 2, 9)[1:]:
        pts.append((12.2 - 1.2 * np.sin(t), 39.22 + 1.2 * np.cos(t)))
    pts.append((11, 26.7))
    for t in np.linspace(0, np.pi / 2, 9)[1:]:
        pts.append((12.2 - 1.2 * np.cos(t), 26.7 - 1.2 * np.sin(t)))
    pts.append((16.32, 25.5))
    for a, b in zip(pts, pts[1:]):
        delta = np.subtract(b, a)
        length = np.linalg.norm(delta)
        angle = np.arctan2(-delta[1], delta[0])
        for lateral, width, y, kind in [
            (0, 0.22, 0.009, IRON),
            (-0.083, 0.024, 0.016, COPPER),
            (0.083, 0.024, 0.016, COPPER),
            (0, 0.052, 0.019, GLASS),
        ]:
            x, z = (
                np.add(a, b) * 0.5 + lateral * np.array([-delta[1], delta[0]]) / length
            )
            box((x, y, z), (length + 0.002, 0.01, width), kind, angle, (0, 1, 0))
        for offset in np.arange(0.55, length - 0.28, 1.50):
            x, z = a + delta * (offset / length)
            box((x, 0.027, z), (0.087, 0.013, 0.246), COPPER, angle, (0, 1, 0))
    write("conduit")


if __name__ == "__main__":
    DEST.mkdir(parents=True, exist_ok=True)
    arch()
    plaque()
    conduit()

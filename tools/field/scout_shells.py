"""Build the belfry scouts' two original, opaque, single-surface shell meshes.

Run with Python, numpy and trimesh. Cross sections are in the Spine bone's
centimetre coordinate system (+Z forward). One UV channel stores shell pigment
and the other stores the distance along the growing plate.
"""

from pathlib import Path
import math

import numpy as np
import trimesh


ROOT = Path(__file__).resolve().parents[2] / "assets/models/FieldScout"


def plate(rings, sides=8):
    """Join slightly ridged sections, keeping both end caps closed."""
    points = []
    faces = []
    uv = []
    for i, (x, y, z, width, depth, pigment) in enumerate(rings):
        for j in range(sides):
            a = math.tau * j / sides
            radius = 1.0 if j % 2 == 0 else 0.86
            points.append([x + radius * width * math.cos(a), y, z + radius * depth * math.sin(a)])
            uv.append([pigment * (1.0 if j % 2 == 0 else 0.75), i / (len(rings) - 1)])
            if i:
                v = (i - 1) * sides + j
                w = (i - 1) * sides + (j + 1) % sides
                faces.extend([(v, v + sides, w), (w, v + sides, w + sides)])
    last = sides * (len(rings) - 1)
    for j in range(1, sides - 1):
        faces.extend([(0, j, j + 1), (last, last + j + 1, last + j)])
    mesh = trimesh.Trimesh(np.asarray(points) * 0.01, faces, process=False)
    assert mesh.is_watertight and mesh.is_winding_consistent and mesh.volume > 0
    return mesh, uv


def paired_mesh(filename, plates):
    shells = []
    uv = []
    for mesh, coords in plates:
        mirror = mesh.copy()
        mirror.apply_scale([-1, 1, 1])
        assert mirror.volume > 0
        shells.extend([mesh, mirror])
        uv.extend(coords + coords)
    joined = trimesh.util.concatenate(shells)
    assert len(joined.vertices) == len(uv) and len(joined.faces) < 900
    assert np.isfinite(joined.vertex_normals).all()
    out = ["# Original belfry carapace", f"o {filename}", "s 1"]
    for tag, values in (("v", joined.vertices), ("vt", uv), ("vn", joined.vertex_normals)):
        out.extend(tag + " " + " ".join(f"{n:.6f}" for n in row) for row in values)
    for face in joined.faces + 1:
        out.append("f " + " ".join(f"{n}/{n}/{n}" for n in face))
    ROOT.mkdir(parents=True, exist_ok=True)
    path = ROOT / (filename + ".obj")
    path.write_text("\n".join(out) + "\n", encoding="ascii")
    print(filename, "triangles", len(joined.faces), "extents", joined.extents.round(3))


def main():
    # Diagonal bone comb. The lower hooks overlap the base without filling
    # the negative spaces that separate the three teeth from a distance.
    paired_mesh("scout_comb", [
        plate([(8, -8, -4, 3, 4, .05), (13, 1, -5, 9, 12, .15),
               (18, 9, -6, 12, 14, .4), (20, 17, -9, 9, 11, .24),
               (19, 23, -14, 4, 7, .55), (18, 26, -18, .4, .5, .92)]),
        plate([(13, 9, -4, 6, 8, .09), (16, 15, -7, 9, 11, .42),
               (18, 18, -8, 9.5, 10, .82), (19, 21, -10, 8, 9, .31),
               (21, 26, -13, 7.5, 8, .62), (24, 34, -19, 6, 6, .69),
               (28, 41, -29, 4, 4, .94), (32, 46, -42, .2, .3, 1)]),
        plate([(17, 6, -3, 4, 9, .12), (23, 13, -4, 8, 11, .51),
               (26, 16, -6, 8, 9, .9), (28, 19, -8, 6, 7, .37),
               (33, 24, -12, 5, 6, .59), (40, 29, -21, 3, 4, .82),
               (46, 32, -30, .2, .3, 1)]),
        plate([(21, 0, 0, 4, 5, .08), (25, 6, 0, 7, 8, .35),
               (31, 10, -1, 7, 8, .76), (35, 12, -3, 5, 6, .36),
               (41, 15, -6, 4, 5, .68), (49, 18, -17, .2, .2, 1)]),
    ])
    # Paired, high, fluted gill fans. The fork at each tip is left open.
    paired_mesh("scout_gills", [
        plate([(8, -12, -3, 2, 3, .08), (14, 1, -3, 10, 9, .19),
               (23, 12, -6, 11, 9, .25), (28, 24, -9, 13, 6, .45),
               (31, 36, -11, 13, 5, .74), (31, 45, -13, 10, 4, .83),
               (30, 51, -15, 7, 3, .45), (27, 57, -18, 1, 1, .15)]),
        plate([(11, -3, 1, 5, 6, .1), (24, 9, -1, 6, 7, .25),
               (36, 21, -5, 6, 6, .23), (43, 33, -10, 5, 5, .19),
               (44, 44, -13, 3, 4, .24), (39, 54, -16, 2, 3, .62),
               (31, 62, -21, .2, .2, .87)]),
        plate([(11, 0, 4, 4, 4, .1), (16, 13, 1, 4, 6, .4),
               (18, 25, -3, 4, 5, .7), (19, 38, -7, 3, 4, .82),
               (20, 48, -11, 2, 3, .68), (22, 56, -17, .2, .2, 1)]),
        plate([(16, 6, 3, 2, 4, .25), (23, 17, 0, 4, 3, .65),
               (30, 27, -3, 3, 3, .88), (33, 38, -6, 2, 2.5, 1),
               (33, 46, -10, 1, 1.3, .65), (30, 53, -15, .2, .2, .4)]),
    ])


if __name__ == "__main__":
    main()

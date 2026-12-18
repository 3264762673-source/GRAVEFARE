"""Rebuild both field pickups in memory and check the delivered triangles."""

from pathlib import Path
import sys
from unittest.mock import patch

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/field"))
import relics

a = relics.a
ART = ROOT / "assets/models/FieldRelics"


def signal_faces(vertices):
    # Preserve the step between the white bars. The inner corners must
    # penetrate the eight-sided red barrel even at the ends of the bars.
    for x, y in ((1, 0), (0, 1), (-1, 0), (0, -1)):
        local = vertices @ np.array([[x, -y, 0], [y, x, 0], [0, 0, 1]])
        for depth, w, h in ((0.221, 0.031, 0.0985), (0.217, 0.0985, 0.031)):
            corners = local[local[:, 0] == depth, 1:]
            assert set(map(tuple, corners)) == {(i * w, j * h) for i in (-1, 1) for j in (-1, 1)}
        back = local[(local[:, 0] > 0.1) & (local[:, 0] < 0.2)]
        assert len(back) and np.all(back[:, 0] + (np.sqrt(2) - 1) * abs(back[:, 1]) < 0.201)


def inspect(name, generator, low, high, expected_profiles):
    profiles = 0
    closed = 0
    export = a.export

    def check_parts(stem):
        nonlocal profiles, closed
        assert stem == name
        for mesh, _ in a.parts:
            assert mesh.is_volume and mesh.is_watertight and mesh.is_winding_consistent
            assert mesh.area_faces.min() > 1e-7 and mesh.unique_faces().all()
            closed += 1
            # Rotational hardware is centered on the spindle. Count the
            # inclined strips, excluding the existing faceted crystals.
            if np.linalg.norm(mesh.centroid[:2]) < 1e-6 and len(mesh.faces) > 20:
                slope = abs(mesh.face_normals[:, 2])
                if np.count_nonzero((slope > 0.05) & (slope < 0.99)) >= 16:
                    profiles += 1
        return export(stem)

    with patch.object(a, "DEST") as target, patch.object(a, "export", check_parts):
        faces = generator()
        target.__truediv__.assert_called_once_with(name + ".obj")
        encoded = target.__truediv__.return_value.write_text.call_args.args[0].encode("ascii")
    assert profiles == expected_profiles
    assert encoded == (ART / (name + ".obj")).read_bytes()
    lines = encoded.decode("ascii").splitlines()
    assert lines.count("o " + name) == 1 and not any(s.startswith(("g ", "usemtl ")) for s in lines)

    def rows(key):
        return np.array([s.split()[1:] for s in lines if s.startswith(key + " ")], dtype=float)

    v, normals, uv = rows("v"), rows("vn"), rows("vt")
    assert (len(v), len(normals), len(uv)) == (faces * 3, faces, faces * 3)
    np.testing.assert_array_equal([v.min(axis=0), v.max(axis=0)], [low, high])
    np.testing.assert_allclose(uv[:, 1], 0.28 - 0.68 * v[:, 2] + 0.5 * v[:, 1], atol=1.2e-6)
    assert np.all(np.ptp(uv[:, 0].reshape(-1, 3), axis=1) == 0)
    codes = {a.BLUE, a.BRONZE, a.GOLD, a.LIGHT, a.ICE}
    if name == "Votive":
        signal_faces(v[(uv[:, 0] == a.ICE) & (np.abs(v[:, 2]) < 0.1)])
    else:
        codes.add(a.INK)
    assert set(uv[:, 0]) == codes
    p, q, r = v.reshape(-1, 3, 3).transpose(1, 0, 2)
    cross = np.cross(q - p, r - p)
    area2 = np.linalg.norm(cross, axis=1)
    assert area2.min() > 1e-7 and np.all(np.sum(cross * normals, axis=1) > area2 * 0.9999)
    print(name, "profiles", profiles, "closed pieces", closed, "triangles", faces)
    return faces


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without Python optimization flags.")
    base = inspect("Meridian", relics.pedestal, [-0.58, -0.58, 0], [0.58, 0.58, 0.235721], 6)
    cap = np.array([0.244, 0.244, 0.2705])
    jar = inspect("Votive", relics.vessel, -cap, cap, 8)
    assert base + jar < 2400
    print(f"RELIC_MESH_RESULT faces={base + jar} placed={base * 10 + jar * 5} failures=0")

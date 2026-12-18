"""Offline dimensional, topological and line-of-sight checks for lamp_cage()."""

import numpy as np

from lamp import lamp_cage


GLASS = 0.080


def dot(a, b):
    return np.sum(a * b, axis=-1)


def check_topology(triangles):
    vertices, indices = np.unique(triangles.reshape(-1, 3), axis=0, return_inverse=True)
    faces = indices.reshape(-1, 3)
    assert len({tuple(sorted(f)) for f in faces}) == len(faces)
    fans = [{} for _ in vertices]
    for a, b, c in faces:
        for i, j, k in ((a, b, c), (b, c, a), (c, a, b)):
            assert j not in fans[i]
            fans[i][j] = k
    for i, neighbors in enumerate(fans):
        j = next(iter(neighbors))
        visited = set()
        while j not in visited:
            assert fans[j].get(i) is not None
            visited.add(j)
            j = neighbors[j]
        assert j == next(iter(neighbors)) and visited == neighbors.keys()
    connected = {0}
    pending = [0]
    while pending:
        i = pending.pop()
        for j in fans[i]:
            if j not in connected:
                connected.add(j)
                pending.append(j)
    assert len(connected) == len(vertices)
    # Two annuli plus three additional handles from the paired stays.
    assert len(vertices) - len(faces) // 2 == 2 - 2 * 5
    return vertices


def check_clearance(triangles):
    a, b, c = triangles.transpose(1, 0, 2)
    normal = np.cross(b - a, c - a)
    length = np.linalg.norm(normal, axis=1)
    assert length.min() > 1e-6 and dot(a, normal).sum() > 0
    # Distance to triangle interiors and edges, including the flat bevels.
    inside = np.ones(len(a), dtype=bool)
    radius = np.inf
    for u, v in ((a, b), (b, c), (c, a)):
        edge = v - u
        t = np.clip(-dot(u, edge) / dot(edge, edge), 0, 1)
        radius = min(radius, np.linalg.norm(u + t[:, None] * edge, axis=1).min())
        inside &= dot(np.cross(edge, -u), normal) >= 0
    distance = np.abs(dot(a, normal)) / length
    radius = min(radius, distance[inside].min(initial=np.inf))
    assert radius > GLASS + 0.0059, radius
    return radius - GLASS


def check_view(triangles, camera):
    # Deterministic equal-area sight lines to the full sphere. Count only
    # intersections in front of the glass so rear ribs cannot mask it.
    eye = np.asarray(camera)
    d = np.linalg.norm(eye)
    forward = -eye / d
    right = np.cross(forward, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, forward)
    angles = np.arange(64) * (2 * np.pi / 64)
    rings = np.sqrt((np.arange(32) + 0.5) / 32)
    directions = np.cos(angles)[:, None] * right + np.sin(angles)[:, None] * up
    rho = GLASS * d / np.sqrt(d * d - GLASS * GLASS)
    targets = np.vstack((np.zeros(3), (rho * rings[:, None, None] * directions).reshape(-1, 3)))
    rays = targets - eye
    rays /= np.linalg.norm(rays, axis=1)[:, None]
    t = -dot(rays, eye)
    near = t - np.sqrt(t * t - d * d + GLASS * GLASS)
    blocked = np.zeros(len(near), dtype=bool)
    # Test segments against the plane and three edges, in small batches.
    a, b, c = triangles.transpose(1, 0, 2)
    edges = np.stack((b - a, c - b, a - c), axis=1)
    normal = np.cross(b - a, c - a)
    offset = dot(a - eye, normal)
    halfspaces = np.cross(triangles - eye, edges)
    for i in range(0, len(rays), 32):
        batch = rays[i:i + 32]
        sides = np.einsum('ijk,lk->ilj', halfspaces, batch)
        inside = (sides >= 0).all(axis=2) | (sides <= 0).all(axis=2)
        with np.errstate(divide='ignore', invalid='ignore'):
            depth = offset[:, None] / np.einsum('ij,kj->ik', normal, batch)
        blocked[i:i + 32] = (inside & (depth > 0) & (depth < near[i:i + 32])).any(axis=0)
    clear = 1 - blocked[1:].mean()
    assert not blocked[np.linalg.norm(targets, axis=1) < 0.25 * rho].any()
    assert clear > 0.67, clear
    return clear


def main():
    tris = np.asarray(lamp_cage(), dtype=np.float32).astype(float)
    assert tris.shape[1:] == (3, 3) and len(tris) <= 1000 and np.isfinite(tris).all()
    vertices = check_topology(tris)
    np.testing.assert_allclose(vertices.min(axis=0), [-0.107, -0.082, -0.107], atol=1e-7)
    np.testing.assert_allclose(vertices.max(axis=0), [0.107, 0.085, 0.107], atol=1e-7)
    assert np.linalg.norm(vertices[:, [0, 2]], axis=1).max() < 0.108
    assert not np.isclose(tris[:, :, 1], -0.080).all(axis=1).any()
    assert np.abs(vertices[np.abs(vertices[:, 1]) < 0.059, 0]).min() > 0.067
    # For the forward-facing +Z arm, a conservative swept bound through +/-50 deg.
    nearest_z = min(0.220 - 0.060, 0.220 + 0.460 * np.cos(np.deg2rad(50)) - 0.070)
    assert nearest_z - vertices[:, 2].max() > 0.052
    clearance = check_clearance(tris)
    stop = check_view(tris, (-0.880, 0.070195, 0.920))
    west = check_view(tris, (0.330, 0.070195, 2.230))
    print(f'LAMP_CAGE_OK triangles={len(tris)} vertices={len(vertices)} '
          f'glass_gap={1000 * clearance:.2f}mm stop_clear={stop:.1%} west_clear={west:.1%}')


if __name__ == '__main__':
    main()

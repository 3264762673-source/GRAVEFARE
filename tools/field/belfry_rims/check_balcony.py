"""Read the actual placement and check both castings without using the engine."""
from collections import Counter, defaultdict
from math import radians, sin
from pathlib import Path
import re

import numpy as np

from balcony import balcony_rail, balcony_post

if not __debug__:
    raise RuntimeError("Geometry checks require Python assertions")


ROOT = Path(__file__).resolve().parents[3]
SCENE = (ROOT / "game/d54/m1_belfry/D54Belfry.tscn").read_text()
GALLERY = (ROOT / "game/induction/gallery/Gallery.tscn").read_text()
RIMS = "Generated/Navigation/Props/Rims"


def node(text, name, parent=None):
    part = '' if parent is None else f'[^\\n]*parent="{re.escape(parent)}"'
    return re.search(r'\[node name="' + re.escape(name) + '"' + part + r'[^\n]*\n([^\[]*)', text)[1]


def vector(block, field):
    return np.fromstring(re.search(field + r" = \w+\(([^)]+)\)", block)[1], sep=",")


def subsize(resource):
    block = re.search('id="' + resource + r'"\]\n(size = Vector3\([^)]*\))', SCENE)[1]
    return vector(block, "size")


def planes(tris):
    a, b, c = tris.transpose(1, 0, 2)
    n = np.cross(b - a, c - a)
    length = np.linalg.norm(n, axis=1)
    assert np.isfinite(n).all() and length.min() > 1e-7
    n /= length[:, None]
    axis = np.argmax(abs(n), axis=1)
    n *= np.sign(n[np.arange(len(n)), axis])[:, None]
    return set(map(tuple, np.column_stack((n, (n * a).sum(axis=1))).round(7)))


def shape(build, size):
    source = build()
    assert isinstance(source, list) and all(len(t) == 3 for t in source)
    triangles = np.asarray(source, dtype=float)
    p = triangles.reshape(-1, 3)
    assert np.array_equal(p.min(axis=0), -np.array(size) * 0.5)
    assert np.array_equal(p.max(axis=0), np.array(size) * 0.5)
    # Every edge occurs once in each direction; each vertex has a single fan.
    unique, index = np.unique(p.astype('<f4'), axis=0, return_inverse=True)
    t = index.reshape(-1, 3)
    edges = Counter()
    fans = defaultdict(dict)
    for tri in t:
        for i in range(3):
            a, b, c = tri[i - 1], tri[i], tri[(i + 1) % 3]
            edges[a, b] += 1
            fans[b][a] = c
    assert all(v == edges[b, a] == 1 for (a, b), v in edges.items())
    for fan in fans.values():
        start = k = next(iter(fan))
        while k in fan:
            k = fan.pop(k)
        assert k == start and not fan
    assert len(unique) - len(edges) // 2 + len(t) == 2
    # Positive signed volume fixes the exterior orientation of the closed shell.
    a, b, c = unique[t].astype(float).transpose(1, 0, 2)
    n = np.cross(b - a, c - a)
    volume = (n * a).sum() / 6
    area = np.linalg.norm(n, axis=1) * 0.5
    assert np.isfinite(area).all() and area.min() > 1e-6 and volume > 0
    print(build.__name__, 'triangles', len(t), 'corners', len(unique),
          'size', size, 'min_area_m2', round(area.min(), 8), 'volume_m3', round(volume, 7))
    return triangles


def place(name, tris):
    matrix = vector(node(SCENE, name, RIMS), 'transform')
    assert np.array_equal(matrix[:9], np.eye(3).ravel())
    center = matrix[9:]
    body = RIMS + '/' + name
    for part in ('Shape', 'Mesh'):
        resource = re.search(r'SubResource\("([^"]+)"\)', node(SCENE, part, body))[1]
        assert np.array_equal(subsize(resource), np.ptp(tris.reshape(-1, 3), axis=0))
    world = tris + center
    verts = world.reshape(-1, 3)
    assert verts[:, 1].min() == 0 and not np.any(np.all(world[:, :, 1] == 0, axis=1))
    for wall in (24.0, 27.0):
        assert not np.any(np.all(np.isclose(world[:, :, 2], wall, atol=1e-7, rtol=0), axis=1))
    print(name, 'min', verts.min(axis=0), 'max', verts.max(axis=0))
    return world


rail = place("BalconyRail", shape(balcony_rail, [0.18, 1.1, 3.0]))
post = shape(balcony_post, [0.22, 1.2, 0.22])
posts = [place('BalconyPost_' + suffix, post) for suffix in ('241', '255', '269')]
faces = planes(rail)
for placed in posts:
    # The tenons sit inside the posts, but no pair of skins shares a plane.
    assert not faces.intersection(planes(placed))
total = len(rail) + 3 * len(post)
assert total <= 2300

lever = vector(node(SCENE, 'BridgeLever', 'Belfry'), 'transform')
arm = vector(node(SCENE, 'Arm', 'Belfry/BridgeLever'), 'transform')
grip = vector(node(SCENE, 'Grip', 'Belfry/BridgeLever/Arm'), 'transform')
sole = lever[9] + subsize('Box_plinth')[2] / 2
grip_x = lever[9] - arm[11] + grip[10] * sin(radians(50)) + 0.07
arch = vector(node(GALLERY, 'BalconyTrim'), 'position')
vertices = (ROOT / 'assets/models/FieldGallery/arch.obj').read_text().splitlines()
arch_x = arch[0] - min(float(line.split()[3]) for line in vertices if line.startswith('v '))
ring_x = vector(node(GALLERY, 'CrankRing'), 'position')[0]
front = np.vstack([rail] + posts)[:, :, 0].min()
for k, x in [('lever_plinth', sole), ('grip_sweep', grip_x), ('trim', arch_x), ('dial', ring_x)]:
    assert x < front
    print(k, 'X clearance >=', round(front - x, 6))
assert np.vstack([rail] + posts)[:, :, 0].max() < 18
print('BALCONY_CHECK failures=0 placed_triangles=', total)

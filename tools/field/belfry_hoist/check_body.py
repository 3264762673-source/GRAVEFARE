"""Offline checks for the two solids and their installation on BridgeLever."""
from collections import Counter, defaultdict
from math import cos, radians, sin
from pathlib import Path
import re
import sys

import numpy as np

from body import lever_housing, lever_plinth

if not __debug__:
    raise RuntimeError("Run with assertions enabled")

ROOT = next(p for p in Path(__file__).resolve().parents if (p / "project.godot").is_file())
sys.path.insert(0, str(ROOT / "tools/field"))
from belfry_rims.bake import build

SCENE = (ROOT / "game/d54/m1_belfry/D54Belfry.tscn").read_text()
COMMON = (ROOT / "game/d54/common/lever_switch.gd").read_text()


def size(key):
    part = SCENE.split(f'id="{key}"]', 1)[1]
    return np.fromstring(re.search(r'size = Vector3\((.*?)\)', part)[1], sep=',')


def pos(key):
    parent = 'Belfry/BridgeLever' + ('/Arm' if key == 'Grip' else '')
    part = SCENE.split(f'[node name="{key}" parent="{parent}"', 1)[1]
    return np.fromstring(re.search(r'transform = Transform3D\((.*?)\)', part)[1], sep=',')[-3:]


def radius(key):
    part = SCENE.split(f'id="{key}"]', 1)[1].split('[', 1)[0]
    return max(map(float, re.findall(r'(?:top|bottom)_radius = ([0-9.]+)', part)))


def disjoint_surfaces(t, ids):
    # Narrow phase for non-neighbouring triangles with overlapping bounds.
    # Include in-plane separation axes for the flat deck and lamp landing.
    lo, hi = t.min(axis=1), t.max(axis=1)
    pairs = []
    for i in range(len(t) - 1):
        hit = (lo[i+1:] <= hi[i]) & (hi[i+1:] >= lo[i])
        pairs.extend((i, j+i+1) for j in np.flatnonzero(hit.all(axis=1)))
    a, b = np.array(pairs).T
    keep = ~(ids[a, :, None] == ids[b, None, :]).any(axis=(1, 2))
    for start in range(0, keep.sum(), 512):
        left = t[a[keep][start:start+512]]
        right = t[b[keep][start:start+512]]
        u, v = (np.roll(x, -1, axis=1) - x for x in (left, right))
        n, m = (np.cross(x[:, 0:1], x[:, 1:2]) for x in (u, v))
        crosses = np.cross(u[:, :, None], v[:, None]).reshape(-1, 9, 3)
        axes = np.concatenate((n, m, crosses, np.cross(n, u), np.cross(m, v)), axis=1)
        lengths = np.linalg.norm(axes, axis=2, keepdims=True)
        axes /= np.where(lengths > 1e-14, lengths, np.inf)
        p, q = (np.einsum('nij,nkj->nik', x, axes) for x in (left, right))
        split = (p.max(1) < q.min(1) - 1e-10) | (q.max(1) < p.min(1) - 1e-10)
        assert split.any(1).all(), "crossing non-neighbouring triangles"


def shell(name, func, box):
    extent = size(box)
    src = func()
    # Test the project's planar tangent charts without writing OBJ files.
    face_count, text = build(name, func, extent)
    assert face_count == len(src) and text.count('\no ') == 0
    v, ids = np.unique(np.round(src, 7).astype('<f4').reshape(-1, 3), axis=0, return_inverse=True)
    ids = ids.reshape(-1, 3)
    assert np.array_equal(v.max(0), (extent/2).astype('<f4'))
    assert np.array_equal(v.min(0), (-extent/2).astype('<f4'))
    assert np.isfinite(v).all()

    # A closed, connected sphere with one reverse per edge and a single
    # fan per vertex. Positive signed volume fixes the exterior orientation.
    edge, fans = Counter(), defaultdict(dict)
    for tri in ids:
        for i in range(3):
            a, b, c = tri[i-1], tri[i], tri[(i+1) % 3]
            edge[a, b] += 1
            fans[b][a] = c
    assert all(n == edge[b, a] == 1 for (a, b), n in edge.items())
    assert len(v) - len(edge)//2 + face_count == 2
    todo, seen = [0], set()
    while todo:
        i = todo.pop()
        if i not in seen:
            seen.add(i)
            todo.extend(fans[i])
    assert len(seen) == len(v)
    for fan in fans.values():
        start = i = next(iter(fan))
        while i in fan:
            i = fan.pop(i)
        assert not fan and i == start
    t = v[ids].astype(float)
    a, b, c = t.transpose(1, 0, 2)
    n = np.cross(b-a, c-a)
    area = np.linalg.norm(n, axis=1) * 0.5
    volume = (n*a).sum()/6
    assert area.min() > 1e-6 and volume > 0
    disjoint_surfaces(t, ids)
    top = t[:, :, 1].min(axis=1) > extent[1] * 0.5 - 0.017
    assert (n[top, 1] > 0).all(), "the upper rim folds back on a captive key"
    print(name, 'triangles', face_count, 'points', len(v), 'size_m', extent.tolist(),
          'minimum_area_m2', round(area.min(), 9), 'volume_m3', round(volume, 7))
    return np.round(src, 7) + pos(name)


def flat_seat(h, center):
    surface = h[np.isclose(h[:, :, 1], center[1]).all(axis=1)]
    a, b, c = surface.transpose(1, 0, 2)
    assert np.all(np.cross(b-a, c-a)[:, 1] > 0)
    edges = Counter()
    inside = False
    for tri in surface:
        sides = []
        for k in range(3):
            p, q = tri[k-1], tri[k]
            sides.append(np.cross(q-p, center-p)[1])
            edges[tuple(sorted((tuple(p), tuple(q))))] += 1
        inside |= min(sides) >= -1e-10
    assert inside
    nearest = np.inf
    for pair, count in edges.items():
        if count == 1:
            a, b = np.asarray(pair)
            step = b-a
            closest = a + step * np.clip((center-a) @ step / (step @ step), 0, 1)
            nearest = min(nearest, np.linalg.norm(center-closest))
    return nearest


h = shell('Housing', lever_housing, 'Box_housing')
p = shell('Plinth', lever_plinth, 'Box_plinth')
assert len(h) + len(p) <= 1850
assert np.array_equal(size('BoxShape3D_ggsw1'), [0.9, 1.5, 0.7])
assert np.isclose(p[:, :, 1].min(), 0) and np.isclose(p[:, :, 1].max(), h[:, :, 1].min())
for t in [p, h]:
    assert not np.isclose(t[:, :, 1], t[:, :, 1].min()).all(axis=1).any()
lamp = pos('Lamp')
assert np.allclose(lamp, (0, 1.58, 0.10))
seating = flat_seat(h, lamp - (0, 0.08, 0))
assert seating >= 0.112

slot = pos('Slot')
lo, hi = slot - size('Box_slot')/2, slot + size('Box_slot')/2
near = h[(h[:, :, :2].max(1) >= lo[:2]).all(1) & (h[:, :, :2].min(1) <= hi[:2]).all(1)
         & (h[:, :, 2].min(1) > 0.18)]
assert near[:, :, 2].min() > lo[2] and near[:, :, 2].max() < hi[2]
hub_front = pos('Hub')[2] + radius('Cyl_hub')
assert hub_front > hi[2]
# Field orientation: local rod runs along +Z before its X-axis swing.
# These analytical bounds apply throughout the continuous +/-50 degree arc.
sweep = max(abs(float(x)) for x in re.findall(r'(?:up|down)_angle: float = (-?[0-9.]+)', COMMON))
theta = radians(sweep)
pivot = pos('Arm')
front = h[:, :, 2].max()
rod = pivot[2] - radius('Cyl_rod') * sin(theta) - front
grip = pivot[2] + .46 * cos(theta) - radius('Cyl_grip') - front
assert min(rod, grip) > 0
print('flat_lamp_radius_m', round(seating, 6), 'slot_proud_m', round(hi[2]-near[:, :, 2].max(), 6),
      'hub_proud_m', round(hub_front-front, 6), 'forward_arm_lower_bounds_m',
      round(rod, 6), round(grip, 6))
print('BODY_CHECK_RESULT failures=0 triangles=%d' % (len(h)+len(p)))

"""Check the two pressure gauges in memory. Run with .venv/bin/python -IB."""

from functools import partial
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools" / "field"))
import hall_routes as casting


if not __debug__:
    raise RuntimeError("The geometry checks require Python assertions")


def triangles(make):
    m = casting.f.Surface("in_memory")
    make(m)
    # Match the precision and rounding at the input to the visibility integral.
    data = np.array(m.data, dtype="<f4").round(6)
    assert data.shape[1] == 12 and np.isfinite(data).all()
    tri = data[np.asarray(m.index, dtype=int)].astype(float)
    points = tri[:, :, :3]
    normals = tri[:, :, 3:6]
    assert np.all(np.ptp(tri[:, :, 9], axis=1) == 0)
    assert np.allclose(np.linalg.norm(normals, axis=2), 1.0, atol=0.00001)
    cross = np.cross(points[:, 2] - points[:, 0], points[:, 1] - points[:, 0])
    area2 = np.linalg.norm(cross, axis=1)
    assert area2.min() > 1e-7
    # Godot faces are clockwise. A transformed face must agree with its normals.
    alignment = (normals * cross[:, None]).sum(axis=2) / area2[:, None]
    assert alignment.min() > 0.80
    return tri


def bounds(tri):
    xyz = tri[:, :, :3].reshape(-1, 3)
    return np.stack((xyz.min(0), xyz.max(0)))


def radius(xy):
    return np.linalg.norm(xy, axis=-1)


def nearest_xy_box(xy):
    # Distance to the projected bounding rectangle of each triangle, a
    # conservative lower bound on distance to the actual projected face.
    return radius(np.maximum(0.0, np.maximum(xy.min(1), -xy.max(1))))


station = triangles(casting.valve)
assert len(station) == 8756
assert np.allclose(bounds(station), [[3.47, -0.0045, 0.66], [28.03, 7.672, 10.872]])
assert set(station[:, 0, 9]) == {0, 1, 2, 13, 14, 15, 26, 27}
for code in (26, 27):
    glass = station[station[:, 0, 9] == code, :, :3]
    assert len(glass) == 5 * 6
    edges = glass[:, 1:] - glass[:, :1]
    area = np.linalg.norm(np.cross(edges[:, 0], edges[:, 1]), axis=1).sum() * 0.5
    assert np.isclose(area, 0.06106, atol=0.000002)
    assert np.allclose(np.ptp(glass[:, :, 2]), 0.0)

# The animated dial meshes are separate from the casting and rotate about local Z.
dial = triangles(casting._valve_gauge)
tip = triangles(casting.needle)[:, :, :3]
sweep_radius = radius(tip[:, :, :2]).max()
dial_xy = dial[:, :, :2] - (0.66, 2.23)
in_sweep = nearest_xy_box(dial_xy) <= sweep_radius
clearance = -0.040 + tip[:, :, 2].min() - dial[in_sweep, :, 2].max()
assert clearance > 0.0129
assert np.allclose(dial[dial[:, 0, 9] == 15, :, 2], -0.078)
assert np.isclose(radius(dial_xy).max(), 0.29)
# Check the centrelines of the 21 stroke tops against the live endpoints.
stroke = dial_xy[-210:].reshape(21, 10, 3, 2)
# Count all four corners once, omitting the duplicated diagonal from the fan.
tops = np.array([np.unique(pair.reshape(-1, 2), axis=0).mean(0) for pair in stroke[:, -2:]])
angles = np.unwrap(np.arctan2(tops[:, 1], tops[:, 0]))
assert np.allclose(angles, np.linspace(-0.22, 1.22, 21) * np.pi, atol=0.00002)
assert np.all(radius(stroke).min(axis=(1, 2))[::5] < 0.15)
assert np.all(radius(stroke).min(axis=(1, 2))[np.arange(21) % 5 != 0] > 0.17)
# The nearest possible point of ValveReader's rotated box is in front of the gauge.
pitch = np.deg2rad(14.0)
plate_back = 0.075 - np.sin(pitch) * 0.4 * 0.66 - np.cos(pitch) * 0.45 * 0.104
plate_gap = plate_back - bounds(dial)[1, 2]
assert plate_gap > 0.013
assert np.hypot(0.66, 2.85 - 2.23) - 0.29 > 0.16

wheel = triangles(casting.handwheel)[:, :, :3]
wheel_r = radius(wheel[:, :, :2]).max()
wheel_min_z = 0.25 + wheel[:, :, 2].min()
assert bounds(dial)[1, 2] < wheel_min_z
shaft = triangles(casting._valve_bearing)[:, :, :3] - (0, 1.50, 0)
assert np.isclose(shaft[:, :, 2].max(), 0.25 - 0.003)
# Only the spindle reaches the back of the hub, inside its inscribed circle.
front = shaft[shaft[:, :, 2] >= wheel_min_z]
assert radius(front[:, :2]).max() < 0.108 * np.cos(np.pi / 40)
assert np.all(shaft[:, :, 2] <= 0.247001)
for sign in (-1, 1):
    end = triangles(partial(casting._valve_flange, origin=np.zeros(3), side=sign))
    assert (end[:, :, 0] * sign).min() - wheel_r > 0.0259
    assert bounds(end)[1, 1] < 1.74
    # For the old 14-sided flange the 18-sided outer band clears even
    # a circular cross section at the inherited 420 mm maximum radius.
    assert 0.431 * np.cos(np.pi / 18.0) > 0.42

print(f"GAUGE_CLEARANCE pointer={1000 * clearance:.2f}mm "
      f"reader>={1000 * plate_gap:.2f}mm wheel_to_flanges>={(0.647-wheel_r)*1000:.2f}mm")
print(f"DAY_VALVES_MESH base=3264 current={len(station)} "
      f"delta={len(station)-3264} failures=0")

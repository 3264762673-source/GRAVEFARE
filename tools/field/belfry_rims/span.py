"""Dressed ashlar for the Belfry lift bridge. Godot XYZ, metres, outward CCW.

Use span_parapet() on NorthL and SouthL. Turn only the right Mesh instances
180 degrees about Y. Keep the original local origins. The +X end finishes
inside the pier instead of extending through its carved face. All four
abutments can instance span_post() without a rotation.

No asset I/O. Each mesh is one closed surface with actual carved recesses.
The caller supplies the original world-triplanar stone and face normals.
"""

from math import hypot


def _quad(a, b, c, d):
    return [(a, b, c), (a, c, d)]


def _cap(loop):
    return [(loop[0], b, c) for b, c in zip(loop[1:], loop[2:])]


def _inset(outline, margin):
    """Intersect offset edges so that the bevel has consistent width."""
    def normal(p, q):
        dx, dy = q[0] - p[0], q[1] - p[1]
        length = hypot(dx, dy)
        return -dy / length, dx / length

    points = []
    for i, (x, y) in enumerate(outline):
        a = normal(outline[i - 1], (x, y))
        b = normal((x, y), outline[(i + 1) % len(outline)])
        d = margin / (1.0 + a[0] * b[0] + a[1] * b[1])
        points.append((x + (a[0] + b[0]) * d, y + (a[1] + b[1]) * d))
    return points


def _cut(frame, path, joins, width, depth, crest=None):
    """Stitch a planar border and a splayed stone reveal into the host face.

    joins[i] is the edge of the cut facing edge i of the frame. The sloping
    shoulders are real geometry. No overlaid patches or hidden backing quad.
    """
    z = frame[0][2]
    outer = [(x, y, z) for x, y in path]
    inner = [(x, y, z - depth) for x, y in _inset(path, width)]
    faces = []
    n = len(outer)
    for i, first in enumerate(joins):
        a, b = frame[i], frame[(i + 1) % len(frame)]
        k = (first + 1) % n
        faces.extend(_quad(a, b, outer[k], outer[first]))
        while k != joins[(i + 1) % len(joins)]:
            j = (k + 1) % n
            faces.append((b, outer[j], outer[k]))
            k = j
    for k, p in enumerate(outer):
        faces.extend(_quad(outer[k - 1], p, inner[k], inner[k - 1]))
    if crest is None:
        faces.extend(_cap(inner))
    else:
        faces.extend((inner[i - 1], p, crest) for i, p in enumerate(inner))
    return faces


def _web(a, b, c, d):
    # These paired blind fans leave a solid bed under the diagonal iron.
    # Coordinates follow the 1.663 m bay, measured from its outboard jamb.
    x = a[0]
    lower = [
        (x + 0.110, 0.296), (x + 0.183, 0.223), (x + 1.016, 0.223),
        (x + 1.226, 0.249), (x + 0.255, 0.562), (x + 0.110, 0.476),
    ]
    upper = [
        (x + 1.553, 0.539), (x + 1.477, 0.620), (x + 0.669, 0.620),
        (x + 0.543, 0.604), (x + 1.418, 0.318), (x + 1.553, 0.396),
    ]
    return (
        _cut((a, b, d), lower, (1, 3, 5), 0.035, 0.052)
        + _cut((c, d, b), upper, (1, 3, 5), 0.027, 0.052)
    )


def _strip(low, high):
    """Join two parallel arrises with different numbers of stones."""
    i = j = 0
    faces = []
    while i + 1 < len(low) or j + 1 < len(high):
        if j + 1 == len(high) or (i + 1 < len(low) and low[i + 1][0] <= high[j + 1][0]):
            faces.append((low[i], low[i + 1], high[j]))
            i += 1
        else:
            faces.append((low[i], high[j + 1], high[j]))
            j += 1
    return faces


def _back(p):
    return p[0], p[1], -p[2]


def _local(triangles, y_origin):
    def point(p):
        return round(p[0], 7), round(p[1] - y_origin, 7), round(p[2], 7)
    return [tuple(point(p) for p in triangle) for triangle in triangles]


def span_parapet():
    """One parapet. Its buried joint stops 150 mm beyond the post shoulder."""
    # Height above the nave floor, half-depth. Lock's two iron rails are
    # centred at 153 and 694 mm. The coping rests on the upper return.
    courses = [
        (0.000, 0.169), (0.030, 0.200), (0.098, 0.200),
        (0.145, 0.172), (0.207, 0.196),
        (0.638, 0.196), (0.666, 0.170),
        (0.767, 0.194), (0.793, 0.194), (0.810, 0.166),
        (0.837, 0.166), (0.887, 0.200), (0.976, 0.200),
        (1.050, 0.169),
    ]
    # The nearest upright is 2.471 m off the bridge centre line. The
    # original L mesh origin is 6.75 m off it. Both banks use this pitch.
    jambs = [6.75 - 2.471 - i * 1.663 for i in reversed(range(6))]
    rows = []
    for height, z in courses:
        detailed = height in (0.207, 0.638)
        xs = [-5.218, *(jambs if detailed else [jambs[2]]), 4.800]
        # Miter the exposed end. Lift the hidden heel a few millimetres
        # inside the pier to avoid two overlapping undersides at y=0.
        row = [(-5.250, 0.022 + height * (1 - 0.044 / 1.05), z - 0.023)]
        row.extend((x, height, z) for x in xs)
        if height < 0.040:
            row.insert(-1, (4.64, height, z))
        if height == 0.0:
            row[-1] = (4.80, 0.014, z)
        rows.append(row)

    relief = []
    for low, high in zip(rows, rows[1:]):
        if low[1][1] != 0.207:
            relief.extend(_strip(low, high))
            continue
        for i, (a, b) in enumerate(zip(low, low[1:])):
            c, d = high[i + 1], high[i]
            if 2 <= i < 7:
                relief.extend(_web(a, b, c, d))
            elif i == 1:
                # A plain clipped panel at the outer wall, beyond the truss.
                path = [
                    (-5.030, 0.252), (-4.290, 0.252), (-4.185, 0.345),
                    (-4.185, 0.505), (-4.290, 0.593), (-5.030, 0.593),
                    (-5.142, 0.505), (-5.142, 0.345),
                ]
                relief.extend(_cut((a, b, c, d), path, (0, 2, 4, 6), 0.046, 0.054))
            else:
                relief.extend(_quad(a, b, c, d))

    faces = relief + [(_back(a), _back(c), _back(b)) for a, b, c in relief]
    for low, high in zip(rows, rows[1:]):
        faces.extend(_quad(low[0], high[0], _back(high[0]), _back(low[0])))
        faces.extend(_quad(low[-1], _back(low[-1]), _back(high[-1]), high[-1]))
    for a, b in zip(rows[0], rows[0][1:]):
        faces.extend(_quad(a, _back(a), _back(b), b))
    for a, b in zip(rows[-1], rows[-1][1:]):
        faces.extend(_quad(a, b, _back(b), _back(a)))
    return _local(faces, 0.525)


def _quarter(p, turn):
    x, y, z = p
    return ((x, y, z), (z, y, -x), (-x, y, -z), (-z, y, x))[turn]


def span_post():
    """One octagonal abutment. All four faces share the same lancet."""
    # Height, half-width, corner cut. The wider courses sit against the
    # bronze and iron bands already supplied by Banks and Lock.
    courses = [
        (0.000, 0.272, 0.044), (0.025, 0.300, 0.058),
        (0.184, 0.300, 0.058), (0.239, 0.271, 0.050),
        (0.274, 0.271, 0.050), (0.310, 0.297, 0.046),
        (0.390, 0.264, 0.048),
        (0.436, 0.282, 0.049), (0.980, 0.282, 0.049),
        (1.018, 0.297, 0.054),
        (1.104, 0.268, 0.054), (1.128, 0.282, 0.056),
        (1.214, 0.282, 0.056), (1.264, 0.263, 0.056),
        (1.309, 0.263, 0.056), (1.369, 0.300, 0.072),
        (1.424, 0.300, 0.072), (1.481, 0.280, 0.064),
        (1.600, 0.282, 0.074),
    ]
    path = [
        (-0.122, 0.494), (0.122, 0.494), (0.181, 0.562),
        (0.172, 0.787), (0.129, 0.855), (0.0, 0.939),
        (-0.129, 0.855), (-0.172, 0.787), (-0.181, 0.562),
    ]
    rings = [
        [_quarter((sign * (r - cut), h, r), k) for k in range(4) for sign in (-1, 1)]
        for h, r, cut in courses
    ]
    faces = _cap(rings[0][::-1]) + _cap(rings[-1])
    for low, high in zip(rings, rings[1:]):
        for i, a in enumerate(low):
            j = (i + 1) % 8
            b, c, d = low[j], high[j], high[i]
            if a[1] == 0.436 and i % 2 == 0:
                # The stone below the pointed arch rises into a shallow
                # diamond facet rather than continuing into a through-slot.
                frame = (low[0], low[1], high[1], high[0])
                panel = _cut(frame, path, (0, 2, 4, 7), 0.042, 0.044, (0, 0.698, 0.263))
                faces.extend(tuple(_quarter(p, i // 2) for p in tri) for tri in panel)
            else:
                faces.extend(_quad(a, b, c, d))
    return _local(faces, 0.8)

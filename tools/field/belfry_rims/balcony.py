"""Solid iron castings in metres, Y up. Outer faces are counter-clockwise."""


def _oct(a, b, cut):
    return [(a, b - cut), (a - cut, b), (cut - a, b), (-a, b - cut),
            (-a, cut - b), (cut - a, -b), (a - cut, -b), (a, cut - b)]


def _face(dst, points):
    for i in range(2, len(points)):
        dst.append((points[0], points[i - 1], points[i]))


def _join(dst, outer, inner):
    for i in range(len(outer)):
        _face(dst, [outer[i - 1], outer[i], inner[i], inner[i - 1]])


def _mitre(dst, rect, lip):
    # The rectangular opening and the eight-sided lip share a single skin.
    for i in range(4):
        a, b = lip[2 * i:2 * i + 2]
        dst.append((rect[i], b, a))
        _face(dst, [rect[i - 1], rect[i], a, lip[2 * i - 1]])


def _both(front):
    return front + [tuple((-x, y, z) for x, y, z in reversed(tri)) for tri in front]


def _panel(dst, boundary, z):
    # A pair of cast diagonal braces spring out of four recessed webs.
    # The central boss has a counterbore and a raised octagonal head.
    rings = [
        [(x, y - 0.023, z + t) for y, t in _oct(h, span, cut)]
        for x, h, span, cut in [
            (0.065, 0.321, 0.555, 0.094),
            (0.085, 0.293, 0.527, 0.078),
            (0.085, 0.266, 0.500, 0.064),
            (0.061, 0.239, 0.473, 0.049),
            (0.061, 0.119, 0.119, 0.070),
            (0.082, 0.098, 0.098, 0.057),
            (0.082, 0.077, 0.077, 0.045),
            (0.062, 0.067, 0.067, 0.039),
            (0.062, 0.050, 0.050, 0.029),
            (0.088, 0.041, 0.041, 0.024),
        ]
    ]
    _mitre(dst, boundary, rings[0])
    for index, (a, b) in enumerate(zip(rings, rings[1:])):
        if index != 3:
            _join(dst, a, b)
            continue
        for i in range(8):
            q = [a[i - 1], a[i], b[i], b[i - 1]]
            if i % 2:
                _face(dst, q)
                continue
            center_y = sum(p[1] for p in q) / 4
            center_z = sum(p[2] for p in q) / 4
            pocket = [(0.038, y + 0.19 * (center_y - y), t + 0.19 * (center_z - t))
                      for _, y, t in q]
            _join(dst, q, pocket)
            _face(dst, pocket)
    _face(dst, rings[-1])


def balcony_rail():
    """One continuous 180 x 1100 x 3000 mm parapet, not an open grille."""
    # The sole sits on a line instead of laying a coplanar cap over the tile.
    # The roll under the handrail gives its underside a second grazing edge.
    section = [
        (0.000, -0.550), (0.070, -0.544), (0.088, -0.525),
        (0.088, -0.460), (0.067, -0.441), (0.067, -0.419),
        (0.080, -0.407), (0.080, -0.391), (0.065, -0.375),
        (0.065, 0.329), (0.081, 0.346), (0.081, 0.370),
        (0.064, 0.386), (0.064, 0.418), (0.082, 0.438),
        (0.090, 0.462), (0.090, 0.516), (0.080, 0.536),
        (0.057, 0.550),
    ]
    front = []
    end = 1.477
    for lo, hi in [(-end, 0.0), (0.0, end)]:
        for (x, y), (u, v) in zip(section, section[1:]):
            q = [(u, v, hi), (x, y, hi), (x, y, lo), (u, v, lo)]
            if y == -0.375:
                _panel(front, q, 0.700 if lo == 0 else -0.700)
            else:
                _face(front, q)
    tris = _both(front)
    x, y = section[-1]
    for lo, hi in [(-end, 0.0), (0.0, end)]:
        _face(tris, [(-x, y, lo), (-x, y, hi), (x, y, hi), (x, y, lo)])
    # Close each stepped band independently, sharing its horizontal edges.
    # Only the buried center key reaches the wall at Z = 24 or 27.
    for sign in [-1, 1]:
        z = sign * end
        for (x, y), (u, v) in zip(section, section[1:]):
            q = [(x, y, z), (u, v, z), (-u, v, z), (-x, y, z)]
            if y == -0.375:
                for i in range(4):
                    tris.append(((0.0, 0.0, sign * 1.5), q[(i - sign) % 4], q[i]))
            else:
                _face(tris, (q if x else q[:3])[::sign])
    return tris


def balcony_post():
    """Crimson cast standard. One mesh fits both jambs and the center socket."""
    # Flared foot, double collar and domed cap with a recessed keeper.
    # The stem remains wider than the adjoining handrail at every height.
    profile = [
        (-0.596, 0.099, 0.024), (-0.581, 0.110, 0.028),
        (-0.502, 0.110, 0.028), (-0.485, 0.098, 0.025),
        (-0.443, 0.098, 0.025), (-0.427, 0.108, 0.026),
        (-0.405, 0.108, 0.026), (-0.389, 0.098, 0.023),
        (0.311, 0.098, 0.023), (0.329, 0.108, 0.026),
        (0.356, 0.108, 0.026), (0.370, 0.098, 0.023),
        (0.443, 0.098, 0.023), (0.465, 0.110, 0.027),
        (0.529, 0.110, 0.027), (0.551, 0.099, 0.033),
        (0.570, 0.077, 0.038), (0.570, 0.058, 0.034),
        (0.558, 0.049, 0.029), (0.558, 0.039, 0.023),
        (0.590, 0.039, 0.023), (0.600, 0.030, 0.018),
    ]
    # A little more depth around the tenon keeps the iron ends inside the red post.
    rings = [[(x, y, -z) for x, z in _oct(r, max(0.102, r) if y < 0.45 else r, cut)]
             for y, r, cut in profile]
    tris = []
    for i in range(8):
        tris.append(((0.0, -0.600, 0.0), rings[0][i], rings[0][i - 1]))
    for i, (a, b) in enumerate(zip(rings, rings[1:])):
        if i != 7:
            _join(tris, a, b)
            continue
        # The chamfered vertical flutes are pressed into both visible faces.
        for j in range(8):
            if j not in (0, 4):
                _face(tris, [a[j - 1], a[j], b[j], b[j - 1]])
        strip = []
        lip = [(0.109, y - 0.039, z) for y, z in _oct(0.315, 0.060, 0.039)]
        recess = [(0.094, y - 0.039, z) for y, z in _oct(0.277, 0.035, 0.022)]
        _mitre(strip, [b[7], a[7], a[0], b[0]], lip)
        _join(strip, lip, recess)
        _face(strip, recess)
        tris.extend(_both(strip))
    _face(tris, rings[-1])
    return tris

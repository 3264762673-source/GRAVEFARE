"""One closed, untextured cage for the existing Belfry switch lamp.

The origin is the centre of the original glass. Dimensions below are in
millimetres. lamp_cage() returns outward CCW triangle triples in metres.
Use the stationary metal finish, leaving the glass and its light independent.
"""

from math import cos, radians, sin


# Pair the guards at the sides of the instrument. The front and back each
# have an open 132 degree window. The denser sectors accept the guards.
_ANGLES = tuple(radians(t + half) for half in (0, 180)
                for t in (0, 12, 24, 46, 68, 90, 112, 134, 156, 168))
_GUARDS = (1, 8, 11, 18)


def _quad(a, b, c, d):
    return [(a, b, c), (a, c, d)]


def _point(radius, y, angle, offset=0.0):
    c, s = cos(angle), sin(angle)
    return (radius * c - offset * s, y, -radius * s - offset * c)


def _join(a, b, omit=()):
    tris = []
    for i in range(len(a)):
        if i not in omit:
            j = (i + 1) % len(a)
            tris.extend(_quad(a[i], a[j], b[j], b[i]))
    return tris


def _turn(tris, profile, seat):
    # The third column carries the little projecting shoulders at the four
    # rib roots. Leave their seats open so each rib continues the same skin.
    rings = [
        [_point(r + (shoulder if i in _GUARDS or i - 1 in _GUARDS else 0), y, t)
         for i, t in enumerate(_ANGLES)]
        for r, y, shoulder in profile
    ]
    for i, row in enumerate(rings):
        nxt = rings[(i + 1) % len(rings)]
        tris.extend(_join(row, nxt, _GUARDS if i == seat else ()))
    outer, inner = sorted(rings[seat:seat + 2], key=lambda row: -row[0][0])
    return [(outer[i + 1], inner[i + 1], inner[i], outer[i]) for i in _GUARDS]


def _rib(angle, y, radius, width, cut):
    w, k = width, width - cut
    return [_point(radius + dr, y, angle, side)
            for dr, side in ((w, k), (k, w), (-k, w), (-w, k),
                             (-w, -k), (-k, -w), (k, -w), (w, -k))]


def _flare(seat, octagon):
    # Fold the octagonal guard down to the four edges of its cast socket.
    tris = []
    for i in range(4):
        a, b = octagon[2 * i:2 * i + 2]
        tris.append((seat[i], b, a))
        tris.extend(_quad(seat[i - 1], seat[i], a, octagon[2 * i - 1]))
    return tris


def lamp_cage():
    """A stepped skirt, a hollow crown and four chamfered stays."""
    tris = []
    # The shoe enters the plinth by 2 mm. Its inner edge sweeps out from
    # the glass, leaving the entire stock 80 mm radius sphere untouched.
    bottom = _turn(tris, [
        (98, -82, 0), (107, -77, 0), (107, -73, 0),
        (101, -69, 0), (95, -69, 3), (95, -64, 3),
        (91, -60, 0), (71, -60, 0), (60, -66, 0), (37, -82, 0),
    ], 6)
    # A short outer roll and a second raised lip leave the top open.
    top = _turn(tris, [
        (71, 60, 0), (91, 60, 0), (96, 65, 3), (96, 71, 3),
        (90, 76, 0), (78, 76, 0), (69, 85, 4), (52, 85, 0),
    ], 0)
    for i, foot, head in zip(_GUARDS, bottom, top):
        angle = (_ANGLES[i] + _ANGLES[i + 1]) * 0.5
        sections = [
            _rib(angle, -47, 88, 8, 2.5),
            _rib(angle, -30, 92, 6, 2.0),
            _rib(angle, 30, 92, 6, 2.0),
            _rib(angle, 47, 88, 8, 2.5),
        ]
        tris.extend(_flare(foot, sections[0]))
        for a, b in zip(sections, sections[1:]):
            tris.extend(_join(a, b))
        tris.extend((a, c, b) for a, b, c in _flare(head, sections[-1]))
    return [tuple(tuple(round(v * 0.001, 7) for v in p) for p in tri) for tri in tris]

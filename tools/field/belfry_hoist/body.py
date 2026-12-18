"""Belfry lever castings. Return local metres in Godot axes, outward CCW.

Each part is a single closed skin. Face normals and the inherited triplanar
finishes are supplied by the same path as the balcony castings.
"""

from math import sqrt


def _oct(w, top, bottom, head, toe):
    return [(w, top-head), (w-head, top), (head-w, top), (-w, top-head),
            (-w, bottom+toe), (toe-w, bottom), (w-toe, bottom), (w, bottom+toe)]


def _face(out, ring):
    for a, b in zip(ring[1:], ring[2:]):
        out.append((ring[0], a, b))


def _relief(out, frame, rings):
    # The return stitches directly into the host face, including the mitres.
    for i in range(4):
        a, b = rings[0][2*i:2*i+2]
        out.append((frame[i], b, a))
        _face(out, [frame[i-1], frame[i], a, rings[0][2*i-1]])
    for outer, inner in zip(rings, rings[1:]):
        for i in range(8):
            _face(out, [outer[i-1], outer[i], inner[i], inner[i-1]])
    _face(out, rings[-1])


def _unit(a, b):
    v = tuple(x-y for x, y in zip(a, b))
    length = sqrt(sum(x*x for x in v))
    return tuple(x/length for x in v)


def _key(out, frame, normal, radius, profile):
    """A captive keeper in a machined return, aligned to its host facet."""
    center = tuple(sum(row)/4 for row in zip(*frame))
    right = _unit(frame[0], frame[1])
    up = tuple(normal[i-2]*right[i-1] - normal[i-1]*right[i-2] for i in range(3))

    def point(u, v, d):
        return tuple(c + a*u + b*v + n*d for c, a, b, n in zip(center, right, up, normal))

    rings = []
    for ratio, height in profile:
        r = radius * ratio
        rings.append([point(u, v, height) for u, v in _oct(r, r, -r, r*0.586, r*0.586)])
    _relief(out, frame, rings)


def _panel(out, frame, side):
    # Keep the iron under the slot continuous. The long lands on either side
    # of it carry the dial, while the side webs taper up into lancet ribs.
    if side == 6:
        shape = [
            (263, 397, -397, 65, 34, 231),
            (246, 381, -381, 57, 28, 247),
            (226, 361, -361, 48, 23, 247),
            (208, 344, -344, 42, 18, 224),
            (134, 333, -297, 30, 22, 224),
            (113, 322, -282, 23, 16, 241),
            (97, 310, -268, 19, 13, 241),
            (90, 303, -255, 16, 10, 232),
        ]
    elif side == 2:
        shape = [
            (259, 395, -395, 80, 48, 231),
            (232, 370, -370, 68, 38, 243),
            (210, 350, -350, 57, 29, 213),
            (108, 296, -296, 76, 53, 213),
            (83, 270, -270, 58, 40, 235),
        ]
    else:
        shape = [
            (158, 397, -397, 111, 32, 339),
            (139, 376, -376, 95, 27, 362),
            (120, 355, -355, 84, 21, 362),
            (99, 331, -331, 68, 17, 317),
            (67, 293, -280, 47, 22, 317),
            (50, 267, -245, 35, 31, 345),
            (31, 239, -208, 22, 21, 345),
            (19, 213, -172, 13, 12, 326),
        ]

    def point(u, v, d):
        if side == 6:
            return u, v, d
        if side == 2:
            return -u, v, -d
        return (d, v, -u) if side == 0 else (-d, v, u)

    rings = [[point(u, v, depth) for u, v in _oct(w, top, bottom, head, toe)]
             for w, top, bottom, head, toe, depth in shape]
    _relief(out, frame[2:] + frame[:2], rings)


def _cast(profile, housing):
    # Dimensions are millimetres to keep both joints and ledges exact.
    rings = [[(x, y, -z) for x, z in _oct(w, d, -d, cut, cut)] for y, w, d, cut in profile]
    out = []
    # The sole touches the support on its perimeter. The shallow underside
    # relief keeps the coincident bottom and top planes out of the depth buffer.
    sole = (0, profile[0][0] + 4, 0)
    for i in range(8):
        out.append((sole, rings[0][i], rings[0][i-1]))

    for a, b in zip(rings, rings[1:]):
        y = a[0][1]
        for i in range(8):
            q = [a[i-1], a[i], b[i], b[i-1]]
            if housing and y == -420 and i % 2 == 0:
                _panel(out, q, i)
            elif housing and y in (-592, 522) and i in (5, 7):
                n = (1 if i == 7 else -1) / sqrt(2)
                _key(out, q, (n, 0, abs(n)), 24 if y > 0 else 16,
                     [(1, 0), (0.80, -7), (0.64, -7), (0.55, 3), (0.42, 6)])
            elif housing and y == 625 and i in (0, 4):
                # Two flush keepers outboard of the signalling lamp.
                _key(out, q, (0, 1, 0), 61,
                     [(1, 0), (0.83, -12), (0.65, -12), (0.57, -6), (0.44, -2)])
            elif not housing and y == 125 and i % 2:
                _key(out, q, (0, 1, 0), 44,
                     [(1, 0), (0.83, -11), (0.67, -11), (0.59, -4), (0.46, -1)])
            else:
                _face(out, q)
    _face(out, rings[-1])
    return [tuple(tuple(c/1000 for c in p) for p in tri) for tri in out]


def lever_housing():
    """Folded iron hood with a flat 224 mm front return for the lamp."""
    return _cast([
        (-625, 342, 216, 48), (-611, 366, 235, 54),
        (-592, 375, 246, 60), (-552, 375, 246, 60),
        (-537, 362, 235, 56), (-522, 348, 225, 52),
        (-485, 348, 225, 52), (-468, 361, 237, 56),
        (-447, 361, 237, 56), (-420, 339, 231, 54),
        (420, 339, 231, 54), (439, 355, 238, 56),
        (466, 355, 238, 56), (481, 344, 229, 54),
        (501, 344, 229, 54), (522, 375, 250, 68),
        (585, 375, 250, 68), (603, 365, 244, 61),
        (625, 342, 224, 53), (625, 159, 190, 52),
    ], True)


def lever_plinth():
    """Dressed stepped plinth with four sunken keys on the corner landings."""
    return _cast([
        (-125, 510, 410, 88), (-115, 533, 433, 99),
        (-96, 550, 450, 110), (-60, 550, 450, 110),
        (-45, 534, 434, 104), (-37, 515, 415, 94),
        (-25, 510, 410, 90), (29, 510, 410, 90),
        (44, 523, 423, 96), (57, 543, 443, 106),
        (86, 543, 443, 106), (104, 531, 431, 101),
        (125, 506, 406, 90), (125, 375, 254, 90),
    ], False)

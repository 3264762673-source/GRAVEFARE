"""Offline hard-surface tools for the Field gauntlet.

Coordinates here are (right, up, forward) in thousandths of one Godot
unit. Only the writer changes the sign of forward. Cross sections wind
counterclockwise when seen from their positive face, before Godot indexing.
The index, normals and paint live in one surface per independently moving
piece. Tiny features can be omitted when welding a whole rack prop.
"""

from __future__ import annotations

import math
import struct
from contextlib import contextmanager
from math import cos, pi, sin

from line_fittings import FORMAT, cross, octahedral, packet, sub, unit

# Authored sRGB, response family. The same families drive the shader.
DARK = ("171b20", 1)
IRON = ("343e49", 1)
SLATE = ("4e6170", 1)
STEEL = ("8c969b", 1)
NICKEL = ("b9b8ac", 1)
BRASS = ("c6904a", 2)
GOLD = ("e1b36a", 2)
COPPER = ("a55a3c", 2)
TEAL = ("176066", 3)
OIL = ("274951", 3)
BLUE = ("1d446b", 3)
OXIDE = ("9e3830", 3)
CREAM = ("d6c9a9", 3)
OCHRE = ("d18a2e", 3)
MOSS = ("606e48", 3)
WALNUT = ("773922", 4)
CHERRY = ("99442a", 4)
LEATHER = ("643c2c", 5)
RUBBER = ("262526", 5)
LUMEN = ("69e0d4", 6)
COAL = ("ff7632", 6)
ENAMEL = ("ffffff", 7)
VOID = ("100f12", 8)

# Pixel centres and half extents of the nine original railway badges.
PLATES = (
    (207, 210, 184, 184), (626, 209, 184, 184), (1041, 208, 183, 183),
    (208, 615, 186, 178), (626, 614, 187, 178), (1043, 614, 186, 178),
    (208, 1025, 186, 187), (626, 1025, 186, 187), (1043, 1025, 186, 187),
)


def outline(w, h, corner):
    a, b = w * .5, h * .5
    assert min(a, b) > 0
    e = min(corner, .86 * min(a, b))
    if not e:
        return [(-a, -b), (a, -b), (a, b), (-a, b)]
    return [(-a + e, -b), (a - e, -b), (a, -b + e), (a, b - e),
            (a - e, b), (-a + e, b), (-a, b - e), (-a, -b + e)]


def circle(n, phase=0):
    return [(cos(2*pi*i/n + phase), sin(2*pi*i/n + phase)) for i in range(n)]


def inset(poly, d):
    """Intersect adjacent inward-offset lines to cut a true bevel."""
    offsets = []
    for i, (x, y) in enumerate(poly):
        a, b = poly[i - 1]
        c, e = poly[(i + 1) % len(poly)]
        m, n = math.hypot(x-a, y-b), math.hypot(c-x, e-y)
        u, v, s, t = (b-y)/m, (x-a)/m, (y-e)/n, (c-x)/n
        k = d / (1 + u*s + v*t)
        offsets.append((x + (u+s)*k, y + (v+t)*k))
    return offsets


def ccw(poly):
    area = sum(poly[i-1][0]*y - x*poly[i-1][1] for i, (x, y) in enumerate(poly))
    assert abs(area) > 1e-4
    return poly if area > 0 else poly[::-1]


def triangulate(poly):
    """Ear clipping for side cheek plates with a thumb or saddle cut."""
    def orient(a, b, c):
        return (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])
    ids = list(range(len(poly)))
    while len(ids) > 3:
        for i, mid in enumerate(ids):
            tri = ids[i-1], mid, ids[(i+1) % len(ids)]
            a, b, c = (poly[j] for j in tri)
            if orient(a, b, c) < .0001:
                continue
            if any(min(orient(a, b, p), orient(b, c, p), orient(c, a, p)) >= -.0001
                   for j in ids if j not in tri for p in [poly[j]]):
                continue
            ids.pop(i)
            yield tri
            break
        else:
            raise ValueError(f"Self-crossing or collapsed profile: {poly}")
    yield ids


def xyz(v):
    return v[0]*.001, v[1]*.001, -v[2]*.001


def vector(v):
    return "Vector3(%s)" % ", ".join(f"{x:.7g}" for x in xyz(v))


def depth(x, y, s, axis):
    """Return coordinates in the positive face's drawing plane and depth."""
    if axis == "port":
        return -s, y, -x
    if axis == "right":
        return s, y, x
    if axis == "top":
        return x, s, y
    return x, y, -s


def point(u, v, d, axis):
    if axis == "port":
        return -d, v, -u
    if axis == "right":
        return d, v, u
    if axis == "top":
        return u, d, v
    return u, v, -d


class Part:
    def __init__(self, pivot=(0, 0, 0), parent="."):
        self.pivot = pivot
        self.parent = parent
        self.faces = []
        self.small = False

    @contextmanager
    def closeup(self):
        saved = self.small
        self.small = True
        try:
            yield
        finally:
            self.small = saved

    def face(self, vertices, mat, wear=.27, shade=1., uv=None):
        self.faces.append((vertices, mat, wear, shade, uv, self.small))

    def join(self, back, front, mat, wear=.28, shade=1.):
        assert len(back) == len(front)
        for i in range(len(front)):
            self.face([back[i-1], back[i], front[i], front[i-1]], mat, wear, shade)

    def loft(self, rows, mat, *, rim=None, caps=True):
        # A row is a closed ring of vertices. Alternate finishes along
        # the sweep by passing a list of interval materials.
        for i, (a, b) in enumerate(zip(rows, rows[1:])):
            edge = rim is not None and i in (0, len(rows)-2)
            m = mat[i] if isinstance(mat, list) else mat
            self.join(a, b, rim if edge else m, .89 if edge else .36)
        if caps:
            for k in (0, -1):
                self.face(rows[k] if k else rows[k][::-1],
                          mat[k] if isinstance(mat, list) else mat, .43)

    def span(self, rows, mat, *, rim=None, vertical=False, x=0, roll=0):
        """Loft (station, centre, width, height, corner) from rear to nose
        or from sole to crown. Variable sections allow curved furniture."""
        out = []
        for d, m, w, h, c in rows:
            ring = []
            for u, v in outline(w, h, c):
                a, b = u*cos(roll)-v*sin(roll), u*sin(roll)+v*cos(roll)
                ring.append((x+a, d, m+b) if vertical else (x+a, m+b, d))
            out.append(ring)
        if not vertical:
            out.reverse()
            if isinstance(mat, list):
                mat = mat[::-1]
        self.loft(out, mat, rim=rim)

    def block(self, x, y, s, width, height, length, mat, clip=2, lip=0, rim=None, roll=0):
        d = length/2
        rows = [(s-d+lip, y, width, height, clip), (s+d-lip, y, width, height, clip)]
        if lip:
            assert lip < min(d, width/2, height/2)
            rows.insert(0, (s-d, y, width-2*lip, height-2*lip, clip))
            rows.append((s+d, y, width-2*lip, height-2*lip, clip))
        self.span(rows, mat, rim=(rim or mat) if lip else None, x=x, roll=roll)

    def cheek(self, x, width, poly, mat, bevel=0, rim=None):
        """Symmetric bevels on the outside faces of a moulded side plate."""
        poly = ccw(poly)
        inner = inset(poly, bevel) if bevel else poly
        assert width > 2*bevel
        a, b = x-width/2, x+width/2
        def loop(side, p):
            return [(side, y, s) for s, y in p]
        left, right = loop(a, inner), loop(b, inner)
        if bevel:
            self.join(left, loop(a+bevel, poly), rim or mat, .96)
            self.join(loop(b-bevel, poly), right, rim or mat, .96)
        self.join(loop(a+bevel, poly), loop(b-bevel, poly), mat, .39)
        for ids in triangulate(inner):
            self.face([right[i] for i in ids], mat)
            self.face([left[i] for i in reversed(ids)], mat)

    def trim(self, x, width, line, thick, mat):
        """Profile sweep, often around an open hand guard or along a rib."""
        left, right = [], []
        for i, (s, y) in enumerate(line):
            a, b = line[max(0, i-1)]
            c, d = line[min(len(line)-1, i+1)]
            k = thick*.5 / math.hypot(c-a, d-b)
            left.append((s+(b-d)*k, y+(c-a)*k))
            right.append((s-(b-d)*k, y-(c-a)*k))
        self.cheek(x, width, left + right[::-1], mat)

    def tube(self, x, y, steps, mat, n=12, hole=0, phase=0, flutes=0):
        """Profile in forward order, optionally hollow all the way through."""
        ring = circle(n, phase)
        def loop(s, radius, outer=True):
            return [(x + u*r, y + v*r, s) for i, (u, v) in enumerate(ring)
                    for r in [radius - (flutes if outer and i % 2 else 0)]]
        rows = [loop(s, r) for s, r in reversed(steps)]
        self.loft(rows, mat[::-1] if isinstance(mat, list) else mat, caps=not (hole or flutes))
        if flutes and not hole:
            for k, row in ((0, rows[-1]), (-1, rows[0][::-1])):
                finish = mat[k] if isinstance(mat, list) else mat
                for i, q in enumerate(row):
                    self.face([(x, y, steps[k][0]), row[i-1], q], finish, .41)
        if hole:
            assert min(r for _, r in steps) - flutes > hole
            a, b = loop(steps[-1][0], hole, False), loop(steps[0][0], hole, False)
            self.join(a, rows[0], mat[-1] if isinstance(mat, list) else mat, .95)
            self.join(rows[-1], b, mat[0] if isinstance(mat, list) else mat, .87)
            self.join(b, a, DARK, .03, .45)

    def ring(self, x, y, s, length, radius, mat, n=12, hole=0):
        lip = min(2.4, length*.24, (radius-hole)*.41)
        self.tube(x, y, [(s-length/2, radius-lip), (s-length/2+lip, radius),
                         (s+length/2-lip, radius), (s+length/2, radius-lip)],
                  mat, n, hole, pi/n)

    def stud(self, x, y, s, r=4, axis="port", mat=NICKEL, n=6, slot=True):
        u, v, d = depth(x, y, s, axis)
        def loop(k, h):
            return [point(u+a*r*k, v+b*r*k, d+h*r, axis) for a, b in circle(n, pi/n)]
        with self.closeup():
            root, rim, top = loop(1.26, -.28), loop(1.21, .13), loop(.84, .41)
            self.join(root, rim, DARK, .07)
            self.join(rim, top, mat, .83)
            self.face(top, mat, .52)
            if slot:
                self.face([point(u+a*r, v+(b+.48*a)*r, d+.43*r, axis)
                           for a, b in outline(1.25, .25, 0)], DARK, .09)

    def badge(self, index, x, y, s, w, h=None, axis="rear", rim=BRASS, cant=0):
        """Frame a region of the original atlas with a real raised bezel."""
        u, v, d = depth(x, y, s, axis)
        h = h or w
        r = min(w, h)
        shape = circle(24) if index < 3 else outline(2, 2, .17)
        def loop(scale, offset):
            a = cos(cant)
            b = sin(cant)
            return [point(u+(i*w*a-j*h*b)*.5*scale, v+(i*w*b+j*h*a)*.5*scale,
                          d+offset*r, axis) for i, j in shape]
        base, lip = loop(1.12, -.076), loop(1.12, .025)
        peak, centre = loop(1.045, .066), loop(1., .049)
        self.join(base, lip, IRON, .17)
        self.join(lip, peak, rim, .92)
        self.join(peak, centre, rim, .54, .79)
        a, b, c, e = PLATES[index]
        uv = [((a+c*i)/1254., (b-e*j)/1254.) for i, j in shape]
        self.face(centre, ENAMEL, .12, 1., uv)


def surface(faces, pivot=(0, 0, 0)):
    """Encode immutable ArrayMesh v2. COLOR.a is baked cavity light,
    UV is plating projection or decal, UV2 is response and contact wear."""
    positions = []
    attributes, bases, indices = bytearray(), bytearray(), []
    cache = {}

    def polygon(points, mat, wear, shade, uv):
        tangent = unit(sub(points[1], points[0]))
        normal = unit(cross(tangent, sub(points[-1], points[0])))
        if len(points) == 4 and abs(sum(a*b for a, b in zip(normal, sub(points[2], points[0])))) > .000002:
            for ids in ((0, 1, 2), (2, 3, 0)):
                polygon([points[k] for k in ids], mat, wear, shade, None)
            return
        if uv is None:
            nx, ny, nz = map(abs, normal)
            if ny > max(nx, nz):
                uv = [(-s, x + .31) for x, y, s in points]
            elif nx > nz:
                uv = [(-s, y + (.68 if normal[0] > 0 else 0)) for x, y, s in points]
            else:
                uv = [(x+.51, y+.14) for x, y, s in points]
        color, family = mat
        color = bytes.fromhex(color) + bytes([round(shade*255)])
        tx, ty = octahedral(tangent)
        basis = struct.pack("<HHHH", *octahedral(normal), tx, 32768+ty//2)
        ids = []
        for p, (u, v) in zip(points, uv):
            attribute = color + struct.pack("<4f", u, v, family, wear)
            key = (p, attribute, basis)
            if key not in cache:
                cache[key] = len(positions)
                positions.append(p)
                bases.extend(basis)
                attributes.extend(attribute)
            ids.append(cache[key])
        for i in range(1, len(ids)-1):
            test = unit(cross(sub(points[i], points[0]), sub(points[i+1], points[0])))
            if sum(a*b for a, b in zip(normal, test)) < .985:
                raise ValueError(f"Folded polygon {points}")
            indices.extend((ids[0], ids[i+1], ids[i]))

    for vertices, paint, exposure, cavity, uv, _ in faces:
        polygon([xyz(sub(p, pivot)) for p in vertices], paint, exposure, cavity, uv)
    assert 0 < len(positions) < 65535 and max(indices) < len(positions)
    assert len(positions)*20 == len(attributes)
    points = b"".join(struct.pack("<3f", *p) for p in positions)
    index_bytes = struct.pack(f"<{len(indices)}H", *indices)
    ranges = [(min(axis)-.001, max(axis)+.001) for axis in zip(*positions)]
    box = ", ".join(f"{value:.6f}" for value in
                    [a for a, b in ranges] + [b-a for a, b in ranges])
    data = f'''[gd_resource type="ArrayMesh" format=4]

[resource]
_surfaces = [{{
"aabb": AABB({box}),
"attribute_data": PackedByteArray("{packet(attributes)}"),
"format": {FORMAT | 8 | 32},
"index_count": {len(indices)},
"index_data": PackedByteArray("{packet(index_bytes)}"),
"primitive": 3,
"uv_scale": Vector4(0, 0, 0, 0),
"vertex_count": {len(positions)},
"vertex_data": PackedByteArray("{packet(points+bases)}")
}}]
'''
    return data, len(indices)//3


class Exhibit(Part):
    """One silhouette for each rotating world pickup. Keep the actual outline
    and bores, omit camera-scale machining, recesses and embossed screws."""

    def stud(self, *args, **kwargs):
        pass

    def tube(self, x, y, steps, mat, n=12, hole=0, phase=0, flutes=0):
        sides = min(n, 10 if steps[0][1] > 40 else 8)
        super().tube(x, y, steps, mat, sides, hole, phase)

    def ring(self, x, y, s, length, radius, mat, n=12, hole=0):
        self.tube(x, y, [(s-length/2, radius), (s+length/2, radius)], mat, n, hole, pi/n)

    def block(self, x, y, s, width, height, length, mat, clip=2, lip=0, rim=None, roll=0):
        if max(width, height, length) < 6:
            return
        super().block(x, y, s, width, height, length, mat,
                      clip if min(width, height) >= 22 else 0, roll=roll)

    def cheek(self, x, width, poly, mat, bevel=0, rim=None):
        super().cheek(x, width, poly, mat)

    def badge(self, index, x, y, s, w, h=None, axis="rear", rim=BRASS, cant=0):
        if w >= 24:
            super().badge(index, x, y, s, w, h, axis, rim, cant)

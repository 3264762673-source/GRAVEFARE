"""Pure Python checks for the two bridge stones. Run with python3 -B check_span.py."""

from collections import Counter, defaultdict
from math import gcd, hypot, isfinite, sqrt
from span import span_parapet, span_post

if not __debug__:
    raise RuntimeError("Geometry checks require Python assertions")



def minus(a, b):
    return tuple(x - y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    l, m, n = b
    return y*n - z*m, z*l - x*n, x*m - y*l


def dot(a, b):
    return sum(x*y for x, y in zip(a, b))


def connected(graph, start):
    seen = set()
    pending = [start]
    while pending:
        v = pending.pop()
        if v not in seen:
            seen.add(v)
            pending.extend(graph[v])
    return len(seen) == len(graph)


def surface(tris, low, high, pillar):
    points = {p for tri in tris for p in tri}
    assert tuple(map(min, zip(*points))) == low
    assert tuple(map(max, zip(*points))) == high
    assert all(isfinite(q) for p in points for q in p)
    assert len({frozenset(t) for t in tris}) == len(tris)
    edges = Counter()
    links = defaultdict(lambda: defaultdict(set))
    volume = 0.0
    smallest = float("inf")
    for a, b, c in tris:
        n = cross(minus(b, a), minus(c, a))
        smallest = min(smallest, sqrt(dot(n, n)) / 2)
        volume += dot(a, n) / 6
        for x, y, z in ((a, b, c), (b, c, a), (c, a, b)):
            edges[x, y] += 1
            links[x][y].add(z)
            links[x][z].add(y)
        # Check every face's outward sense, including all cut surfaces.
        if pillar:
            if a[1] == b[1] == c[1]:
                assert n[1] * a[1] > 0
            else:
                assert n[0] * (a[0] + b[0] + c[0]) + n[2] * (a[2] + b[2] + c[2]) > 0
        elif a[0] == b[0] == c[0]:
            assert n[0] * a[0] > 0
        elif a[2] * b[2] > 0 and a[2] * c[2] > 0:
            assert n[2] * a[2] > 0
        else:
            assert n[1] * a[1] > 0
    assert smallest > 1e-5
    assert all(edges[u, v] == edges[v, u] == 1 for u, v in edges)
    assert len(points) - len(edges) // 2 + len(tris) == 2
    assert connected(links, next(iter(points)))
    # A single cycle around each vertex rules out pinched joins.
    for graph in links.values():
        assert all(len(g) == 2 for g in graph.values())
        assert connected(graph, next(iter(graph)))
    box = minus(high, low)
    fill = volume / (box[0] * box[1] * box[2])
    assert 0.72 < fill < 1.0
    print(f"vertices={len(points)} triangles={len(tris)} min_area={smallest:.7f}m2 fill={fill:.3f}")


def bounds_by_plane(mesh, x, y, turn):
    """Canonical integer planes and X ranges, after placement on the nave."""
    planes = defaultdict(list)
    for tri in mesh:
        pts = [(turn*u + x, v + y, turn*w) for u, v, w in tri]
        a, b, c = [tuple(round(q * 10**7) for q in p) for p in pts]
        n = cross(minus(b, a), minus(c, a))
        sign = 1 if next(v for v in n if v) > 0 else -1
        h = tuple(v // (sign * gcd(*n)) for v in n)
        planes[h, dot(h, a)].extend(p[0] for p in pts)
    return planes


def joint(wall, post):
    for turn in (1, -1):
        # Left and right local placements relative to the passage centre.
        panels = bounds_by_plane(wall, -6.75*turn, 0.525, turn)
        piers = bounds_by_plane(post, -1.8*turn, 0.8, 1)
        for key in panels.keys() & piers.keys():
            lo, hi = panels[key], piers[key]
            assert max(lo) < min(hi) or max(hi) < min(lo), key
    # The end fits inside a conservative rectangular core of the pier.
    joint_end = [p for tri in wall for p in tri if p[0] == 4.8]
    assert all(abs(x-4.95) < 0.151 and abs(z) <= 0.2 and 0.013 < y+0.525 < 1.06
               for x, y, z in joint_end)
    for tri in post:
        if all(abs(p[1]) == 0.8 for p in tri):
            continue
        assert any(min(s*p[k] for p in tri) > extent
                   for k, extent in ((0, 0.151), (2, 0.2)) for s in (-1, 1))


def truss(wall):
    # Verify that the blind fans stop short of the projected ironwork.
    margin = 1.0
    count = 0
    for x, y, z in set(p for t in wall for p in t):
        if not (-4.036 < x < 4.279 and 0.2071 < y+0.525 < 0.6379):
            continue
        u = (4.279 - x) % 1.663
        assert min(u, 1.663-u) > 0.073
        d = abs(1.628*(y+0.525-0.163) - 0.546*u) / hypot(1.628, 0.546)
        margin = min(margin, d - 0.039)
        count += 1
    assert count == 240 and margin > 0.012
    print(f"brace_clearance={1000 * margin:.1f}mm")


if __name__ == "__main__":
    wall, post = span_parapet(), span_post()
    surface(wall, (-5.25, -0.525, -0.2), (4.8, 0.525, 0.2), False)
    surface(post, (-0.3, -0.8, -0.3), (0.3, 0.8, 0.3), True)
    joint(wall, post)
    truss(wall)
    pair = len(wall) + len(post)
    assert pair <= 1300
    print(f"IRON_SPAN_RESULT pair={pair} placed={4*pair} failures=0")

"""Bake five staggered mail-sack walls on inherited sandbag cover.

    python3 -B tools/field/mail_sacks.py
    python3 -B tools/field/mail_sacks.py --preview
    python3 -B tools/field/mail_sacks.py --mount
    python3 -B tools/field/mail_sacks.py --check

One surface per bank. The original stop, staging, rotation and material
textures belong to the base maps. Only the derived visual resource changes.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin, tanh
import re
import struct

if __package__:
    from .yard_crate import (
        LAYOUTS,
        ROOT,
        Foundry,
        bind_cover,
        cross,
        inherited,
        normal,
        packet,
        scenes,
        sub,
        unit,
    )
else:
    from yard_crate import (
        LAYOUTS,
        ROOT,
        Foundry,
        bind_cover,
        cross,
        inherited,
        normal,
        packet,
        scenes,
        sub,
        unit,
    )


BANKS = (
    (0, "Platforms", "HighSand", "High", (0.8, 0.7, 4.0), 5),
    (0, "Cover", "Sand_s2a", "Rail", (4.0, 0.9, 0.8), 5),
    (0, "Cover", "Sand_s2b", "Fork", (3.0, 0.9, 0.8), 4),
    (1, "Cover", "SandbagsLever", "Gate", (4.5, 1.0, 1.0), 5),
    (1, "Cover", "SandbagsEast", "East", (1.0, 1.0, 4.5), 5),
)
# Each section lists the distance along the bag, loft and breadth.
# Bags have pressed heels, a sag across the middle and gathered necks.
CLOTH = (
    ((0.0, 0.73, 0.79), (0.14, 0.987, 0.98), (0.84, 0.99, 0.98), (1.0, 0.72, 0.74)),
    ((0.0, 0.671, 0.712), (0.151, 1.0, 1.0), (0.849, 1.0, 1.0), (1.0, 0.634, 0.69)),
    (
        (0.0, 0.39, 0.65),
        (0.067, 0.901, 0.92),
        (0.231, 1.0, 1.0),
        (0.515, 0.984, 1.018),
        (0.776, 1.0, 0.99),
        (0.934, 0.836, 0.823),
        (1.0, 0.313, 0.56),
    ),
)
MOUTH = ((0.873, 0.916, 0.941), (0.935, 0.417, 0.292), (0.956, 0.319, 0.228), (1.0, 0.474, 0.39))


def squeeze(v):
    """A rounded rectangle keeps broad faces on a compressed parcel."""
    return (abs(v) ** 0.426) * (1.0 if v >= 0 else -1.0)


def bisect(a, b, c):
    before = unit(sub(b, a))
    after = unit(sub(c, b))
    return tuple(u + v for u, v in zip(before, after))


def sew(m, rows, uv, ends=True):
    n = len(rows[0])
    prev = []
    for i, row in enumerate(rows):
        lo = rows[max(i - 1, 0)]
        hi = rows[min(i + 1, len(rows) - 1)]
        section = []
        for j, point in enumerate(row):
            along = bisect(lo[j], point, hi[j]) if 0 < i < len(rows) - 1 else sub(hi[j], lo[j])
            around = bisect(row[j - 1], point, row[(j + 1) % n])
            nx = unit(cross(around, along))
            section.append(m.smooth(point, nx, *uv[i][j]))
        if prev:
            m.join(prev, section)
        prev = section
    if ends:
        for end, sign in ((0, -1), (-1, 1)):
            # Separate the cut face from the curved cloth at its gathered hem.
            ring = [m.smooth(pt, (sign, 0, 0), *uv[end][k]) for k, pt in enumerate(rows[end])]
            m.cap(ring if sign == 1 else ring[::-1])


def bag(m, origin, length, height, depth, run, code, turned, neck, grade):
    # Fit every point to the inherited half-extents, including gathered ears.
    m.mount(origin, run + (pi if turned else 0.0))
    weave = 2 + code % 17
    phase = code * 1.651
    contour = CLOTH[grade]
    if neck and grade == 2:
        contour = contour[:5] + MOUTH
    count = (6, 6, 10)[grade]
    rows, coords = [], []
    for at, h, w in contour:
        section, uv = [], []
        for j in range(count):
            a = (j + 0.5) * 2 * pi / count
            c, s = squeeze(cos(a)), squeeze(sin(a))
            fold = 0.038 * sin(3 * a + phase + at * 4.2) + 0.019 * cos(6 * a + phase - at * 7.3)
            fall = sin(phase + at * 4.92)
            x = (at - 0.5) * length
            y = height * (0.565 * h * c * (1 + fold) + 0.022 * fall + 0.027 * s * sin(at * 2 + phase))
            z = depth * (0.544 * w * s * (1 + fold * 0.75) + 0.021 * fall)
            section.append((x, y, z))
            uv.append((weave + 0.04 + at * 0.92, 0.5 + c * 0.44))
        rows.append(section)
        coords.append(uv)
    sew(m, rows, coords)
    if neck and grade == 2:
        # Two waxed strands cinch each exposed end below the flared cloth.
        sections, coords = [], []
        for x, r in ((0.927, 0.44), (0.933, 0.498), (0.945, 0.414), (0.954, 0.452), (0.962, 0.39)):
            section, uv = [], []
            for j in range(6):
                a = j * pi / 3
                fall = sin(phase + x * 4.92)
                y = height * (r * 0.603 * cos(a) + 0.022 * fall)
                z = depth * (r * 0.397 * sin(a) + 0.021 * fall)
                section.append(((x - 0.5) * length, y, z))
                uv.append((1.0 + (x - 0.92) * 16.0, 0.5 + 0.32 * cos(a)))
            sections.append(section)
            coords.append(uv)
        sew(m, sections, coords, False)


def press(v, extent, band):
    edge = extent * 0.5 - band
    if abs(v) <= edge:
        return v
    return (1 if v >= 0 else -1) * (edge + band * tanh((abs(v) - edge) / band))


def wall(bank, grade):
    _, _, _, _, dims, pieces = bank
    length, high, width = max(dims[::2]), dims[1], min(dims[::2])
    run = 0 if dims[0] > dims[2] else -pi / 2
    m = Foundry()
    m.mount((0, 0, 0), run)
    # A dark inner course prevents openings between the overlapping bags.
    m.plate(0, 0, 0, length - 0.53, high * 0.54, width * 0.16, 0)
    for row in range(4):
        if grade == 0:
            bag(
                m,
                (0, (row - 1.5) * high / 4, 0),
                length,
                high / 4,
                width,
                run,
                row * 7,
                False,
                False,
                grade,
            )
            continue
        for lane in range(2):
            slot = length / pieces
            # Offset each bed joint by half a bag in both directions.
            stagger = (row + lane) % 2
            bounds = [-length * 0.5]
            for j in range(1, pieces + stagger):
                shift = 0.052 * sin(2.18 * j + row + lane * 1.3)
                bounds.append(-length * 0.5 + slot * (j - 0.5 * stagger + shift))
            bounds.append(length * 0.5)
            for j, (lo, hi) in enumerate(zip(bounds, bounds[1:])):
                end = j == len(bounds) - 2
                # The flat ears tuck below the opposite seam. The outside
                # hems keep their original position along both end caps.
                if j > 0:
                    lo -= slot * 0.03
                if not end:
                    hi += slot * 0.03
                code = row * 31 + lane * 9 + j * 13 + pieces
                m.mount((0, 0, 0), run)
                origin = m.world(((lo + hi) * 0.5, (row - 1.5) * high / 4, (lane - 0.5) * width / 2))
                bag(
                    m,
                    origin,
                    hi - lo,
                    high / 4,
                    width / 2,
                    run,
                    code,
                    j == 0 or (not end and code % 2 == 0),
                    j == 0 or end,
                    grade,
                )
    # Press bottom and outer cheeks flush to the cover, without changing
    # any transform of the owning MeshInstance3D or its physical stop.
    limits = (0.007, high * 0.018, width * 0.047) if run == 0 else (width * 0.047, high * 0.018, 0.007)
    m.points = [
        tuple(
            -high * 0.5 if axis == 1 and v < -high * 0.5 else press(v, extent, band)
            for axis, (v, extent, band) in enumerate(zip(pt, dims, limits))
        )
        for pt in m.points
    ]
    return m


def examine(m, grade):
    tri = len(m.indices) // 3
    if not 0 < tri <= (270, 2400, 8000)[grade]:
        raise ValueError(f"Unexpected density in grade {grade}: {tri}")
    nv = [normal(pair) for pair in struct.iter_unpack("<HH4x", m.bases)]
    for j in range(0, len(m.indices), 3):
        a, b, c = m.indices[j : j + 3]
        d = unit(cross(sub(m.points[c], m.points[a]), sub(m.points[b], m.points[a])))
        for i in (a, b, c):
            weight = sum(x * y for x, y in zip(d, nv[i]))
            if weight < 0.2:
                raise ValueError(f"Flipped face {j // 3} of {tri} at {m.points[i]}: {weight}")
    return tri


def pack(bank):
    levels = [wall(bank, i) for i in (2, 1, 0)]
    counts = [examine(m, i) for i, m in zip((2, 1, 0), levels)]
    mesh = levels[0]
    lod = []
    for length, other in zip((0.0195, 0.067), levels[1:]):
        offset = len(mesh.points)
        mesh.points.extend(other.points)
        mesh.bases += other.bases
        mesh.attributes += other.attributes
        blob = packet(struct.pack(f"<{len(other.indices)}H", *(i + offset for i in other.indices)))
        lod.append(f'{length}, PackedByteArray("{blob}")')
    text = mesh.text().replace('"primitive": 3', '"lods": [' + ", ".join(lod) + '],\n"primitive": 3')
    bounds = ", ".join(f"{v:.6f}" for v in [-x / 2 for x in bank[4]] + list(bank[4]))
    text = re.sub(r"AABB\([^)]+\)", f"AABB({bounds})", text, count=1)
    return text.encode("ascii"), counts


def bake(check):
    total = 0
    for bank in BANKS:
        body, counts = pack(bank)
        total += len(body)
        target = ROOT / f"MailSacks{bank[3]}.tres"
        if not target.exists() or target.read_bytes() != body:
            if check:
                raise SystemExit(f"Rebuild {target.name}")
            target.write_bytes(body)
        print(bank[3], counts, len(body))
    if total > 1570000:
        raise ValueError(f"Bank resources exceed 1.57 MB: {total}")
    print(f"MAIL_SACKS_BAKE_RESULT walls={len(BANKS)} bytes={total} failures=0")


def mount(layout, original):
    entries = []
    wanted = [("Material", "MailSacks", "61_sack")]
    for i, (index, group, name, slug, size, _) in enumerate(BANKS, 62):
        if layout != LAYOUTS[index]:
            continue
        model = "MailSacks" + slug
        item = (layout[0], layout[1], group, {name: size})
        for j, key, branch, _ in inherited(item):
            entries.append((j, key, branch, model))
        wanted.append(("ArrayMesh", model, f"{i}_sack_{slug.lower()}"))
    return bind_cover(layout, original, entries, wanted)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    mode = p.add_mutually_exclusive_group()
    for name in ("preview", "mount", "check"):
        mode.add_argument("--" + name, action="store_true")
    a = p.parse_args()
    bake(a.check or a.preview or a.mount)
    if a.preview or a.mount or a.check:
        scenes(a.preview, a.mount, mount, "MAIL_SACKS", len(BANKS))

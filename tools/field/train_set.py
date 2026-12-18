"""Build original train and vault meshes with per-face copper patina and motion tags.

Run with NumPy in the project root, then run train_set_mesh.gd in Godot.
"""

from math import cos, sin, pi
from pathlib import Path
import random
import struct
import numpy as np
from train_cab import cabin

out = Path("tmp/answer/set")
out.mkdir(exist_ok=True, parents=True)
rng = random.Random(81)
steel = "243344"
iron = "102032"
coal = "09111b"
slate = "415269"
brass = "cf9252"
gold = "f7c874"
rust = "764435"
teal = "255064"
ice = "66d4df"
ember = "f79e37"
lamp = "ffe594"
glass = "ffba58"
v = np.array
verts = []
indices = []
axle = None


def face(points, color, mode=0, *, skin=False):
    a, b, c = map(v, points[:3])
    normal = np.cross(b - a, c - a)
    normal = normal / np.linalg.norm(normal)
    rgb = [int(color[i : i + 2], 16) / 255 for i in (0, 2, 4)]
    idx = len(verts)
    for p in points:
        verts.append((*p, *normal, *rgb, 10 if axle is not None else mode, p[1] if skin else (axle or 0)))
    for i in range(2, len(points)):
        indices.extend((idx, idx + i, idx + i - 1))


def soften_cab(raw):
    # Keep normal groups separate across the jaw, glass and cloth. Reject
    # steep neighbours so lapel edges and the nose crease stay sharp.
    groups = {}
    tags = raw[:, 9]
    skin = (tags >= 11) & (raw[:, 10] > 3.0)
    for i in np.flatnonzero(skin | (tags == 11.25) | (tags == 7)):
        key = (*raw[i, :3], raw[i, 9])
        groups.setdefault(key, []).append(i)
    for row in groups.values():
        normals = raw[row, 3:6]
        affinity = np.clip((normals @ normals.T - 0.45) / 0.4, 0, 1)
        smooth = affinity @ normals
        raw[row, 3:6] = smooth / np.linalg.norm(smooth, axis=1, keepdims=True)


def save(name):
    with (out / (name + ".meshbin")).open("wb") as f:
        f.write(struct.pack("<II", len(verts), len(indices)))
        raw = np.asarray(verts, dtype="<f4")
        if name == "Coach":
            soften_cab(raw)
        assert np.isfinite(raw).all()
        raw.tofile(f)
        np.asarray(indices, dtype="<i4").tofile(f)
    print(name, len(verts), len(indices) // 3)
    verts.clear()
    indices.clear()


def bridge(front, back, color, mode=0, ends=True):
    if ends:
        face(front, color, mode)
        face(back[::-1], color, mode)
    for i in range(len(front)):
        face([front[i - 1], back[i - 1], back[i], front[i]], color, mode)


def hull(z0, z1, xy, color, mode=0):
    bridge([(x, y, z1) for x, y in xy], [(x, y, z0) for x, y in xy], color, mode)


def box(x, y, z, w, h, d, color, mode=0):
    hull(
        z - d / 2,
        z + d / 2,
        [
            (x - w / 2, y - h / 2),
            (x + w / 2, y - h / 2),
            (x + w / 2, y + h / 2),
            (x - w / 2, y + h / 2),
        ],
        color,
        mode,
    )


def bar(a, b, r, color, mode=0, n=6):
    a, b = v(a), v(b)
    normal = b - a
    normal = normal / np.linalg.norm(normal)
    u = np.cross(normal, (1, 0, 0) if abs(normal[0]) < 0.8 else (0, 1, 0))
    u /= np.linalg.norm(u)
    w = np.cross(normal, u)
    pts = [
        (u * cos(i * 2 * pi / n + pi / n) + w * sin(i * 2 * pi / n + pi / n)) * r
        for i in range(n)
    ]
    bridge([b + p for p in pts], [a + p for p in pts], color, mode)


def badge(z, y, width):
    # Echo the angular wing and central clock dial of the player's breastplate.
    def diamond(radius, color, dz):
        pts = [
            (0, y - radius),
            (radius * 0.71, y),
            (0, y + radius),
            (-radius * 0.71, y),
        ]
        base = [(px, py, z + dz - 0.04) for px, py in pts]
        cap = [(px * 0.89, y + (py - y) * 0.89, z + dz + 0.013) for px, py in pts]
        face(base[::-1], iron)
        bridge(cap, base, color, ends=False)
        face(cap, color)

    for s in (-1, 1):
        for j in range(3):
            p = width * (1 - j * 0.19)
            y1 = y - 0.18 + j * 0.121
            bar((s * 0.12, y1, z), (s * p, y1 + 0.19 * p, z), 0.046, gold, 0, 4)
    diamond(0.43, brass, 0.04)
    diamond(0.35, coal, 0.063)
    diamond(0.245, gold, 0.09)
    diamond(0.14, ice, 0.118)


def bogie_wheel(z, x, r, sides):
    """Turn the two visible wheels of the leading bogie in the flood insert."""
    def turn(profile, segments):
        previous = []
        for offset, radius, paint in profile:
            ring = [
                (x + offset, 0.705 + radius * cos(a), z + radius * sin(a))
                for a in (i * 2 * pi / segments for i in range(segments))
            ]
            if previous:
                bridge(ring, previous, paint, ends=False)
            else:
                face(ring[::-1], paint)
            previous = ring
        face(previous, paint)

    # A continuous front profile joins the tread, inner web and bearing.
    # The tyre and the hub share the same axle and never need interior caps.
    turn([
        (-0.18, r, iron),
        (0.086, r, steel),
        (0.110, r - 0.018, "7e96a7"),
        (0.119, r - 0.043, slate),
        (0.142, r - 0.059, rust),
        (0.149, r - 0.068, brass),
        (0.149, r - 0.085, "c38855"),
        (0.106, r - 0.111, iron),
        (0.106, 0.232, coal),
        (0.166, 0.232, iron),
        (0.183, 0.219, "6f8c9d"),
        (0.188, 0.199, slate),
        (0.199, 0.193, brass),
        (0.199, 0.161, "955938"),
        (0.187, 0.148, coal),
        (0.217, 0.127, brass),
        (0.222, 0.113, gold),
        (0.208, 0.092, steel),
    ], sides)
    turn([
        (0.197, 0.086, coal), (0.235, 0.086, steel), (0.246, 0.074, "93a9b8"),
        (0.246, 0.049, iron), (0.253, 0.039, brass), (0.253, 0.031, slate),
    ], 6)
    # Bury each end of a tapered spoke under the lip of the casting.
    for i in range(10):
        angle = i * pi / 5
        dy, dz = cos(angle), sin(angle)

        def local(depth, distance, offset=0):
            return (x + depth, 0.705 + dy * distance - dz * offset, z + dz * distance + dy * offset)

        def spoke(depth, shrink):
            return [
                local(depth, length, sign * (width - shrink))
                for length, sign, width in (
                    (0.2, -1, 0.054), (0.526, -1, 0.036),
                    (0.526, 1, 0.036), (0.2, 1, 0.054),
                )
            ]

        lower, middle, upper = spoke(0.098, 0), spoke(0.134, 0), spoke(0.146, 0.011)
        face(lower[::-1], iron)
        bridge(middle, lower, rust, ends=False)
        bridge(upper, middle, brass, ends=False)
        face(upper, "915733")
        # Each fastener has a dark seat and a bright chamfer.
        def stud(depth, radius):
            return [
                local(depth, 0.18 + radius * cos(a), radius * sin(a))
                for a in (j * pi / 3 for j in range(6))
            ]

        base, lip, head = stud(0.191, 0.022), stud(0.215, 0.022), stud(0.222, 0.016)
        face(base[::-1], iron)
        bridge(lip, base, steel, ends=False)
        bridge(head, lip, brass, ends=False)
        face(head, "e0b36e")


def wheel(z, x=1.29, r=0.605, sides=0):
    global axle
    axle = z
    for s in (1, -1):

        def drum(start, end, radius, c, n=18):
            bar((s * (x + start), 0.705, z), (s * (x + end), 0.705, z), radius, c, 0, n)

        if sides and s == 1:
            bogie_wheel(z, x, r, sides)
            continue
        drum(-0.18, 0.10, r, slate)
        drum(0.10, 0.125, r * 0.94, rust)
        drum(0.125, 0.14, r * 0.82, coal)
        if s == 1:
            for i in range(5):

                def spoke(d):
                    return (
                        s * (x + 0.16),
                        0.705 + d * sin(i * pi * 0.2),
                        z + d * cos(i * pi * 0.2),
                    )

                bar(spoke(-r * 0.83), spoke(r * 0.83), 0.051, brass, 0, 4)
        drum(0.14, 0.197, 0.22, iron, 12)
        drum(0.197, 0.222, 0.15, brass, 10)
        drum(0.222, 0.24, 0.093, slate, 6)
    axle = None


def carriage(z0, z1, engine):
    # Bogies, running boards and clipped armor corners.
    length = z1 - z0
    mid = (z1 + z0) / 2
    box(0, 0.89, mid, 2.36, 0.92, length, coal)
    wheel(z1 - 1.04, sides=26 if engine else 0)
    wheel(z1 - 2.44, sides=20 if engine else 0)
    wheel(z0 + 2.44)
    wheel(z0 + 1.04)
    hull(
        z0,
        z1,
        [
            (-1.33, 1.22),
            (1.33, 1.22),
            (1.62, 1.56),
            (1.62, 3.62),
            (1.29, 4.02),
            (-1.29, 4.02),
            (-1.62, 3.62),
            (-1.62, 1.56),
        ],
        teal,
    )
    for s in (-1, 1):
        for y, h, c in [
            (1.31, 0.15, coal),
            (1.414, 0.046, gold),
            (1.5, 0.092, rust),
            (1.76, 0.05, brass),
            (2.47, 0.13, rust),
            (2.55, 0.03, gold),
            (3.49, 0.067, brass),
            (3.62, 0.14, iron),
        ]:
            box(s * 1.64, y, mid, 0.12, h, length, c)
        for y, r, c in [
            (1.13, 0.044, slate),
            (1.19, 0.041, brass),
            (3.8, 0.062, brass),
        ]:
            bar((s * 1.54, y, z0 + 0.05), (s * 1.54, y, z1 - 0.05), r, c)
        for i in range(7):
            z = z0 + (i + 0.5) * length / 7
            w = length / 7
            box(s * 1.64, 2.093, z, 0.07, 0.52, w - 0.065, iron)
            box(s * 1.687, 2.107, z, 0.045, 0.434, w - 0.133, teal)
            if engine and i < 4:
                box(s * 1.66, 3.02, z, 0.086, 0.72, w - 0.15, coal)
                for j in range(4):
                    box(s * 1.73, 2.75 + j * 0.17, z, 0.11, 0.069, w - 0.21, slate)
                if i % 2:
                    for j in range(5):
                        box(
                            s * 1.721,
                            2.88 + j * 0.09,
                            z,
                            0.061,
                            0.027,
                            w - 0.25,
                            ember,
                            1,
                        )
            else:
                box(s * 1.656, 3.023, z, 0.10, 0.846, w - 0.11, brass)
                box(s * 1.704, 3.023, z, 0.036, 0.786, w - 0.16, iron)
                box(
                    s * 1.733,
                    3.027,
                    z,
                    0.033,
                    0.648,
                    w - 0.29,
                    rng.choice([glass, lamp, "f29a3c"]),
                    1,
                )
                box(s * 1.77, 3.037, z, 0.047, 0.68, 0.04, iron)
                box(s * 1.76, 3.21, z, 0.074, 0.038, w - 0.21, iron)
                if not engine and s > 0:
                    # In silhouette through frosted carriage glass.
                    dz = z + 0.21
                    body = rng.uniform(2.71, 2.89)
                    box(s * 1.761, body - 0.037, dz, 0.04, 0.26, 0.27, rust)
                    bar(
                        (1.75, body + 0.125, dz),
                        (1.79, body + 0.125, dz),
                        0.10,
                        rust,
                        0,
                        9,
                    )
            if s > 0:
                for dy in (-0.14, 0.14):
                    for dz in [-0.385, 0.385]:
                        box(1.716, 2.104 + dy, z + dz, 0.027, 0.054, 0.054, brass)
        for i in (0, 4, 7):
            z = z0 + 0.08 + (length - 0.16) * i / 7
            box(s * 1.774, 2.492, z, 0.144, 2.03, 0.11, iron)
            box(s * 1.86, 2.492, z, 0.033, 1.85, 0.055, brass)
    for i in range(6):
        z = z0 + (i + 0.5) * length / 6
        box(0, 4.035, z, 2.54, 0.105, length / 6 - 0.048, steel)
    for i in (1, 3):
        z = z0 + i * length / 5
        box(0, 4.21, z, 1.56, 0.26, 0.70, coal)
        box(0, 4.36, z, 1.7, 0.07, 0.81, slate)
    for s in (-1, 1):
        bar((s * 1.28, 3.98, z0), (s * 1.28, 3.98, z1), 0.073, slate)


def lamp_housing(x, y, z, radius, channel=2):
    """One turned shell with a recessed lens, a brass lip and four lugs."""
    # The front three lamps travel through the fog. Use concentric pieces of
    # tinted glass for their falloff so the water reflection sees the same lamp.
    segments = 20

    def ring(scale, depth):
        return [
            (x + radius * scale * cos(a), y + radius * scale * sin(a), z + depth)
            for a in (2 * pi * i / segments for i in range(segments))
        ]

    last = ring(1.17, -0.055)
    face(last[::-1], iron)
    for size, depth, colour, tag in (
        (1.37, 0.024, steel, 0),
        (1.37, 0.065, iron, 0),
        (1.23, 0.102, slate, 0),
        (1.16, 0.119, brass, 0),
        (1.13, 0.171, coal, 0),
        (1.17, 0.187, brass, 0),
        (1.16, 0.219, rust, 0),
        (1.06, 0.241, gold, 0),
        (0.95, 0.243, brass, 0),
        (0.88, 0.208, iron, 0),
        (0.82, 0.202, coal, 0),
        (0.71, 0.223, "876036", channel),
        (0.62, 0.227, "cd9652", channel),
        (0.56, 0.224, "b37a3d", channel),
        (0.32, 0.239, "e2ad67", channel),
    ):
        front = ring(size, depth)
        bridge(front, last, colour, tag, ends=False)
        last = front
    face(last, "edcc91", channel)
    for sx in (-1, 1):
        for sy in (-1, 1):
            a, b = x + sx * radius * 0.728, y + sy * radius * 0.728
            bar((a, b, z + 0.215), (a, b, z + 0.253), radius * 0.088, steel, n=6)


def pressing(x, y, z, width, height, depth, cut, bevel, enamel, lip):
    """Folded metal with clipped corners and a narrow return on the front edge."""
    def loop(inset, at):
        a = width / 2 - inset
        b = height / 2 - inset
        c = cut - (2 - 2 ** 0.5) * inset
        return [
            (x + px, y + py, z + at)
            for px, py in (
                (-a + c, -b), (a - c, -b), (a, -b + c), (a, b - c),
                (a - c, b), (-a + c, b), (-a, b - c), (-a, -b + c),
            )
        ]

    back = loop(0, 0)
    shoulder = loop(0, depth - bevel)
    front = loop(bevel, depth)
    face(back[::-1], iron)
    bridge(shoulder, back, steel, ends=False)
    bridge(front, shoulder, lip, ends=False)
    face(front, enamel)


def buffer_block(x):
    pressing(x, 1.19, 0.265, 0.55, 0.31, 0.313, 0.064, 0.038, iron, slate)
    pressing(x, 1.19, 0.559, 0.485, 0.25, 0.054, 0.043, 0.021, rust, brass)
    pressing(x, 1.19, 0.606, 0.219, 0.138, 0.034, 0.029, 0.014, coal, iron)
    for side in (-1, 1):
        a = x + side * 0.171
        bar((a, 1.19, 0.592), (a, 1.19, 0.638), 0.037, brass)


def lens(x, y, z, rad, c, m, back=False):
    d = -1 if back else 1
    for i, (r, col, kind) in enumerate(
        [(1.37, coal, 0), (1.20, brass, 0), (1.08, iron, 0), (1, c, m)]
    ):
        bar(
            (x, y, z + d * i * 0.06),
            (x, y, z + d * (i + 1) * 0.06),
            rad * r,
            col,
            kind,
            14,
        )


def skirt_plate(side):
    """Stamped cover and three drain slots on the sloping plow return."""
    first = len(verts)
    pressing(0, 0, -0.012, 0.318, 0.805, 0.049, 0.065, 0.024, steel, "7995a1")
    pressing(0, 0, 0.028, 0.232, 0.667, 0.034, 0.057, 0.018, "344452", rust)
    for sign in (-1, 1):
        y = sign * 0.254
        bar((0, y, 0.059), (0, y, 0.084), 0.039, brass)
    for i in (-1, 0, 1):
        y = i * 0.102
        box(0, y, 0.061, 0.142, 0.053, 0.009, coal)
        bar((-0.069, y + 0.024, 0.065), (0.069, y + 0.024, 0.065), 0.014, brass, n=4)

    # Mount the local plate axes on the plow without skewing the bolt heads.
    rise = 0.88
    run = 0.19
    length = (rise * rise + run * run) ** 0.5
    across = v((0, 0, -side))
    up = v((-side * run, rise, 0)) / length
    outward = np.cross(across, up)
    frame = np.column_stack((across, up, outward))
    origin = v((1.665 * side, 0.81, 0.10))
    for i in range(first, len(verts)):
        row = verts[i]
        verts[i] = (*(origin + frame @ row[:3]), *(frame @ row[3:6]), *row[6:])


def build_train():
    carriage(-8, 0, True)
    carriage(-17.44, -8.46, False)
    box(0, 2.52, -8.23, 2.48, 2.37, 0.52, iron)
    for z in (-8.13, -8.3):
        box(0, 2.52, z, 2.58, 2.54, 0.12, coal)
    # Armored plow, striped skirt, cast brass rails.
    hull(-0.07, 0.27, [(-1.76, 0.37), (1.76, 0.37), (1.57, 1.25), (-1.57, 1.25)], iron)
    box(0, 0.37, 0.29, 3.56, 0.092, 0.13, brass)
    box(0, 1.26, 0.18, 3.59, 0.185, 0.38, steel)
    box(0, 1.39, 0.22, 3.47, 0.081, 0.38, gold)
    for s in (-1, 1):
        for i in range(6):
            x = (0.21 + i * 0.242) * s
            bar(
                (x, 0.48, 0.297),
                (x - s * 0.165, 1.12, 0.309),
                0.074,
                rust if i % 2 else brass,
                0,
                4,
            )
        skirt_plate(s)
        buffer_block(0.98 * s)
        bar((1.47 * s, 1.58, 0.25), (1.47 * s, 3.58, 0.25), 0.043, brass)
        for y in [1.62, 2.52, 3.52]:
            bar((1.48 * s, y, 0.03), (1.48 * s, y, 0.25), 0.055, brass)
        box(s * 0.73, 3.615, 0.195, 1.42, 0.129, 0.541, teal)
        lamp_housing(s * 1.184, 1.879, 0.048, 0.225)
        for y in (1.55, 2.556, 3.72):
            box(s * 0.69, y, 0.058, 1.42, 0.054, 0.134, brass)
        lens(s * 1.16, 1.92, -17.49, 0.21, "ff4414", 5, True)
        box(s * 0.96, 3.0, -17.489, 0.81, 0.813, 0.10, iron)
        box(s * 0.96, 3.0, -17.549, 0.714, 0.71, 0.046, glass, 1)
        box(s * 0.96, 3.0, -17.589, 0.05, 0.713, 0.037, coal)
    cabin(box, face, bar, bridge)
    pressing(0, 2.003, -0.016, 1.8, 0.896, 0.189, 0.137, 0.027, iron, slate)
    badge(0.181, 2.014, 0.845)
    pressing(0, 4.12, -0.147, 1.61, 0.491, 0.294, 0.092, 0.043, iron, slate)
    lamp_housing(0, 4.138, 0.139, 0.278)
    for side in (-1, 1):
        for i in range(3):
            x = side * (0.46 + i * 0.105)
            pressing(x, 4.12, 0.136, 0.064, 0.243, 0.037, 0.022, 0.012, coal, brass)
    pressing(0, 1.021, 0.189, 0.66, 0.322, 0.46, 0.076, 0.046, coal, slate)
    pressing(0, 1.021, 0.629, 0.513, 0.296, 0.095, 0.048, 0.031, rust, brass)
    pressing(0, 1.025, 0.712, 0.377, 0.19, 0.030, 0.034, 0.019, coal, iron)
    box(0, 2.546, -17.51, 1.025, 2.051, 0.173, iron)
    box(0, 2.546, -17.613, 0.933, 1.968, 0.081, teal)
    box(0, 3, -17.696, 0.63, 0.691, 0.056, lamp, 1)
    box(0, 1.31, -17.52, 3.34, 0.216, 0.231, brass)
    for s in [-1, 1]:
        for i in range(3):
            bar(
                (s * 0.11, 2.049 - i * 0.112, -17.84),
                (s * (0.81 - 0.16 * i), 2.24 - i * 0.112, -17.84),
                0.043,
                gold,
                0,
                4,
            )
    lens(0, 2.03, -17.72, 0.154, ice, 1, True)
    save("Coach")


def vault(z, r, d, h, c, n=18, span=0.22):
    pts = [(r * cos(i * pi / n), h + r * sin(i * pi / n)) for i in range(n + 1)]
    for i in range(n):
        a, b = pts[i : i + 2]
        hull(
            z - d * 0.5,
            z + d * 0.5,
            [
                a,
                (a[0] * (1 + span / r), h + (a[1] - h) * (1 + span / r)),
                (b[0] * (1 + span / r), h + (b[1] - h) * (1 + span / r)),
                b,
            ],
            c,
        )


def build_vault():
    # Rail deck, low submerged quay on camera right, vaulted nave.
    vault(0, 6.18, 80, 3.85, iron, 22)
    for s in (-1, 1):
        box(6.18 * s, 1.9, 0, 0.17, 4.05, 80, steel)
        box(4.64 * s, 0.10, 0, 2.73, 0.25, 80, iron)
        box(3.27 * s, 0.216, 0, 0.142, 0.042, 80, brass)
        box(3.54 * s, 0.22, 0, 0.067, 0.039, 80, slate)
        for y in (1.38, 3.59, 3.95):
            box(6.0 * s, y, 0, 0.19, 0.19, 80, slate)
        for x, y in [(5.22, 6.31), (5.56, 5.67), (3.28, 8.66)]:
            bar((x * s, y, -40), (x * s, y, 40), 0.16, steel)
            bar(
                ((x - 0.21) * s, y - 0.04, -40),
                ((x - 0.21) * s, y - 0.04, 40),
                0.071,
                rust,
            )
        box(1.30 * s, 0.01, 0, 0.192, 0.154, 80, steel)
        box(1.30 * s, 0.088, 0, 0.127, 0.028, 80, gold)
    for j in range(-6, 7):
        z = 6 * j - 1.72
        vault(z, 5.65, 0.62, 3.85, slate, 16, 0.47)
        vault(z, 5.60, 0.16, 3.85, rust, 16, 0.142)
        for s in (-1, 1):
            box(s * 5.63, 2.02, z, 0.804, 4.09, 0.83, steel)
            for y, w, h, c in [
                (3.95, 1.16, 0.25, slate),
                (0.48, 1.11, 0.74, iron),
                (3.74, 1.14, 0.11, brass),
                (0.87, 1.1, 0.09, rust),
            ]:
                box(s * 5.63, y, z, w, h, w, c)
            box(s * 5.196, 2.35, z, 0.084, 2.69, 0.22, iron)
            for dz in (-0.36, 0.36):
                box(s * 5.23, 2.34, z + dz, 0.107, 2.86, 0.082, rust)
            # Wall light box and long frosted clerestory.
            box(s * 5.039, 2.97, z, 0.25, 1.06, 0.529, coal)
            box(s * 5.021, 2.94, z, 0.412, 0.802, 0.315, lamp, 1)
            box(s * 4.766, 2.93, z, 0.098, 0.9, 0.077, brass)
            for y in (3.414, 2.486):
                box(s * 4.973, y, z, 0.562, 0.096, 0.471, brass)
            box(s * 5.939, 2.555, z + 3, 0.124, 2.034, 4.182, coal)
            for i in range(3):
                zz = z + 1.67 + i * 1.33
                box(s * 5.84, 2.48, zz, 0.101, 1.694, 1.194, "274659")
                box(s * 5.77, 2.61, zz, 0.054, 1.32, 0.088, ice, 1)
            # Repeated roof braces, pendant lamps and warning stripes.
            bar((s * 5.17, 4.428, z), (s * 3.41, 5.79, z), 0.151, steel, 0, 4)
            bar((s * 5.29, 4.61, z), (s * 3.8, 5.83, z), 0.052, rust, 0, 4)
            if j % 2 == 0:
                bar((s * 2.3, 6.21, z), (s * 2.3, 8.83, z), 0.043, steel, 0, 4)
                box(s * 2.32, 6.317, z, 0.55, 0.175, 0.53, brass)
                box(s * 2.32, 5.992, z, 0.25, 0.531, 0.231, ice, 1)
            for zz in (-0.48, 0.0, 0.48):
                box(s * 3.627, 0.223, z + zz, 0.55, 0.043, 0.122, brass)
        box(0, 5.93, z, 10.74, 0.312, 0.413, steel)
        box(0, 5.742, z, 10.943, 0.07, 0.531, rust)
        if j % 2 == 1:
            box(0, 6.012, z, 0.923, 0.713, 0.609, iron)
            box(0, 6.005, z, 0.176, 0.551, 0.692, ice, 1)
    for s in (-1, 1):
        box(0, 4.63, s * 39.794, 12.6, 10.68, 0.375, coal)
        for x in (-3, 3):
            box(x, 2.47, s * 39.527, 0.22, 4.924, 0.25, ice, 1)
    save("Vault")


def build_signal():
    box(0, 0.223, 0, 0.536, 0.48, 0.541, iron)
    bar((0, 0.446, 0), (0, 3.83, 0), 0.108, brass)
    for y in [0.49, 0.732, 1.513, 2.391]:
        bar((0, y, 0), (0, y + 0.182, 0), 0.16, steel, 0, 8)
    pressing(0, 3.302, -0.237, 0.734, 1.526, 0.475, 0.126, 0.039, iron, slate)
    pressing(0, 3.302, 0.226, 0.685, 1.468, 0.061, 0.112, 0.026, rust, brass)
    pressing(0, 3.302, 0.271, 0.619, 1.395, 0.044, 0.094, 0.023, coal, steel)
    for i, y in enumerate((3.628, 2.967)):
        lamp_housing(0, y, 0.326, 0.204, channel=3 + i)
        pressing(0, y + 0.305, 0.21, 0.713, 0.074, 0.492, 0.030, 0.014, slate, brass)
    bar((0, 1.869, 0), (0, 2.254, 0), 0.124, steel)
    for i in range(4):
        box(0, 1.977 + i * 0.084, 0.113, 0.177, 0.032, 0.05, "e2ad67", 4)
    for i, row in enumerate(verts):
        verts[i] = (row[0], row[1] - 0.61, *row[2:])
    save("Signal")


if __name__ == "__main__":
    build_train()
    build_vault()
    build_signal()

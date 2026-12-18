"""Bake the First Light generator hall and five brick impact guards.

    python3 -B tools/field/south_works.py
    python3 -B tools/field/south_works.py --check

Only the two ArrayMeshes are generated here. SouthWorks.tscn holds their
editable locations. The generator hall sits against the outside wall and
the guards fasten directly to existing cover. All units are metres.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin

if __package__:
    from .line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL, unit
    from .span_car import Coach, IVORY, OXBLOOD
    from .span_fittings import roof, turned
else:
    from line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL, unit
    from span_car import Coach, IVORY, OXBLOOD
    from span_fittings import roof, turned


def belt(m: Coach, section):
    """Wrap a stepped band around the square post using a constant radius.
    Smooth corner normals turn around Y, with creases at the return lips.
    """
    corners = []
    for i, (x, z) in enumerate(((1, -1), (-1, -1), (-1, 1), (1, 1))):
        for j in range(3):
            t = (i + .5*j) * pi/2
            corners.append((x, z, round(cos(t), 12), round(-sin(t), 12)))
    radius = .086
    for start, end in zip(section, section[1:]):
        nx, ny, _ = unit((end[1]-start[1], start[0]-end[0], 0))
        loops = []
        for h, y, _, ao in (start, end):
            paths = []
            for x, z, a, b in corners:
                point = (x*(h-radius) + radius*a, y, z*(h-radius) + radius*b)
                paths.append((point, (nx*a, ny, nx*b), ao))
            loops.append(paths)
        m.strip(*loops, end[2])


def corner(m: Coach):
    """Upright shield on one 90-degree corner. The inside return sinks
    just under the brick. Contact shade collects at the profile's root.
    """
    course = ((.459, .693, INK, .51), (.472, .712, IRON, .79),
              (.502, .717, BRONZE, 1.13), (.532, .721, TEAL, .91),
              (.629, .721, TEAL, .98), (.675, .716, IRON, .93),
              (.703, .703, SALT, 1.14))
    course = course + tuple((z, x, coat, ao) for x, z, coat, ao in reversed(course[:-1]))
    for a, b in zip(course, course[1:]):
        def upright(k, y):
            return k[0], y, k[1]
        shade = (.61*a[3], .61*b[3], b[3], a[3])
        m.face([upright(a, .238), upright(b, .238),
                upright(b, 2.966), upright(a, 2.966)], b[2], shade)


def guard() -> Coach:
    """A metre-and-a-half of brick remains visible above the rubbed band."""
    m = Coach()
    belt(m, ((.683, .023, INK, .53), (.743, .048, IRON, .72),
             (.743, .207, TEAL, .97), (.728, .229, SALT, 1.14),
             (.726, .288, IRON, .79), (.744, .306, BRONZE, .96),
             (.744, .351, BRONZE, 1.14), (.693, .42, IRON, .69)))
    belt(m, ((.687, 2.778, INK, .49), (.729, 2.833, IRON, .83),
             (.729, 2.903, BRONZE, .97), (.746, 2.932, GILT, 1.17),
             (.746, 3.122, TEAL, .97), (.735, 3.152, SALT, 1.12),
             (.691, 3.189, IRON, .81)))
    belt(m, ((.691, .847, INK, .66), (.734, .873, IRON, .81),
             (.734, .999, OXBLOOD, .87), (.739, 1.018, BRONZE, 1.17),
             (.739, 1.059, BRONZE, 1.11), (.687, 1.094, IRON, .7)))
    for i in range(4):
        m.mount((0, 0, 0), i*pi/2)
        corner(m)
        if i % 2 == 0:
            m.mould(0, 2.081, .722, .673, .886, .044, .123, .018, TEAL,
                    rim=BRONZE, ao=.87)
            m.plate(0, 2.103, .724, .424, .423, .016,
                    IRON, .008, .051, rim=GILT, turn=pi/4, rear=False)
            m.plate(0, 2.101, .732, .175, .179, .015,
                    BRONZE, .005, turn=pi/4, rim=IVORY, rear=False)
        for x in (-.584, .584):
            m.stud(x, 2.491, .718, .04, BRONZE)
    return m


def transom(m: Coach, x, width, low=False):
    """The lower sashes are all raised above the player's eye line. Their
    height and continuous sill distinguish them from the two route gates.
    """
    m.mould(x, 6.241, .071, width - .613, 2.754, .143, .409,
            .064, INK, rim=IRON, steps=3)
    m.mould(x, 6.408, .099, width - .963, 2.071, .059, .158,
            .026, GLASS, rim=BRONZE)
    glass = width - 1.2
    for j in range(-1, 2):
        m.plate(x + .245 * j * glass, 6.374, .127,
                .137, 2.149, .118, TEAL, .029, rim=BRONZE, rear=False)
    m.plate(x, 6.788, .117, width - .756, .107, .181, BRONZE, .031, rim=SALT, rear=False)
    m.plate(x, 5.13, .113, width - .518, .23, .227, IRON, .055, rim=BRONZE, rear=False)
    for side in (-1, 1):
        # Short corbels root the narrow weather shelf in its frame.
        m.trace([(x+side*(width*.5-.454), 7.328), (x+side*(width*.5-.766), 7.643),
                 (x+side*(width*.5-1.348), 7.734)],
                .132, .165, .25, TEAL, BRONZE, rear=False)
    if low:
        m.mould(x, 1.852, .094, width - 1.094, 2.622, .157,
                .286, .052, INK, rim=BRONZE)
        for j in range(6):
            m.louvre(x, .912+j*.369, .081, width - 1.462, .256, .128)


def drum(m: Coach, centre, height):
    """Broad fanlight with a curved sheet roof. The hub carries two rows
    of crown ribs. The openwork above it is visible from the bridge.
    """
    front, back = .197, -7.45
    radius = 5.738
    count = 18
    axis = [(cos(i*pi/count), sin(i*pi/count)) for i in range(count+1)]
    arc = [(centre + radius*c, height + radius*s) for c, s in axis]
    far = [(u, v, back) for u, v in arc]
    near = [(u, v, front) for u, v in arc]
    m.face(far[::-1], TEAL)
    m.face([near[-1], far[-1], far[0], near[0]], INK)
    for i in range(count):
        m.face([far[i], far[i+1], near[i+1], near[i]], TEAL if i%3 else IRON, .84)
        m.face([(centre, height, front), near[i], near[i+1]],
               GLAZE if (i+1)%3 == 0 else GLASS, (.54, .9, .9))
    m.arc(centre, height, .219, 5.663, 5.663, 0, 180, .621, .704, IRON, BRONZE, steps=24)
    m.arc(centre, height, .531, 5.459, 5.459, 0, 180, .15, .214,
          TEAL, GILT, steps=24, rear=False)
    m.arc(centre, height, .271, 3.494, 3.494, 0, 180, .206, .274,
          TEAL, BRONZE, steps=count, rear=False)
    for i in range(1, count):
        c, s = axis[i]
        heavy = i % 3 == 0
        r = .5 if heavy else 3.43
        m.trace([(centre + r*c, height + r*s), (centre + 5.469*c, height + 5.469*s)],
                .321 if heavy else .271, .241 if heavy else .147,
                .353 if heavy else .188, IRON, IVORY if heavy else BRONZE, rear=False)
    m.spin(centre, height, ((1.616, .184, INK, .49), (1.546, .504, TEAL, .96),
                            (1.421, .66, BRONZE, 1.14), (1.286, .684, GILT, .91),
                            (1.192, .611, INK, .72), (.973, .683, IRON, .94)), 20)
    m.plate(centre, height, .704, 1.047, 1.047, .217, TEAL,
            .067, .147, turn=pi/4, rim=BRONZE, rear=False)
    m.stud(centre, height, .81, .296, GILT, 10)
    # A louvred ridge spans the roof's full depth. Its finials are stepped
    # to catch sunlight on the hanging rails without adding another lamp.
    m.plate(centre, height+5.763, -3.492, 2.264, 1.181, 8.412,
            TEAL, .14, rim=BRONZE)
    for i in range(3):
        m.louvre(centre, height+5.916+.178*i, .652, 1.806, .147, .182)
    roof(m, centre, -3.61, height+6.279, 1.493, 4.536, .865)
    for side in (-1, 1):
        x = centre + side*5.559
        m.plate(x, height+.566, -.092, .778, 3.464, 1.263, TEAL, .106, rim=BRONZE)
        m.plate(x, height+2.123, -.107, 1.152, .412, 1.512, BRONZE, .12, rim=GILT)
        turned(m, x, 0, ((height+2.244, .417, INK), (height+2.916, .373, IRON),
                         (height+3.047, .447, BRONZE), (height+4.994, .057, TEAL)), 8)
        m.trace([(x, height+1.648), (centre + side*5.257, height+3.17),
                 (centre+side*3.724, height+4.683), (centre+side*1.034, height+6.184)],
                -.214, .215, .471, TEAL, GILT)


def shaft(m: Coach, x, floor):
    """Half of each cast shaft sits inside the wall. Its shoe opens out
    to a two-tone capital level with the fanlight's lower tie.
    """
    m.plate(x, (floor+7.889)*.5, .044, .598, 7.889-floor, .438,
            IRON, .071, rim=TEAL, rear=False)
    m.plate(x, (floor+7.879)*.5, .235, .266, 7.834-floor, .112,
            TEAL, .032, rim=BRONZE, rear=False)
    m.plate(x, floor+.391, .094, .795, .771, .419,
            IRON, .072, rim=BRONZE, rear=False)
    m.plate(x, floor+.833, .095, .865, .182, .445,
            TEAL, .049, rim=SALT, rear=False)
    m.plate(x, 7.587, .109, .818, .336, .471, TEAL, .051, rim=BRONZE)
    m.plate(x, 7.869, .155, 1.053, .297, .692, BRONZE, .072, rim=GILT)
    m.stud(x, 7.548, .341, .117, GILT)


def flue(m: Coach):
    """Tall stepped boiler return opposite the broad fan. A raised pipe
    flight links the chimney and the windlass on the next shed.
    """
    x = -12.16
    m.plate(x, 11.072, -4.581, 6.916, 6.776, 7.549, IRON, .215, rim=TEAL)
    m.plate(x, 10.08, -.821, 5.731, 3.065, .409, TEAL, .074, rim=BRONZE)
    for j in range(-2, 3):
        m.plate(x+.994*j, 10.13, -.608, .611, 2.462, .428,
                GLASS, .072, .121, rim=BRONZE, rear=False)
    m.plate(x, 12.052, -4.375, 7.471, .471, 8.363, TEAL, .097, rim=BRONZE)
    m.plate(x, 14.294, -4.447, 7.143, .477, 7.912, TEAL, .096, rim=SALT)
    for y in (12.778, 13.531):
        for i in range(-2, 3):
            m.plate(x + 1.141*i, y, -.83, .814, .502, .362,
                    GLAZE, .082, rim=BRONZE, rear=False)
    for side in (-1, 1):
        u = x + side*3.362
        m.plate(u, 11.172, -.693, .334, 6.661, .521, IRON, .097, rim=BRONZE)
        h = 21.016 + side*1.747
        smooth = ((14.211, 1.394, IRON), (15.761, 1.342, TEAL),
                  (15.965, 1.439, BRONZE), (16.414, 1.157, IRON),
                  (h-1.647, .947, IRON), (h-1.409, 1.083, TEAL),
                  (h-.282, 1.117, BRONZE), (h, 1.218, TEAL), (h-.04, .794, IRON))
        turned(m, x+1.618*side, -4.754, smooth, 10, cap=True)
    # The slender service bridge sits behind the roofline, with short
    # return bracing at each end to support the upper hot-water main.
    m.plate(-6.009, 11.618, -4.122, 6.472, .349, 1.721, IRON)
    m.plate(-6.21, 12.931, -3.883, 5.948, .263, 1.307, BRONZE)
    for i in range(3):
        u = -7.864+i*1.819
        m.trace([(u-.826, 12.886), (u, 11.737), (u+.826, 12.886)],
                -3.203, .17, .294, IRON, SALT)


def flywheel(m: Coach):
    """A shaft house above the return line. The foot of the bearing
    carries the end of the walk and braces all the way down to the eave.
    """
    x = -3.728
    for z in (-5.058, -3.696):
        m.plate(x, 10.684, z, .867, 5.121, .488, TEAL, .076, rim=SALT)
        m.trace([(x-1.65, 8.461), (x, 11.352)], z-.01,
                .363, .374, IRON, BRONZE)
        m.plate(x, 12.627, z, 1.391, .644, .731, BRONZE, .113, rim=GILT)
    m.spin(x, 12.723, ((.351, -5.378, INK, .91), (.32, -2.918, IRON, .93),
                       (.452, -2.716, TEAL, 1.14), (.4, -2.614, GILT, .91)), 12)
    m.spin(x, 12.723, ((1.317, -3.133, IRON, .68), (1.377, -3.069, IRON, .96),
                       (1.367, -2.723, BRONZE, .98), (1.247, -2.672, GILT, 1.12),
                       (1.038, -2.692, TEAL, .87), (1.03, -3.113, IRON, .63)),
           20, cap=False)
    for i in range(3):
        m.plate(x, 12.723, -2.911+.027*i, 2.248, .173, .17, TEAL,
                .033, turn=pi*i/3, rim=BRONZE)


def clerestory(m: Coach):
    """Two small ventilation hoods interrupt the low wing's roofline."""
    for i in range(2):
        x = 12.613 + i*6.025
        y = 11.431 - i*1.118
        m.plate(x, y-1.337, -4.695, 3.35, 3.126, 4.846, TEAL, .12, rim=BRONZE)
        m.plate(x, y-.614, -2.303, 2.474, 1.526, .45,
                INK, .131, .149, rim=SALT)
        for h in range(3):
            m.louvre(x, y-1.013+h*.418, -2.127, 2.209, .319, .294)
        roof(m, x, -4.662, y+.137, 2.036, 2.975, 1.398)
        for side in (-1, 1):
            height = y+2.096+side*.373
            turned(m, x+side*1.397, -5.688,
                   ((y-.833, .312, INK), (height-.276, .299, IRON),
                    (height-.208, .389, BRONZE), (height, .399, TEAL)),
                   8, cap=True)


def building() -> Coach:
    """The wall faces the landing. Coordinates are relative to its
    courtyard side. The scene places this casting at the south boundary.
    """
    m = Coach()
    posts = (-21.717, -15.263, -8.821, -2.391, 3.56, 9.511, 15.626, 21.741)
    for i, (left, right) in enumerate(zip(posts, posts[1:])):
        x = (left+right)*.5
        width = right-left
        transom(m, x, width, i < 2)
        if i not in (1, 3, 4):
            rise = (1.734, .806, 1.152)[i%3]
            roof(m, x, -4.116, 8.157, .483*width, 4.467, rise)
    for i, x in enumerate(posts):
        shaft(m, x, .115 if i < 3 else 4.096)
    m.plate(0, 8.025, -3.879, 44.581, .446, 8.529, IRON, .091, rim=BRONZE)
    m.plate(0, 8.193, .272, 44.408, .137, .417, BRONZE, .047, rim=GILT)
    m.plate(0, 4.338, .072, 43.741, .218, .321, IRON, .066, rim=BRONZE, rear=False)
    m.plate(posts[4], 8.491, -3.776, 11.746, .779, 8.275,
            TEAL, .118, rim=BRONZE)
    m.plate(posts[4], 8.833, .231, 11.239, .145, .372,
            IRON, .046, rim=SALT)
    drum(m, posts[4], 8.842)
    flue(m)
    flywheel(m)
    clerestory(m)
    return m


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Read and compare the existing models")
    args = parser.parse_args()
    pending = []
    total = size = 0
    for label, model, copies in (("BrakePillar", guard(), 5), ("SouthArcade", building(), 1)):
        for x, y, z in model.points:
            if label == "BrakePillar":
                if max(abs(x), abs(z)) > .747 or not .01 < y < 3.20:
                    raise ValueError("Casting above the cover or outside the brick return")
                if max(abs(x), abs(z)) < .65:
                    raise ValueError("Hardware inside the central brick mass")
            else:
                if abs(x) >= 22.4 or not .08 < y < 23 or not -8.83 < z < 1.11:
                    raise ValueError("Generator hall outside the southern boundary")
                if y < 7.1 and z > .32:
                    raise ValueError("A lower fitting reaches past the wall return")
                if y < 4.0 and x > -8.33:
                    raise ValueError("A lower fitting collides with the landing")
        count = len(model.indices)//3
        raw = model.text().encode("ascii")
        total += copies*count
        size += len(raw)
        print(f"{label}: {len(model.points)} vertices, {count} triangles x {copies}")
        path = ROOT / (label + ".tres")
        if not path.exists() or path.read_bytes() != raw:
            pending.append((path, raw))
    print(f"South works: {total} triangles, {size/1024:.1f} KiB")
    if total > 12_000 or size > 670_000:
        raise ValueError("South works budget exceeded")
    for path, raw in pending:
        if args.check:
            raise SystemExit(f"{path.name} differs from source, run south_works.py")
        path.write_bytes(raw)
    print("SOUTH_WORKS_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

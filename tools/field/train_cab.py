"""Handrail, driver's cab and the station operator. Dimensions in metres.

All components share the existing coach surface and the corresponding
reflection. Mode 7 is the stationary uniform. Modes 11 and 11.25 turn with the neck, 12 bends at the
elbow, 13 and 14 sweep the wipers, 15 follows the jaw and 16 moves the
dial hands. The gauge scales, garment piping and windows stay fixed.
"""

from math import sin, cos, pi

CAP = "203445"
COAT = "1e4051"
COPPER = "c18540"
PIPE = "edc177"
LINING = "0f1b2b"
SKIN = "ab6753"
HAIR = "211c26"
SHADE = "492e32"
HIDE = "613938"


def clipped_rect(x, y, w, h, notch, depth):
    corners = [
        (-w + notch, -h), (w - notch, -h),
        (w, -h + notch), (w, h - notch),
        (w - notch, h), (-w + notch, h),
        (-w, h - notch), (-w, -h + notch),
    ]
    return [(x + dx, y + dy, depth) for dx, dy in corners]


def turned_glass(x, y, profile, sides, aspect, center, face, bridge):
    # The crystal, bezel and seat have a common axis and one closed shell.
    last = None
    for z, radius, color, tag in profile:
        ring = [
            (x + radius * cos(a), y + aspect * radius * sin(a), z)
            for a in (j * 2 * pi / sides for j in range(sides))
        ]
        if last is None:
            face(ring[::-1], color, tag)
        else:
            bridge(ring, last, color, tag, ends=False)
        last = ring
    face(last, *center)


def surround(axis, bridge):
    # A single hollow stamping. Travel around the lip from the back of
    # the outer shell to the rubber seal behind the pane, then close it.
    loops = []
    for w, h, notch, depth, color in (
        (0.674, 0.451, 0.046, 0.062, LINING),
        (0.674, 0.451, 0.046, 0.235, CAP),
        (0.657, 0.434, 0.040, 0.254, "628099"),
        (0.644, 0.421, 0.036, 0.254, LINING),
        (0.644, 0.421, 0.036, 0.294, HIDE),
        (0.631, 0.408, 0.032, 0.314, PIPE),
        (0.612, 0.389, 0.026, 0.314, COPPER),
        (0.605, 0.382, 0.025, 0.343, CAP),
        (0.590, 0.367, 0.019, 0.372, "52748b"),
        (0.556, 0.333, 0.014, 0.372, CAP),
        (0.548, 0.325, 0.012, 0.361, "0c131c"),
        (0.548, 0.325, 0.012, 0.062, LINING),
    ):
        rim = clipped_rect(axis, 3.103, w, h, notch, depth)
        if loops:
            bridge(rim, loops[-1], color, ends=False)
        loops.append(rim)
    bridge(loops[0], loops[-1], LINING, ends=False)


def dial(x, face, bridge, bar):
    # One recessed ceramic scale behind a turned brass lip. Keep
    # the moving hand in front of the scale and behind the wiper.
    y = 2.854
    profile = (
        (0.309, 0.071, LINING, 0),
        (0.323, 0.073, CAP, 0),
        (0.337, 0.068, "688698", 0),
        (0.345, 0.062, PIPE, 0),
        (0.345, 0.055, COPPER, 0),
        (0.339, 0.049, LINING, 0),
    )
    turned_glass(x, y, profile, 12, 1.0, ("d5ba81", 1), face, bridge)
    # Flat ink sits a millimetre over the ceramic face.
    for j in range(-3, 4):
        angle = j * pi / 5
        length = 0.031 if j % 3 == 0 else 0.037
        mark = [
            (x + radius * sin(angle + offset), y + radius * cos(angle + offset), 0.34)
            for radius, offset in ((length, -0.08), (length, 0.08), (0.047, 0.075), (0.047, -0.075))
        ]
        face(mark, "ca5036" if j == 3 else LINING)
    bar((x, y, 0.339), (x, y, 0.355), 0.009, LINING, 0, 4)


def operator_head(emit):
    # Rest height in UV.y lets the brim cast a stable shadow through a nod.
    def face(points, paint, tag):
        emit(points, paint, tag, skin=True)

    # Cross sections in millimetres from the chin to the hairline. Use
    # more samples from philtrum to cheekbone than behind the ear cups.
    # The two central rows recess the sockets under the raised brow.
    sections = [
        # y, half width, tip, inner cheek, cheek, outer cheek, temple, ear, rear
        (3042, 41, 208, 206, 199, 191, 177, 156, 103),
        (3051, 47, 236, 235, 227, 208, 185, 157,  96),
        (3066, 58, 256, 255, 246, 228, 203, 164,  86),
        (3075, 64, 258, 257, 249, 231, 211, 165,  78),
        (3084, 69, 254, 253, 247, 234, 214, 166,  68),
        (3095, 77, 257, 255, 249, 237, 218, 166,  59),
        (3107, 82, 261, 260, 251, 241, 222, 165,  55),
        (3121, 91, 264, 261, 253, 248, 234, 162,  50),
        (3138, 99, 265, 261, 257, 255, 242, 163,  47),
        (3151,102, 264, 255, 249, 246, 234, 164,  47),
        (3170,104, 265, 254, 244, 242, 230, 166,  46),
        (3190,105, 268, 267, 264, 257, 238, 166,  45),
        (3203,106, 271, 270, 269, 260, 242, 168,  45),
        (3239,108, 267, 265, 261, 255, 236, 169,  48),
    ]
    last = None
    for y, w, tip, inner, cheek, outer, temple, ear, rear in sections:
        half = [(0, tip), (0.17*w, inner), (0.38*w, cheek), (0.62*w, outer),
                (0.84*w, temple), (0.96*w, 0.58*temple + 0.42*ear),
                (w, ear), (0.86*w, rear + 34), (0.53*w, rear + 10), (0, rear)]
        outline = half + [(-x, z) for x, z in half[-2:0:-1]]
        ring = [(0.708 + x*0.001, y*0.001, z*0.001) for x, z in outline]
        if last is None:
            for i, point in enumerate(ring):
                face([(0.708, 3.042, 0.16), point, ring[i-1]], SHADE, 11)
        else:
            for i in range(len(ring)):
                lane = min(i, len(ring) - 1 - i)
                paint = SKIN
                if y <= 3051 or lane >= 5:
                    paint = "86504a"
                elif 3151 <= y <= 3190 and 1 <= lane <= 4:
                    paint = "834b42"
                elif 3121 <= y <= 3138 and 2 <= lane <= 3:
                    paint = "b36957"
                elif y == 3084 and lane <= 1:
                    paint = "975044"
                j = (i + 1) % len(ring)
                # The jaw and the orbital ridge turn in two planes.
                face([ring[i], last[i], last[j]], paint, 11)
                face([ring[i], last[j], ring[j]], paint, 11)
        last = ring
    for i, point in enumerate(last):
        face([(0.708, 3.239, 0.16), last[i-1], point], SKIN, 11)

    # A continuous bridge tapers to the tip and widens again at the alae.
    last = None
    for y, width, depth, wing, paint in [
        (3111, 10, 276, 269, "844238"),
        (3115, 20, 289, 278, "925046"),
        (3121, 21, 298, 280, SKIN),
        (3128, 15, 297, 274, "bd775f"),
        (3137, 11, 290, 269, SKIN),
        (3174, 10, 271, 262, SKIN),
    ]:
        ring = [(0.708 + x*width*0.001, y*0.001, z*0.001) for x, z in [
            (-1, 250), (-1, wing - 6), (-0.72, wing), (-0.37, depth - 3),
            (0, depth), (0.37, depth - 3), (0.72, wing), (1, wing - 6), (1, 250),
        ]]
        if last:
            for a, b, c, d in zip(ring, last, last[1:], ring[1:]):
                face([a, b, c], paint, 11)
                face([a, c, d], paint, 11)
        last = ring

    # The upper lip remains fixed. The slit and lower lip share their
    # edge so the dialogue curve cannot open a seam between them.
    last = None
    for x, arch, lower, depth in [
        (-29, 97, 94, 251), (-20, 100, 92, 256), (-8, 103, 91, 262),
        (0, 101, 90, 263), (8, 103, 91, 262), (20, 100, 92, 256), (29, 97, 94, 251),
    ]:
        top = 96 if abs(x) >= 20 else 97
        strip = [(0.708 + x*0.001, 3 + y*0.001, z*0.001) for y, z in [
            (arch, depth - 3), (top, depth + 1), (lower, depth),
            (lower - 2, depth + 2), (lower - 4, depth - 2),
        ]]
        if last:
            for i, (paint, tag) in enumerate([
                ("8f433e", 11), ("261724", 15), ("bb6959", 15), ("9e5046", 15),
            ]):
                face([last[i], last[i+1], strip[i+1]], paint, tag)
                face([last[i], strip[i+1], strip[i]], paint, tag)
        last = strip


def peaked_cap(face, bar):
    # One continuous stack from the leather sweatband over the turned
    # peak, brass braid and wool crown. A shallow crease breaks symmetry
    # on the dropped side of the cap. Keep the rear just under the rail.
    last = None
    count = 24
    for y, x, z, rx, rz, rise, lean, paint in [
        (3228, 711, 148, 123, 137,  0,  0, LINING),
        (3231, 711, 161, 136, 143,  6,  0, LINING),
        (3224, 711, 176, 147, 167, 10,  0, LINING),
        (3228, 711, 178, 149, 170, 10,  0, "39556a"),
        (3232, 711, 178, 149, 170, 10,  0, "c99254"),
        (3237, 711, 177, 148, 168,  9,  0, LINING),
        (3251, 715, 156, 134, 142,  1,  0, CAP),
        (3255, 715, 156, 137, 144,  1,  0, COPPER),
        (3265, 715, 156, 138, 145,  0,  0, "9f6638"),
        (3268, 715, 156, 136, 142,  0,  0, PIPE),
        (3281, 717, 154, 138, 142,  0, -2, CAP),
        (3306, 726, 151, 161, 152, -2, -8, CAP),
        (3321, 730, 150, 170, 154, -4, -9, "254050"),
        (3327, 731, 150, 169, 152, -4, -9, "416073"),
        (3334, 733, 148, 157, 147, -2, -8, CAP),
        (3349, 736, 147, 110,  98,  0,  0, CAP),
    ]:
        ring = []
        for i in range(count):
            a = 2 * pi * i / count
            side, front = sin(a), cos(a)
            fold = lean * (0.38*cos(5*a) + 0.31*sin(3*a))
            h = y + rise*front**2 + lean*side
            ring.append(((x + (rx + fold)*side)*0.001, h*0.001,
                         (z + (rz + fold)*front + 46*min(0, front)**2)*0.001))
        if last is None:
            face(ring[::-1], LINING, 11)
        else:
            for i in range(count):
                face([ring[i-1], last[i-1], last[i]], paint, 11)
                face([ring[i-1], last[i], ring[i]], paint, 11)
        last = ring
    face(last, CAP, 11)
    # Stepped diamond and the two bars of the station insignia.
    for z, r, color in [(0.308, 0.035, COPPER), (0.312, 0.026, LINING), (0.315, 0.015, PIPE)]:
        diamond = [(0.715, 3.298-r, z), (0.715+r*0.77, 3.298, z),
                   (0.715, 3.298+r, z), (0.715-r*0.77, 3.298, z)]
        face(diamond, color, 11)
        for i in range(4):
            a, b = diamond[i-1], diamond[i]
            face([a, (*a[:2], z-0.014), (*b[:2], z-0.014), b], color, 11)
    for s in (-1, 1):
        bar((0.715+s*0.020, 3.299, 0.305), (0.715+s*0.061, 3.305, 0.293),
            0.005, COPPER, 11, 4)


def glove_and_sleeve(face, bridge):
    # Build the sleeve around the elbow axis. The cloth bunches above
    # the brass cuff, then gives way to the rolled edge of the gauntlet.
    last = None
    for distance, radius, color in [
        (0, 52, COAT), (47, 61, COAT), (77, 60, COAT),
        (94, 64, "305569"), (102, 56, COAT), (118, 60, "26465e"),
        (128, 58, COAT), (132, 62, PIPE), (139, 62, COPPER),
        (142, 59, LINING), (158, 59, CAP), (162, 61, COPPER),
        (167, 61, PIPE), (171, 57, COPPER), (175, 46, LINING),
        (190, 48, "263042"), (210, 42, LINING), (232, 39, HIDE),
    ]:
        ring = []
        for i in range(10):
            a = i * pi / 5
            u, v = radius*cos(a), radius*sin(a)
            ring.append(((509 + 0.375*distance + 0.91*u + 0.16*v)*0.001,
                         (2867 + 0.843*distance - 0.41*u + 0.35*v)*0.001,
                         (217 + 0.388*distance - 0.923*v)*0.001))
        if last is None:
            face(ring[::-1], color, 12)
        else:
            bridge(ring, last, color, 12, ends=False)
        last = ring
    face(last, HIDE, 12)

    # Each finger curls over the side of the radio, with a wider knuckle
    # and a flattened fingertip resting on the housing.
    for i in range(4):
        last = None
        y = 3035 + 16*i
        length = (0, 9, 13, 10)[i]
        for x, lift, depth, radius, color in [
            (565, -4, 308, 6, HIDE), (578, 0, 329, 9, HIDE),
            (599, 6, 342, 10, "79453f"), (609, 6, 343, 9, "9f6654"),
            (618+length, 6, 337, 9, HIDE), (626+length, 5, 330, 8, "87534a"),
            (630+length, 4, 326, 5, HIDE),
        ]:
            ring = [(x*0.001, (y + lift + radius*0.9*cos(a))*0.001,
                     (depth + radius*sin(a))*0.001)
                    for a in (j*pi/3 for j in range(6))]
            if last is None:
                face(ring[::-1], color, 12)
            else:
                bridge(ring, last, color, 12, ends=False)
            last = ring
        face(last, HIDE, 12)


def cabin(box, face, bar, bridge):
    def paint_strip(x, y, z, w, h, color, part=0):
        # Flush markings have no visible back or thickness.
        face([(x-w/2, y-h/2, z), (x+w/2, y-h/2, z),
              (x+w/2, y+h/2, z), (x-w/2, y+h/2, z)], color, part)

    def loft(profiles, color, part):
        # Only cap the open ends. Interior caps split a moving jaw or collar.
        last = None
        for ring in profiles:
            if last is None:
                face(ring[::-1], color, part)
            else:
                bridge(ring, last, color, part, ends=False)
            last = ring
        face(last, color, part)

    def rings(layers, color, part, n=12):
        loft([
            [(x + rx * cos(a), y, z - rz * sin(a))
             for a in (j * 2 * pi / n for j in range(n))]
            for y, x, z, rx, rz in layers
        ], color, part)

    def lens(x):
        # A stamped rim and crystal rotate with the head. The fractional
        # motion tag selects the reflection in the same coach shader.
        profile = (
            (0.228, 0.043, LINING, 11),
            (0.256, 0.047, HIDE, 11),
            (0.268, 0.046, COPPER, 11),
            (0.274, 0.041, PIPE, 11),
            (0.271, 0.037, LINING, 11),
            (0.275, 0.034, "24475b", 11.25),
            (0.282, 0.028, "386677", 11.25),
            (0.285, 0.016, "41677b", 11.25),
        )
        turned_glass(x, 3.167, profile, 16, 0.93, ("39586b", 11.25), face, bridge)

    for sign in (-1, 1):
        axis = sign * 0.694
        # The painted backlight sits behind the actor.
        box(axis, 3.103, 0.012, 1.34, 0.876, 0.022, LINING)
        box(axis, 3.103, 0.03, 1.25, 0.81, 0.019, "ffbd6c", 6)
        surround(axis, bridge)
        for side in (-1, 1):
            x = axis + side * 0.529
            box(x, 3.103, 0.381, 0.018, 0.68, 0.026, "8a6854")
            for y in (2.764, 3.442):
                bar((x, y, 0.365), (x, y, 0.406), 0.025, LINING, 0, 6)
                bar((x, y, 0.397), (x, y, 0.413), 0.017, PIPE, 0, 5)
                paint_strip(x, y, 0.416, 0.019, 0.005, LINING)
            for level in (-1, 0, 1):
                x = axis + side * 0.572
                y = 3.103 + level * 0.29
                bar((x, y, 0.367), (x, y, 0.379), 0.012, "91a2ad", 0, 5)
        box(axis, 3.408, 0.376, 1.10, 0.034, 0.029, LINING)
        box(axis, 2.767, 0.352, 1.128, 0.046, 0.138, LINING)
        for x in (-0.409, 0.409):
            box(axis + x, 3.103, 0.36, 0.026, 0.669, 0.042, LINING)
        # A slotted shade runs behind the top rail. Keep the accent
        # shorter than the gap above the moving driver's cap.
        box(axis, 3.39, 0.049, 1.11, 0.062, 0.02, CAP)
        for i in range(8):
            paint_strip(axis - 0.455 + i * 0.13, 3.371, 0.064,
                        0.094, 0.012, "e0a760", 1)
        box(axis, 2.81, 0.276, 1.108, 0.14, 0.08, CAP)
        box(axis, 2.88, 0.275, 1.112, 0.032, 0.084, LINING)
        for i in (-1, 0, 1):
            x = axis + 0.316 * i
            dial(x, face, bridge, bar)
            bar((x, 2.854, 0.35), (x + 0.023 * i, 2.885, 0.35), 0.004, HIDE, 16, 4)
        # Both blades have one motor. The bridge between the windows is fixed.
        k = 13 if sign > 0 else 14
        x = axis + 0.237
        bar((x, 2.769, 0.394), (x, 2.769, 0.441), 0.04, COPPER, 0, 8)
        bar((x, 2.769, 0.423), (x, 3.152, 0.423), 0.011, CAP, k)
        box(x, 3.184, 0.398, 0.022, 0.374, 0.022, LINING, k)
        # Two nickel clips ride on the blade and share its pivot.
        for y in (3.06, 3.27):
            box(x, y, 0.408, 0.029, 0.021, 0.014, "7893aa", k)
        bar((x, 2.768, 0.428), (x, 2.768, 0.448), 0.022, LINING, 0, 8)
    # The driver's left shoulder stays down as the radio comes up.
    rings(
        [
            (2.778, 0.757, 0.143, 0.243, 0.132),
            (2.968, 0.748, 0.14, 0.236, 0.125),
            (3.031, 0.724, 0.138, 0.16, 0.114),
            (3.062, 0.709, 0.141, 0.076, 0.078),
        ],
        COAT,
        7,
    )
    rings(
        [
            (3.009, 0.722, 0.144, 0.158, 0.124),
            (3.06, 0.712, 0.143, 0.148, 0.109),
            (3.078, 0.709, 0.139, 0.109, 0.089),
        ],
        HIDE,
        7,
    )
    for s in (-1, 1):
        bar(
            (0.732 + s * 0.125, 3.048, 0.213),
            (0.734 + s * 0.04, 2.964, 0.269),
            0.014,
            COPPER, 7,
        )
        bar(
            (0.735 + s * 0.192, 3.0, 0.224),
            (0.744 + s * 0.234, 2.882, 0.207),
            0.046,
            COAT, 7,
        )
    # The collar folds over a storm flap. Two seam edges, the clasp
    # and a station stripe catch the window light when the arm drops.
    for side in (-1, 1):
        outside = (0.74 + side * 0.145, 3.045, 0.211)
        inside = (0.737 + side * 0.057, 2.941, 0.264)
        bar(outside, inside, 0.023, "113149", 7, 6)
        bar((outside[0], 3.045, 0.23), (inside[0], 2.942, 0.283), 0.006, "7996a0", 7, 5)
        bar((0.733 + side * 0.111, 3.015, 0.242),
            (0.733 + side * 0.111, 3.015, 0.256), 0.013, PIPE, 7, 6)
    for i in range(2):
        y = 3.019 + i * 0.026
        bar((0.644, y - 0.002, 0.232), (0.727, y - 0.013, 0.268), 0.008, SHADE, 7)
        bar((0.727, y - 0.013, 0.268), (0.814, y, 0.229), 0.008, "92574a", 7)
    box(0.738, 2.921, 0.266, 0.057, 0.128, 0.018, LINING, 7)
    for y in (2.923, 2.968):
        bar((0.738, y, 0.269), (0.738, y, 0.281), 0.015, COPPER, 7, 8)
    box(0.868, 2.964, 0.25, 0.101, 0.036, 0.023, LINING, 7)
    for i, color in enumerate(("996b50", "deb37c", "668c96")):
        box(0.837 + i * 0.031, 2.964, 0.262, 0.026, 0.022, 0.009, color, 7)
    bar((0.898, 3.018, 0.195), (0.948, 2.977, 0.218), 0.041, "324f66", 7, 8)
    bar((0.934, 2.979, 0.209), (0.953, 2.964, 0.221), 0.045, "b98246", 7, 8)
    # A three-quarter profile with a low ponytail, cap and headset.
    operator_head(face)
    rings(
        [
            (3.08, 0.769, 0.108, 0.076, 0.044),
            (3.208, 0.751, 0.104, 0.098, 0.06),
            (3.254, 0.743, 0.141, 0.093, 0.081),
        ],
        HAIR,
        11,
    )
    bar((0.773, 3.13, 0.081), (0.855, 3.035, 0.102), 0.049, HAIR, 11, 9)
    bar((0.81, 3.109, 0.094), (0.835, 3.078, 0.103), 0.041, COPPER, 11, 8)
    for s in (-1, 1):
        x = 0.707 + s * 0.096
        bar((x, 3.161, 0.158), (x + s * 0.027, 3.16, 0.158), 0.06, CAP, 11, 12)
        bar(
            (x + s * 0.027, 3.16, 0.158),
            (x + s * 0.034, 3.16, 0.158),
            0.042,
            COPPER,
            11,
            10,
        )
        bar(
            (x + s * 0.034, 3.16, 0.158),
            (x + s * 0.039, 3.16, 0.158),
            0.029,
            LINING,
            11,
            10,
        )
    peaked_cap(face, bar)
    bar((0.691, 3.172, 0.27), (0.725, 3.172, 0.27), 0.009, COPPER, 11)
    for s in (-1, 1):
        x = 0.708 + s * 0.049
        lens(x)
        bar((x + s * 0.04, 3.176, 0.253), (x + s * 0.075, 3.18, 0.177), 0.011, COPPER, 11)
    # A leather glove on the radio, hinged at the right elbow.
    glove_and_sleeve(face, bridge)
    # The knuckles close around the speaker grille and the thumb rests on
    # the switch. The arm and radio still use one elbow pivot.
    body = []
    for z, inset in ((0.263, 0.004), (0.271, 0), (0.309, 0), (0.318, 0.007)):
        w, h = 0.042 - inset, 0.060 - inset
        body.append(clipped_rect(0.621, 3.099, w, h, 0.009, z))
    loft(body, "29435a", 12)
    box(0.621, 3.12, 0.32, 0.062, 0.055, 0.008, LINING, 12)
    for i in range(4):
        y = 3.10 + 0.013 * i
        box(0.621, y, 0.325, 0.05, 0.005, 0.005, COPPER, 12)
    bar((0.603, 3.152, 0.288), (0.603, 3.192, 0.288), 0.008, LINING, 12)
    bar((0.603, 3.188, 0.288), (0.603, 3.194, 0.288), 0.009, COPPER, 12)
    rings([
        (3.036, 0.635, 0.308, 0.015, 0.014),
        (3.055, 0.650, 0.311, 0.018, 0.016),
        (3.079, 0.664, 0.315, 0.014, 0.015),
        (3.087, 0.664, 0.316, 0.014, 0.014),
        (3.102, 0.653, 0.321, 0.012, 0.011),
        (3.108, 0.651, 0.319, 0.008, 0.007),
    ], "87534a", 12, 6)
    # Passenger-side grab handle and two dispatch tags on the empty side.
    for x in (-0.489, -0.97):
        bar((x, 3.38, 0.145), (x, 3.11, 0.145), 0.007, HIDE, 0, 4)
        bar((x - 0.071, 3.124, 0.144), (x + 0.071, 3.124, 0.144), 0.018, HIDE, 0, 5)
        bar((x - 0.071, 3.124, 0.144), (x, 3.02, 0.144), 0.012, HIDE, 0, 5)
        bar((x + 0.071, 3.124, 0.144), (x, 3.02, 0.144), 0.012, HIDE, 0, 5)
    box(-0.7, 2.941, 0.212, 0.448, 0.136, 0.043, CAP)
    for j in range(7):
        paint_strip(-0.88 + 0.056 * j, 2.974, 0.2495, 0.023, 0.044,
                    PIPE if j == 2 else COPPER)

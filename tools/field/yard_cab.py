"""Bake the yard mail engine's faceted cab, weather hood and live lamps.

Run python3 -B tools/field/yard_cab.py before using --attach on FieldRailyard.
--check verifies the exact meshes and the narrow scene patch without writing.
All modelling dimensions are in metres in the original cart frame.
"""
from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin
import re

if __package__:
    from . import yard_lens, yard_points as yard
    from .line_fittings import BRONZE, GILT, GLASS, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach, IVORY, OXBLOOD
else:
    import yard_lens
    import yard_points as yard
    from line_fittings import BRONZE, GILT, GLASS, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach, IVORY, OXBLOOD

CAB_ORIGIN = (0, 1.765, -2.15)
CAB_SCALE = .93157895
BROW_ORIGIN = (0, 2.2, -3.32)
LAMP_RISE = .088


def localize(m, origin, scale=1.0):
    ox, oy, oz = origin
    m.points = [(x-ox, (y-oy)/scale, z-oz) for x, y, z in m.points]
    return m


def rounded(x, y, z, w, h, r, samples):
    outline = []
    for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for i in range(samples + 1):
            theta = (k+i/samples)*pi/2
            outline.append((x + sx*(w/2-r) + r*cos(theta), y + sy*(h/2-r) + r*sin(theta), z))
    return outline


def windscreen(m, side, grade):
    """Rolled bronze surround and compressed gasket. Each glass pane has a
    softly lit transom in CabFinish and an individual wiper blade.
    """
    x = .547*side
    y = 2.172
    # Two fillets and the return towards the glazing leave a dark valley
    # separating the pane from the surrounding metal.
    steps = (1, 2, 4)[grade]
    profile = [
        (0, 3.140, IRON, .41), (.003, 3.213, TEAL, .92),
        (.016, 3.248, BRONZE, 1.04), (.023, 3.256, SALT, 1.18),
        (.035, 3.258, BRONZE, .95), (.048, 3.252, BRONZE, .83),
        (.052, 3.239, GILT, 1.05), (.059, 3.236, INK, .81),
        (.068, 3.211, INK, .45),
    ]
    if grade < 2:
        profile = [profile[k] for k in ((0, 3, 5, 8) if not grade else (0, 1, 3, 5, 7, 8))]
    prior = None
    for inset, z, coat, ao in profile:
        row = rounded(x, y, z, 1.044-2*inset, .735-2*inset, .142-inset, steps)
        if prior:
            m.band(prior, row, coat, last_ao, ao)
        prior, last_ao = row, ao
    m.face(prior, GLASS, [.48 + .69*(p[1] - y + .3) for p in prior])
    if not grade:
        return
    pivot = x+.119
    m.stud(pivot, 2.50, 3.247, .039, BRONZE, 8)
    m.trace([(pivot, 2.499), (pivot+.024, 2.392), (x-.198, 2.059)],
            3.268, .018, .015, IRON, SALT)
    m.plate(x-.195, 2.053, 3.254, .397, .028, .026, INK, .006, .008, turn=-.085)
    if grade == 2:
        m.stud(pivot, 2.50, 3.270, .024, SALT)
        m.plate(x-.198, 2.062, 3.266, .285, .009, .009, SALT, .002, turn=-.085, rear=False)
        for dx in (-.399, .399):
            m.stud(x+dx, 1.84, 3.251, .018, SALT)


def grille(m, grade):
    """Paired cooling shutters and a pressed brass mail seal."""
    m.plate(0, 1.458, 3.216, 1.424, .494, .098, IRON, .034, .096, rim=BRONZE)
    for side in (-1, 1):
        x = .408*side
        m.plate(x, 1.473, 3.26, .523, .352, .024, INK, .011, .063, rim=SALT, rear=False)
        for k in range(4 if grade else 2):
            m.louvre(x, 1.363+k*(.077 if grade else .189), 3.266, .445, .069, .033)
        if grade == 2:
            m.plate(x, 1.469, 3.277, .026, .315, .042, BRONZE, .005, rear=False)
            m.stud(x, 1.683, 3.247, .02, SALT)
    m.spin(0, 1.48, [(.184, 3.237, INK, .47), (.18, 3.27, IRON, .72),
                        (.165, 3.288, BRONZE, 1.12), (.144, 3.28, OXBLOOD, 1.0)],
           (8, 12, 18)[grade])
    m.plate(0, 1.48, 3.281, .217, .131, .014, IVORY, .006, .019, rim=GILT, rear=False)
    if grade:
        m.trace([(-.10, 1.532), (0, 1.464), (.10, 1.532)], 3.289, .017, .008, BRONZE, INK)


def shell(grade):
    m = Coach()
    m.mount((0, 0, 0), pi)
    # Retain the original top, underside and rear, including their overlap
    # with WheelWell. The waist retreats to carry the folded window returns.
    m.plate(0, 1.765, 2.089, 2.600, 1.770, 2.178, TEAL, .037, .068, rim=IRON)
    m.plate(0, 1.355, 3.169, 2.47, .807, .109, TEAL, .031, .081, rim=BRONZE, rear=False)
    m.plate(0, 1.754, 3.205, 2.438, .077, .143, OXBLOOD, .022, .034, rim=SALT)
    if grade:
        m.plate(0, 1.752, 3.276, 2.292, .017, .008, IVORY, .002, rear=False)
        m.plate(0, 2.571, 3.203, 2.357, .071, .086, IRON, .014, .026, rim=BRONZE)
    for s in (-1, 1):
        windscreen(m, s, grade)
        if grade:
            m.mould(s*1.192, 1.822, 3.279, .204, 1.494, .208, .081, .037,
                    TEAL, rim=IRON, steps=grade, roll=grade)
            m.plate(s*1.186, 2.145, 3.286, .069, .753, .028, BRONZE, .005, .029, rear=False)
            for h in (1.283, 1.656, 2.447):
                m.stud(s*1.177, h, 3.276, .031, SALT)
        else:
            m.plate(s*1.192, 1.822, 3.196, .204, 1.494, .208, TEAL, .037, .081, rim=IRON)
        m.plate(s*.951, 1.465, 3.232, .412, .554, .063, OXBLOOD, .024, .096,
                rim=IRON, rear=False)
        if grade:
            m.plate(s*.949, 1.688, 3.265, .304, .049, .021, BRONZE, .008, .021,
                    rim=GILT, rear=False)
    grille(m, grade)
    return localize(m, CAB_ORIGIN, CAB_SCALE)


def canopy(m, grade):
    """Pressed crown rises over both existing LetterPress roof castings."""
    m.mount((0, 0, 0), pi)
    # Main roof is swept longitudinally. Give the return a different
    # finish at each change of curvature, including its exposed underside.
    half = [(1.37, 2.603), (1.37, 2.677), (1.345, 2.734), (1.259, 2.792),
            (.972, 2.843), (.509, 2.879)]
    if not grade:
        half = [half[k] for k in (0, 1, 3, 5)]
    shape = half + [(0, 2.89)] + [(-x, y) for x, y in reversed(half)]
    back = [(x, y, 1.044) for x, y in shape]
    front = [(x, y, 3.401) for x, y in shape]
    cap = [(x*.969, 2.724+(y-2.724)*.969, 3.462) for x, y in shape]
    m.face(back[::-1], TEAL, .85)
    m.band(back, front, TEAL, .87, 1.1)
    m.band(front, cap, IRON, 1.17, .95)
    m.face(cap, TEAL, .93)
    if grade:
        for z in (1.172, 2.184, 3.201):
            m.trace(shape[1:-1], z, .023, .044, IRON, BRONZE)
        for s in (-1, 1):
            m.plate(s*1.356, 2.632, 2.247, .077, .068, 2.371, IRON, .016, .022,
                    rim=BRONZE)
    m.plate(0, 2.611, 3.355, 2.601, .088, .267, IRON, .022, .041, rim=SALT)
    if grade:
        m.plate(0, 2.638, 3.485, 2.437, .025, .017, BRONZE, .006, .008, rim=GILT, rear=False)
        for x in (-1.113, -.587, 0, .587, 1.113):
            m.stud(x, 2.709, 3.458, .023, SALT)


def signal_cage(m, grade):
    """A broad mounting foot and four cage rods stand around the live glass."""
    m.mount((0, 0, -2.6), tilt=-pi/2)
    base = [(.368, 2.835, INK, .55), (.338, 2.923, IRON, .98),
            (.284, 2.961, BRONZE, 1.1), (.237, 2.972, IRON, .77),
            (.223, 3.062, TEAL, .93), (.224, 3.081, GILT, 1.12),
            (.208, 3.109, IRON, .81)]
    lid = [(.206, 3.383, IRON, .55), (.211, 3.407, BRONZE, 1.14),
           (.179, 3.424, IRON, .97), (.131, 3.458, TEAL, 1.06),
           (.043, 3.475, BRONZE, 1.1)]
    if not grade:
        base = [base[k] for k in (0, 1, 3, 6)]
        lid = [lid[k] for k in (0, 1, 4)]
    n = (8, 12, 16)[grade]
    m.spin(0, 0, base, n)
    if grade:
        m.mould(0, 0, 3.034, .579, .602, .186, .108, .034, TEAL, rim=BRONZE,
                steps=grade, roll=grade)
    m.spin(0, 0, lid, n)
    m.face([(.206*cos(j*2*pi/n), .206*sin(j*2*pi/n), 3.383)
            for j in range(n-1, -1, -1)], IRON, .48)
    for s in (-1, 1):
        for t in (-1, 1):
            m.spin(s*.124, t*.124, [(.014, 3.086, INK, .54), (.014, 3.393, BRONZE, 1.0)],
                   6 if grade else 4, cap=False)


def lamp_socket(m, s, grade):
    m.mount((0, LAMP_RISE, 0), pi)
    x = .95*s
    # Raise both the working glass and the hood above the pilot without
    # changing the lamp anchor in the base scene.
    collar = [(.195, 3.221, INK, .53), (.187, 3.278, IRON, .91), (.173, 3.306, SALT, 1.18),
              (.166, 3.354, TEAL, .94), (.153, 3.373, BRONZE, 1.16),
              (.126, 3.377, GILT, 1.05), (.112, 3.369, IRON, .88),
              (.102, 3.328, INK, .55)]
    if grade < 2:
        collar = [collar[i] for i in ((0, 2, 4, 7) if not grade else (0, 2, 3, 4, 6, 7))]
    m.spin(x, 1.35, collar, (12, 16, 20)[grade], cap=False)
    if grade:
        # Rolled half-visor flares out solely over the upper semicircle.
        n = 4+4*grade
        for k in range(n):
            a, b = k*pi/n, (k+1)*pi/n
            def arc(angle, r, z):
                return (x + r*cos(angle), 1.35 + r*sin(angle), z)
            m.face([arc(a, .183, 3.288), arc(b, .183, 3.288),
                    arc(b, .182, 3.419), arc(a, .182, 3.419)], IRON, [.62,.62,.94,.94])
            m.face([arc(a, .164, 3.419), arc(b, .164, 3.419),
                    arc(b, .165, 3.288), arc(a, .165, 3.288)], INK, [.76,.76,.46,.46])
            m.face([arc(a, .182, 3.419), arc(b, .182, 3.419),
                    arc(b, .164, 3.419), arc(a, .164, 3.419)], BRONZE, 1.12)
        for a in (0, pi):
            row = [arc(a, .183, 3.288), arc(a, .182, 3.419),
                   arc(a, .164, 3.419), arc(a, .165, 3.288)]
            m.face(row if a == 0 else row[::-1], SALT)


def boarding(m, s, grade):
    """An uninterrupted grip on each leading post and a port-side ladder."""
    m.mount((0, 0, 0), yaw=s*pi/2)
    u = 3.206*s
    for y in (1.124, 2.496):
        m.plate(u, y, 1.327, .109, .144, .178, IRON, .024, .033, rim=SALT)
        m.plate(u, y, 1.437, .071, .083, .119, BRONZE, .018, .027, rim=GILT)
        if grade == 2:
            m.stud(u, y, 1.493, .022, SALT)
    m.mount((s*1.458, 0, -3.206), tilt=-pi/2)
    grip = [(.033, 1.146, INK, .47), (.033, 1.206, BRONZE, 1.09),
            (.024, 1.221, GILT, .99), (.024, 2.397, SALT, .94),
            (.033, 2.420, GILT, 1.13), (.033, 2.481, BRONZE, .61)]
    if not grade:
        grip = grip[:1] + grip[-1:]
    m.spin(0, 0, grip, (6, 8, 10)[grade], cap=False)
    if s < 0:
        return
    # Foremost wheel centre lies 2.4 m ahead of the pivot. At the closest
    # inner step corner the wheel still has more than 4 cm radial clearance.
    m.mount((0, 0, 0), yaw=pi/2)
    for x in (2.896, 3.22):
        m.plate(x, .626, 1.383, .063, .843, .096, IRON, .014, .024, rim=SALT)
        m.plate(x, .917, 1.314, .092, .158, .217, TEAL, .022, .037, rim=BRONZE)
        if grade == 2:
            for y in (.305, .651, .934):
                m.stud(x, y, 1.429, .026, BRONZE)
    m.mount((0, 0, 0), tilt=-pi/2)
    for h in (.272, .614, .986):
        m.plate(1.392, 3.056, h, .254, .398, .064, IRON, .012, .032, rim=SALT)
        if grade:
            m.plate(1.494, 3.056, h+.027, .027, .354, .022, BRONZE, .007, .012,
                    rim=GILT, rear=False)
        if grade == 2:
            for x in (1.367, 1.4, 1.433, 1.466):
                m.plate(x, 3.056, h+.03, .014, .247, .018, SALT, .005, rear=False)


def brow(grade):
    m = Coach()
    canopy(m, grade)
    signal_cage(m, grade)
    for s in (-1, 1):
        lamp_socket(m, s, grade)
        boarding(m, s, grade)
    return localize(m, BROW_ORIGIN)


def headlight(grade):
    """Warm glass inserts. Keep the donor's original unshaded material."""
    m = Coach()
    m.mount((0, LAMP_RISE, 0), pi)
    profile = [(.110, -.039, INK, .45), (.110, .017, INK, .49),
               (.102, .03, INK, .46), (.073, .04, INK, .84), (.039, .044, INK, 1)]
    if not grade:
        profile = profile[::2]
    m.spin(0, 0, profile, (8, 12, 20)[grade])
    return m


def beacon(grade):
    """Retain the full coloured aperture and the original local AABB."""
    m = Coach()
    m.mount((0, 0, 0), tilt=-pi/2)
    profile = [(.1115, -.16, INK, .48), (.148, -.136, INK, .88)]
    for i in range(1+grade*2):
        a = -.13 + .26*i/(1+grade*2)
        b = -.13 + .26*(i+1)/(1+grade*2)
        profile.extend([(.16, a+.005, INK, 1.0), (.16, b-.009, INK, .92),
                        (.148, b, INK, .56)])
    profile.append((.112, .16, INK, .53))
    m.spin(0, 0, profile, (8, 12, 16)[grade], cap=False)
    m.points = [(x*yard_lens.RADIAL_X, y, z) for x, y, z in m.points]
    return m


def head_tint(x, y, z, gain):
    # Give the outer flutes a warm amber return around the filament.
    r = hypot(x, y-LAMP_RISE)
    bloom = min(1, gain + .12*max(0, 1-abs(x+.045)/.025))
    return (bloom, bloom**1.5, bloom**(1.2+15*r))


def bevel_tint(x, y, z, gain):
    # The cylindrical lens has four bright faces, one per cage opening.
    r = max(.001, x*x+z*z)
    slope = min(1, abs(2*x*z)/r)
    return min(1, gain*(1.12 - .57*slope**2))


PARTS = {
    "CabShell": (shell, (2.6, 1.9, 2.3), (3900, 2200, 1000), (.022, .062)),
    "CabHood": (brow, None, (4300, 2700, 1250), (.022, .062)),
    "CabHeadlight": (headlight, None, (200, 135, 50), (.014, .042)),
    "CabBeacon": (beacon, yard_lens.GLOBE, (550, 285, 90), (.014, .042)),
}
NODES = [
    ("Cab", 5, "CabShell"),
    ("Slit", 6, "CabHood"),
    ("LampL", 8, "CabHeadlight"),
    ("LampR", 9, "CabHeadlight"),
    ("Beacon", 17, "CabBeacon"),
]


def inspect(name, m, grade):
    if name != "CabHood":
        return
    for x, y, z in m.points:
        y += BROW_ORIGIN[1]
        z += BROW_ORIGIN[2]
        if not (.199 < y < 3.49 and abs(x) <= 1.523 and -3.51 <= z <= -1.0):
            raise ValueError(f"Hood outside trim at {(x, y, z)}")
        if y < .86 and (abs(x) <= 1.20 or z >= -2.85):
            raise ValueError("Step clearance at the front wheel")
        if abs(x) > 1.3 and 1.086 <= y <= 1.164 and -2.932 <= z <= -1.369:
            raise ValueError("Obscured side lamp")
        if 3.11 < y < 3.38 and hypot(x, z+2.6) < .161:
            raise ValueError("Beacon glass intersects cage")


def mount(scene: str) -> str:
    """Override only presentation properties on the original five parts."""
    base = (yard.GAME / "d54/common/TransportCart.tscn").read_text(encoding="utf-8")
    link = 'id="throw_livery"]'
    if scene.count(link) != 1:
        raise ValueError("Missing carriage enamel")
    extra = []
    for key in PARTS:
        path = f"res://assets/client/greyline/fittings/{key}.tres"
        line = f'[ext_resource type="ArrayMesh" path="{path}" id="yard_{key}"]'
        if line not in scene:
            if path in scene or f'id="yard_{key}"' in scene:
                raise ValueError("Contradictory resource " + key)
            extra.append(line)
    finish = ('[ext_resource type="Material" path="res://assets/client/greyline/fittings/'
              'CabFinish.tres" id="yard_CabFinish"]')
    if finish not in scene:
        if 'id="yard_CabFinish"' in scene:
            raise ValueError("Conflicting windshield material")
        extra.append(finish)
    if extra:
        scene = scene.replace(link, link+"\n"+"\n".join(extra))
    # Preserve the original albedo, emission energy, shader mode and local
    # resource setting. Only opt in to the baked vertex tint.
    for source, name in (("Mat_lamp", "CabLens"), ("Mat_beacon", "CabStatus")):
        stock = f'[sub_resource type="StandardMaterial3D" id="{source}"]\n'
        properties = base.split(stock, 1)[1].split("\n\n", 1)[0]
        local = (
            f'[sub_resource type="StandardMaterial3D" id="{name}"]\n'
            f'{properties}\nvertex_color_use_as_albedo = true\n'
        )
        if local not in scene:
            if f'id="{name}"' in scene:
                raise ValueError(f"Conflicting {name}")
            at = scene.index("[sub_resource ")
            scene = scene[:at] + local + "\n" + scene[at:]
    for node, index, key in NODES:
        stock = yard.header(base, ".", node)
        group = "scene_surface" if node == "Cab" else "scene_surface_exempt"
        if f'"{group}"' not in stock[0]:
            raise ValueError(f"Unexpected inherited surface on {node}")
        parent = "Track/Cart"
        if f'[node name="{node}" parent="{parent}"' not in scene:
            if node == "Cab":
                raise ValueError("Missing inherited cab transform")
            after = {"Slit": "Cab", "LampL": "Plow", "LampR": "LampL", "Beacon": "CoreGlow"}[node]
            start = scene.index("\n[", yard.header(scene, parent, after).end())
            insert = f'[node name="{node}" parent="{parent}" index="{index}"]'
            scene = scene[:start] + "\n" + insert + "\n" + scene[start:]
        header = yard.header(scene, parent, node)
        if node == "Cab" and '"field_foreground"' not in header[0]:
            raise ValueError("Missing cab shot clearance")
        end = scene.index("\n[", header.end())
        body = scene[header.end():end]
        fields = {"mesh": f'ExtResource("yard_{key}")'}
        if node == "Cab":
            fields["material_override"] = 'ExtResource("yard_CabFinish")'
            previous = f"material_override = {yard.PAINT}"
            if 'mesh = ExtResource("yard_CabShell")' in body and previous in body.splitlines():
                body = body.replace(previous, 'material_override = ExtResource("yard_CabFinish")')
        elif node == "Slit":
            fields["material_override"] = yard.PAINT
        else:
            source = "CabStatus" if node == "Beacon" else "CabLens"
            fields["material_override"] = f'SubResource("{source}")'
        for prop, value in fields.items():
            line = f"{prop} = {value}"
            if line not in body.splitlines():
                if re.search(rf"^{prop} =", body, re.M):
                    raise ValueError(f"Refusing conflicting {node}.{prop}")
                body = "\n" + line + body
        scene = scene[:header.end()] + body + scene[end:]
    return scene


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    payload = {}
    for key in PARTS:
        body, counts = yard.encode(key, PARTS, IVORY, inspect)
        if key == "CabBeacon":
            body = yard_lens.glass(body, bevel_tint)
        if key == "CabHeadlight":
            body = yard_lens.glass(body, head_tint)
        payload[ROOT / (key + ".tres")] = body
        print(f"{key} triangles={counts} bytes={len(body)}")
    size = sum(map(len, payload.values()))
    if size > 820000:
        raise ValueError(f"Cab budget exceeded by {size-820000} bytes")
    for path, body in payload.items():
        if not path.exists() or path.read_bytes() != body:
            if args.attach or args.check:
                raise SystemExit("Rebuild " + path.name)
            path.write_bytes(body)
    if args.attach or args.check:
        scene = yard.SCENE.read_text(encoding="utf-8")
        target = mount(scene)
        if mount(target) != target:
            raise ValueError("Non-idempotent attachment")
        if target != scene:
            if args.check:
                raise SystemExit("Attach yard_cab.py to FieldRailyard")
            yard.SCENE.write_text(target, encoding="utf-8")
    print(f"YARD_CAB_BAKE_RESULT meshes=4 bytes={size} failures=0")


if __name__ == "__main__":
    main()

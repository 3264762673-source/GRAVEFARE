"""Bake the final station's flue windows, draw fans and condensate traps.

    python3 -B tools/field/pressure_house.py
    python3 -B tools/field/pressure_house.py --check

All coordinates are metres. The original yard owns the two power hall
doors, grilles, warning lamps, thick buttresses and collision. The fitted
parts sit entirely in the narrow clearances between those castings.
"""

from __future__ import annotations

import argparse
from math import cos, pi, sin
import struct

from line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL, packet
from mail_coach import Foundry

# Centres of individual bays. Z faces the local passenger. The eastern
# return is mounted at -90 degrees. Widths exclude the pier shoes and seals.
# For each entry, resource, wall and (centre along wall, clear width).
ROWS = {
    "Head": ("Draw", "N", [(15.31, 4.08)]),
    "Crown": ("Light", "N", [(19.53, 4.24)]),
    "Drums": ("Draw", "E", [(-20.12, 3.15), (-13.02, 2.93)]),
    "Rise": ("Light", "E", [(-16.00, 2.91)]),
    "Ward": ("Trap", "E", [(-9.61, 1.58), (-2.34, 1.53)]),
    "Exchange": ("Light", "E", [(1.49, 3.95), (6.50, 3.95)]),
    "Drain": ("Trap", "E", [(10.35, 1.58), (17.66, 1.59)]),
    "Return": ("Draw", "E", [(21.50, 3.94)]),
    "Gable": ("Light", "E", [(26.59, 4.12)]),
}


class Bay(Foundry):
    def __init__(self, grade: int, span: float):
        super().__init__()
        self.grade = grade
        self.fine = grade == 0
        self.cast = grade != 2
        self.span = span

    def fit(self, x, y, back, face, w, h, finish, rim=None, edge=0.0, corner=0.0, ao=1.0):
        """A panel has no unseen back. At distance only its face is retained."""
        if not self.cast or (not self.fine and face - back < .046):
            a, b = w * .5, h * .5
            self.face([(x-a, y-b, face), (x+a, y-b, face),
                       (x+a, y+b, face), (x-a, y+b, face)], finish, ao)
            return
        self.plate(x, y, (back+face)*.5, w, h, face-back, finish, edge if self.fine else 0,
                   corner if self.fine else 0, rim=rim, rear=False, ao=ao)

    def jamb(self):
        """Deep stills and a cast band follow the level of the original pier shoes."""
        s = self.span
        self.fit(0, 2.707, -.016, .019, s, 5.37, INK, IRON, .013, .091, .69)
        self.fit(0, .602, .012, .052, s-.047, 1.12, TEAL, IRON, .019, .039)
        self.fit(0, .179, -.013, .124, s, .311, IRON, SALT, .028)
        self.fit(0, 1.178, .009, .135, s-.032, .146, IRON, BRONZE, .027)
        self.fit(0, 5.307, .006, .211, s, .159, TEAL, BRONZE, .024)
        for k in (-1, 1):
            x = k*(s*.5-.095)
            self.fit(x, 3.238, .012, .107, .137, 3.971, TEAL, IRON, .022)
            if self.cast:
                self.fit(x, 1.431, .059, .153, .189, .356, IRON, BRONZE, .022, .049)
                self.fit(x, 5.086, .098, .19, .186, .24, BRONZE, GILT, .018, .034)
        if not self.cast:
            return
        self.fit(0, .317, .078, .133, s-.108, .048, BRONZE, GILT, .009)
        self.fit(0, 1.101, .059, .112, s-.14, .028, GILT, BRONZE, .007)
        self.fit(0, 5.196, .037, .15, s-.392, .054, GILT, BRONZE, .009)
        count = 4 if s > 2 else 2
        pitch = (s-.125)/count
        for i in range(count):
            x = (i+.5-count/2)*pitch
            self.fit(x, .738, .051, .075, pitch-.037, .648, IRON, BRONZE, .015, .069)
            self.fit(x, .737, .074, .081, pitch-.117, .546, INK, corner=.064, ao=.82)
            self.fit(x, .732, .078, .087, pitch-.18, .454, TEAL, IRON, .006, .046)
            if self.fine:
                for k in (-1, 1):
                    self.stud(x + k*(pitch*.5-.10), .953, .083, .028, BRONZE)
                    self.stud(x + k*(pitch*.5-.10), .509, .083, .026, SALT)


def grille(m, x, y, width, height, count):
    """The lip of each blade projects over the next. Broad faces survive the mid mesh."""
    m.fit(x, y, .017, .05, width, height, INK, IRON, .013, .064, .58)
    if not m.cast:
        return
    pitch = height/count
    a, b = x-width*.5+.034, x+width*.5-.034
    for i in range(count):
        c = y+height*.5-i*pitch-.017
        f = c-.67*pitch
        m.face([(a, f, .119), (b, f, .119), (b, c, .055), (a, c, .055)],
               IRON, (.95, 1.04, .57, .61))
        if m.fine:
            m.face([(a, f-.024, .122), (b, f-.024, .122),
                    (b, f, .119), (a, f, .119)], BRONZE, (.57, .76, 1.07, 1.07))
            for p in (a, b):
                side = [(p, f-.024, .122), (p, c, .055), (p, f-.024, .055)]
                m.face(side if p == a else side[::-1], INK, .65)


def draw_fan(grade):
    m = Bay(grade, 4.0)
    m.jamb()
    m.fit(0, 3.25, .015, .047, 3.58, 3.828, TEAL, BRONZE, .021, .169, .89)
    m.fit(0, 3.247, .034, .057, 3.424, 3.668, INK, IRON, .012, .338, .96)
    y = 3.239
    pieces = (32, 22, 14)[grade]
    # Aged copper fixed ring. The tunnel and shut vanes remain entirely
    # behind this lip, unlike the floor dials on the active play route.
    ring = [(.035, 1.648, .53), (.139, 1.622, .87), (.177, 1.585, 1.16),
            (.181, 1.469, .93), (.16, 1.414, .73), (.081, 1.386, .47)]
    if not m.fine:
        ring = [ring[0], ring[2], ring[4]]
    m.turn(0, y, 0, BRONZE, ring, pieces, closed=False)
    if m.cast:
        m.turn(0, y, 0, IRON, [(.085, 1.382, .66), (.141, 1.378, .97),
                                (.149, 1.31, 1.12), (.116, 1.28, .73)], pieces, closed=False)
    # A few blades still carry the warm oxide of older replacement stock.
    for n in range(10):
        metal = BRONZE if n == 4 else TEAL
        phase = (.2*n+.04)*pi

        def vane(radius, bias, depth):
            return radius*cos(phase + bias), y+radius*sin(phase+bias), depth

        # The material stream reserves bank 16 for the moving blades.
        # Each blade has a narrow polished fold and a broad face in shade.
        a = vane(.403, -.177, .142)
        b = vane(1.281, .02, .114)
        c = vane(1.296, .466, .072)
        d = vane(.403, .353, .098)
        m.face([a, b, c], 16+metal, (.81, 1.02, .41))
        m.face([a, c, d], 16+metal, (.81, .41, .58))
        if m.cast:
            e = vane(1.282, -.028, .113)
            f = vane(.41, -.24, .143)
            m.face([f, e, b], 16+SALT, (.54, .78, 1.12))
            m.face([f, b, a], 16+SALT, (.54, 1.12, .77))
        if m.fine:
            m.stud(1.517*cos(phase), y+1.517*sin(phase), .176, .019, IRON)
    m.turn(0, y, 0, IRON, [(.052, .417, .46), (.179, .444, .94), (.207, .379, 1.18)],
           (16, 12, 8)[grade])
    if m.cast:
        m.turn(0, y, 0, BRONZE, [(.195, .328, .74), (.222, .321, 1.09), (.241, .222, .92)],
               (12, 8)[grade])
        for k in (-1, 1):
            for side in (-1, 1):
                x = k*1.476
                h = y+side*1.475
                m.plate(x, h, .086, .391, .464, .089, IRON,
                        .021 if m.fine else 0, .096 if m.fine else 0, rim=BRONZE, rear=False)
                if m.fine:
                    m.screw(x, h, .1305, .075, SALT, k*side*.813, True)
    if m.fine:
        m.screw(0, y, .241, .151, IRON, .72, True)
    for sign in (-1, 1):
        m.fit(0, y+sign*1.754, .045, .071, 1.929, .084, IRON, BRONZE, .011, .037)
        for j in (-1, 0, 1):
            m.fit(j*.432, y+sign*1.754, .067, .074, .323, .029, GLAZE)
    return m


def flue_light(grade):
    m = Bay(grade, 4.0)
    m.jamb()
    # Several occupied panes beneath a radial fanlight. The thin jambs and
    # most of the lamps sit in shadow, well below an objective's luminance.
    grille(m, 0, 1.788, 3.391, .859, 6)
    for k in (-1, 1):
        m.fit(k*.93, 1.772, .013, .137, .108, .914, IRON, GILT, .014)
    m.fit(0, 2.27, .018, .141, 3.575, .164, TEAL, BRONZE, .027)
    y = 3.812
    for j in range(-2, 3):
        # Bank 32 is backlit glass, with the outer lights on the core circuit.
        finish = 32+GLASS if abs(j) == 2 else 32+GLAZE if j else GLAZE
        x = j*.638
        m.fit(x, 3.097, .02, .044, .603, 1.45, finish, IRON, .017, .043, .78)
        if j == 0:
            for i in range(3):
                m.fit(x, 2.624+i*.482, .044, .051, .518, .39, 11, ao=.62)
        if m.cast:
            for k in (-1, 1):
                m.fit(x+k*.119, 3.105, .044, .078, .025, 1.427, IRON)
        m.fit(x-.308, 3.081, .022, .108, .052, 1.492, TEAL, BRONZE, .013)
    for k in (-1, 1):
        m.fit(k*1.657, 3.073, .018, .117, .145, 1.529, TEAL, BRONZE, .021)
    if m.cast:
        for h in (2.86, 3.334):
            m.fit(0, h, .079, .125, 3.258, .053, TEAL, IRON, .014)
    rx, ry = 1.63, 1.172
    pieces = 12 if m.cast else 8
    arc = [(cos(i*pi/pieces), sin(i*pi/pieces)) for i in range(pieces+1)]
    for n in range(pieces):
        a, b = arc[n], arc[n+1]
        tip, end = (rx*a[0], y+ry*a[1]), (rx*b[0], y+ry*b[1])
        m.face([(0, y, .048), (*tip, .048), (*end, .048)],
               GLASS if n//2 in (0, 3, 5) else GLAZE, (.66, .9, .9))
        if n and m.cast:
            m.trace([(.242*a[0], y+.183*a[1]), tip], .077,
                    .058 if n % 2 == 0 else .034, .072, IRON, BRONZE, rear=False)
    m.arc(0, y, .068, rx, ry, 0, 180, .133, .126, IRON, BRONZE, steps=pieces, rear=False)
    if m.cast:
        m.arc(0, y, .102, rx-.185, ry-.148, 0, 180, .048, .05,
              TEAL, BRONZE, steps=pieces, rear=False)
        m.arc(0, y, .098, .748, .505, 0, 180, .067, .076,
              IRON, GILT, steps=8, rear=False)
    m.fit(0, y, .049, .163, 3.601, .139, IRON, BRONZE, .021)
    m.turn(0, y, 0, BRONZE, [(.052, .272, .56), (.151, .263, 1.07), (.177, .206, 1.03)],
           (16, 12, 6)[grade])
    if m.fine:
        m.screw(0, y, .177, .115, IRON, .3, True)
        for k in (-1, 1):
            for i in range(3):
                m.stud(k*(.653+i*.456), y, .1625, .039, SALT)
            for i in range(4):
                # Stepped, blind spandrels.
                x = k*(1.578-.162*i)
                h = 4.31+.185*i
                m.fit(x, 4.97-(4.97-h)*.5, .017, .064, .126, 5.01-h,
                      IRON, TEAL, .013, .023)
    return m


def trap(grade):
    m = Bay(grade, 1.6)
    m.jamb()
    # Warm return pipe with porcelain couplings and a pair of clamping shoes.
    m.fit(0, 3.205, .014, .036, 1.171, 3.774, IRON, TEAL, .013, .116, .73)
    m.fit(0, 3.208, .035, .044, 1.074, 3.627, INK, corner=.141, ao=.71)
    for k in (-1, 1):
        x = k*.313
        m.mount((0, 0, .035), 0, -pi/2)
        m.turn(x, 0, 0, BRONZE if k < 0 else TEAL,
               [(1.336, .139, .45), (1.702, .116, .91),
                (4.776, .116, 1.04), (5.113, .145, .62)], (12, 8, 6)[grade], closed=False)
        if m.cast:
            for h in (1.725, 3.737, 4.847):
                m.turn(x, 0, h, SALT,
                       [(-.08, .122, .73), (-.053, .143, 1), (.045, .143, 1), (.068, .119, .65)],
                       (12, 8)[grade], closed=False)
    m.mount((0, 0, 0))
    for h in (1.43, 3.411, 5.06):
        m.fit(0, h, .051, .163, 1.212, .192, TEAL, BRONZE, .021, .063)
        if m.cast:
            for k in (-1, 1):
                m.stud(k*.478, h, .162, .037, SALT)
    m.fit(0, 2.576, .042, .162, 1.067, .973, INK, BRONZE, .031, .186)
    m.fit(0, 2.58, .151, .174, .891, .774, IRON, SALT, .012, .123)
    if m.cast:
        for i in range(4):
            m.fit(0, 2.36+i*.143, .166, .188, .644, .082, INK, BRONZE, .008, .029)
        if m.fine:
            for k in (-1, 1):
                for h in (2.252, 2.911):
                    m.stud(k*.372, h, .164, .036, BRONZE)
    return m


TOOLS = {"Draw": draw_fan, "Light": flue_light, "Trap": trap}


def pack(parts):
    """Share matching vertices across distances, including normal and UV seams."""
    mesh = Foundry()
    pool = {}
    levels = []
    for part in parts:
        indices = []
        low, high = zip(*[(min(axis), max(axis)) for axis in zip(*part.points)])
        assert low[0] >= -part.span/2-.001 and high[0] <= part.span/2+.001
        assert low[1] > .012 and high[1] < 5.416
        assert low[2] >= -.14 and high[2] < .31
        assert max(p[2] for p in part.points if p[1] < 2.22) < .19
        for i in part.indices:
            pos = tuple(round(v, 7) for v in part.points[i])
            normal = bytes(part.bases[8*i:8*i+8])
            mark = bytes(part.attributes[8*i:8*i+8])
            key = (pos, normal, mark)
            if key not in pool:
                pool[key] = len(mesh.points)
                mesh.points.append(pos)
                mesh.bases.extend(normal)
                mesh.attributes.extend(mark)
            indices.append(pool[key])
        levels.append(indices)
    mesh.indices = levels[0]
    assert len(mesh.points) < 65536
    lods = []
    for threshold, indices in zip((.022, .062), levels[1:]):
        data = packet(struct.pack(f"<{len(indices)}H", *indices))
        lods.append(f'{threshold}, PackedByteArray("{data}")')
    return mesh.text().replace('"primitive": 3', '"lods": ['+', '.join(lods)+'],\n"primitive": 3')


def assembly():
    result = ['[gd_scene format=3]', '']
    root = 'res://assets/client/greyline/fittings/'
    for key in TOOLS:
        result.append(f'[ext_resource type="ArrayMesh" path="{root}Pressure{key}.tres" id="{key}"]')
    result.extend([
        f'[ext_resource type="Shader" path="{root}pressure_house.gdshader" id="draft"]',
        '[ext_resource type="Texture2D" path="res://assets/v2_hall/textures/v2_iron_albedo.png" id="wear"]',
        '[ext_resource type="Texture2D" path="res://assets/v2_hall/textures/v2_iron_normal.png" id="relief"]',
        '[ext_resource type="Script" path="res://game/greyline/dawn/pressure_house.gd" id="control"]',
        '', '[sub_resource type="ShaderMaterial" id="finish"]', 'resource_local_to_scene = true',
        'shader = ExtResource("draft")', 'shader_parameter/tooth = ExtResource("wear")',
        'shader_parameter/knurl = ExtResource("relief")', ''])
    occupied = {"N": [], "E": []}
    for name, (part, wall, bays) in ROWS.items():
        cells = []
        for at, span in bays:
            scale = span / (1.6 if part == "Trap" else 4)
            low, high = at-span*.5, at+span*.5
            if wall == "N":
                assert low > 13.14 and high < 21.72
                cells += [1*scale, 0, 0, at, 0, 1, 0, 0, 0, 0, 1, -22]
            else:
                assert low > -21.79 and high < 28.86
                for pier in (-18, -11, -1, 4, 9, 19, 24):
                    assert low > pier+.45 or high < pier-.45, (name, pier)
                for gate in (-6, 14):
                    assert low > gate+2.79 or high < gate-2.79
                cells += [0, 0, -1, 22, 0, 1, 0, 0, scale, 0, 0, at]
            assert not any(low < b and high > a for a, b in occupied[wall])
            occupied[wall].append((low, high))
        data = ', '.join(f'{v:.6g}' for v in cells)
        result.extend([f'[sub_resource type="MultiMesh" id="{name}"]',
                       'transform_format = 1', f'instance_count = {len(bays)}',
                       f'mesh = ExtResource("{part}")',
                       f'buffer = PackedFloat32Array({data})', ''])
    result.append('[node name="PressureHouse" type="Node3D"]')
    result.append('script = ExtResource("control")')
    for name in ROWS:
        result.extend(['', f'[node name="{name}" type="MultiMeshInstance3D" parent="."]',
                       'material_override = SubResource("finish")',
                       'cast_shadow = 0', f'multimesh = SubResource("{name}")'])
    return '\n'.join(result)+'\n'


def bake(check=False):
    bodies = {"House.tscn": assembly()}
    for key, form in TOOLS.items():
        versions = [form(grade) for grade in range(3)]
        bodies[key+'.tres'] = pack(versions)
        counts = [len(m.indices)//3 for m in versions]
        print(key, counts, 'triangles')
        assert counts[0] > counts[1] > counts[2]
    for suffix, text in bodies.items():
        out = ROOT / ("Pressure"+suffix)
        if check:
            if out.read_text() != text:
                raise ValueError(f"Rebuild {out.name}")
        else:
            out.write_text(text)
    print(f'PRESSURE_BAKE_RESULT checks={len(bodies)} bays={sum(len(x[2]) for x in ROWS.values())}'
          f' bytes={sum(len(x) for x in bodies.values())} failures=0')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    bake(parser.parse_args().check)

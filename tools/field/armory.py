"""Bake the Grey Line view props and their matching depot silhouettes.

Run from the project root with Python 3.9+ (no packages).
    python3 -B tools/field/armory.py
    python3 -B tools/field/armory.py --check

Only the static meshes and scene graphs go into the client pack. The moving
part names and pivots belong to ViewModel. See armory_mesh for coordinates.
"""

from __future__ import annotations

import argparse
from math import atan2, pi
from pathlib import Path

from armory_mesh import (
    BLUE, BRASS, COAL, COPPER, CREAM, DARK, GOLD, IRON, LEATHER,
    LUMEN, MOSS, NICKEL, OCHRE, OIL, OXIDE, RUBBER, SLATE, STEEL, TEAL,
    VOID, Exhibit, Part, circle, sub, surface, vector,
)

BASE = "assets/client/greyline/armory"
OUT = Path(__file__).resolve().parents[2] / BASE
ORIGIN = (0, 0, 0)

# The ordinary railway issue shares subdued hardware. Distinct furniture
# and the exposed cartridge cases are authored separately in each recipe.
BLUED = ("2d343c", 1)
GUNMETAL = ("4c5458", 1)
SATIN_GREY = ("48535a", 3)
PEWTER = ("797b77", 1)
SMOKED_NICKEL = ("85847d", 1)
CASE_STEEL = ("595650", 1)
PHOSPHATE = ("41463e", 3)
OILED_WALNUT = ("543a2c", 4)
ELM = ("77553a", 4)
ROSEWOOD = ("684132", 4)
SADDLE = ("49372c", 5)
CANVAS = ("736b50", 5)
AGED_BRASS = ("97805d", 2)
SHELL_RED = ("733b32", 3)
ISSUE_HARDWARE = {
    IRON: BLUED, SLATE: GUNMETAL, STEEL: ("62696b", 1), NICKEL: PEWTER,
    BRASS: GUNMETAL, GOLD: PEWTER, LEATHER: SADDLE,
    LUMEN: ("b4b59e", 6), COAL: ("b19c73", 6),
}


class Prop:
    def __init__(self, name, muzzle, eject, support, sight, *, body="House", display=False):
        self.name = name
        self.section = Exhibit if display else Part
        self.markers = {"Grip": ORIGIN, "Muzzle": muzzle, "ShellEject": eject,
                        "Support": support, "SightMount": sight, "GripOrigin": ORIGIN,
                        "MuzzlePoint": muzzle, "EjectPoint": eject, "LeftHandGrip": support}
        self.parts = {}
        self.body = self.part(body)

    def part(self, name, pivot=ORIGIN, parent="."):
        assert name not in self.parts
        part = self.section(pivot, parent)
        self.parts[name] = part
        if name == "Magazine":
            self.markers["MagWell"] = pivot
        return part


def grip(p, mat=RUBBER, end=IRON, *, top=54, short=False, bow=1, dropped=False):
    # Taper near the thumb, swell at the palm and flare below the little finger.
    foot = -96 if short else -113
    p.span([(foot, -24*bow, 38, 54, 9), (foot+8, -23*bow, 42, 57, 11),
            (-56, -13*bow, 41, 58, 10), (-3, 0, 38, 52, 10),
            (top-11, 4, 35, 48, 9), (top, 7, 42, 57, 8)], mat, vertical=True)
    p.span([(foot-6, -26*bow, 40, 55, 8), (foot-3, -25*bow, 46, 62, 9),
            (foot+6, -23*bow, 45, 62, 8), (foot+9, -22*bow, 41, 58, 8)],
           end, rim=STEEL, vertical=True)
    for sign, side in [(-1, "port"), (1, "right")]:
        cheek = [(-39*bow, foot+12), (-17*bow, 1), (-9*bow, 15),
                 (17, 11), (19, -9), (3, foot+19), (-9*bow, foot+10)]
        p.cheek(sign*19, 5.6, cheek, mat if mat != RUBBER else IRON, 1.5)
        p.stud(sign*22, -2, -1, 4, side, BRASS)
        p.stud(sign*22, foot+21, -17*bow, 4, side, BRASS)
        with p.closeup():
            for i in range(6):
                p.trim(sign*22, 1.4, [(-12-i*2*bow, -17-i*8), (11-i*2*bow, -12-i*8)], 2., DARK)
    # The lower bow really is an open sweep. Keep daylight around the trigger.
    if dropped:
        p.trim(0, 14, [(8, -29), (32, -34), (61, -34), (73, -26), (78, -14), (79, 4)], 7, end)
        p.trim(0, 10, [(50, 4), (40, -5), (39, -17), (50, -24)], 6, BRASS)
    else:
        p.trim(0, 15, [(9, -7), (59, -9), (71, -2), (78, top-18), (80, top)], 7, end)
        p.trim(0, 10, [(47, top), (40, top-16), (39, 14), (44, 6), (53, 4)], 6, BRASS)


def sight(p, s, y, *, x=0, size=1., material=IRON, signal=LUMEN):
    # Raised paired ears, an open notch and two enamel inserts facing the eye.
    w = size
    p.block(x, y+2*w, s, 44*w, 10*w, 26*w, material, 3*w, 1.6*w, STEEL)
    for sign in (-1, 1):
        a = x + sign*14*w
        p.block(a, y+11*w, s, 12*w, 19*w, 23*w, material, 3*w, 1.5*w, SLATE)
        p.block(a, y+14*w, s-11.8*w, 5*w, 5*w, 2*w, signal, 1*w)
    p.block(x, y+6.3*w, s-12*w, 17*w, 2*w, 3*w, BRASS, .5*w)


def foresight(p, s, y, size=1., x=0):
    w = size
    p.cheek(x, 12*w, [(s-15*w, y), (s-6*w, y+12*w), (s-5*w, y+20*w),
                      (s+6*w, y+20*w), (s+8*w, y+8*w), (s+11*w, y)], IRON, 1.2*w)
    p.block(x, y+18*w, s, 5*w, 6*w, 12*w, COAL, w)


def shoulder(p, s, y, mat=TEAL, drop=39, length=154):
    # Open heel on a twin strut. The smaller collar is set into the stock socket.
    heel = s-length
    p.span([(heel, y-drop, 39, 42, 8), (heel+47, y-drop*.48, 40, 44, 11),
            (s-34, y, 37, 35, 7), (s, y, 43, 40, 10)], IRON)
    p.cheek(0, 39, [(heel-9, y-drop-74), (heel+6, y-drop-73),
                     (s-13, y-11), (s-38, y-8), (heel+22, y-drop-42),
                     (heel+19, y-drop), (heel-5, y-drop+20)], mat, 3)
    p.cheek(0, 51, [(heel-18, y-drop+16), (heel-16, y-drop-69),
                     (heel-8, y-drop-77), (heel+4, y-drop-72), (heel, y-drop+21)],
            RUBBER, 4)
    p.span([(heel+5, y-drop+14, 43, 25, 7), (heel+38, y-drop*.61+18, 48, 26, 8),
            (s-39, y+16, 45, 19, 6), (s-28, y+13, 36, 11, 4)], mat, rim=LEATHER)
    p.stud(-22, y, s-31, 5)


def bolter(display=False):
    gun = Prop("LastLight", (0, 109.7, 559.3), (50.9, 125.3, 144.9),
               (0, 47, 372.1), (0, 169, 69), display=display)
    p = gun.body
    grip(p, LEATHER, IRON, top=57)
    shoulder(p, -16, 68, OIL, drop=57, length=159)
    # A round-shouldered, partly armoured body with a recessed breech.
    p.span([(-42, 100, 62, 74, 16), (-27, 100, 85, 97, 19),
            (12, 102, 94, 116, 21), (228, 102, 94, 116, 21),
            (293, 109, 82, 102, 18), (308, 110, 74, 88, 14)],
           [IRON, SLATE, IRON, OIL, STEEL])
    p.block(0, 59, 161, 83, 39, 261, OIL, 9, 5, SLATE)
    p.block(0, 40, 207, 90, 30, 133, IRON, 9, 4, STEEL)
    p.block(0, 31, 207, 92, 15, 136, TEAL, 5, 2, BRASS)
    p.block(0, 156, 154, 65, 22, 270, DARK, 6, 3)
    p.block(0, 166, 154, 40, 9, 249, TEAL, 3, 2, STEEL)
    # Hinged rear cap, with the pressure glass let into its port shoulder.
    p.block(0, 117, -7, 104, 106, 51, OXIDE, 22, 6, COPPER)
    p.block(0, 117, 17, 107, 109, 12, CREAM, 22, 2, BRASS)
    p.block(0, 122, -31, 79, 73, 20, IRON, 13, 3, STEEL)
    p.badge(3, 4, 124, -41, 44, 43, rim=GOLD)
    p.tube(-47, 121, [(-43, 28), (-36, 33), (-2, 33), (18, 27)],
           [BRASS, OIL, IRON], 16)
    p.ring(-47, 121, -40, 8, 32, BRASS, 20)
    p.badge(0, -47, 121, -44, 49, rim=GOLD, cant=-.11)
    p.stud(31, 111, -41, 4, "rear")
    p.stud(31, 135, -41, 4, "rear")
    for sign, axis in [(-1, "port"), (1, "right")]:
        p.cheek(48*sign, 10, [(25, 90), (38, 84), (247, 84), (265, 109),
                               (265, 141), (246, 154), (45, 154), (25, 141)], TEAL, 3)
        p.block(50*sign, 77, 145, 10, 12, 222, DARK, 3)
        for s in (42, 245):
            p.stud(53*sign, 128, s, 5, axis, NICKEL)
            p.stud(53*sign, 97, s, 4, axis, BRASS)
        p.trim(51*sign, 8, [(61, 61), (204, 61), (228, 70)], 6, BRASS)
    # Keep the gold wing as one small, separately inspectable surface.
    wing = gun.part("Wing")
    wing.badge(4, -54, 120, 145, 113, 55, "port", BRASS)
    for dy in (0, 11, 22):
        for sign in (-1, 1):
            wing.trim(-55, 4, [(145+sign*52, 135-dy), (145+sign*(85-dy*.59), 135-dy)], 6, GOLD)
    p.badge(8, 54, 120, 148, 112, 53, "right")
    # The sliding top handle has room for the entire inherited stroke.
    slide = gun.part("ChargingHandle", (47, 148.8, 105.7))
    p.block(0, 172, 144, 23, 6, 242, VOID, 2)
    slide.block(0, 177, 131, 25, 12, 82, IRON, 3, 2, STEEL)
    slide.block(0, 183, 106, 72, 17, 25, STEEL, 4, 2, NICKEL)
    for x in (-33, 33):
        slide.block(x, 181, 106, 17, 20, 36, OXIDE, 4, 3, COPPER)
        slide.stud(x, 181, 88, 4, "rear", BRASS)
    sight(p, 213, 172, size=.93)
    p.tube(0, 110, [(281, 34), (316, 29), (473, 29), (495, 32), (515, 32)],
           [SLATE, DARK, IRON, BRASS], 14)
    # The long shroud has open windows around the barrel and glow rail.
    p.block(0, 150, 381, 60, 21, 193, OXIDE, 7, 4, COPPER)
    p.span([(270, 52, 63, 41, 8), (312, 50, 85, 53, 13), (393, 48, 83, 56, 14),
            (453, 62, 72, 34, 9), (467, 67, 53, 18, 5)], RUBBER, rim=IRON)
    for i, s in enumerate((289, 327, 366, 405, 446, 465)):
        p.ring(0, 110, s, 15 if i in (0, 5) else 9, 50,
               BRASS if i in (0, 5) else TEAL, 10, 40)
    for x in (-36, 36):
        p.block(x, 83, 375, 12, 17, 176, OIL, 3, 2)
    p.block(0, 157, 351, 18, 12, 117, OIL, 3)
    with p.closeup():
        for s in range(301, 408, 15):
            p.block(0, 164, s, 41, 6, 8, STEEL, 2, 1)
        for s in range(316, 402, 17):
            p.block(0, 49, s, 87, 58, 6, LEATHER, 14)
    foresight(p, 449, 158, 1.09)
    p.ring(0, 110, 490, 20, 37, OXIDE)
    p.tube(0, 109.7, [(505, 29), (518, 39), (548, 39), (559.3, 34)],
           [STEEL, IRON, NICKEL], 12, 23, pi/12)
    for s in (523, 542):
        p.ring(0, 109.7, s, 7, 42, BRASS if s == 523 else SLATE, 12, 36)
    mag = gun.part("Magazine", (0, -23.5, 211.5))
    mag.span([(-153, 222, 74, 103, 9), (-142, 221, 82, 110, 10),
              (-35, 211, 78, 106, 12), (35, 209, 77, 105, 12)], OIL, vertical=True)
    mag.block(0, -145, 222, 87, 19, 115, IRON, 6, 4, STEEL)
    for x in (-40, 40):
        for s in (175, 201, 227, 253):
            mag.trim(x, 4, [(s+11, -130), (s, -32), (s, 23)], 9, SLATE)
    mag.block(0, -102, 220, 86, 18, 113, OXIDE, 5, 2)
    mag.badge(6, 0, -99, 162, 47, 24)
    heat = gun.part("HeatStrip")
    for x in (-31, 31):
        heat.tube(x, 117, [(290, 5), (465, 5)], COAL, 8)
    heat.block(0, 158, -33, 32, 5, 3, LUMEN, 1)
    return gun


def service_finish(gun):
    """Finish the common fittings at bake time for both held and rack parts.

    Blued edges catch less polish than the bright trim on the special weapons.
    Preserve the high spots, handling wear and cavity light on each face.
    """
    for part in gun.parts.values():
        part.faces = [(verts, ISSUE_HARDWARE.get(mat, mat), wear*.81, shade, uv, small)
                      for verts, mat, wear, shade, uv, small in part.faces]
    return gun


def stamp_07(part, y, rear):
    # A small unframed works mark, carried by the slide. Match the rear
    # drawing plane used for slotted fasteners and omit it at rack distance.
    with part.closeup():
        for stroke in (
            [(-7,-3), (-5,-3), (-5,3), (-7,3)],
            [(-2,-3), (0,-3), (0,3), (-2,3)],
            [(-7,3), (0,3), (-1.5,4.5), (-5.5,4.5)],
            [(-5.5,-4.5), (-1.5,-4.5), (0,-3), (-7,-3)],
            [(1.5,2.8), (8,2.8), (8,4.5), (1.5,4.5)],
            [(2,-4.5), (4,-4.5), (8,2.8), (6,2.8)],
        ):
            part.face([(x, y+v, rear-.12) for x, v in stroke], PEWTER, .12)


def pistol(display=False):
    gun = Prop("NightPass", (0, 62, 173), (13, 74, 52), (-14, -23, 14), (0, 94, -13), display=display)
    p = gun.body
    grip(p, RUBBER, PHOSPHATE, short=True, top=37)
    p.cheek(0, 41, [(-46, 47), (-22, 28), (27, 24), (61, 31), (145, 26),
                    (152, 32), (153, 51), (-44, 51)], PHOSPHATE, 2.6)
    p.cheek(0, 31, [(83, 33), (95, 17), (139, 17), (154, 31), (145, 36)], IRON, 2)
    p.block(0, 45, 49, 44, 8, 191, DARK, 2, 1)
    p.tube(0, 62, [(16, 14), (55, 13), (161, 13), (169, 16), (173, 15)],
           [GOLD, SLATE, BRASS, STEEL], 12, 8)
    p.block(0, 76, 50, 30, 19, 71, BRASS, 5, 3, NICKEL)
    p.block(0, 86, 50, 17, 3, 39, STEEL, 1)
    p.ring(0, 62, 168, 6, 16.6, BRASS, 12, 13)
    # Replace the slide's centre with an open-top window onto the fixed barrel.
    slide = gun.part("Slide", (0, 79, -16))
    slide.span([(-45, 70, 35, 36, 6), (-39, 70, 49, 48, 9),
                (17, 70, 49, 48, 9), (25, 70, 45, 46, 9)], SATIN_GREY, rim=STEEL)
    slide.span([(78, 70, 45, 46, 9), (84, 70, 49, 48, 9),
                (145, 70, 49, 48, 9), (158, 69, 39, 42, 9)], SATIN_GREY, rim=STEEL)
    # Bored nose instead of a closed end-cap over the muzzle.
    slide.ring(0, 62, 161, 9, 21, IRON, 12, 16)
    slide.block(-19, 82, 51, 10, 21, 78, SATIN_GREY, 3, 2, SLATE)
    for x in (-20, 20):
        slide.block(x, 62, 54, 9, 29, 81, SLATE, 3, 2, STEEL)
        slide.block(x, 54, 51, 11, 3, 195, DARK, 1, .6, SLATE)
        p.block(x, 36, 30, 9, 9, 41, STEEL, 2, 1)
        p.stud(x*1.23, 37, 13, 3.2, "port" if x < 0 else "right")
        with slide.closeup():
            for s in (-31, -23, -15, -7, 1, 106, 114, 122, 130, 138):
                slide.trim(24.3 if x > 0 else -24.3, 2.8,
                           [(s-2, 61), (s+5, 84)], 4, DARK)
    slide.block(0, 74, -44, 32, 31, 6, IRON, 5, 1.2, SLATE)
    stamp_07(slide, 74, -47)
    slide.block(0, 93, 112, 22, 4, 56, DARK, 1)
    with slide.closeup():
        for x in (-6, 0, 6):
            slide.block(x, 95, 111, 2, 1.4, 49, GUNMETAL, .4)
    slide.block(0, 48, -43, 26, 7, 15, DARK, 2)
    sight(slide, -19, 94, size=.88)
    foresight(slide, 141, 93, .73)
    p.block(0, 27, 107, 36, 11, 64, DARK, 3, 2)
    for s in (93, 105, 117, 129):
        p.block(0, 20, s, 31, 6, 7, STEEL, 1)
    mag = gun.part("Magazine", (0, 36, 17))
    mag.span([(-109, -27, 30, 44, 5), (-69, -17, 29, 42, 5),
              (25, 4, 28, 40, 5)], STEEL, vertical=True)
    mag.block(0, -109, -26, 45, 15, 64, RUBBER, 4, 2, IRON)
    mag.block(0, -112, -26, 46, 4, 65, PHOSPHATE, 1.6)
    return service_finish(gun)


def revolver(display=False):
    gun = Prop("SixOClock", (0, 62, 340), (20, 40, 60), (-14, -30, 20), (0, 95, 8), display=display)
    p = gun.body
    grip(p, ROSEWOOD, BLUED, short=True, top=52, bow=1.35, dropped=True)
    # Saddle around the spinning drum. A low heel and high hammer make
    # the back silhouette different from the compact slide of Night Pass.
    p.cheek(0, 47, [(-37, 12), (0, 25), (21, 26), (21, 80), (8, 92),
                    (-23, 83), (-37, 61), (-44, 40)], SMOKED_NICKEL, 4, STEEL)
    p.tube(0, 44, [(-23, 23), (-5, 38), (14, 40), (19, 38)],
           [IRON, STEEL, BRASS], 16)
    p.cheek(0, 40, [(9, 3), (22, -5), (106, -5), (118, 24), (157, 43),
                    (147, 76), (112, 92), (103, 82), (102, 5), (22, 5)], SLATE, 2)
    p.span([(-11, 84, 35, 15, 5), (6, 87, 42, 20, 5),
            (109, 87, 40, 20, 4), (141, 77, 30, 15, 4)], STEEL, rim=NICKEL)
    p.tube(0, 62, [(125, 24), (151, 23), (291, 20), (325, 20), (340, 17)],
           [SLATE, SMOKED_NICKEL, IRON, NICKEL], 10, 10, pi/10)
    p.cheek(0, 27, [(121, 39), (145, 21), (260, 21), (323, 41), (321, 53),
                    (150, 51)], IRON, 3, STEEL)
    p.ring(0, 62, 315, 12, 22, SLATE, 10, 18)
    p.tube(-15, 34, [(113, 7), (132, 9), (244, 7), (258, 5)], STEEL, 8)
    p.block(0, 84, 215, 16, 11, 202, IRON, 3, 2)
    p.block(0, 90, 167, 7, 3, 209, BRASS, 1)
    for s in (147, 177, 207, 237, 267):
        p.block(0, 89, s, 19, 7, 12, NICKEL, 2)
    sight(p, 12, 96, size=.68, material=IRON)
    foresight(p, 302, 88, .81)
    p.block(0, 50, -39, 32, 41, 9, IRON, 8, 2, STEEL)
    with p.closeup():
        p.ring(0, 49, -44, 3, 11, GUNMETAL, 12, 7)
        p.stud(0, 49, -44, 6, "rear", PEWTER, 12)
    p.stud(-24, 68, -19, 6, "port", CASE_STEEL)
    p.stud(-24, 24, -24, 5)
    p.stud(-22, 68, 125, 6)
    hammer = gun.part("Slide", (0, 74, -24))
    hammer.cheek(0, 15, [(-23, 63), (-24, 83), (-13, 89), (-24, 95),
                         (-53, 105), (-62, 98), (-50, 90), (-40, 72)], IRON, 2, STEEL)
    hammer.block(0, 102, -55, 28, 10, 22, BLUED, 3, 1.5, STEEL)
    for s in (-62, -56, -50):
        hammer.block(0, 107, s, 26, 2, 3, DARK, .6)
    cyl = gun.part("Cylinder", (0, 40, 60))
    cyl.tube(0, 40, [(20, 27), (24, 31), (94, 31), (100, 27)],
             [GUNMETAL, IRON, STEEL], 24, flutes=2)
    for a, b in circle(6, pi/2):
        x, y = 23*a, 40 + 23*b
        cyl.tube(x, y, [(24, 9), (34, 11), (84, 11), (96, 8)],
                 [STEEL, SLATE, STEEL], 8)
        cyl.tube(x, y, [(17, 7), (22, 9), (27, 9)], AGED_BRASS, 8)
        cyl.stud(x, y, 17, 3, "rear", NICKEL, slot=False)
    carrier = gun.part("Yoke", (0, -1, 104))
    carrier.block(0, 19, 102, 15, 54, 8, STEEL, 3, 1, NICKEL)
    carrier.tube(0, 40, [(64, 7), (96, 7), (100, 11), (106, 10)], BRASS, 10)
    carrier.tube(0, -1, [(81, 7), (102, 10), (111, 8)], IRON, 10)
    return service_finish(gun)


def rivet(display=False):
    gun = Prop("Rivet", (0, 90, 663), (20, 88, 84), (-12, 50, 319), (0, 141, 197), display=display)
    p = gun.body
    grip(p, OILED_WALNUT, IRON, top=49)
    # Laminated sloping butt with a raised cheek comb and metal shoe.
    p.span([(-216, 27, 39, 109, 12), (-208, 30, 50, 118, 16),
            (-161, 41, 46, 91, 17), (-92, 56, 37, 57, 10),
            (-74, 60, 32, 49, 10), (-25, 71, 45, 54, 10)], OILED_WALNUT, rim=LEATHER)
    p.block(0, 26, -214, 54, 120, 14, DARK, 12, 4, SLATE)
    for s in (-161, -143, -125):
        p.block(0, 40+(s+161)*.19, s, 50, 97-(s+161)*.44, 14, LEATHER, 19, 2)
    p.block(0, 73, -31, 52, 63, 41, IRON, 9, 4, STEEL)
    p.cheek(0, 57, [(-27, 48), (51, 34), (166, 29), (221, 44), (249, 78),
                    (230, 110), (9, 110), (-29, 97)], IRON, 4, SLATE)
    # Rounded cover, swaged seams, tangent leaf and knurled release.
    p.tube(0, 100, [(-35, 17), (-27, 26), (9, 29), (157, 29), (186, 24)],
           [STEEL, SLATE, IRON, STEEL], 12, phase=pi/12)
    p.block(0, 124, 73, 25, 10, 162, SLATE, 4, 2, IRON)
    p.block(0, 130, 66, 9, 3, 126, NICKEL, 1)
    for s in (-17, 28, 122, 158):
        p.ring(0, 100, s, 7, 31, STEEL if s == -17 else SLATE, 12, 26)
    p.block(0, 100, -32, 36, 34, 19, IRON, 7, 3, STEEL)
    # Ribbed release set into the back of the cover.
    p.block(0, 102, -42, 23, 17, 7, GUNMETAL, 3, 1, STEEL)
    with p.closeup():
        for y in (98, 102, 106):
            p.block(0, y, -45.5, 17, 2, 1.6, DARK, .5)
    p.block(0, 120, 206, 45, 38, 67, IRON, 7, 3)
    p.cheek(0, 26, [(165, 126), (168, 142), (229, 137), (232, 123)], STEEL, 2)
    sight(p, 180, 141, size=.75, material=DARK)
    with p.closeup():
        for s in (193, 202, 211, 220):
            p.block(0, 141-.08*(s-180), s, 25, 3, 4, BRASS, 1)
    for x, axis in [(-29, "port"), (29, "right")]:
        p.cheek(x, 7, [(-19, 58), (13, 50), (98, 46), (149, 48), (170, 62),
                       (154, 88), (-12, 91)], PHOSPHATE, 1.8)
        p.block(x, 97, 80, 4, 14, 164, DARK, 1.2)
        p.trim(x, 10, [(26, 64), (111, 62), (122, 68)], 5, IRON)
        for u, v in ((-9, 79), (9, 60), (31, 78), (121, 76), (145, 58), (195, 93)):
            p.stud(x*1.11, v, u, 4, axis, STEEL)
    handle = gun.part("ChargingHandle", (19, 88, 134))
    handle.block(0, 97, 128, 71, 14, 39, SLATE, 3, 2, STEEL)
    handle.block(-45, 97, 122, 28, 9, 14, STEEL, 3, 2)
    handle.block(-58, 97, 121, 13, 21, 36, RUBBER, 6, 2, NICKEL)
    handle.stud(-58, 97, 103, 4, "rear", BRASS)
    p.tube(0, 90, [(202, 19), (275, 16), (584, 13), (623, 14)], SLATE)
    p.tube(0, 119, [(227, 15), (275, 12), (398, 12), (422, 10)], IRON)
    p.cheek(0, 23, [(409, 87), (406, 130), (427, 129), (463, 92)], IRON, 3, STEEL)
    p.span([(215, 62, 47, 49, 7), (244, 60, 65, 59, 12),
            (311, 57, 70, 69, 15), (375, 62, 59, 59, 11), (401, 66, 53, 53, 9)],
           ELM, rim=OILED_WALNUT)
    p.span([(238, 119, 43, 30, 9), (263, 119, 54, 40, 12),
            (355, 119, 50, 38, 10), (389, 119, 39, 29, 9)], ELM, rim=OILED_WALNUT)
    for s in (242, 383):
        p.block(0, 87, s, 66, 109, 13, IRON, 13, 3, STEEL)
        p.stud(-33, 82, s, 5, "port", BRASS)
    with p.closeup():
        for s in (270, 293, 316, 339, 362):
            for x in (-1, 1):
                p.trim(x*32, 6, [(s, 43), (s-8, 75)], 5, OILED_WALNUT)
    for s in (445, 551, 587):
        p.ring(0, 90, s, 15, 18, IRON)
    p.tube(0, 66, [(389, 4), (564, 4), (575, 6)], STEEL, 8)
    p.cheek(0, 18, [(541, 82), (549, 102), (557, 141), (574, 141),
                    (578, 113), (595, 94), (586, 80)], SLATE, 2)
    p.ring(0, 143, 566, 17, 18, IRON, 12, 13)
    foresight(p, 566, 129, .75)
    p.tube(0, 90, [(603, 15), (616, 19), (643, 18), (653, 21), (663, 19)],
           [STEEL, IRON, SLATE, STEEL], 12, 10)
    # Curved and flared at the toe. The pressed channels follow the same arc.
    mag = gun.part("Magazine", (0, 52, 124))
    bend = [(-171, 217), (-146, 193), (-111, 168), (-69, 146),
            (-36, 136), (0, 131), (48, 128)]
    mag.span([(y, s, 39, 79, 8) for y, s in bend], IRON, vertical=True)
    for x in (-19, 19):
        for i in (-25, -9, 7, 23):
            mag.trim(x, 4, [(s+i, y) for y, s in bend], 6, SLATE)
    mag.span([(-180, 224, 45, 90, 6), (-174, 219, 49, 92, 6),
              (-159, 204, 46, 90, 7)], DARK, vertical=True)
    mag.span([(-106, 165, 45, 84, 5), (-82, 152, 45, 84, 5)], CANVAS, vertical=True)
    return service_finish(gun)


def walnut_stock(p, finish=OILED_WALNUT):
    p.span([(-218,-8,47,112,18), (-200,-4,59,123,20), (-168,5,57,103,20),
            (-104,13,53,68,15), (-65,17,46,47,11), (-30,8,41,56,10),
            (4,5,45,60,11), (51,21,47,48,11)], finish, rim=LEATHER)
    p.block(0,-10,-218,54,117,18,RUBBER,14,4,IRON)
    p.block(0,-6,-206,60,121,6,BRASS,17,1.5)
    p.cheek(0,44,[(-52,5),(-47,-40),(-31,-62),(-11,-64),(-8,-28),(23,-16),
                  (27,12),(-4,23)], finish, 6)
    p.trim(0,14,[(-4,-23),(55,-36),(84,-35),(99,-21),(100,0)],7,IRON)
    p.trim(0,9,[(50,0),(40,-15),(43,-23),(55,-27)],5,BRASS)
    for sign in (-1,1):
        x=sign*22
        p.cheek(x,5,[(-47,-5),(-38,-39),(-20,-49),(-15,-24),(4,-10),
                     (5,7),(-9,15),(-41,10)], LEATHER,1.5)
        p.stud(x*1.1,-17,-29,4, "port" if sign<0 else "right", GOLD)
    p.cheek(0,56,[(-186,16),(-180,48),(-118,52),(-77,34),(-93,22)],LEATHER,5)


def pump(display=False):
    gun = Prop("LongHaul", (0, 12, 766), (20, 18, 145), (-12, -38, 430), (0, 70, 94), display=display)
    p = gun.body
    walnut_stock(p)
    # Sloping blue-steel bolt housing with an open side port.
    p.cheek(0, 57, [(-29, 5), (-8, -2), (99, -10), (222, -34), (255, -19),
                    (255, 30), (191, 49), (37, 65), (-13, 51)], IRON, 5, STEEL)
    p.span([(-36, 32, 43, 27, 9), (18, 51, 55, 38, 11),
            (81, 53, 55, 37, 9), (230, 34, 43, 19, 6)], PHOSPHATE, rim=SLATE)
    p.block(0, 70, 53, 38, 9, 72, IRON, 3, 1.5)
    p.block(0, 51, -4, 46, 34, 35, IRON, 7, 3, STEEL)
    for x in (-12, 12):
        p.stud(x, 53, -21.5, 3.5, "rear", GUNMETAL, 8)
    p.cheek(-28, 7, [(29, 13), (69, 4), (214, -17), (231, 14),
                      (192, 37), (39, 51)], DARK, 2)
    p.cheek(-32, 5, [(91, 6), (184, -5), (204, 4), (199, 25), (91, 38)], SLATE, 1.5)
    p.trim(-35, 4, [(117, 28), (183, 20)], 5, NICKEL)
    with p.closeup():
        for s in (49, 57, 65):
            p.trim(-31.5, 1.8, [(s+4, 17), (s, 39)], 3, GUNMETAL)
    p.trim(0, 16, [(82, 70), (148, 64), (229, 42)], 5, IRON)
    for s in (14, 85, 217):
        p.stud(-30, 20, s, 4, "port", GOLD)
    sight(p, 65, 75, size=.91, material=IRON)
    # Vented top rib. The lower tube slides inside a turned wooden sleeve.
    p.tube(0, 12, [(227, 23), (249, 20), (663, 17), (738, 18), (759, 19), (766, 17)],
           [STEEL, SLATE, IRON, STEEL, NICKEL], 16, 12, pi/16)
    p.tube(0, -22, [(211, 17), (242, 15), (638, 14), (653, 11)], IRON, 12)
    p.block(0, 40, 481, 13, 8, 506, IRON, 3, 2, STEEL)
    for s in range(256, 726, 57):
        p.block(0, 33, s, 14, 14, 19, STEEL, 3, 2)
    for s in (257, 584, 625):
        p.block(0, -5, s, 43, 77, 12, IRON, 9, 2, SLATE)
    p.ring(0, -22, 644, 19, 17, BRASS)
    p.ring(0, 12, 738, 9, 20, BRASS, 12, 16)
    foresight(p, 714, 42, .9)
    guard = gun.part("Pump", (0,-17,430))
    guard.tube(0, -20, [(321, 22), (336, 34), (364, 36), (476, 34), (507, 24)],
               [OILED_WALNUT, ELM, ELM, OILED_WALNUT], 14, 17)
    for s in range(354, 482, 14):
        guard.ring(0, -20, s, 10, 38-(s-354)/62, OILED_WALNUT, 14, 31)
    for s in (337, 490):
        guard.ring(0, -20, s, 14, 35, BRASS if s==337 else IRON, 14, 25)
    for x in (-21, 21):
        guard.block(x, -15, 289, 8, 12, 139, STEEL, 2, 2)
    guard.block(-38, 1, 205, 15, 12, 48, STEEL, 3, 2)
    guard.block(-35, -7, 266, 8, 10, 127, IRON, 3)
    return service_finish(gun)


def twins(display=False):
    gun = Prop("Crossing", (0, 30, 680), (20, 35, 100), (-12,-36,400), (0, 83, 64), display=display)
    p = gun.body
    walnut_stock(p, ROSEWOOD)
    # Two bolsters and two cocking ears. The nose and the wooden palm rest
    # form a single assembly about the pin on the lower edge of the breech.
    p.cheek(0, 66, [(-45, 9), (-6, -8), (127, -13), (166, -10), (172, 3),
                    (111, 18), (105, 57), (78, 72), (9, 60)], CASE_STEEL, 5, PEWTER)
    for x, side in ((-26, "port"), (26, "right")):
        p.tube(x, 33, [(-8, 19), (21, 29), (78, 30), (101, 28)],
               [CASE_STEEL, IRON, STEEL], 12)
        p.ring(x, 33, 89, 13, 31, GUNMETAL, 12, 26)
        p.cheek(x*1.79, 13, [(0, 15), (19, 3), (66, 0), (94, 19),
                              (82, 40), (17, 48)], CASE_STEEL, 3, PEWTER)
        p.stud(x*2.05, 19, 69, 7, side, IRON)
        p.stud(x*2.05, 27, 24, 4, side, AGED_BRASS)
        p.stud(x, 33, -8, 6, "rear", STEEL, 10)
    p.block(0, 65, 58, 29, 14, 89, IRON, 5, 3)
    p.block(0, 74, 49, 9, 8, 80, CASE_STEEL, 2)
    p.stud(-35, 0, 149, 9, "port", STEEL)
    slide = gun.part("Slide", (0, 54, 34))
    for x in (-29, 29):
        slide.cheek(x, 14, [(11, 58), (38, 42), (63, 47), (49, 77), (34, 81),
                            (28, 65), (14, 74), (2, 75)], IRON, 2, NICKEL)
        slide.block(x, 75, 12, 20, 14, 25, STEEL, 4, 2)
        for s in (6, 12, 18):
            slide.block(x, 82, s, 19, 3, 3, DARK, 1)
    slide.block(0, 77, 42, 20, 9, 33, BRASS, 3, 2)
    pivot = gun.part("Breech", (0, 0, 149))
    for x in (-24, 24):
        pivot.tube(x, 30, [(105, 26), (130, 26), (264, 23), (632, 20),
                            (669, 21), (680, 20)], [NICKEL, SLATE, IRON, SLATE, STEEL], 16, 15)
        pivot.ring(x, 30, 159, 17, 27, BLUED, 14, 22)
        pivot.ring(x, 30, 656, 12, 22, BRASS, 16, 18)
        pivot.ring(x, 30, 628, 6, 22, NICKEL, 16, 19)
        pivot.ring(x, 30, 115, 14, 27, STEEL, 14, 20)
    pivot.span([(144, 1, 54, 18, 7), (203, -4, 82, 38, 14),
                (319, -8, 91, 46, 13), (412, -6, 82, 42, 14),
                (468, 4, 66, 21, 8)], ROSEWOOD, rim=OILED_WALNUT)
    pivot.block(0, 48, 386, 19, 15, 556, IRON, 4, 3, STEEL)
    pivot.block(0, 56, 384, 5, 4, 558, CASE_STEEL, 1)
    for s in (218, 408):
        pivot.block(0, -2, s, 89, 47, 13, BRASS, 13, 3)
    with pivot.closeup():
        for s in range(267, 377, 13):
            pivot.trim(-44, 4, [(s+13, -19), (s, 3)], 5, OILED_WALNUT)
    foresight(pivot, 640, 56, .6)
    for x, name in [(-24, "ShellLeft"), (24, "ShellRight")]:
        shell = gun.part(name, (x, 30, 106), "Breech")
        shell.tube(x, 30, [(102, 16), (111, 16), (118, 14), (169, 14)],
                   [AGED_BRASS, AGED_BRASS, SHELL_RED])
        shell.stud(x, 30, 102, 5, "rear", NICKEL, 8, False)
    return service_finish(gun)


def rotary(heavy, display):
    # Both designs inherit the spin axis in ViewModel. Their stationary
    # clamps clear the swept volume, including the rotating nose collars.
    y, end = (87, 862) if heavy else (60, 780)
    muzzle = (-3.2836953, 87.281995, 862.4641) if heavy else (0, y, end)
    gun = Prop("Firebox" if heavy else "Switchgear", muzzle,
               (50, 50, 180), (-12, 20, 280), (0, y+76, 147), display=display)
    p = gun.body
    color = OXIDE if heavy else OCHRE
    band = CREAM if heavy else IRON
    grip(p, RUBBER, IRON, top=47)
    p.span([(-55, y-11, 80, 90, 25), (-32, y, 119, 127, 28),
            (59, y, 135, 147, 28), (215, y, 127, 139, 33),
            (287, y, 103, 109, 28)], [SLATE, IRON, OIL, SLATE])
    p.block(0, y-43, 103, 132, 53, 228, IRON, 12, 7, STEEL)
    p.tube(0, y, [(207, 63), (231, 79), (284, 79), (313, 69)],
           [IRON, color, SLATE], 16)
    p.ring(0, y, 301, 14, 80, band, 16, 66)
    p.ring(0, y, 241, 13, 84, STEEL, 16, 73)
    # Coupled rear gearbox. Side cheeks are narrow enough to see the support wrist.
    p.tube(0, y, [(-56, 49), (-41, 60), (2, 60), (14, 58)], [STEEL, color, DARK], 12, phase=pi/12)
    p.ring(0, y, -53, 14, 54, IRON, 12)
    p.ring(0, y, -61, 8, 42, STEEL, 12)
    p.badge(5 if heavy else 1, 0, y, -65, 57, rim=GOLD)
    for a,b in circle(8, pi/8):
        p.stud(46*a, y+46*b, -60, 4.7, "rear")
    for sign, axis in [(-1, "port"), (1, "right")]:
        x = 64*sign
        p.cheek(x, 18, [(4, y+7), (30, y-30), (170, y-32), (218, y-1),
                        (209, y+47), (153, y+64), (48, y+61)], color, 4, band)
        p.cheek(x*1.14, 7, [(36, y+2), (145, y+1), (169, y+18),
                            (148, y+43), (46, y+40)], IRON, 2, STEEL)
        p.badge(8 if heavy else 6, 77*sign, y+20, 100, 84, 33, axis, BRASS)
        p.stud(74*sign, y+38, 183, 7, axis)
        p.stud(74*sign, y+47, 54, 4, axis)
        p.tube(46*sign, y+58, [(-13, 12), (12, 16), (187, 16), (231, 13)],
               [STEEL, band, DARK], 10)
        p.block(46*sign, y+59, 78, 38, 38, 23, color, 8, 4, BRASS)
        p.stud(46*sign, y+58, -14, 9, "rear", STEEL)
    p.block(0, y+70, 116, 78, 19, 183, color, 6, 4, STEEL)
    if heavy:
        # A bridge above the inboard cooling duct and a separate saddle motor.
        for x in (-27, 27):
            p.cheek(x, 15, [(24, y+73), (53, y+105), (186, y+105), (207, y+74),
                             (190, y+73), (177, y+90), (64, y+90), (44, y+72)],
                    band, 2, STEEL)
        p.block(0, y+101, 118, 59, 11, 115, IRON, 4, 2)
        p.tube(67, y-19, [(29, 24), (57, 31), (194, 31), (222, 24)], SLATE, 12)
        p.ring(67, y-19, 54, 20, 35, OXIDE)
        p.badge(1, -47, y+58, -17, 27, rim=BRASS)
    else:
        sight(p, 157, y+78, size=1.15, material=SLATE)
        for s in range(47,136,16):
            p.block(0,y+81,s,63,7,9,IRON,3,1)
    # Open hand cage below the rotating cluster.
    p.span([(219,y-54,69,54,11),(285,y-82,77,29,12),
            (391,y-83,81,32,8),(422,y-82,63,26,8)], RUBBER, rim=IRON)
    for x in (-43, 43):
        p.trim(x,15,[(271,y-24),(299,y-75),(419,y-77),(429,y-48)],16,STEEL)
    p.tube(0, y, [(394, 74), (411, 78), (436, 76)], [band, color], 16, 67)
    # Side feed box, clasp and a short curved belt of copper links.
    box = gun.part("Magazine", (-115,0,120))
    if heavy:
        box.tube(-92, y-52, [(5, 42),(21, 55),(186, 55),(201, 43)], [IRON, OXIDE, STEEL], 16)
        for s in (28, 169):
            box.ring(-92,y-52,s,17,58,CREAM,16,49)
        box.badge(6,-92,y-52,4,62,41)
    else:
        box.block(-85,y-79,113,94,126,157,OIL,13,7,IRON)
        box.block(-85,y-27,113,99,34,164,IRON,9,4,STEEL)
        box.block(-85,y-126,113,98,15,162,SLATE,5,3)
        box.badge(5,-85,y-70,34,51,49,rim=OCHRE)
        for s in (62, 117, 163):
            box.block(-132,y-79,s,8,95,12,SLATE,3,1)
    p.block(-81, y+37, 87, 37, 33, 68, IRON, 6, 3, SLATE)
    for i in range(6):
        x,h = -116+1.17*i*i, y-20+14*i-.46*i*i
        s = 155-i*9
        box.tube(x,h,[(s-44,6),(s+4,7),(s+12,3)], [BRASS, COPPER], 8)
        box.ring(x,h,s-20,12,8,IRON,8)
    # Barrel cluster, muzzle collars and spindle all ride one rotating node.
    rotor = gun.part("Barrels", (0,y,580))
    rotor.tube(0,y,[(307,21),(415,19),(end-72,16),(end-32,13)], DARK, 10)
    count = 6 if heavy else 5
    radius = 43 if heavy else 39
    for i,(a,b) in enumerate(circle(count, pi/2)):
        u,v = radius*a, y+radius*b
        rotor.tube(u,v,[(307,15),(332,17),(end-71,15),(end-12,16),(end,14)],
                   [IRON, STEEL if i%2 else SLATE, IRON, NICKEL], 10, 9)
        rotor.ring(u,v,end-20,12,18,band,10,14)
        rotor.ring(u,v,354,23,19,BRASS if i==0 else DARK,10,14)
    for s, tone in ((368, IRON), (end-184, color), (end-69, band)):
        rotor.tube(0,y,[(s-16,59),(s-11,64),(s+11,64),(s+16,59)],
                   [STEEL, tone, SLATE],16,51)
    heat = gun.part("HeatStrip")
    for x in (-28, 28):
        heat.block(x, y+78, 116, 7, 7, 143, COAL if heavy else LUMEN, 2)
    for i in range(4):
        heat.block(-29+i*19, y+60, -33, 11, 4, 7, COAL, 1)
    if not heavy:
        p.badge(6, 0, y+70, 121, 33, 26, "top")
    return gun


def chain(display=False):
    return rotary(False, display)


def heavy(display=False):
    return rotary(True, display)


def arc(display=False):
    gun = Prop("Arc", (0, 75, 660), (30, 60, 120), (-12, 0, 300), (0, 153, 202), display=display)
    p = gun.body
    grip(p, RUBBER, TEAL, top=45)
    shoulder(p, -18, 43, TEAL, drop=56, length=134)
    p.span([(-37, 85, 70, 80, 19), (-17, 83, 98, 115, 21),
            (195, 83, 101, 108, 19), (264, 78, 85, 90, 14),
            (361, 70, 72, 69, 18)], [TEAL, OIL, IRON, SLATE])
    # Ceramic insulating clamshell around a luminous spine. A gap between
    # the two halves lets the line of stored charge run toward the muzzle.
    for sign, side in [(-1, "port"), (1, "right")]:
        x = 41*sign
        p.cheek(x, 34, [(-31, 63), (25, 52), (72, 57), (123, 83), (187, 90),
                        (223, 119), (191, 151), (26, 157), (-30, 133)], CREAM, 6, NICKEL)
        p.cheek(57*sign, 7, [(3, 77), (31, 71), (83, 82), (120, 116),
                            (113, 139), (38, 141), (5, 126)], TEAL, 2, BRASS)
        p.badge(5, 61*sign, 107, 56, 44, 48, side, BRASS, -.13*sign)
        p.stud(60*sign, 105, 17, 5, side)
        p.stud(57*sign, 122, 180, 6, side, BRASS)
        p.tube(x, 65, [(-24, 14), (24, 18), (199, 13), (256, 11)], COPPER, 10)
        p.ring(x, 65, -16, 16, 19, TEAL, 10)
        p.stud(x, 65, -26, 9, "rear", GOLD)
        with p.closeup():
            for i in range(5):
                s = 120+12*i
                p.trim(58*sign, 2, [(s,102), (s+15,135)], 6, DARK)
    p.block(0, 85, -32, 81, 71, 27, DARK, 15, 4, TEAL)
    p.badge(5, 0, 87, -46, 51, 52, rim=GOLD)
    p.block(0, 143, 113, 55, 22, 192, DARK, 5, 2)
    p.block(0, 43, 147, 79, 28, 129, TEAL, 8, 4, BRASS)
    # Open copper induction hoops, interrupted by white induction forks.
    p.tube(0, 75, [(290, 31), (381, 24), (572, 23), (592, 27)], IRON)
    p.span([(246, 20, 67, 45, 13), (274, 12, 87, 56, 15),
            (407, 16, 79, 56, 15), (452, 27, 63, 34, 11)], TEAL, rim=CREAM)
    for i,s in enumerate((263, 305, 341, 379, 419, 462, 507, 547)):
        r = 59-i*1.4
        p.ring(0, 75, s, 16 if i%3 else 22, r, COPPER if i%3 else CREAM, 12, r-13)
    for x in (-33,33):
        p.cheek(x, 17, [(222, 121), (239, 147), (409, 144), (481, 125),
                        (550, 114), (552, 98), (451, 101), (382, 115)], TEAL, 3, STEEL)
        p.block(x, 51, 462, 19, 26, 241, CREAM, 6, 3, NICKEL)
    p.tube(0,75,[(548,36),(571,44),(613,41),(629,34),(651,40),(660,36)],
           [STEEL, OIL, BRASS, IRON, STEEL], 12, 22)
    for a,b in circle(4,pi/4):
        p.block(30*a,75+30*b,600,19,21,85,CREAM,6,4,STEEL)
    slide = gun.part("Slide")
    slide.block(0, 157, 152, 67, 9, 38, IRON, 3, 1)
    for x in (-28,28):
        slide.block(x, 165, 151, 19, 16, 44, BRASS, 4, 2)
        slide.block(x, 165, 128, 8, 5, 2, LUMEN, 1)
    cell = gun.part("Magazine", (0, -35, 140))
    cell.tube(0, -15, [(91, 40),(107, 50),(171, 50),(192, 37)], [IRON, CREAM, TEAL], 12)
    cell.block(0, 14, 140, 69, 72, 86, TEAL, 9, 5, SLATE)
    cell.ring(0, -15, 101, 13, 49, COPPER)
    cell.badge(7, 0, -15, 90, 56, 54)
    light = gun.part("GlowSpine", (0, 126, 200))
    light.block(0, 155, 82, 12, 9, 131, LUMEN, 3, 2)
    light.block(0, 129, -36, 40, 7, 12, LUMEN, 3)
    light.ring(0, 75, 580, 14, 46, LUMEN, 16, 40)
    for x in (-29,29):
        light.tube(x, 82, [(248, 10), (551, 9)], LUMEN, 8)
        light.block(x, 123, 340, 11, 15, 149, LUMEN, 3)
    return gun


def beacon(display=False):
    gun = Prop("FarBeacon", (0, 85, 780), (30, 80, 100), (-12, 0, 300),
               (0, 181, 116), body="Reliquary", display=display)
    p = gun.body
    grip(p, LEATHER, BRASS, top=49)
    shoulder(p, -15, 43, BLUE, drop=57, length=167)
    p.span([(-55, 77, 59, 59, 15), (-37, 81, 89, 82, 15),
            (34, 84, 91, 92, 20), (194, 77, 83, 91, 15),
            (266, 78, 68, 73, 15)], [STEEL, BLUE, OIL, BRASS])
    # An enamel compass rose nested in two stepped bezels. The old floating
    # lens still folds into its cutaway cradle, above the paired gold rails.
    p.ring(0, 91, -27, 26, 45, BRASS, 12)
    p.ring(0, 91, -46, 22, 38, BLUE, 16)
    p.badge(2, 0, 91, -57, 68, rim=GOLD)
    p.block(0, 108, 144, 45, 36, 186, BLUE, 11, 4, STEEL)
    for sign, side in [(-1, "port"), (1, "right")]:
        x = sign*38
        p.tube(x, 70, [(-29, 12), (-18, 16), (191, 14), (239, 13)],
               [GOLD, BLUE, BRASS], 10)
        p.stud(x, 70, -30, 8, "rear", NICKEL)
        p.cheek(x, 13, [(8, 74), (71, 92), (196, 80), (253, 81), (235, 115),
                        (170, 125), (116, 110), (61, 128), (7, 107)], BLUE, 3, GOLD)
        p.trim(sign*45, 5, [(23, 90), (64, 106), (139, 94), (218, 96)], 6, BRASS)
        p.stud(sign*46, 101, 52, 5, side, GOLD)
        p.block(sign*26, 119, 205, 18, 20, 181, GOLD, 5, 3, BRASS)
    p.block(0, 38, 122, 75, 31, 117, IRON, 8, 4, STEEL)
    p.block(0, 31, 122, 77, 11, 119, GOLD, 4, 2)
    p.span([(214, 44, 53, 40, 8), (253, 25, 78, 59, 12),
            (385, 23, 84, 60, 14), (452, 40, 62, 39, 10)], BLUE, rim=GOLD)
    for s in (305,369):
        p.block(0, 22, s, 86, 61, 19, LEATHER, 15, 3, BRASS)
    p.tube(0, 85, [(215, 25), (252, 24), (589, 18), (691, 22)], IRON, 12)
    for x in (-24,24):
        p.tube(x, 90, [(215, 13), (279, 12), (564, 9), (659, 11)], GOLD, 8)
        p.block(x, 115, 380, 11, 12, 301, BLUE, 3, 2)
    for i,s in enumerate((249, 277, 327, 388, 449, 514, 584, 647)):
        p.ring(0, 85, s, 29 if i%3==0 else 11, 43 if i<5 else 38,
               BLUE if i%3==0 else GOLD, 12, 32 if i<5 else 29)
    p.tube(0, 85, [(653, 25),(679, 34),(719, 34),(762, 26),(780, 27)],
           [BRASS, BLUE, STEEL, GOLD], 12, 15)
    p.ring(0, 85, 730, 9, 34, LUMEN, 12, 30)
    p.ring(0, 85, 703, 10, 37, GOLD, 12, 32)
    p.block(0, 107, 424, 14, 8, 354, LUMEN, 3)
    cell = gun.part("Magazine", (0, -30, 120))
    cell.span([(-95,130,47,65,13),(-74,126,64,89,16),
               (4,120,61,88,14),(40,120,62,90,13)], BLUE, vertical=True, rim=GOLD)
    cell.block(0,-64,126,66,18,91,BRASS,6,2)
    for x in (-30,30):
        cell.block(x,-16,119,8,69,27,LUMEN,3)
    if display:
        # Small static silhouette of the orbital lens on a rotating pad.
        p.ring(0,181,116,19,56,BRASS,16,43)
        p.ring(0,181,116,27,24,LUMEN,10)
        p.block(0,140,116,8,55,10,GOLD,3)
    return gun


def grenade(display=False):
    gun = Prop("Semaphore", (0, 80, 620), (30, 50, 100), (-12, -30, 280),
               (0, 162, 185), display=display)
    p = gun.body
    grip(p, RUBBER, SLATE, top=53)
    shoulder(p,-18,68,IRON,drop=38,length=143)
    # Twin cheeks on a steel yoke leave room around the six-lobed drum.
    p.span([(-58,80,54,58,10),(-40,82,79,82,14),(35,84,90,103,18),
            (77,78,100,118,23)], [STEEL, OIL, IRON])
    p.block(0, 81, -38, 78, 84, 31, OCHRE, 14, 6, STEEL)
    p.badge(4, 0, 91, -54, 48, 41, rim=BRASS)
    p.ring(0,65,64,23,72,IRON,14)
    p.ring(0,65,278,26,75,OCHRE,14)
    p.tube(0,65,[(259,26),(280,27),(327,31)],SLATE)
    p.cheek(0,47,[(2,104),(30,145),(70,171),(280,171),(338,113),
                  (284,100),(247,147),(97,147),(59,99)],IRON,4,SLATE)
    p.block(0,169,164,52,13,186,OCHRE,5,3,STEEL)
    p.block(0,177,171,16,5,148,IRON,2)
    for s in (84,111,138,165,192,219,246):
        p.block(0,181,s,27,6,11,SLATE,2)
    p.block(0,118,1,71,27,46,SLATE,7,3)
    p.badge(6,0,119,-24,54,17,rim=IRON)
    for x,axis in [(-45,"port"),(45,"right")]:
        p.cheek(x,10,[(-12,53),(41,41),(65,94),(31,118),(-15,109)],OCHRE,2)
        p.stud(x*1.12,86,15,7,axis,NICKEL)
        p.stud(x*1.12,70,38,4,axis,IRON)
    p.tube(0,80,[(283,54),(326,45),(478,43),(557,39),(598,46),(620,42)],
           [SLATE,IRON,SLATE,DARK,STEEL],14,32)
    for i,s in enumerate((323,353,456,498,548,572)):
        p.ring(0,80,s,14 if i!=4 else 27,51 if i<3 else 46,
               OCHRE if i in (1,2,4) else NICKEL,14,39)
    p.span([(284,5,64,64,12),(318,5,78,73,16),(404,19,74,59,12),
            (467,35,51,31,8)],RUBBER,rim=SLATE)
    with p.closeup():
        for s in range(324,393,13):
            p.block(0,12, s,80,61,8,IRON,15)
    p.block(0,132,357,33,28,94,SLATE,6,4)
    p.ring(0,157,361,15,24,OCHRE,12,17)
    foresight(p,361,139,.93)
    drum = gun.part("Cylinder",(0,65,170))
    drum.tube(0,65,[(76,49),(95,54),(236,54),(262,51)],IRON,12)
    for i,(a,b) in enumerate(circle(6,pi/2)):
        x,y = 51*a,65+51*b
        drum.tube(x,y,[(81,23),(95,27),(214,27),(254,24)],
                  [BRASS, OCHRE if i%2==0 else OXIDE, SLATE],10)
        drum.ring(x,y,108,14,29,IRON,10,24)
        drum.ring(x,y,200,10,28,STEEL,10,24)
        drum.tube(x,y,[(76,16),(81,19),(87,18)],GOLD,10)
        drum.stud(x,y,76,6,"rear",NICKEL,8,False)
        if i==1:
            drum.badge(6,-69,y,151,51,23,"port",IRON)
    carrier = gun.part("Yoke", (0,-16,267))
    p.block(0, -10, 281, 38, 33, 32, SLATE, 7, 3, STEEL)
    carrier.block(0,25,267,29,105,14,IRON,6,2,STEEL)
    carrier.block(0,25,259,10,78,4,OCHRE,2)
    carrier.tube(0,65,[(194,12), (254,12), (258,21), (275,21)], BRASS,12)
    carrier.tube(0,-16,[(247,12),(250,17),(285,17)], STEEL,10)
    carrier.stud(0,-16,246,9,"rear",BRASS)
    slide = gun.part("Slide")
    slide.block(0,172,63,64,19,37,IRON,4,3,STEEL)
    sight(slide,61,181,size=.95)
    return gun


def rocket(display=False):
    gun = Prop("Drifter", (0, 100, 700), (0, 100, -200), (-12, -30, 340),
               (-49, 180, 194), display=display)
    p = gun.body
    grip(p, RUBBER, IRON, top=45)
    p.cheek(0,68,[(-66,55),(-23,27),(89,22),(218,33),(281,65),
                   (174,76),(-27,87)],IRON,5,SLATE)
    # Flared exhaust and separate insulated bronze liner. Use a short heel
    # so the player can still see the warning tile over their shoulder.
    p.tube(0,100,[(-76,71),(-55,69),(-5,57),(116,61),(214,61),(348,54),
                 (471,56),(518,64),(598,65),(671,58),(700,68)],
           [NICKEL,IRON,SLATE,MOSS,LEATHER,MOSS,IRON,MOSS,OXIDE,STEEL],16,42,pi/16)
    p.tube(0,100,[(-72,40),(-43,42),(54,41)],BRASS,16,33,pi/16)
    p.ring(0,100,-55,17,73,RUBBER,16,65)
    p.ring(0,100,-39,9,69,CREAM,16,60)
    p.ring(0,100,-24,10,65,OXIDE,16,58)
    # Rear vane ring, visibly recessed in the bell.
    p.ring(0,100,-79,9,68,IRON,16,54)
    p.ring(0,100,-81,8,51,BRASS,16,44)
    p.ring(0,100,-48,10,41,VOID,14)
    p.ring(0,100,-58,14,17,BRASS,12)
    p.stud(0,100,-66,10,"rear",IRON,10,False)
    for a,b in circle(10):
        p.block(26*a,100+26*b,-58,27,7,12,SLATE,2,1,STEEL,roll=atan2(b,a)+.33)
    for a,b in circle(8,pi/8):
        p.stud(60*a,100+60*b,-83,4.5,"rear",NICKEL)
    for i,s in enumerate((9,117,168,262,332,434,523,571,624,666,688)):
        radius = (63,66,67,61,60,60,68,69,68,65,72)[i]
        color = [IRON,CREAM,IRON,IRON,BRASS,IRON,OXIDE,CREAM,IRON,BRASS,SLATE][i]
        p.ring(0,100,s,23 if i in (1,6) else 12,radius,color,16,radius-12)
    for x,axis in [(-61,"port"),(61,"right")]:
        p.cheek(x,13,[(1,85),(15,57),(206,59),(232,121),(198,143),(25,145)],
                MOSS,3,STEEL)
        p.badge(6,x*1.105,100,83,104,48,axis,IRON)
        p.stud(x*1.11,77,172,6,axis,BRASS)
        p.stud(x*1.11,128,172,6,axis,BRASS)
    p.block(0,28,358,84,62,188,LEATHER,16,6,RUBBER)
    p.block(0,7,356,77,38,149,RUBBER,13,5)
    for s in (296,333,370,407):
        p.block(0,16,s,87,63,14,IRON,15,3,SLATE)
    # Offset, pierced ladder sight and a service battery above the bell.
    p.block(-41,144,192,52,37,66,IRON,7,3,STEEL)
    p.cheek(-55,20,[(154,135),(173,185),(202,185),(230,129)],MOSS,4,STEEL)
    p.ring(-55,188,187,29,30,IRON,12,22)
    p.ring(-55,188,171,8,30,BRASS,12,24)
    p.block(-55,174,183,5,22,15,COAL,2)
    for x in (-75,-35):
        p.block(x,188,186,12,4,15,NICKEL,1)
    p.block(0,161,330,41,16,249,IRON,5,3,STEEL)
    p.block(0,168,288,16,8,125,CREAM,3)
    p.block(-39,139,548,40,38,54,IRON,8,3)
    foresight(p,548,151,1.38,x=-46)
    p.block(0,163,86,61,13,125,IRON,5,3,STEEL)
    p.block(0,168,84,51,7,97,DARK,2,2)
    p.tube(31,166,[(21,7),(142,7)],BRASS,10)
    for x in (-14,0,14):
        p.tube(x,169,[(51,6),(120,6)],COPPER,8)
    cassette = gun.part("Magazine", (0, 120, 640))
    cassette.block(0,178,84,55,29,102,OCHRE,6,3,STEEL)
    for s in (47,101):
        cassette.ring(31,166,s,22,9,STEEL,10,6)
        cassette.block(26,172,s,14,14,22,IRON,3)
    cassette.badge(5,0,178,32,35,21,rim=IRON)
    cassette.badge(8,0,193,84,44,67,"top",IRON)
    slide = gun.part("Slide")
    slide.block(0,174,144,74,25,14,IRON,5,2,STEEL)
    slide.block(-25,178,142,11,10,16,LUMEN,3)
    return gun


def outputs(factory):
    """Serialize hand parts in their pivot frames. Merge the display at rest."""
    gun = factory()
    meshes = {}
    draws, tris = 0, 0
    head = ['[gd_scene format=3]\n',
            f'[ext_resource type="Material" path="res://{BASE}/Carriage.tres" id="paint"]']
    body = [f'[node name="{gun.name}" type="Node3D"]']
    if gun.name == "Drifter" or {"Breech", "Cylinder", "GlowSpine", "HeatStrip"}.intersection(gun.parts):
        head.append('[ext_resource type="Script" path="res://game/induction/filigree/lockwork.gd" id="lock"]')
        body[0] += '\nscript = ExtResource("lock")'
    if gun.name == "Drifter":
        body[0] += '\nmetadata/crown_loader = true'
    for name, pos in gun.markers.items():
        body.append(f'[node name="{name}" type="Marker3D" parent="."]\n'
                    f'position = {vector(pos)}\ngizmo_extents = 0.012')
    for name, part in gun.parts.items():
        path = f"{gun.name}/{name}.tres"
        data, faces = surface(part.faces, part.pivot)
        meshes[path] = data
        draws += 1
        tris += faces
        head.append(f'[ext_resource type="ArrayMesh" path="res://{BASE}/{path}" id="{name}"]')
        parent = ORIGIN if part.parent == "." else gun.parts[part.parent].pivot
        body.append(f'[node name="{name}" type="MeshInstance3D" parent="{part.parent}"]\n'
                    f'position = {vector(sub(part.pivot, parent))}\n'
                    f'layers = 2\ncast_shadow = 0\nmesh = ExtResource("{name}")\n'
                    'material_override = ExtResource("paint")')
    # StarDial retains its project scene, script, per-instance material and
    # two existing orbiting meshes. Its two solid meshes are baked here.
    if gun.name != "FarBeacon":
        meshes[f"{gun.name}.tscn"] = "\n".join(head) + "\n\n" + "\n\n".join(body) + "\n"
    rack = 0
    if gun.name not in ("LastLight", "Firebox"):
        exhibit = factory(display=True)
        faces = [face for piece in exhibit.parts.values() for face in piece.faces if not face[-1]]
        bounds = [p for face in faces for p in face[0]]
        centre = tuple((min(axis) + max(axis))*.5 for axis in zip(*bounds))
        data, rack = surface(faces, centre)
        meshes[f"{gun.name}/Rack.tres"] = data
        meshes[f"Rack/{gun.name}.tscn"] = f'''[gd_scene format=3]

[ext_resource type="Material" path="res://{BASE}/Display.tres" id="paint"]
[ext_resource type="ArrayMesh" path="res://{BASE}/{gun.name}/Rack.tres" id="shape"]

[node name="{gun.name}" type="Node3D"]

[node name="Exhibit" type="MeshInstance3D" parent="."]
rotation = Vector3(0, 0, -1.38)
cast_shadow = 0
mesh = ExtResource("shape")
material_override = ExtResource("paint")
metadata/railway_exhibit = true
'''
    print(f"{gun.name:14s} {draws:2} draws {tris:5} triangles   rack {rack:5}")
    return meshes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    changed = []
    for factory in (bolter, pistol, revolver, rivet, pump, twins, chain, heavy, arc, beacon, grenade, rocket):
        for name, payload in outputs(factory).items():
            path = OUT / name
            if path.exists() and path.read_bytes() == payload.encode():
                continue
            if args.check:
                changed.append(name)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(payload.encode())
    if changed:
        raise SystemExit("Armory bake out of date: " + ", ".join(changed))


if __name__ == "__main__":
    main()

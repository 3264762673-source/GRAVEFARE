"""Machine two telescopic rams for the pressure hall's existing single draw.

Run python3 -B tools/field/pressure_ram.py to bake the three distance tiers.
--attach changes only the mesh, finish and moving bounds on PressureHall/Drives.
--check verifies the deployed geometry, articulated limits and attachment.
"""

from __future__ import annotations

import argparse
from math import cos, pi, radians, sin
import struct

if __package__:
    from . import yard_points
    from .line_fittings import BRONZE, INK, IRON, ROOT, SALT
    from .span_car import Coach, OXBLOOD
else:
    import yard_points
    from line_fittings import BRONZE, INK, IRON, ROOT, SALT
    from span_car import Coach, OXBLOOD

HALL = yard_points.GAME / "greyline/hall/PressureHall.tscn"
FINISH = HALL.with_name("pressure_ram.gdshader")
NAME = "PressureRams"

# The head centre is an exact registration point, even while pitched. Height
# remains in the model matrix. UV.x groups the moving parts by sixteen.
HEIGHT = 4.09
CROWN = .18
LOWER = .435 * (HEIGHT-CROWN)
MIDDLE = .725 * (HEIGHT-CROWN)
BASE, CASING, SHAFT, CUP, SHOE = (16*i for i in range(1, 6))


def sleeve(m, part, sections, samples):
    """A turned section reads as height from its own end, radius, metal, shade."""
    datum = {BASE: 0, CASING: LOWER, SHAFT: MIDDLE, CUP: HEIGHT}[part]
    profile = [(r, datum+y, part+finish, shade) for y, r, finish, shade in sections]
    m.spin(0, 0, profile, samples, cap=False)


def bearing(m, grade):
    """A decagonal foundation engages the floor socket at the original radius."""
    steps = [
        (0., .219, IRON, .42), (.026, .221, IRON, .71),
        (.041, .217, BRONZE, 1.07), (.084, .217, IRON, .92),
        (.099, .211, SALT, 1.09), (.103, .191, BRONZE, .84),
        (.125, .181, IRON, .81), (.141, .180, INK, .49),
        (.154, .186, SALT, 1.07), (.164, .182, BRONZE, .94),
        (.164, .154, INK, .52),
    ]
    if grade < 2:
        steps = [steps[i] for i in ((0, 1, 3, 4, 6, 8, 10) if grade else (0, 1, 4, 10))]
    sleeve(m, BASE, steps, 10)


def outer(m, grade):
    steps = [
        (-LOWER, .163, IRON, .46), (-.242, .163, OXBLOOD, .89),
        (-.219, .175, BRONZE, 1.11), (-.202, .175, BRONZE, .96),
        (-.191, .165, INK, .48), (-.168, .164, IRON, .76),
        (-.149, .191, SALT, 1.03), (-.077, .191, OXBLOOD, .98),
        (-.068, .194, BRONZE, 1.02), (-.043, .194, BRONZE, 1.10),
        (-.032, .186, SALT, .94), (-.032, .147, IRON, .79),
        (-.011, .141, INK, .52), (0, .143, BRONZE, .97), (0, .114, INK, .49),
    ]
    if grade == 2:
        for i in range(8):
            a = pi*i/4
            m.stud(.164*cos(a), .164*sin(a), LOWER-.034, .012, CASING+SALT)
    else:
        steps = [steps[i] for i in ((0, 1, 2, 4, 6, 7, 9, 11, 13, 14)
                                      if grade else (0, 1, 6, 9, 14))]
    sleeve(m, CASING, steps, (8, 12, 16)[grade])


def extension(m, grade):
    steps = [
        (-MIDDLE, .118, IRON, .56), (-.193, .118, IRON, .97),
        (-.183, .130, SALT, 1.10), (-.162, .129, BRONZE, .99),
        (-.159, .118, INK, .58), (-.137, .118, IRON, .68),
        (-.102, .146, OXBLOOD, .98), (-.084, .146, IRON, .85),
        (-.071, .149, BRONZE, 1.07), (-.028, .149, BRONZE, .98),
        (-.012, .133, SALT, 1.1), (-.012, .102, IRON, .71),
        (0, .097, INK, .52), (0, .070, INK, .37),
    ]
    if grade < 2:
        steps = [steps[i] for i in ((0, 1, 2, 4, 6, 8, 9, 10, 12, 13)
                                      if grade else (0, 1, 6, 9, 13))]
    sleeve(m, SHAFT, steps, (8, 12, 16)[grade])


def socket(m, grade):
    """A steel spindle, annular oil seal and tapered ball seat."""
    steps = [
        (-HEIGHT, .074, IRON, .51), (-.209, .074, SALT, .94),
        (-.204, .086, BRONZE, .86), (-.181, .086, IRON, .78),
        (-.174, .101, SALT, 1.07), (-.126, .101, BRONZE, 1.1),
        (-.120, .087, INK, .64), (-.120, .074, INK, .57),
        (-.100, .073, IRON, .8), (-.067, .065, SALT, 1.02),
        (-.043, .051, SALT, .97), (-.035, .011, IRON, .71),
    ]
    if grade < 2:
        steps = [steps[i] for i in ((0, 1, 2, 4, 5, 7, 9, 11)
                                      if grade else (0, 1, 4, 5, 11))]
    sleeve(m, CUP, steps, (8, 10, 14)[grade])
    # The top lies on the original axis at full extension. Both ends tilt
    # about that point instead of widening the contact gap on the downhill side.
    m.plate(0, 0, HEIGHT-.023, .238, .326, .046, SHOE+IRON, .017, .024,
            rim=SHOE+SALT)
    m.plate(0, 0, HEIGHT-.056, .203, .291, .038, SHOE+BRONZE, .01,
            .021 if grade else 0, rim=SHOE+IRON)


def pair(grade):
    m = Coach()
    for end in (-1, 1):
        m.mount((0, 0, end*1.82), tilt=-pi/2)
        bearing(m, grade)
        outer(m, grade)
        extension(m, grade)
        socket(m, grade)
    # Keep the original [0,1] height. The shader restores the unscaled
    # profile normals and uses metre offsets to keep the collars rigid.
    m.points = [(x, y/HEIGHT, z) for x, y, z in m.points]
    return m


PARTS = {
    NAME: (pair, None, (3350, 1670, 680), (.013, .031)),
}
def verify(key, mesh, grade):
    """Project all profile vertices through the same three-second travel.
    Check the original moving bounds plus the explicit 60 mm return, the two
    intact seats and the distance to the physical walking surface.
    """
    bounds = [(-.221, .221), (0., 1.), (-2.030184, 2.030184)]
    for axis, (lo, hi) in zip(zip(*mesh.points), bounds):
        if abs(min(axis)-lo) + abs(max(axis)-hi) > .000003:
            raise ValueError(f"{key} changed an original extent")
    profile, corners = set(), set()
    fields = struct.iter_unpack("<ff", mesh.attributes)
    for (x, y, z), (finish, _) in zip(mesh.points, fields):
        part = int(finish/16)*16
        if part not in (BASE, CASING, SHAFT, CUP, SHOE):
            raise ValueError("Unexpected articulation")
        if y >= .999999:
            corners.add((round(x, 6), round(z, 6)))
            if part != SHOE:
                raise ValueError("Only the guide runs against the deck plate")
        profile.add((round(x, 7), round(y*HEIGHT, 7), part))
    if len(corners) != 16:
        raise ValueError("The two guide faces must have eight corners apiece")
    last = 0.
    for frame in range(181):
        t = frame/180
        p = t*t*(3-2*t)
        s, c = sin(radians(28.43689)*p), cos(radians(28.43689)*p)
        pivot = .025 + 4.975*p
        lift = pivot - (1.08*s + .286)/c
        if lift <= .02:
            continue
        if lift < last:
            raise ValueError("Non-monotone extension")
        last = lift
        travel = lift-HEIGHT
        offsets = {BASE: min(0., .435*(lift-CROWN)-.30), CASING: travel*.435,
                   SHAFT: travel*.725, CUP: travel}
        for x, rest, part in profile:
            if part == SHOE:
                x, y = c*x - s*(rest-HEIGHT), lift + s*x + c*(rest-HEIGHT)
            else:
                y = rest + offsets[part] if rest > .0001 else -.006
            y = max(y, -.006)
            if abs(x) > .221001 or y-lift > .059:
                raise ValueError("Insufficient culling bounds")
            plane = c*(y-pivot)-s*(x-1.08)
            if plane > -.235:
                raise ValueError("Raised fitting reaches the walkable surface")
            if part == SHOE and rest > HEIGHT-.0001 and abs(plane+.286) > 1e-6:
                raise ValueError(f"Grade {grade} has a gap at {frame}")


def mount(scene):
    old = '[ext_resource type="ArrayMesh" path="res://game/greyline/hall/Drives.res" id="m_drives"]'
    current = (
        f'[ext_resource type="ArrayMesh" path="res://assets/client/greyline/fittings/{NAME}.tres" id="m_drives"]\n'
        f'[ext_resource type="Shader" path="res://game/greyline/hall/{FINISH.name}" id="ram_finish"]'
    )
    if scene.count(old)+scene.count(current) != 1:
        raise ValueError("Conflicting drive resource")
    scene = scene.replace(old, current)
    anchor = '[node name="PressureHall" type="Node3D"]'
    definition = (
        '[sub_resource type="ShaderMaterial" id="RamAlloy"]\n'
        'resource_local_to_scene = true\n'
        'shader = ExtResource("ram_finish")\n'
        'shader_parameter/iron = ExtResource("3_iron")\n'
        'shader_parameter/pit = ExtResource("4_pit")\n'
        'shader_parameter/tide = ExtResource("5_tide")\n\n'
    )
    if definition not in scene:
        if 'id="RamAlloy"' in scene or scene.count(anchor) != 1:
            raise ValueError("Conflicting drive material")
        scene = scene.replace(anchor, definition+anchor)
    start = yard_points.header(scene, ".", "Drives").end()
    end = scene.index("\n\n", start)
    block = scene[start:end]
    source = 'material_override = SubResource("Cast")'
    fitted = 'extra_cull_margin = 0.06\nmaterial_override = SubResource("RamAlloy")'
    if block.count(source)+block.count(fitted) != 1 or 'mesh = ExtResource("m_drives")' not in block:
        raise ValueError("Unexpected drive arrangement")
    return scene[:start]+block.replace(source, fitted)+scene[end:]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data, counts = yard_points.encode(NAME, PARTS, SHOE+OXBLOOD, verify)
    if len(data) > 280000 or not FINISH.is_file():
        raise SystemExit("Check the ram shader and geometry size")
    path = ROOT / (NAME+".tres")
    original = HALL.read_text(encoding="utf-8")
    target = mount(original)
    if target != mount(target):
        raise ValueError("Non-idempotent installation")
    if not path.is_file() or path.read_bytes() != data:
        if args.check or args.attach:
            raise SystemExit("Rebuild " + NAME)
        path.write_bytes(data)
    if original != target:
        if args.check:
            raise SystemExit("Attach pressure_ram to PressureHall first")
        if args.attach:
            HALL.write_text(target, encoding="utf-8")
    print(f"PRESSURE_RAM_BAKE_RESULT faces={counts} bytes={len(data)} failures=0")


if __name__ == "__main__":
    main()

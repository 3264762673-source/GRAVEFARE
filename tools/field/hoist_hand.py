"""Turn the M1 bridge control inside the installed arm and lantern cage.

Run without options to bake three indexed meshes and the common metal finish.
--attach replaces only the field lever overrides. --check is read only.
"""

from __future__ import annotations

import argparse
from collections import Counter
from math import cos, hypot, pi, radians, sin

if __package__:
    from . import yard_lens, yard_points
    from .line_fittings import INK, ROOT
    from .span_car import Coach
else:
    import yard_lens
    import yard_points
    from line_fittings import INK, ROOT
    from span_car import Coach


SCENE = yard_points.GAME / "induction/FieldBelfry.tscn"
IRON = SCENE.parent / "gallery/PressedIron.tres"
METAL = "HoistAlloy"
ROD, GRIP, BULB = "HoistShank", "HoistGrip", "HoistLens"

# The temporary exposure attribute carries a colour swatch until the surface
# is packed. The deployed mesh contains only a linear vertex colour.
BLACK, BLUE, STEEL, EDGE, COPPER, BRASS, WINE, RED, LIP = range(3, 12)
SWATCHES = {
    BLACK: (.065, .061, .056), BLUE: (.26, .33, .39),
    STEEL: (.53, .60, .67), EDGE: (.96, .96, .91),
    COPPER: (.59, .28, .103), BRASS: (1., .69, .32),
    WINE: (.31, .018, .012), RED: (.78, .051, .029), LIP: (1., .166, .064),
}


def alloy(x, y, z, swatch):
    return SWATCHES[round(swatch*10)]


def crystal(x, y, z, brightness):
    """Neutral absorption leaves the mission in control of all three colours."""
    radius = max(.0001, hypot(x, y))
    line = max(0., 1.-abs(.81*x+.58*y)*3.8/radius)
    sparkle = (.92 if y > 0 else .28) * line * min(1., radius/.037)
    return brightness + (1.-brightness)*sparkle


def turned(profile, count, poles=None):
    """Closed radial sweep in millimetres, with separate shoulders on each
    side of a sharp cut. A pair of pole depths makes the glass caps convex.
    """
    part = Coach()
    if poles is None:
        part.mount((0, 0, 0), tilt=-pi/2)
    rings = [(r*.001, h*.001, INK, value if poles else value*.1)
             for h, r, value in profile]
    part.spin(0, 0, rings, count, cap=False)
    for sign, end in ((-1, 0), (1, -1)):
        r, z, _, shade = rings[end]
        height = poles[end]*.001 if poles else z
        gain = 1. if poles and sign > 0 else shade
        centre = part.vertex((0., 0., height), (0., 0., sign), INK, gain)
        distance = hypot(height-z, r)
        ids = []
        for i in range(count):
            a = 2*pi*i/count
            u, v = cos(a), sin(a)
            k = abs(height-z)/distance
            normal = (k*u, k*v, sign*r/distance)
            ids.append(part.vertex((r*u, r*v, z), normal, INK, shade))
        if sign < 0:
            ids.reverse()
        for i, index in enumerate(ids):
            part.indices.extend([centre, index, ids[i-1]])
    return part


def shank(grade):
    rows = [
        (-230, 47, BLACK), (-145, 47, BLUE), (-135, 60, STEEL),
        (-101, 60, BLUE), (-94, 57, BLACK), (-88, 60, BRASS),
        (-81, 56, COPPER), (-69, 38, BLACK), (-59, 35, EDGE),
        (129, 32, STEEL), (143, 43, COPPER), (159, 46, BRASS),
        (177, 46, BLUE), (230, 37, BLACK),
    ]
    if grade != 2:
        keep = (0, 1, 2, 3, 5, 7, 8, 9, 11, 13) if grade else (0, 2, 5, 8, 9, 13)
        rows = [rows[i] for i in keep]
    return turned(rows, (8, 12, 12)[grade])


def grip(grade):
    """An uninterrupted enamel centre, paired collars and recessed end discs."""
    rows = [
        (46, 54, RED), (51, 57, LIP), (59, 57, COPPER), (63, 52, WINE),
        (70, 52, RED), (111, 52, RED), (117, 57, WINE), (125, 57, BRASS),
        (132, 69, BLUE), (157, 69, STEEL), (170, 56, BRASS), (164, 34, BLACK),
    ]
    if grade != 2:
        keep = (0, 2, 4, 5, 7, 8, 9, 10, 11) if grade else (0, 5, 8, 10, 11)
        rows = [rows[i] for i in keep]
    return turned([(-h, r, swatch) for h, r, swatch in reversed(rows)] + rows,
                  (8, 12, 16)[grade])


def lens(grade):
    # The west-facing bull's eye captures the light, while the darker
    # prismatic steps break up the original flat pool of signal colour.
    rows = [
        (-64, 48, .65), (-32, 72, .76), (0, 80, .38),
        (26, 75, .58), (40, 68, .87), (37, 63, .26),
        (56, 56, .90), (52, 49, .30), (69, 39, .96), (65, 32, .48),
    ]
    if grade != 2:
        keep = (0, 1, 2, 4, 5, 6, 7, 8) if grade else (0, 2, 4, 7, 8)
        rows = [rows[i] for i in keep]
    return turned(rows, (8, 12, 20)[grade], (-80, 80))


# Identical near counts and extents to the previous installed parts.
PARTS = {
    ROD: (shank, (.12, .46, .12), (336, 240, 96), (.025, .046)),
    GRIP: (grip, (.138, .34, .138), (768, 432, 160), (.025, .046)),
    BULB: (lens, (.16, .16, .16), (400, 192, 80), (.025, .046)),
}


def check(key, mesh, grade):
    """Check the actual tessellation, closed caps and clearance on both stops."""
    if len(mesh.indices) != 3 * PARTS[key][2][2-grade]:
        raise ValueError("Unexpected face count for " + key)
    vertices = [tuple(round(v, 7) for v in pos) for pos in mesh.points]
    edges = Counter()
    for i in range(0, len(mesh.indices), 3):
        a, b, c = (vertices[n] for n in mesh.indices[i:i+3])
        edges.update(((a, b), (b, c), (c, a)))
    if any(n != 1 or edges[b, a] != 1 for (a, b), n in edges.items()):
        raise ValueError("Open joint on " + key)
    if key == BULB:
        if any(hypot(*p) > .080001 for p in vertices):
            raise ValueError("The lamp exceeds the free space in its cage")
        return
    # The arm's rotation axis is 320 mm forward of the case centre.
    # The stock drum and socket are intentionally connected to the shaft.
    angle = radians(50)
    if key == ROD:
        nearest = min(.32+(.23+y)*cos(angle)-abs(z)*sin(angle) for x, y, z in vertices)
    else:
        nearest = min(.32+.46*cos(angle)-hypot(x, z) for x, y, z in vertices)
    if nearest < .274:
        raise ValueError("Control hits the case: " + key)


def material():
    source = IRON.read_text(encoding="utf-8")
    old = "albedo_color = Color(0.95, 0.97, 1.0, 1)"
    if source.count(old) != 1 or "uv1_triplanar = true" not in source:
        raise ValueError("Review changes to the existing triplanar metal")
    return source.replace(old, """vertex_color_use_as_albedo = true
albedo_color = Color(1.48, 1.48, 1.48, 1)
uv1_scale = Vector3(2, 2, 2)""").encode("utf-8")


def replace(scene, old, new):
    if scene.count(new) == 1 and old not in scene:
        return scene
    if scene.count(old) != 1 or new in scene:
        raise ValueError(f"Unexpected override for {old[:72]}")
    return scene.replace(old, new)


def mount(scene):
    def link(kind, name, key):
        path = f"res://assets/client/greyline/fittings/{name}.tres"
        return f'[ext_resource type="{kind}" path="{path}" id="{key}"]'

    old = '\n'.join(f'[ext_resource type="ArrayMesh" path="res://assets/models/BelfryHoist/{n}.obj" id="{k}"]'
                    for n, k in (("Shaft", "38_shaft"), ("Grip", "39_grip")))
    fitted = '\n'.join([link("ArrayMesh", ROD, "38_shaft"), link("ArrayMesh", GRIP, "39_grip"),
                        link("ArrayMesh", BULB, BULB), link("Material", METAL, METAL)])
    scene = replace(scene, old, fitted)
    original_lens = """[sub_resource type="SphereMesh" id="HoistLens"]
radius = 0.08
height = 0.16
radial_segments = 20
rings = 9

"""
    if '[sub_resource type="SphereMesh" id="HoistLens"]' in scene:
        if scene.count(original_lens) != 1:
            raise ValueError("Review the original signal dimensions")
        scene = scene.replace(original_lens, "")
    scene = replace(scene, 'mesh = SubResource("HoistLens")', 'mesh = ExtResource("HoistLens")')
    head = '[sub_resource type="StandardMaterial3D" id="HoistGlass"]'
    start = scene.index(head)
    end = scene.index("\n[", start+1)
    glass = scene[start:end]
    if "vertex_color_use_as_albedo = true" not in glass:
        if "vertex_color_use_as_albedo" in glass:
            raise ValueError("Conflicting glass override")
        scene = scene[:start]+glass.replace(head, head+"\nvertex_color_use_as_albedo = true")+scene[end:]
    for key, coat in (("38_shaft", "32_rail"), ("39_grip", "33_post")):
        mesh = f'mesh = ExtResource("{key}")\nsurface_material_override/0 = ExtResource'
        scene = replace(scene, f'{mesh}("{coat}")', f'{mesh}("{METAL}")')
    return scene


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    scene = SCENE.read_text(encoding="utf-8")
    target = mount(scene)
    if mount(target) != target:
        raise ValueError("Non-idempotent hoist attachment")
    assets = {METAL: material()}
    totals = [0, 0, 0]
    for key in PARTS:
        data, counts = yard_points.encode(key, PARTS, validate=check)
        assets[key] = yard_lens.glass(data, crystal if key == BULB else alloy)
        totals = [a+b for a, b in zip(totals, counts)]
    size = sum(map(len, assets.values()))
    if size > 160000:
        raise ValueError("Excessive mesh storage")
    for name, body in assets.items():
        path = ROOT / (name+".tres")
        if not path.exists() or path.read_bytes() != body:
            if args.check or args.attach:
                raise SystemExit("Rebuild " + name)
            path.write_bytes(body)
    if scene != target:
        if args.check:
            raise SystemExit("Attach hoist_hand to the field lever first")
        if args.attach:
            SCENE.write_text(target, encoding="utf-8")
    print(f"HOIST_HAND_BAKE_RESULT faces={totals} bytes={size} failures=0")


if __name__ == "__main__":
    main()

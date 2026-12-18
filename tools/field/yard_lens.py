"""Replace the two coarse M3 turnout globes with one pressed railway lens.

The two local StandardMaterial3D instances still receive the original route
colours from the mission. A greyscale vertex tint models the optical flutes.
Run with no arguments to bake. --attach writes only lamp overrides to the
field scene, --check verifies both the asset and attachment without writing.
"""
from __future__ import annotations

import argparse
import base64
from math import cos, hypot, pi
import re
import struct

if __package__:
    from . import yard_points as yard
    from .line_fittings import FORMAT, INK, ROOT, packet
    from .span_car import Coach
else:
    import yard_points as yard
    from line_fittings import FORMAT, INK, ROOT, packet
    from span_car import Coach


# A ten-segment SphereMesh reaches its poles on Y and Z. The widest two
# flanks on X are one half step away from the horizontal diameter.
RADIAL_X = cos(pi/10)
GLOBE = (.32*RADIAL_X, .32, .32)


def lens(grade):
    """A flanged heel fits the existing yoke. The exposed face is a set of
    stepped annular prisms surrounding a convex clear bull's eye.
    """
    m = Coach()
    rings = [
        (.031, -.160, .29), (.136, -.089, .30), (.157, -.071, .42),
        (.160, -.043, .52), (.160, -.028, .31), (.154, -.021, .75),
        (.149, -.010, .35), (.150, .015, .45), (.150, .026, .74),
        (.145, .033, .34), (.137, .050, .69), (.131, .057, .82),
        (.126, .051, .43), (.121, .071, .74), (.114, .081, .93),
        (.111, .073, .51), (.103, .092, .79), (.093, .104, .91),
        (.089, .098, .55), (.081, .116, .86), (.071, .124, .98),
        (.068, .118, .62), (.061, .133, .91), (.049, .143, .79),
        (.038, .151, .88), (.022, .157, 1.0), (.011, .16, 1.0),
    ]
    if grade == 0:
        rings = [rings[i] for i in (0, 4, 9, 14, 20, 26)]
    elif grade == 1:
        rings = [rings[i] for i in (0, 4, 6, 8, 9, 11, 12, 14, 15, 17, 20, 21, 23, 26)]
    m.spin(0, 0, [(r, z, INK, value) for r, z, value in rings], (8, 12, 20)[grade])
    m.points = [(x*RADIAL_X, y, z) for x, y, z in m.points]
    return m


def flutes(x, y, z, gain):
    r = max(.001, hypot(x, y))
    # Glints run from the clerestory on the top left to the faint
    # reflection of the rails on the opposite lower cheek.
    strip = max(0.0, 1.0 - abs(.80*x+.60*y)/r*2.5)
    strength = .81 if y > 0 else .36
    if z > -.04:
        shade = min(1.0, max(.70, 1.02-1.58*r-.54*y))
        gain = gain*shade
        gain += (1.0-gain)*strip*strength*min(1.0, .16+9*r)
    return gain


def glass(data, field=flutes):
    """Store only a vertex colour. The live material never samples UVs."""
    raw = data.decode("ascii")
    attrs = re.search(r'"attribute_data": PackedByteArray\("([^"]+)"\)', raw)[1]
    xyz = re.search(r'"vertex_data": PackedByteArray\("([^"]+)"\)', raw)[1]
    points = base64.b64decode(xyz)
    colors = bytearray()
    for i, (_, gain) in enumerate(struct.iter_unpack("<ff", base64.b64decode(attrs))):
        x, y, z = struct.unpack_from("<fff", points, 12*i)
        gain = field(x, y, z, gain)
        rgb = gain if isinstance(gain, tuple) else (gain, gain, gain)
        colors.extend(round(255*c) for c in rgb)
        colors.append(255)
    raw = raw.replace(attrs, packet(colors))
    return raw.replace(f'"format": {FORMAT},', f'"format": {FORMAT - 16 + 8},').encode("ascii")


def mount(scene):
    source = (yard.GAME / "d54/m3_railyard/D54Railyard.tscn").read_text(encoding="utf-8")
    asset = "res://assets/client/greyline/fittings/PointsLens.tres"
    link = f'[ext_resource type="ArrayMesh" path="{asset}" id="yard_PointsLens"]'
    pivot = 'id="yard_PointsHood"]'
    if scene.count(pivot) != 1:
        raise ValueError("Attach yard_points first")
    if link not in scene:
        if asset in scene or 'id="yard_PointsLens"' in scene:
            raise ValueError("Duplicate signal glass reference")
        scene = scene.replace(pivot, pivot+"\n"+link)
    for n, signal in enumerate(yard.SIGNALS, 1):
        base = yard.header(source, signal, "Lamp")
        if '"scene_surface_exempt"' not in base[0]:
            raise ValueError(f"Original glass group missing at {signal}")
        block = source[base.end():source.index("\n[", base.end())]
        rid = re.search(r'material_override = SubResource\("([^"]+)"\)', block)[1]
        old = f'[sub_resource type="StandardMaterial3D" id="{rid}"]\n'
        template = source.split(old, 1)[1].split("\n\n", 1)[0]
        if "resource_local_to_scene = true" not in template or "shading_mode = 0" not in template:
            raise ValueError(f"Unexpected base material on turnout {n}")
        key = f"YardAspect{n}"
        material = (
            f'[sub_resource type="StandardMaterial3D" id="{key}"]\n'
            f'{template}\nvertex_color_use_as_albedo = true\n'
        )
        if material not in scene:
            if f'id="{key}"' in scene:
                raise ValueError(f"Conflicting signal material {key}")
            pos = scene.index("[sub_resource ")
            scene = scene[:pos] + material + "\n" + scene[pos:]
        current = yard.header(scene, signal, "Lamp")
        if '"field_foreground"' not in current[0]:
            raise ValueError(f"Lost camera clearance on {signal}")
        end = scene.index("\n[", current.end())
        body = scene[current.end():end]
        lines = ('mesh = ExtResource("yard_PointsLens")', f'material_override = SubResource("{key}")')
        for line in lines:
            if line in body.splitlines():
                continue
            if re.search("^"+line.split("=")[0]+"=", body, re.M):
                raise ValueError(f"Conflicting lamp override on {signal}")
            body = "\n" + line + body
        scene = scene[:current.end()] + body + scene[end:]
    return scene


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--attach", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    parts = {"PointsLens": (lens, GLOBE, (1060, 330, 90), (.012, .034))}
    data, counts = yard.encode("PointsLens", parts)
    body = glass(data)
    path = ROOT / "PointsLens.tres"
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
                raise SystemExit("Attach yard_lens.py to FieldRailyard")
            yard.SCENE.write_text(target, encoding="utf-8")
    print(f"YARD_LENS_BAKE_RESULT triangles={counts} bytes={len(body)} failures=0")


if __name__ == "__main__":
    main()

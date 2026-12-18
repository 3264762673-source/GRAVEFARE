"""Two single-surface, solid brass props sharing the clock's palette UVs."""

from math import sin, cos, pi
import numpy as np
import trimesh
import astral as a


def blank(center, radius, height, tone, n=12):
    mesh = trimesh.creation.cylinder(radius=radius, height=height, sections=n)
    a.add(mesh.apply_translation(center), tone)


def turned(profile, sides, tone):
    """Make a closed section with one flat normal per face and the dial palette."""
    mesh = trimesh.creation.revolve(np.asarray(profile), sections=sides)
    a.add(mesh, tone)


def plinth(radius, low, high, inset, tone):
    turned(
        [(0, low), (radius - inset, low), (radius, low + inset),
         (radius, high - inset), (radius - inset, high), (0, high)],
        12, tone,
    )


def bezel(z, radius, width, depth, tone, sides):
    inner, outer = radius - width / 2, radius + width / 2
    low, high = z - depth / 2, z + depth / 2
    cut = min(width * 0.27, depth * 0.34)
    turned(
        [(inner, low), (outer, low), (outer, high - cut), (outer - cut, high),
         (inner + cut, high), (inner, high - cut), (inner, low)],
        sides, tone,
    )


def pedestal():
    # Keep the black foot in contact with the floor. Both shoulders of each
    # raised ring catch light as the camera sweeps across the display.
    plinth(0.58, 0.0, 0.08, 0.016, a.INK)
    plinth(0.51, 0.049, 0.135, 0.011, a.BLUE)
    bezel(0.061, 0.56, 0.037, 0.04, a.BRONZE, 12)
    bezel(0.13, 0.456, 0.046, 0.048, a.GOLD, 24)
    bezel(0.14, 0.38, 0.034, 0.025, a.LIGHT, 24)
    bezel(0.14, 0.192, 0.02, 0.028, a.BRONZE, 12)
    for i in range(8):
        theta = i * pi / 4
        vec = np.array([cos(theta), sin(theta), 0])
        foot = np.array([0, 0, 0.143])
        if i % 2 == 0:
            a.facet(foot + 0.58 * vec, foot + 0.34 * vec, (0.136, 0.11), a.BRONZE, 0.56)
            a.crystal(foot + 0.50 * vec, [0.055, 0.055, 0.109], a.ICE)
            a.ring((0, 0, 0.092), 0.513, 0.014, 0.025, a.LIGHT, theta + 0.21, 1.14, 4)
        a.facet(
            foot + 0.041 * vec,
            foot + (0.24 if i % 2 else 0.34) * vec,
            (0.12, 0.027),
            a.GOLD,
            0.055,
        )
    a.crystal((0, 0, 0.164), [0.095, 0.095, 0.065], a.ICE)
    return a.export("Meridian")


def vessel():
    blank((0, 0, 0), 0.201, 0.36, a.LIGHT, 8)
    # Mirror the same octagonal hardware on the lid and foot. The gold lip
    # sits in the blue shoulder, leaving a dark reveal under the bronze boss.
    for end in (-1, 1):
        for tone, profile in [
            (a.BLUE, [(0, 0.153), (0.217, 0.153), (0.23, 0.166),
                      (0.23, 0.216), (0.219, 0.225), (0, 0.225)]),
            (a.GOLD, [(0.226, 0.176), (0.244, 0.186), (0.244, 0.206),
                      (0.226, 0.216), (0.226, 0.176)]),
            (a.BRONZE, [(0, 0.221), (0.155, 0.221), (0.155, 0.232),
                        (0.138, 0.25), (0.118, 0.258), (0, 0.258)]),
            (a.ICE, [(0, 0.252), (0.09, 0.252), (0.09, 0.264),
                     (0.0835, 0.2705), (0, 0.2705)]),
        ]:
            turned([(r, end * z) for r, z in profile], 8, tone)
    for i in range(4):
        theta = i * pi / 2
        outward = np.array([cos(theta), sin(theta), 0])
        side = np.array([-sin(theta), cos(theta), 0])
        up = np.array([0, 0, 1])
        hinge = (outward + side) * 0.146
        a.facet(hinge + 0.164 * up, hinge - 0.164 * up, (0.043, 0.043), a.BRONZE)
        # Extend only the backs into the sloping enamel. The white faces
        # keep the original 197 x 62 mm silhouette and 4 mm relief step.
        for ray, front, back in [(up, 0.221, 0.185), (side, 0.217, 0.157)]:
            bar = trimesh.creation.box(
                extents=0.062 + 0.135 * np.abs(ray) + (front - back - 0.062) * np.abs(outward)
            )
            a.add(bar.apply_translation(outward * (front + back) * 0.5), a.ICE)
    return a.export("Votive")


if __name__ == "__main__":
    a.DEST = a.DEST.with_name("FieldRelics")
    total = pedestal() + vessel()
    assert total < 2400
    print(f"FIELD_RELIC_BAKE surfaces=2 triangles={total}")

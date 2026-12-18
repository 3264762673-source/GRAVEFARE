"""Cast the gate and carriage-way lamps in First Light, in metres.

Reuse each existing pair of box instances for a shoe and two opposing
locator slits. Keeping every other instance ID fixed preserves the original
weathering in castwork.gdshader. The turned cages use a single shared batch.

    python3 -B tools/field/pier_lantern.py [--check]
"""

from __future__ import annotations

import argparse
from math import hypot, pi
from pathlib import Path
import re

if __package__:
    from .mail_coach import AMBER, BRONZE, IRON, ROOT, TEAL, Foundry
else:
    from mail_coach import AMBER, BRONZE, IRON, ROOT, TEAL, Foundry

HALL = Path(__file__).resolve().parents[2] / "game/greyline/dawn/SignalHouse.tscn"


def lantern() -> Foundry:
    m = Foundry()
    # A spun, glazed foot grips the corners of the square mounting shoe.
    m.mount((0, 0, 0), tilt=-pi / 2)
    m.turn(0, 0, 0, TEAL, [
        (.094, .326, .48), (.143, .340, .96), (.177, .309, 1.18),
        (.204, .214, .53), (.335, .214, .79), (.361, .273, .61),
    ], 10, closed=False)
    m.turn(0, 0, 0, BRONZE, [
        (.348, .289, .62), (.391, .303, 1.12), (.427, .231, .67),
    ], 10, closed=False)
    # Solid opal glass is visible through the cage at a grazing angle
    # and overhead. No alpha pass or punctual light is required.
    m.turn(0, 0, 0, AMBER, [
        (.403, .233, .61), (.622, .236, .94), (.751, .199, .85),
        (.835, .110, .99), (.863, .043, .86),
    ], 10, closed=False)
    m.turn(0, 0, 0, IRON, [
        (.634, .251, .58), (.665, .265, 1.12), (.691, .219, .70),
    ], 10, closed=False)
    m.turn(0, 0, 0, BRONZE, [
        (.834, .091, .48), (.898, .137, 1.15), (.948, .088, .76),
        (1.0, .056, 1.10),
    ], 8)
    # Four broad protective ribs read as a cross on the curved shoulder.
    for k in range(4):
        m.mount((0, 0, 0), yaw=pi * (.125 + k * .5))
        m.trace([(.275, .385), (.266, .660), (.180, .818), (.070, .875)],
                0, .048, .062, IRON, BRONZE)
    return m


def placements():
    """Bridge posts rise to 0.390 m. The viaduct walkway is at 0.020 m."""
    for sign, first in ((-1, 171), (1, 365)):
        for end, z in enumerate((-24.920, -33.716)):
            yield "NorthSignal", first + end * 10, (3.803 * sign, .382, z), (.98, .6575, 1.03)
    for z, first in ((-52.805, 335), (-47.195, 694)):
        for bay in range(12):
            yield "Viaduct", first + bay * 2, (15 + 6.035 * bay, .019, z), (.89, .6525, .64)


def matrix(x, y, z, sx, sy, sz):
    return [f"{v:.7f}".rstrip("0").rstrip(".") for v in (sx, 0, 0, x, 0, sy, 0, y, 0, 0, sz, z)]


def fit_buffers(scene: str) -> str:
    """Rewrite only the two former lamp boxes and the new cage transforms."""
    def fit(match):
        prefix, key, buf = match.groups()
        cages = []
        src = buf.split(", ")
        for batch, shoe, where, scale in placements():
            x, y, z = where
            sx, sy, sz = scale
            cages.extend(matrix(*where, *scale))
            if batch != key:
                continue
            for i in (shoe, shoe + 1):
                a = i * 16
                if abs(float(src[a + 3]) - x) > .001 or abs(float(src[a + 11]) - z) > .001:
                    raise ValueError(f"Missing {key} lamp anchor {i}")
                if i == shoe:
                    row = matrix(x, y + sy * .049, z, sx * .558, sy * .108, sz * .552)
                else:
                    row = matrix(x, y + sy * .269, z, sx * .053, sy * .090, sz * .452)
                    src[a + 12:a + 16] = ["0.54", "0.216", "0.047", "0.26"]
                src[a:a + 12] = row
        if key == "PierCages":
            src = cages
        return prefix + ", ".join(src) + ")"

    pattern = (r'(\[sub_resource type="MultiMesh" id="(NorthSignal|Viaduct|PierCages)"\]'
               r'[^\[]*?buffer = PackedFloat32Array\()([^)]*)\)')
    out, changed = re.subn(pattern, fit, scene)
    if changed != 3:
        raise ValueError("Expected the two ironwork batches and one lantern batch")
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    m = lantern()
    instances = len(list(placements()))
    tris = len(m.indices) // 3
    if tris * instances > 12000 or instances != 28:
        raise ValueError("Lantern budget exceeded")
    for x, y, z in m.points:
        if hypot(x, z) > .34001 or not .09 <= y <= 1.00001:
            raise ValueError("Outside the base or original luminous cap")
    for path, content in ((ROOT / "PierLantern.tres", m.text()), (HALL, fit_buffers(HALL.read_text()))):
        if not path.exists() or path.read_text() != content:
            if args.check:
                raise ValueError(f"Rebake {path.name}")
            path.write_text(content)
    print("PIER_LANTERN_RESULT lamps=%d each=%d triangles=%d failures=0" % (
        instances, tris, tris * instances))


if __name__ == "__main__":
    main()

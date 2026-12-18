"""Generate five castings and validate all seven parts for the field bridge lever."""

import argparse
from collections import Counter
from pathlib import Path
import sys

import numpy as np

if __package__:
    from . import body, handle, lamp
else:
    import body
    import handle
    import lamp

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from belfry_rims.bake import build  # noqa: E402


PARTS = {
    "Drum": (handle.hub, (.24, .18, .24)),
    "EnamelGuide": (handle.guide, (.16, .70, .06)),
    "Grip": (handle.grip, (.138, .34, .138)),
    "Shaft": (handle.shaft, (.12, .46, .12)),
    "Plinth": (body.lever_plinth, (1.1, .25, .9)),
    "Housing": (body.lever_housing, (.75, 1.25, .5)),
    "Lantern": (lamp.lamp_cage, (.214, .167, .214)),
}


def assembled_case():
    # The housing, guard and fixed axle share one iron finish. Bake them
    # around the existing housing pivot in one draw. Only the arm moves.
    drum = np.asarray(handle.hub())
    turned = np.stack((-drum[:, :, 1], drum[:, :, 0], drum[:, :, 2]), axis=2)
    return np.concatenate((
        body.lever_housing(),
        turned + [0, .125, .30],
        np.asarray(lamp.lamp_cage()) + [0, .705, .10],
    ))


def check_part(name, triangles):
    edges = Counter()
    for triangle in triangles:
        a, b, c = map(tuple, triangle)
        edges.update([(a, b), (b, c), (c, a)])
    for (a, b), count in edges.items():
        if count != 1 or edges.get((b, a)) != 1:
            raise ValueError(f"{name} has an unpaired edge at {a}")
    a, b, c = triangles.transpose(1, 0, 2)
    if np.sum(a * np.cross(b, c)) <= 0:
        raise ValueError(f"{name} must have an outward winding")


def check_swing():
    # The crank's zero angle points towards the approaching player. The
    # carriage rotates about X, with the original 50 degree stops.
    grip = np.asarray(handle.grip()).reshape(-1, 3)
    shaft = np.asarray(handle.shaft()).reshape(-1, 3)
    gap = float("inf")
    for part, reach in ((shaft, .23), (grip, .46)):
        centre = (0, 0, reach)
        if part is shaft:
            local = np.column_stack((part[:, 0], -part[:, 2], part[:, 1]))
        else:
            local = np.column_stack((-part[:, 1], part[:, 0], part[:, 2]))
        points = local + centre
        for angle in np.radians(np.linspace(-50, 50, 201)):
            y = 1 + np.cos(angle)*points[:, 1] - np.sin(angle)*points[:, 2]
            z = .32 + np.sin(angle)*points[:, 1] + np.cos(angle)*points[:, 2]
            gap = min(gap, float(z.min() - .25))
            if y.min() < .28 or z.min() <= .25:
                raise ValueError("The arm cuts into its case")
            if z.max() >= .86:
                raise ValueError("Check the outer sweep of the handle")
            # The lantern's forwardmost edge ends at Z=.207. The plinth
            # ends at Y=.250. The guide and axle meet inside the drum.
            if np.any((z < .29) & (np.hypot(y-1, z-.32) > .12)):
                raise ValueError("The arm clips the enamel guide")
    print(f"Case clearance over 201 positions {gap*1000:.2f} mm")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path,
                        default=Path(__file__).resolve().parents[3] / "assets/models/BelfryHoist")
    args = parser.parse_args()
    parts = {}
    total = 0
    for name, (make, size) in PARTS.items():
        centre = (0, .0015, 0) if name == "Lantern" else (0, 0, 0)
        count, parts[name] = build(name, make, size, centre=centre)
        check_part(name, np.asarray(make()).round(7))
        total += count
        print(name, count)
    del parts["Drum"], parts["Lantern"]
    count, parts["Housing"] = build("Housing", assembled_case, (.75, 1.415, .67),
                                     centre=(0, .0825, .085))
    if count != 2894:
        raise ValueError("Unexpected case geometry")
    check_swing()
    if total > 4800:
        raise ValueError("Check the model budget")
    args.out.mkdir(parents=True, exist_ok=True)
    for name, content in parts.items():
        (args.out / f"{name}.obj").write_text(content, encoding="ascii")
    print(f"HOIST_BAKE_RESULT meshes={len(parts)} faces={total} failures=0")


if __name__ == "__main__":
    main()

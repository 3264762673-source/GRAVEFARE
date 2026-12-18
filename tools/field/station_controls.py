"""Bake the First Light voice receiver and the two signal lever covers.

    python3 -B tools/field/station_controls.py
    python3 -B tools/field/station_controls.py --check

Everything is local to the original pedestal. Live lamps, prompts, sound,
the swing arm and collisions are still owned by the interactive scenes.
"""

from __future__ import annotations

import argparse
from math import cos, hypot, pi, sin

if __package__:
    from .span_car import BRONZE, GILT, GLASS, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from .span_car import Coach, badge, cross, sub, unit
else:
    from span_car import BRONZE, GILT, GLASS, INK, IRON, IVORY, OXBLOOD, ROOT, SALT, TEAL
    from span_car import Coach, badge, cross, sub, unit


def resonator(m: Coach):
    """A turned collar, seven tuned reeds and three spring clips. Seat
    the reeds below the lip, so that the well reads hollow when viewed
    from the ramp. The live cyan torus sits in front of the outer groove.
    """
    m.spin(0, 1.245, (
        (.388, .215, INK, .5), (.388, .371, TEAL, .86),
        (.364, .378, BRONZE, 1.16), (.321, .348, IRON, .67),
        (.303, .335, INK, .48), (.283, .361, TEAL, .83),
        (.272, .389, BRONZE, .86), (.26, .4, GILT, 1.16),
        (.245, .4, GILT, .9), (.233, .385, IRON, .74),
        (.233, .317, BRONZE, .55), (.205, .317, INK, .52),
        (.193, .337, SALT, 1.08), (.183, .335, IRON, .72),
        (.169, .308, GLASS, .7),
    ), 32)
    for i, height in enumerate((.074, .167, .114, .267, .166, .201, .066)):
        m.plate((i-3)*.043, 1.245, .33, .028, height, .056, BRONZE,
                .005, .012, rim=IVORY, rear=False)
    for i in range(3):
        t = (.5 + i*2/3) * pi
        x, y = .25*cos(t), 1.245 + .25*sin(t)
        m.plate(x, y, .384, .089, .081, .037, TEAL, .011, .019,
                turn=t, rim=SALT, rear=False)
        m.stud(x, y, .4025, .018, BRONZE)


def reel(m: Coach):
    """The old twelve-sided handle becomes an oil-red winding drum.
    The front and rear hub meet in the semicircle above the casting.
    """
    m.spin(0, 1.671, ((.303, -.123, IRON, .57), (.303, .034, TEAL, .79),
                      (.286, .059, BRONZE, 1.18), (.266, .063, GILT, .84),
                      (.254, .051, INK, .67), (.227, .069, OXBLOOD, .93)), 24)
    m.spin(0, 1.756, ((.116, .057, INK, .5), (.103, .082, IRON, .83),
                      (.071, .083, GILT, 1.16), (.059, .109, IRON, .93)), 16)
    m.plug(0, 1.756, .108, .044)
    m.mount((0, 0, 0), pi)
    m.spin(0, 1.671, ((.303, .122, INK, .59), (.303, .178, TEAL, .82),
                      (.277, .199, BRONZE, 1.14), (.251, .193, OXBLOOD, .9)), 24)
    m.plug(0, 1.789, .192, .076)


def casing(m: Coach):
    """Rear observation hatch and folded cooling fins. The old train's
    winged bell is cast into the cover facing the bridge approach.
    """
    m.mount((0, 0, 0), pi)
    m.mould(0, .796, .353, 1.182, 1.407, .143, .158, .043, IRON,
            rim=TEAL, steps=3)
    m.mould(0, .621, .373, .836, .735, .039, .109, .018, INK, rim=BRONZE)
    for i in range(6):
        m.louvre(0, .352+.108*i, .371, .711, .094, .052)
    m.mould(0, 1.221, .384, 1.021, .398, .042, .119, .028, TEAL,
            rim=BRONZE, steps=3)
    m.mount((0, -1.13, -1.094), pi)
    badge(m)
    for s in (-1, 1):
        m.mount((0, 0, 0), s*pi/2)
        m.mould(.042*s, .784, .638, .642, 1.358, .117, .097, .033, TEAL,
                rim=IRON, rear=True)
        m.mould(.029*s, 1.068, .652, .405, .594, .023, .088, .012, OXBLOOD, rim=GILT)
        for i in range(4):
            m.louvre(.029*s, .861+.129*i, .65, .296, .102, .033)
        m.plug(.029*s, .484, .636, .084)
    m.mount((0, 0, 0), -pi)
    m.mould(0, 1.555, .447, 1.366, .222, .168, .056, .024, OXBLOOD, rim=BRONZE)
    m.mount((0, 0, 0))
    m.mould(0, 1.557, .166, 1.367, .211, .108, .058, .024, TEAL, rim=BRONZE)
    m.mould(0, .407, .427, 1.151, .494, .196, .097, .039, INK, rim=TEAL,
            rear=True)
    for y in (.219, .609):
        m.plate(0, y, .443, 1.035, .057, .062, BRONZE, .013, .02,
                rim=GILT, rear=False)
    for s in (-1, 1):
        x = s*.503
        m.mould(x, 1.074, .319, .157, .654, .114, .058, .021, TEAL, rim=BRONZE)
        for y in (.681, 1.44):
            m.plug(x, y, .356, .066)


def receiver() -> Coach:
    m = Coach()
    resonator(m)
    reel(m)
    casing(m)
    return m


def switch() -> Coach:
    """Two rolled cheeks shield the throw. A split brass collar cradles
    the live light without crossing the swept rod or its grip.
    """
    m = Coach()
    for s in (-1, 1):
        x = .296*s
        m.mount((0, 0, 0))
        m.mould(x, .927, .323, .198, 1.302, .192, .092, .033, TEAL,
                rim=BRONZE, steps=3, rear=True)
        m.mould(x, 1.31, .345, .126, .378, .046, .054, .021, OXBLOOD,
                rim=SALT)
        m.spin(x, 1, ((.094, .311, IRON, .55), (.092, .341, INK, .68),
                      (.081, .357, GILT, 1.17), (.063, .355, BRONZE, .93),
                      (.056, .348, TEAL, .73)), 12)
        m.plug(x, 1, .347, .044)
        for i in range(3):
            m.plate(x, 1.226+.083*i, .35, .084, .025, .025, GILT, .004,
                    turn=s*.204, rim=IVORY, rear=False)
        m.mount((0, 0, 0), s*pi/2)
        m.mould(0, .875, .409, .511, 1.235, .173, .074, .027,
                IRON, rim=TEAL)
        m.mould(0, 1.111, .423, .364, .566, .028, .084, .012,
                INK, rim=BRONZE)
        for i in range(4):
            m.louvre(0, .91+i*.127, .422, .286, .115, .027)
        m.mount((0, 0, .1), tilt=-pi/2)
        a = 0 if s > 0 else 180
        m.arc(0, 0, 1.514, .128, .128, a-32, a+32, .051, .061,
              IRON, BRONZE, steps=5, rear=False)
        m.mould(.295*s, .125, 1.531, .186, .514, .086, .079, .028,
                IRON, rim=BRONZE)
        m.mount((0, 0, 0))
        # Two separate keeper ears leave the central arm slot free.
        start = -31 if s > 0 else 163
        m.arc(0, 1.574, .166, .117, .117, start, start+48, .038, .084,
              BRONZE, GILT, steps=4)
    m.mount((0, 0, 0))
    m.mould(0, .481, .293, .462, .279, .079, .048, .02, INK, rim=BRONZE)
    for i in range(3):
        m.louvre(0, .407+i*.077, .291, .349, .064, .029)
    m.mount((0, 0, 0), pi)
    m.plate(0, .588, .253, .713, .552, .06, TEAL, .018, .066, rim=BRONZE, rear=False)
    for i in range(4):
        m.louvre(0, .416+i*.113, .282, .521, .101, .035)
    m.mount((0, 0, 0), tilt=-pi/2)
    m.mould(0, 0, .291, 1.087, .88, .147, .12, .048, IRON, rim=BRONZE)
    return m


def clearance(m: Coach, is_receiver: bool):
    for i in range(0, len(m.indices), 3):
        p = [m.points[k] for k in m.indices[i:i+3]]
        a, b, c = p
        unit(cross(sub(c, a), sub(b, a)))
        (x0, x1), (y0, y1), (z0, z1) = ((min(v), max(v)) for v in zip(*p))
        if is_receiver:
            if x0 < -.69 or x1 > .69 or z0 < -.49 or z1 > .49 or y1 > 2.04:
                raise ValueError(f"Receiver extends beyond the cradle at {p}")
            radius = max(hypot(x, y-1.245) for x, y, z in p)
            if (z1 > .403 and radius > .285 and x0 < .351 and x1 > -.351
                    and y1 > .893 and y0 < 1.597):
                raise ValueError(f"Loading ring obscured at {p}")
            continue
        if y1 < .875 or x0 > .19 or x1 < -.19:
            continue
        # Protect the entire sweep with a rod-width slab and a conservative
        # cylindrical envelope around the handle's arc, including both stops.
        radius = max(hypot(y-1, z-.32) for x, y, z in p)
        if (x0 < .075 and x1 > -.075) or radius > .67:
            raise ValueError(f"Switch guard crosses the moving arm at {p}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check without writing")
    args = parser.parse_args()
    files = {}
    total = 0
    for name, model in (("VoiceReel", receiver()), ("LeverBoot", switch())):
        clearance(model, name == "VoiceReel")
        data = model.text().encode("ascii")
        files[ROOT / f"{name}.tres"] = data
        triangles = len(model.indices)//3
        total += triangles * (1 if name == "VoiceReel" else 2)
        print(f"{name}: {len(model.points)} vertices, {triangles} triangles, {len(data)/1024:.1f} KiB")
    # Include both levers in the raw scene budget, even though they are
    # independently culled and their distance ranges are disjoint.
    if total > 8000 or sum(map(len, files.values())) > 470000:
        raise ValueError("Controls budget exceeded")
    for path, data in files.items():
        if path.exists() and path.read_bytes() == data:
            continue
        if args.check:
            raise SystemExit(f"{path.name} differs from its source, run station_controls.py")
        path.write_bytes(data)
    print("STATION_CONTROLS_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

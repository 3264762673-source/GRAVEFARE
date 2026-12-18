"""Bake the eastern glass sheds and a low cornice along the far cutting.

    python3 -B tools/field/clock_row.py
    python3 -B tools/field/clock_row.py --check

The two former placeholder blocks are hidden in FieldDawn. Keep the sky
clock visible between these original open gables. All dimensions are in
SignalHouse metres and the actual gate openings remain below the casting.
"""

from __future__ import annotations

import argparse
from math import pi

if __package__:
    from .line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from .span_car import Coach
    from .span_fittings import roof, turned
else:
    from line_fittings import BRONZE, GILT, GLASS, GLAZE, INK, IRON, ROOT, SALT, TEAL
    from span_car import Coach
    from span_fittings import roof, turned


def shed(m: Coach, centre):
    """Turn the existing hollow roof into an open casting. Two slim
    return ribs leave a clear head above all six signal panes below.
    """
    m.mount((24.95, 0, centre), -pi/2)
    m.trace([(-3.121, 10.021), (0, 12.637), (3.121, 10.021)],
            .068, .231, .317, TEAL, BRONZE)
    m.trace([(-2.694, 10.054), (0, 12.312), (2.694, 10.054)],
            .083, .123, .175, IRON, SALT, rear=False)
    m.plate(0, 10.061, .058, 6.399, .267, .537, IRON, .072, rim=BRONZE)
    m.plate(0, 9.861, .114, 5.393, .126, .242, TEAL, .039, rim=GILT)
    m.arc(0, 10.146, .091, 1.438, 1.144, 0, 180,
          .164, .236, IRON, BRONZE, steps=8)
    m.plate(0, 11.363, .164, .247, 2.56, .275,
            TEAL, .051, rim=BRONZE)
    m.plate(0, 11.331, .281, .533, .548, .176,
            IRON, .051, turn=pi/4, rim=GILT, rear=False)
    m.stud(0, 11.331, .368, .106, SALT)
    for side in (-1, 1):
        x = side*2.331
        m.trace([(x, 10.058), (side*1.636, 10.349),
                 (side*.996, 11.441)], .063, .133, .192, TEAL, SALT)
        m.plate(x, 9.157, -.069, .242, 1.761, .638, TEAL,
                .061, rim=BRONZE, rear=False)
        m.plate(x, 9.776, .11, .528, .23, .383, IRON,
                .053, rim=GILT, rear=False)
        m.plate(x, 8.486, .079, .539, .361, .451, TEAL,
                .095, rim=BRONZE, rear=False)


def transom(m: Coach, centre):
    """Carry the adjoining twin lights into the existing vertical post."""
    m.mount((21.781, 0, centre), -pi/2)
    for s in (-1, 1):
        x = 1.032*s
        m.plate(x, 5.489, .039, 1.507, .151, .353,
                TEAL, .038, rim=BRONZE, rear=False)
        m.plate(x, 7.529, .023, 1.457, .16, .322,
                IRON, .046, rim=BRONZE, rear=False)
        m.plate(x+s*.677, 6.512, .007, .097, 2.118, .306, IRON,
                .036, rim=SALT, rear=False)
        m.trace([(s*.119, 4.656), (s*.375, 5.072),
                 (s*.783, 5.283), (s*1.368, 5.436)],
                .091, .146, .294, TEAL, BRONZE, rear=False)
    m.plate(0, 7.278, .168, .609, .361, .307,
            TEAL, .062, .068, rim=BRONZE, rear=False)
    m.plate(0, 5.429, .183, .696, .226, .416, IRON, .067, rim=GILT, rear=False)
    m.stud(0, 7.296, .321, .087, GILT, 6)


def lintel(m: Coach, centre):
    """Non-interactive bracing above the existing gate and eight lamps."""
    m.mount((21.673, 0, centre), -pi/2)
    m.trace([(-2.327, 5.311), (-1.894, 5.832), (-1.267, 6.326),
             (-.615, 6.574), (0, 6.612), (.615, 6.574),
             (1.267, 6.326), (1.894, 5.832), (2.327, 5.311)],
            .023, .174, .353, TEAL, BRONZE, rear=False)
    m.plate(0, 6.606, .19, 1.849, .723, .175,
            TEAL, .046, .109, rim=BRONZE, rear=False)
    for i in range(-2, 3):
        m.plate(i*.312, 6.627, .266, .189, .447, .136,
                GLAZE, .039, rim=IRON, rear=False)
    for side in (-1, 1):
        m.plate(side*2.367, 5.586, .214, .534, .541, .281,
                TEAL, .063, .077, rim=BRONZE, rear=False)
        m.stud(side*2.367, 5.586, .354, .137, GILT, 8)


def edge(m: Coach):
    """Keep the long face of the cutting in shadow. Uneven extractors
    and the overhanging ledge break up the top edge below the skyline.
    """
    m.mount((0, 0, -36))
    m.plate(61, 19.817, .116, 86.711, .573, 1.562,
            IRON, .153, rim=BRONZE)
    m.plate(61, 15.263, .055, 86.17, .417, 1.102,
            TEAL, .113, rim=IRON)
    for i in range(10):
        x = 22.166 + i*8.618
        m.plate(x, 17.491, .073, 7.414, 3.726, .577,
                GLASS, .204, .393, rim=TEAL, rear=False)
        for s in (-1, 1):
            m.plate(x+s*1.483, 17.564, .286, .443, 3.617, .434,
                    TEAL, .087, rim=BRONZE, rear=False)
        m.plate(x-4.122, 16.117, -.028, .591, 7.687, 1.391, IRON)
        m.plate(x-4.122, 19.517, .088, 1.423, .947, 1.815, TEAL)
        heights = {0: 22.183, 2: 21.083, 5: 22.374, 8: 21.634}
        if i in heights:
            h = heights[i]
            m.plate(x, (19.769+h)*.5, -2.158, 6.982, h-19.769,
                    4.651, IRON, .132, rim=TEAL)
            roof(m, x, -2.391, h-.079, 3.63, 2.678, .926)
            if i in (0, 5):
                for j in (-1, 1):
                    top = h + 1.984 + j*.622
                    turned(m, x+j*1.467, -3.367,
                           ((h-.23, .595, IRON), (top-.44, .517, IRON),
                            (top-.36, .746, BRONZE), (top, .789, TEAL)), 8, cap=True)
        elif i in (1, 3, 4, 6, 7):
            m.trace([(x-3.965, 20.029), (x-1.763, 20.785),
                     (x+1.763, 20.785), (x+3.965, 20.029)],
                    -.427, .237, .526, IRON, BRONZE)
    # The near return is visible past the clock from the western gallery.
    m.mount((18, 0, -40.25), -pi/2)
    m.plate(0, 19.807, .169, 8.937, .573, 1.482, IRON, .164, rim=TEAL)
    m.plate(0, 17.502, .059, 7.583, 3.754, .661,
            GLASS, .188, .462, rim=TEAL, rear=False)
    m.plate(0, 15.297, .076, 8.756, .434, 1.103,
            TEAL, .128, rim=IRON)
    for s in (-1, 1):
        m.plate(s*1.489, 17.53, .318, .439, 3.683, .484,
                TEAL, .102, rim=BRONZE, rear=False)
        m.plate(s*3.481, 16.314, -.022, .576, 7.262, 1.228,
                IRON, .16, rim=TEAL)
        m.plate(s*3.474, 19.614, .031, 1.324, .926, 1.586, TEAL)


def build() -> Coach:
    m = Coach()
    for i in range(6):
        shed(m, -17+7.61*i)
    for z in (-18, -11, -1, 4, 9, 19, 24):
        transom(m, z)
    for z in (-6, 14):
        lintel(m, z)
    edge(m)
    for x, y, z in m.points:
        if z < -31:
            if x < 16.99 or y < 12 or y > 25 or z < -44.8:
                raise ValueError("Cornice outside the cutting")
        elif x > 24:
            if x < 24.49 or not 8.21 <= y <= 12.77:
                raise ValueError("Truss outside a gable")
        elif not (21.204 <= x <= 21.963 and 4.58 <= y < 7.7):
            raise ValueError("Return outside the clerestory")
    for i in range(0, len(m.indices), 3):
        xs, ys, zs = zip(*(m.points[j] for j in m.indices[i:i+3]))
        if min(xs) > 24 and min(zs) > -31 and min(ys) < 9.765 and max(ys) > 8.762:
            for k in range(6):
                z = -17+7.61*k
                if min(zs) < z+1.98 and max(zs) > z-1.98:
                    raise ValueError("Shed windows obscured")
    return m


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify the baked mesh without writing")
    args = parser.parse_args()
    m = build()
    raw = m.text().encode("ascii")
    triangles = len(m.indices)//3
    print(f"ClockRow: {len(m.points)} vertices, {triangles} triangles, {len(raw)/1024:.1f} KiB")
    if triangles > 7000 or len(raw) > 525_000:
        raise ValueError("Roofline budget exceeded")
    path = ROOT / "ClockRow.tres"
    if not path.exists() or path.read_bytes() != raw:
        if args.check:
            raise SystemExit("ClockRow.tres differs from source, run clock_row.py")
        path.write_bytes(raw)
    print("CLOCK_ROW_BAKE_RESULT failures=0")


if __name__ == "__main__":
    main()

"""Bake the mail route's two small reusable carriage props.

Use Python 3.9+ from the project root. Validate the saved geometry with
python3 tools/field/rear_coach.py --check. All distances are in metres.
"""
from __future__ import annotations

import argparse
from math import cos, pi, sin

from line_fittings import ROOT, BRONZE, GILT, GLAZE, INK, IRON, SALT, TEAL, Mesh


def window() -> Mesh:
    # The black rubber gasket sits behind a bevelled cast surround. Each
    # course follows its own corner radius, so the highlights stay continuous.
    mesh = Mesh()
    corners = [(1, 1), (-1, 1), (-1, -1), (1, -1)]

    def rail(radius: float, z: float, width: float, depth: float, coat: int, rim: int):
        path = []
        for i, (sx, sy) in enumerate(corners):
            for j in range(7):
                angle = (i + j / 6) * pi / 2
                path.append((sx * .734 + radius * cos(angle),
                             sy * .400 + radius * sin(angle)))
        mesh.trace(path + path[:1], z, width, depth, coat, rim, rear=False)

    rail(.176, .012, .108, .053, INK, TEAL)
    rail(.143, .047, .018, .019, IRON, BRONZE)
    rail(.126, .034, .014, .019, INK, SALT)
    rail(.209, .043, .033, .016, BRONZE, GILT)
    rail(.108, .021, .033, .024, INK, IRON)
    for sx in (-1, 1):
        for sy in (-1, 1):
            mesh.stud(.854 * sx, .521 * sy, .0386, .016, BRONZE, 8)
            mesh.stud(.549 * sx, .574 * sy, .0386, .011, GILT)
        # Rubberised window catches and worn nickel release levers.
        mesh.plate(.901 * sx, -.20, .048, .116, .272, .059, TEAL, .012, .029, rim=IRON)
        mesh.plate(.904 * sx, -.20, .081, .089, .19, .018, INK, .006, .014, rim=BRONZE)
        mesh.plate(.882 * sx, -.215, .101, .052, .145, .031, BRONZE, .007, .012, rim=GILT)
        mesh.plate(.832 * sx, -.257, .114, .19, .043, .04, IRON, .007, .008, rim=GILT)
        mesh.stud(.882 * sx, -.159, .116, .019, SALT, 10)
    # Seven's rail insignia is inset in the lower sill.
    mesh.plate(0, -.548, .051, .302, .108, .032, INK, .006, .017, rim=BRONZE)
    for side in (-1, 1):
        mesh.plate(.096 * side, -.548, .073, .064, .007, .009, GILT)
    for i in range(3):
        mesh.plate(.025 * (i - 1), -.555, .072, .009, .043, .006, GLAZE)
    mesh.arc(0, -.549, .073, .043, .043, -8, 188, .007, .005, BRONZE, GILT, steps=12)
    return mesh


def recorder() -> Mesh:
    mesh = Mesh()
    # Clipped chest cradle, behind the smaller field sleeve. The three
    # exposed studs sit under the reel, aligned with the reply signal.
    mesh.plate(0, .003, -.081, .248, .39, .055, TEAL, .013, .038, rim=BRONZE)
    mesh.plate(0, .003, -.049, .208, .361, .017, INK, .004, .017)
    for side in (-1, 1):
        mesh.plate(.099 * side, 0, -.03, .019, .31, .078, IRON, .004, .006, rim=GILT)
        mesh.plate(0, .174 * side, .016, .236, .034, .207, BRONZE, .006, .012, rim=GILT)
        mesh.plate(0, .174 * side, .121, .164, .023, .015, TEAL, .004, .011)
        mesh.stud(.096 * side, .174, .118, .010, SALT, 8)
    mesh.plate(-.134, .014, -.134, .182, .158, .083, INK, .011, .033, rim=IRON)
    for i in range(3):
        mesh.stud(.052 * (i - 1), -.174, .129, .009, GLAZE, 8)
    return mesh


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    tri = 0
    for name, design in (("CoachWindow", window), ("RecorderClasp", recorder)):
        part = design()
        tri += len(part.indices) // 3
        dest = ROOT / (name + ".tres")
        if args.check:
            if part.text() != dest.read_text():
                raise ValueError(f"Outdated geometry for {name}")
        else:
            dest.write_text(part.text())
    assert tri < 2200
    print(f"REAR_COACH_RESULT surfaces=2 triangles={tri} failures=0")


if __name__ == "__main__":
    main()

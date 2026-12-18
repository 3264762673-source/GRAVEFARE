"""Build the visible Reliquary lift train, in metres.

The geared wall sits in the 100 mm space between deck and masonry.
The cage fittings move with the existing lift. No physics surfaces are added.
Rebuild with python3 -B tools/field/archive_drive.py or verify with --check.
"""
from __future__ import annotations

import argparse
from math import sin, cos, pi, tau

if __package__:
    from .mail_coach import (Foundry, ROOT, INK, IRON, TEAL, BRONZE, GILT, SALT,
                             HIDE, IVORY, AMBER, MINT, RED)
else:
    from mail_coach import (Foundry, ROOT, INK, IRON, TEAL, BRONZE, GILT, SALT,
                            HIDE, IVORY, AMBER, MINT, RED)


def squared(m, x, y, z, w, h, d, finish, bevel=.005, edge=None):
    m.plate(x, y, z, w, h, d, finish, bevel, min(w, h)*.146,
            rim=edge, rear=False)


def lip(m, x, y, z, r, width, finish, sides=52, depth=.008):
    """Rolled edge, with a highlight and a darker return."""
    m.turn(x, y, z, finish, [
        (0, r, .45), (depth*.68, r, 1), (depth, r-.003, 1.17),
        (depth, r-width+.003, .96), (depth*.54, r-width, .84),
        (-.001, r-width, .53),
    ], sides, closed=False)


def bolt_circle(m, x, y, z, r, radius, count, finish, phase=0.0):
    for i in range(count):
        a = tau*i/count + phase
        m.stud(x+r*cos(a), y+r*sin(a), z, radius, finish, 7)


def gear(teeth, phase, finish):
    """Two open hubs at matching 72 mm tooth pitch. Local axle is +Z."""
    m = Foundry()
    r = teeth*.01125
    for i in range(teeth):
        a = tau*i/teeth + phase
        # Chamfered teeth with short shoulders behind the cut edge.
        x, y = (r-.004)*cos(a), (r-.004)*sin(a)
        m.plate(x, y, .014, .050, .030, .026, finish, .004, 0,
                turn=a, rim=SALT, rear=False)
    r -= .024
    m.turn(0, 0, 0, finish, [
        (.001, r, .58), (.023, r, .87), (.028, r-.006, 1.15),
        (.028, r-.048, .98), (.024, r-.052, 1.12), (0, r-.052, .53)
    ], teeth*2, closed=False)
    lip(m, 0, 0, .028, r-.019, .012, GILT, teeth*2, .004)
    spokes = teeth//5
    for i in range(spokes):
        a = tau*i/spokes + phase
        reach = r*.5
        x, y = cos(a)*reach, sin(a)*reach
        m.plate(x, y, .012, r-.038, .066, .020, finish, .006, .015,
                turn=a, rim=BRONZE, rear=False)
        m.plate(x, y, .023, r-.101, .018, .007, INK, .003, .007, turn=a, rear=False)
    m.turn(0, 0, .002, finish, [
        (0, r*.33, .48), (.018, r*.33, 1.0), (.028, r*.29, 1.17),
        (.031, r*.26, 1.03), (.032, r*.10, .73)
    ], 40)
    bolt_circle(m, 0, 0, .029, r*.232, .010, spokes, GILT, phase)
    bolt_circle(m, 0, 0, .028, r-.040, .007, spokes, INK, phase)
    return m


def hand():
    m = Foundry()
    # Counterbalanced needle, points straight up at half travel.
    m.plate(0, .070, 0, .022, .258, .007, INK, .003, .014, rear=False)
    m.plate(0, .075, .005, .012, .228, .005, IVORY, .002, .004, rear=False)
    m.plate(0, .177, .004, .035, .035, .006, AMBER, .002, .006,
            turn=pi/4, rear=False)
    m.turn(0, 0, .004, BRONZE, [
        (0,.038,.58), (.004,.038,.94), (.007,.033,1.15), (.008,.012,.98)
    ], 24)
    m.stud(0, 0, .012, .011, GILT, 9)
    return m


def clock(m, x, y, z):
    m.turn(x, y, z, INK, [(0,.283,.62),(.013,.283,.84),(.016,.23,.71)], 58)
    lip(m, x, y, z+.016, .281, .024, BRONZE, depth=.017)
    lip(m, x, y, z+.016, .253, .010, GILT, depth=.010)
    for i in range(29):
        a = (206-8.3*i)*pi/180
        long = i % 7 == 0
        finish = MINT if i == 28 else (AMBER if long else IVORY)
        m.plate(x+.211*cos(a), y+.211*sin(a), z+.020, .047 if long else .017,
                .013 if long else .006, .004, finish, turn=a, rear=False)
    for i in range(5):
        a = (206-8.3*i*7)*pi/180
        m.stud(x+.155*cos(a), y+.155*sin(a), z+.017, .012, GILT)
    m.arc(x, y, z+.017, .211, .211, 240, 300, .009, .004, GILT, steps=12, rear=False)
    for i in [-1, 0, 1]:
        m.plate(x+.025*i, y-.138, z+.019, .007, .062-.029*abs(i), .005, IVORY, rear=False)


def gears_case(m):
    # Centred between the gate posts. Both dials are attached to the wall.
    squared(m, 0, 1.89, .010, 2.56, 1.36, .023, IRON, .008, SALT)
    squared(m, .114, 1.89, .021, 1.90, 1.194, .014, TEAL, .004, BRONZE)
    for x, r in ((.600, .503), (-.075, .271)):
        m.turn(x, 1.87, .020, INK, [(0,r,.61),(.010,r,.78),(.013,r*.81,.51)], 64)
        bolt_circle(m, x, 1.87, .031, r*.57, .008, SALT if r > .3 else BRONZE, 14)
    # Wear arcs under the interlocking teeth. The ends stay open for mesh.
    m.arc(.600, 1.87, .037, .52, .52, 209, 511, .041, .025, IRON, BRONZE, 48, False)
    m.arc(-.075, 1.87, .037, .296, .296, 46, 315, .036, .026, IRON, BRONZE, 34, False)
    for x, count in ((.600, 16), (-.075, 12)):
        for i in range(count):
            a = tau*i/count
            if (cos(a) < -.84 and x > 0) or (cos(a) > .65 and x < 0):
                continue
            r = .52 if x > 0 else .296
            m.stud(x+r*cos(a), 1.87+r*sin(a), .049, .010, GILT)
        # Stationary axle studs sit proud of the rotating bronze carriers.
        m.turn(x, 1.87, .066, IRON, [(0,.040,.68),(.009,.040,.93),
               (.011,.037,1.15),(.012,.008,1.02)], 16)
        m.stud(x, 1.87, .078, .017, GILT, 6)
        m.plate(x, 1.87, .090, .014, .003, .002, INK, turn=.28, rear=False)
    # Stepped, concentric brass housing for the car travel dial.
    x = -.786
    squared(m, x, 1.868, .031, .744, .994, .028, BRONZE, .009, GILT)
    squared(m, x, 1.868, .049, .702, .952, .017, HIDE, .007, INK)
    # The sight projects only 26 mm beyond the leather.
    clock(m, x, 1.900, .045)
    for side in (-1, 1):
        squared(m, x, 1.868+side*.363, .061, .347, .064, .011, BRONZE, .004)
        for n in range(3):
            squared(m, x+.082*(n-1), 1.868+side*.363, .069, .066, .018,
                    .009, AMBER if side < 0 else MINT, .002)
        for sign in (-1, 1):
            m.screw(x+.254*sign, 1.868+side*.373, .058, .022,
                    GILT, sign*.77, True)
            m.stud(1.184*sign, 1.89+side*.42, .025, .026, BRONZE)
        squared(m, -.056, 1.87+side*.416, .036, .416, .125, .020, IRON)
        for n in range(-3, 4):
            m.plate(-.056+.05*n, 1.87+side*.416, .050, .014, .087, .013,
                    INK, .003, turn=-.21, rear=False)
    # Three tally strips. The third long strip recurs in the train glass.
    for i, w in enumerate((.057, .057, .134)):
        squared(m, -.067+(i-1)*.046, 2.456, .027, .025, w, .011, GILT, .003)


def rack():
    m = Foundry()
    # Four enamelled leaves and lap joints, set back from the carriage.
    for x in (-.720, .720):
        for y in (.675, 3.73):
            m.pad(x, y, .002, 1.415, 1.240 if y < 2 else 2.374, .020, TEAL, .078, .007, 2, 2)
    for side in (-1, 1):
        x = side*1.37
        # A vertical pair of recessed guides, cast in dark iron.
        squared(m, x, 2.50, .013, .257, 4.942, .034, INK, .009, BRONZE)
        for dx in (-.074, .074):
            squared(m, x+dx, 2.50, .035, .041, 4.895, .037, IRON, .009, SALT)
        for i in range(10):
            y = .25+i*.50
            squared(m, x, y, .036, .195, .111, .029, RED, .006, BRONZE)
            for dx in (-.063, .063):
                m.stud(x+dx, y, .052, .022, SALT)
            squared(m, x, y, .055, .068, .020, .010, AMBER if i%2==0 else IVORY, .003)
        # Long cast rails and spaced clips above and below the gear train.
        x = .645*side
        for y, h in ((.641, 1.063), (3.738, 2.195)):
            squared(m, x, y, .020, 1.15, h, .017, BRONZE, .006, GILT)
            squared(m, x, y, .030, 1.077, h-.078, .014, INK, .004)
            for sign in (-1, 1):
                for dx in (-.49, .49):
                    m.stud(x+dx, y+sign*(h*.5-.093), .038, .019, SALT)
            for n in range(-4, 5):
                squared(m, x+n*.103, y, .041, .046, h-.246, .022, IRON, .006, BRONZE)
            for offset in (-.28, .28):
                squared(m, x, y+h*offset, .056, .958, .046, .028, IRON, .007, BRONZE)
        for y in (.48, 3.08, 3.78, 4.47):
            # Directional chevrons are physical enamel strips with a recess.
            for sign in (-1, 1):
                for w, z, depth, color in ((.092,.063,.026,BRONZE),(.045,.080,.011,IVORY)):
                    m.plate(x+sign*.144, y, z, .374, w, depth, color,
                            .005, .011, turn=-sign*.55, rear=False)
    gears_case(m)
    for i in range(5):
        y = .52+i*.983
        y -= .133 if i == 1 else 0
        squared(m, -1.129, y, .066, .219, .151, .023, TEAL, .006, BRONZE)
        for n in range(i+1):
            squared(m, -1.129+(n-i*.5)*.029, y, .080, .013, .084,
                    .012, GILT, .003)
    return m


def carriage():
    """Enclose the existing square rail and heel in rounded metalwork."""
    m = Foundry()
    for sign in (-1, 1):
        # Local +Z faces into the car from each side. Match the posts at
        # 0.85 m and the 1.10 metre collision planes of both handrails.
        m.mount((1.450*sign, 0, 0), -sign*pi/2)
        upright = .85*sign
        squared(m, upright, 1.63, .092, .186, 3.145, .047, IRON, .009, BRONZE)
        squared(m, upright, 2.01, .118, .098, 1.86, .019, TEAL, .006, BRONZE)
        squared(m, upright, 1.908, .131, .073, 1.407, .016, INK, .006, BRONZE)
        for y in (.171, 1.097, 2.79, 3.061):
            squared(m, upright, y, .096, .237, .139, .082, BRONZE, .013, SALT)
            for side in (-1, 1):
                m.screw(upright+.056*side, y, .136, .021, GILT, y, True)
        squared(m, 0, .526, .054, 1.99, 1.076, .045, IRON, .009, SALT)
        for i in range(3):
            x = (i*.587-.672)*sign
            m.pad(x, .485, .082, .565, .804, .049, BRONZE, .058, .008, 2, 2)
            m.pad(x, .485, .107, .512, .747, .033, RED, .043, .010, 3, 2)
            squared(m, x, .493, .129, .355, .528, .019, INK, .008)
            for k in range(6):
                m.plate(x, .317+.071*k, .146, .296, .048, .022, IRON,
                        .006, .014, rim=SALT, rear=False)
            for dx in (-.207, .207):
                for dy in (.173, .781):
                    m.stud(x+dx, dy, .125, .022, GILT)
        m.turn(0, 1.089, .080, BRONZE, [(-.991,.049,.77),(-.942,.061,1.1),
               (.945,.061,1.02),(.990,.049,.77)], 20, across=True)
        for i in (-1, 0, 1):
            x = i*.59
            m.turn(x, 1.089, .08, HIDE, [(-.235,.060,.74),(-.211,.068,.97),
                   (.209,.068,.89),(.228,.062,.71)], 18, across=True)
            for side in (-1, 1):
                m.turn(x+.23*side, 1.089, .080, GILT, [(-.012,.067,.66),
                       (0,.075,1.18),(.012,.067,.66)], 16, across=True, closed=False)
    # Cabin head, floor edges and buffed sill visible on entry and boarding.
    m.mount((0, 0, 0))
    squared(m, 0, 3.208, .975, 2.998, .245, .041, IRON, .015, BRONZE)
    m.mount((0, 0, .85), pi)
    squared(m, 0, 3.204, .138, 3.076, .287, .055, IRON, .009, BRONZE)
    squared(m, 0, 3.170, .169, 2.493, .096, .037, INK, .008, GILT)
    for i in range(10):
        squared(m, (i-4.5)*.182, 3.170, .193, .158, .048, .016, BRONZE, .005)
    for side in (-1, 1):
        m.mount((0, 0, side), 0.0 if side > 0 else pi)
        squared(m, 0, -.154, .008, 3.090, .271, .035, TEAL, .007, BRONZE)
        for k in range(11):
            m.plate((k-5)*.26, -.151, .029, .120, .193, .019,
                    IVORY if k%2 else BRONZE, .005, .012,
                    turn=.45 if k < 5 else -.45, rear=False)
    return m


def lamps():
    """One local light strip per corner and a matching lintel ladder.

    UV.x follows distance up the ladder. UV.y keeps the authored bevels.
    """
    m = Foundry()
    for side in (-1, 1):
        m.mount((1.450*side, 0, 0), -side*pi/2)
        for i in range(10):
            squared(m, .85*side, 1.310+.133*i, .141, .045, .107, .014, i, .004)
    m.mount((0, 0, .85), pi)
    for i in range(10):
        squared(m, (i-4.5)*.182, 3.170, .202, .148, .029, .011, i, .003)
    return m


def bake(check=False):
    meshes = {
        'ArchiveRack': rack(),
        'ArchiveWheel': gear(40, 0, BRONZE),
        'ArchivePinion': gear(20, pi/20, SALT),
        'ArchiveNeedle': hand(),
        'ArchiveCage': carriage(),
        'ArchiveLamps': lamps(),
    }
    # Every plane stays in the chase between the masonry and the car.
    for label, mesh in meshes.items():
        if label in ('ArchiveCage', 'ArchiveLamps'):
            continue
        offset = {'ArchiveRack':0, 'ArchiveNeedle':.073}.get(label, .034)
        far = max(p[2] for p in mesh.points)+offset
        assert far < .095, (label, far)
    assert max(p[1] for p in meshes['ArchiveRack'].points) < 5.0
    total = 0
    for label, mesh in meshes.items():
        tri = len(mesh.indices)//3
        total += tri
        print(f'{label} vertices={len(mesh.points)} faces={tri}')
        target = ROOT / f'{label}.tres'
        text = mesh.text()
        if check:
            if text != target.read_text():
                raise RuntimeError(f'Stale casting {label}')
        else:
            target.write_text(text)
    assert total < 29000, total
    print(f'ARCHIVE_DRIVE_BAKE_RESULT checks={len(meshes)} triangles={total} failures=0')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    bake(parser.parse_args().check)

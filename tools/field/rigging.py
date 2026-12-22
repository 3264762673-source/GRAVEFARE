"""Bake the Grey Line freight transfer and pumping plant in metres.

    python3 -B tools/field/rigging.py [--check]

The placement scenes are authoritative. These meshes contain no collision.
Each near/far pair shares one material slot with the other yard fittings.
"""
from __future__ import annotations

import argparse
from math import cos, pi, sin, tau
from random import Random

if __package__:
    from .breakage import (OUTPUT, Fitting, FE, OXIDE, MINT, STRIPE, LIME, GLASS,
                           OAK, WIRE, CUT, COPPER, SOOT, X, Y, Z, add, cable, lerp,
                           lod_text, sag, sheet, strap)
else:
    from breakage import (OUTPUT, Fitting, FE, OXIDE, MINT, STRIPE, LIME, GLASS,
                          OAK, WIRE, CUT, COPPER, SOOT, X, Y, Z, add, cable, lerp,
                          lod_text, sag, sheet, strap)

OUT = OUTPUT.parent / "rigging"
OCHRE, LINING, LAMP, ENAMEL = 16, 17, 18, 19


def wheel(m, x, y, z, profile, sides=16):
    """Turn a closed section around the local Z axis, with an open bore."""
    count = max(7, sides // 2) if m.far else sides
    circles = [[(x + r * cos(tau*i/count), y + r * sin(tau*i/count), z + depth)
                for i in range(count)] for r, depth, _ in profile]
    for i, (_, _, coat) in enumerate(profile):
        m.band(circles[i-1], circles[i], coat, .77, .98)


def fender(m, x, y):
    """Backing plate and a tyre suspended on a folded shackle."""
    m.plate(x, y+.267, .037, .268, .201, .091, FE, .015, .028)
    wheel(m, x, y, .079, [(.298, -.071, LINING), (.324, -.036, WIRE),
                          (.324, .031, LINING), (.285, .066, WIRE),
                          (.176, .066, LINING), (.152, .04, FE), (.152, -.071, WIRE)])
    strap(m, (x-.045, y+.37, .094), (x+.021, y+.186, .158), .054, .046, OXIDE)
    m.stud(x-.035, y+.325, .118, .026, CUT)


def service_panel(m, x, y, span, high, paint):
    m.plate(x, y, .029, span, high, .081, FE, .018, .043)
    m.plate(x, y, .075, span-.13, high-.132, .021, SOOT)
    for k in range(7):
        if k == 4:
            continue
        drop = .118 if k == 3 else 0
        h = y + (k-3) * (high-.19)/7
        strap(m, (x-.5*span+.06, h, .099), (x+.5*span-.065, h-drop, .099),
              .073, .081, paint, -.381)
    for side in (-1, 1):
        m.plate(x + side*.264*span, y, .123, .046, high, .045, OXIDE)
        for end in (-1, 1):
            m.stud(x+side*(span/2-.058), y+end*(high/2-.049), .073, .033, CUT)


def dock(far=False):
    """A low timber-faced mail dock with tyre fenders on the rail side."""
    m = Fitting(far)
    for side in (-1, 1):
        # Front and rear. Keep the central 2.4 m on the south return open.
        m.mount((0, 0, side*5.5), 0 if side == 1 else pi)
        for sign in (-1, 1):
            x = 1.883*sign
            m.plate(x, .595, .025, 1.043, .766, .084, MINT, .021, .112)
            m.plate(x, .828, .079, 1.028, .171, .041, STRIPE)
            m.plate(x, .516, .079, .714, .325, .072, LINING, .026)
            for k in (-1, 1):
                m.plate(x+k*.389, .536, .123, .093, .54, .063, FE, .009)
                m.stud(x+k*.389, .672, .157, .034, CUT)
        if side == -1:
            service_panel(m, 0, .671, 1.97, .85, FE)
        m.mount((side*2.5, 0, 0), side*pi/2)
        # The existing west bumper is 200 mm proud of the concrete.
        offset = .2 if side == -1 else 0
        m.plate(0, 1.164, .039, 11.15, .087, .141, FE)
        m.plate(0, .216, .017, 10.99, .104, .081, OXIDE)
        for k in range(6):
            x = -5.381 + k*2.147
            m.plate(x, .621, .046 + offset/2, .214, 1.17, .128 + offset, OXIDE, .016)
            for y in (.379, .889):
                m.plate(x, y, .121 + offset, .267, .17, .041, FE, .011)
                m.stud(x, y, .142+offset, .044, CUT)
        if side == -1:
            m.mount((-2.7, 0, 0), -pi/2)
            for x in (-4.34, -1.97, 2.063, 4.311):
                fender(m, x, .62)
            m.plate(.012, .638, .043, 1.548, .224, .098, STRIPE, .014, .037)
        else:
            for x in (-4.276, 2.119):
                service_panel(m, x, .683, 1.689, .699, MINT)
    return m


def tower(far=False):
    """Plate girder retaining wall backing the high siding, below the original cap."""
    m = Fitting(far)
    for sign in (-1, 1):
        m.mount((sign*3., 0, 0), sign*pi/2)
        for y, coat in ((.178, OXIDE), (2.272, FE)):
            m.plate(0, y, .061, 11.08, .193, .162, coat, .016)
        # Wide sheet joints and a bow in one of the diagonal straps.
        for k in range(6):
            x = -5.38 + k*2.15
            m.plate(x, 1.218, .047, .113, 2.02, .126, FE)
            m.plate(x, 1.219, .121, .237, 2.029, .041, OXIDE)
            if sign == -1:
                m.plate(x, 2.849, .113, .158, 1.068, .111, FE)
                m.plate(x, 2.803, .179, .092, .462, .031, OCHRE)
            for y in (.396, 2.008):
                m.plate(x, y, .134, .393, .365, .066, MINT, .014, .087)
                for j in (-1, 1):
                    m.stud(x+.112*j, y, .166, .04, CUT)
            if k in (0, 2, 4):
                strap(m, (x+.071, .249, .056), (x+2.026, 2.18, .056), .111, .088, FE)
        if sign == -1:
            m.plate(0, 3.357, .077, 11.13, .097, .192, OXIDE)
            for x in (-3.392, 1.81):
                m.plate(x, 3.343, .182, 2.12, .104, .044, STRIPE)
            service_panel(m, -2.147, 1.359, 1.59, 1.04, OXIDE)
            sag(m, (-3.201, 2.02, .176), (.971, 1.928, .178), .728, .026)
            sag(m, (-3.185, 2.015, .168), (1.019, 1.914, .172), .96, .018, COPPER)
            m.plate(2.112, 1.421, .047, 1.081, .692, .112, MINT, .03, .076)
            m.plate(2.114, 1.46, .109, .873, .205, .051, STRIPE)
        else:
            service_panel(m, 2.142, 1.072, 1.509, .867, FE)
        m.mount((0, 0, sign*5.5), 0 if sign == 1 else pi)
        for x in (-2.14, 2.14):
            m.plate(x, 1.176, .044, 1.288, 1.984, .127, MINT, .045, .195)
            m.plate(x, 1.886, .114, 1.221, .32, .063, STRIPE)
            for k in range(3):
                m.plate(x, .7+k*.207, .123, .881, .114, .071, LINING)
            for k in (-1, 1):
                m.plate(x+.595*k, 1.113, .133, .084, 1.638, .099, FE)
        if sign == -1:
            service_panel(m, 0, 1.563, 2.262, 1.069, MINT)
            m.plate(0, 3.347, .071, 6.15, .128, .212, OXIDE)
            for x in (-2.26, -.486, 2.26):
                m.plate(x, 2.852, .088, .111, 1.083, .198, FE)
    return m


def stringers(width, run, rise, far):
    """Return steel on the two faces of a 300 mm inclined deck.

    The origin is at the foot, local -Z goes uphill. Side beams remain
    within the depth of the existing plate so the underpass stays open.
    """
    m = Fitting(far)
    bays = max(2, round(run/1.8))
    for sign in (-1, 1):
        # Work in elevation so a bearing can stay vertical on the slope.
        m.mount((sign*width*.5, 0, 0), sign*pi/2)
        a = (sign*.02, -.14, .009)
        b = (sign*run, rise-.14, .009)
        strap(m, a, b, .241, .073, MINT)
        for dy in (-.111, .11):
            strap(m, add(a, Y, dy), add(b, Y, dy), .044, .125,
                  FE if dy < 0 else OXIDE)
        for k in range(bays):
            pos = lerp(a, b, (.68+k)/bays)
            x, y = pos[:2]
            m.plate(x, y, .044, .154, .241, .069, FE, .017, .022)
            m.stud(x, y, .082, .033, CUT)
            if k%3 == 0:
                strap(m, add(lerp(a,b,(k+.21)/bays), Z, .064),
                      add(lerp(a,b,(k+.54)/bays), Z, .064), .101, .037, STRIPE)
        # The short triangular foot is in the wedge below the first step.
        x = sign * run/rise * .525
        m.plate(x, .083, -.05, .26, .163, .247, FE, .019, .041)
        m.plate(x, .197, -.047, .17, .22, .119, OXIDE)
    return m


def abutment(far=False):
    """The concrete back of the departure ramp. World +Z faces south."""
    m = Fitting(far)
    # The accessible north face spans x -22..8, at z 22. Work in the
    # reversed frame from the clerestory side, with a 4 m ramp in the gap.
    m.mount((0,0,0), pi)
    for x in (-7.6, -5.37, -.83, 2.77, 6.34, 9.92, 13.76):
        m.plate(x, 1.801, .064, .217, 3.581, .17, MINT, .023, .036)
        for y in (.294, 3.392):
            m.plate(x, y, .105, .426, .486, .116, OXIDE, .019, .073)
            for sign in (-1, 1):
                m.stud(x+sign*.12, y, .167, .053, CUT)
        m.plate(x, 1.751, .158, .186, 1.083, .031, STRIPE)
    for x, w in [(-6.533, 2.82), (6.54, 15.007)]:
        for y in (.37, 3.548):
            m.plate(x, y, .034, w, .101, .089, OXIDE)
    for x in (-6.516, 1.02, 8.187):
        service_panel(m, x, 2.14, 1.738, 1.31, FE)
    for x in (4.48, 11.95):
        m.plate(x, 1.807, .018, 2.781, 2.568, .119, MINT, .013, .19)
        for k in range(6):
            m.plate(x, .712+.292*k, .094, 2.588, .219, .055, FE)
        for way in (-1,1):
            m.plate(x+way*1.28, 1.786, .128, .086, 2.415, .068, OXIDE)
        m.plate(x, 2.765, .079, 2.687, .271, .113, STRIPE)
    sag(m, (2.791, 3.131, .159), (9.907, 3.267, .168), .79, .049)
    sag(m, (6.354, 3.349, .149), (13.762, 3.396, .175), .63, .021, COPPER)
    return m


def ways(far=False):
    """Under-slung runway on the paired bridge haunches at z 23 and 49."""
    m = Fitting(far)
    for x, lift in ((-9, .9), (9, .55)):
        m.mount((x, 0., 0.), pi/2)
        for z in (-13., 13.):
            m.plate(z, lift/2-.24, 0, .81, lift+.69, .529, FE, .051)
            m.plate(z, -.328, 0, 1.287, .204, .77, OXIDE, .027)
            for side in (-1,1):
                m.stud(z+.423*side, -.327, .375, .071, CUT)
        m.plate(0, -.529, 0, 26.53, .835, .181, MINT)
        for y in (-.956, -.121):
            m.plate(0, y, 0, 26.89, .126, .621, OXIDE)
        for k in range(12):
            pos = (k-5.5)*2.27
            m.plate(pos, -.556, 0, .111, .788, .569, FE)
            if k not in (2,6,7):
                m.plate(pos, -.53, .119, .613, .347, .071, OCHRE)
        if x < 0:
            sag(m, (-12.91, -.49, -.259), (-1.38, -.519, -.326), 3.289, .046)
            sag(m, (-12.96, -.48, -.19), (-1.39, -.698, -.304), 2.747, .036, COPPER)
        else:
            sag(m, (-.326, -.55, .252), (12.94, -.493, .217), 1.403, .037)
    return m


def girder(m, front):
    """Riveted lattice with a shear in the outer two panels."""
    z = .991*front
    for y in (-2.79, -1.33):
        m.plate(0, y, z, 18.916, .205, .205, OCHRE)
        m.plate(0, y-.096, z, 18.983, .059, .36, FE)
    for k in range(11):
        x = -9 + k*1.8
        m.plate(x, -2.036, z, .14, 1.361, .129, FE)
        for y in (-2.653, -1.42):
            m.plate(x, y, z+.087*front, .414, .343, .12, OXIDE, .01, .065)
            if front > 0:
                m.stud(x, y, z+.152, .071, CUT)
        if k == 10:
            continue
        a, b = (-1.42, -2.708) if k%2 == 0 else (-2.708,-1.42)
        if front > 0 and k == 1:
            strap(m, (x, a, z), (x+.62, a+.876, z+.46), .125, .101, OCHRE, -.386)
            strap(m, (x+1.8, b, z), (x+1.381, b-.415, z-.19), .125, .101, OCHRE, .411)
        else:
            strap(m, (x, a, z), (x+1.8, b, z), .13, .134, OCHRE)


def operator_cab(m):
    """Window cage suspended from the east end carriage, facing the depot."""
    m.mount((5.66, -3.67, .62))
    m.plate(0, -.631, 0, 2.238, .817, 2.142, OCHRE, .121, .163)
    m.plate(0, -.966, 0, 2.41, .139, 2.443, FE, .024, .036)
    m.plate(0, .846, 0, 2.471, .193, 2.492, FE, .044, .134)
    for x in (-1.025, 1.025):
        m.plate(x, .242, .003, .131, 1.203, 2.006, GLASS)
        for z in (-.893,.96):
            strap(m, (x,-.81,z), (x,.92,z+.062), .116,.219,MINT)
        m.plate(x,.344,-.217,.186,1.16,.077,FE)
        strap(m,(x,.793,-.87),(x,1.998,-1.63),.123,.193,OXIDE,normal=X)
    m.plate(0, .261, -.958, 1.96, 1.19, .067, GLASS)
    for j in (-1, 0, 1):
        x = j*.658
        m.plate(x, .234, 1.034, .099, 1.21, .136, FE)
        if j < 1:
            m.plate(x+.329, .248, 1.027, .589, .97, .039, GLASS)
        m.plate(x, -.5, 1.062, .53, .201, .056, STRIPE)
    m.plate(-.869,.267,1.032,.287,.91,.062,GLASS)
    m.plate(0,.751,1.138,2.38,.128,.421,OXIDE,turn=.029)
    strap(m,(-.681,-.129,1.149),(-.228,.442,1.158),.035,.043,WIRE)
    m.plate(0,-.144,1.113,2.184,.146,.181,FE)
    m.plate(0,-1.064,.161,1.628,.177,1.302,MINT,.043)
    m.plate(.057,-.915,1.238,.579,.138,.112,LAMP,.019)
    m.mount((0,0,0))


def bridge(far=False):
    m = Fitting(far)
    for side in (-1,1):
        girder(m,side)
        x = side*9
        m.plate(x, -1.243, 0, .93, .458, 3.371, OXIDE, .11, .071)
        for s in (-1,1):
            m.plate(x+s*.371, -.941, 0, .153, .522, 2.93, OCHRE)
        m.plate(x, -2.111, 0, .49, 1.497, 1.872, FE)
        m.plate(x, -2.197, 1.133, .666, .882, .29, STRIPE)
    for k in range(6):
        m.plate((k-2.5)*3.572, -2.746, 0, .277, .159, 2.128, FE)
    # Underslung driver's catwalk has a caved-in section over the switch.
    m.plate(.93, -2.871, -1.432, 16.127, .137, 1.04, OXIDE)
    for i in (0, 1, 2, 3, 5, 6, 7, 8):
        m.plate(-7.044+i*2., -2.292, -1.888, .069, 1.09, .097, FE)
    strap(m, (-7.037,-1.785,-1.888), (-1.061,-1.783,-1.888), .079,.103,FE)
    strap(m, (-1.061,-1.783,-1.888), (.208,-2.449,-2.324), .079,.103,OXIDE)
    strap(m, (2.823,-1.773,-1.888), (8.953,-1.796,-1.888), .079,.103,FE)
    sheet(m,-4.63,-2.676,1.082,2.516,[.78,.97,.69,.716,.516,.672,.451,.289,
             .273,.406,.265,.196,.114],MINT,Random(8),-.068,.362)
    sag(m,(-8.974,-2.34,1.256),(-2.119,-2.426,1.124),1.96,.044)
    sag(m,(-2.119,-2.426,1.124),(5.819,-2.257,1.192),1.02,.028,COPPER)
    operator_cab(m)
    return m


def hoist(far=False):
    """Cross travel trolley with two rope falls and an open forged hook."""
    m = Fitting(far)
    m.plate(0, -2.621, 0, 2.634, .712, 2.958, FE, .07, .19)
    m.plate(0, -2.171, 1.33, 2.511, 1.223, .613, OCHRE, .02, .096)
    m.plate(0, -2.193, 1.647, 2.364, .438, .085, STRIPE)
    for s in (-1, 1):
        m.plate(s*1.219, -2.24, 1.489, .139, 1.55, .538, OXIDE)
        for y in (-2.715, -1.876):
            m.stud(s*1.224,y,1.759,.063,CUT)
    m.plate(0,-2.856,1.691,1.769,.187,.139,FE)
    m.plate(0,-2.862,1.772,1.507,.094,.079,LAMP)
    # Drum and sheaves sit between the two webs of the bridge.
    for s in (-1,1):
        wheel(m,s*.578,-2.943,.382,
              [(.31,-.531,SOOT),(.31,.337,FE),(.259,.42,CUT),
               (.154,.42,OXIDE),(.154,-.531,WIRE)])
        m.stud(s*.574,-2.945,.787,.171,OXIDE,9)
        for z in (.056,.448):
            cable(m, [(s*.743,-3.002,z+.03),(s*.362-.073,-5.071,z)],.034,WIRE)
    m.mount((-.073,-5.071,.249),-.183)
    for x in (-.288,.288):
        wheel(m,x,0,0,[(.198,-.179,FE),(.198,.179,FE),(.105,.179,CUT),(.105,-.179,WIRE)])
    for z in (-.2,.2):
        m.plate(0,0,z,1.078,.622,.104,OCHRE,.031,.146)
        m.plate(0,.001,z*1.269,.98,.298,.061,STRIPE)
        for x in (-.284,.284):
            m.stud(x,0,z*1.42,.093,CUT)
    m.plate(0,-.358,0,.419,.247,.397,FE,.04,.053)
    m.plate(0,-.538,0,.205,.231,.173,CUT,.018)
    m.plate(0,-.616,0,.313,.117,.253,OXIDE,.018)
    m.trace([(0,-.62),(0,-.786),(-.187,-.95),(-.261,-1.097),(-.224,-1.248),
             (-.091,-1.349),(.112,-1.371),(.28,-1.28),(.346,-1.132),(.322,-.991)],
            0, .166, .183, OXIDE, FE)
    strap(m,(.327,-1.047,0),(.246,-.913,0),.081,.168,CUT)
    strap(m,(-.046,-.819,.102),(.181,-.981,.103),.044,.047,COPPER)
    return m


def siding(far=False):
    """A sheared elevated siding, bearing at the west wall and on the toppled stack.

    X follows the track. Z is offset from the girder centre. The fracture near
    x=-19 pitches the last section down to a bearing height of 5.2 m.
    """
    m = Fitting(far)
    path = [(-30.6,7.56),(-19,7.39),(-8.61,5.982),(-5.92,5.456)]
    for sign in (-1,1):
        z = 1.122*sign
        for j, (a, b) in enumerate(zip(path, path[1:])):
            start, end = (*a,z), (*b,z)
            strap(m, add(start,Y,-.415),add(end,Y,-.415),.754,.101,MINT)
            strap(m, start,end,.102,.367,OXIDE)
            strap(m, add(start,Y,-.824),add(end,Y,-.824),.116,.31,FE)
            count = (6,6,1)[j]
            for k in range(count):
                p = lerp(start,end,(k+.2)/count)
                m.plate(p[0],p[1]-.429,z,.146,.738,.32,FE,.018)
                m.plate(p[0],p[1]-.38,z+sign*.143,.297,.438,.08,OXIDE,.021,.062)
                if sign == 1:
                    m.stud(p[0],p[1]-.41,z+.189,.053,CUT)
            gauge = .741*sign
            # Rails are bowed away from the line of the sleepers in the break.
            a1 = (a[0],a[1]+.206,gauge)
            b1 = (b[0],b[1]+.206,gauge)
            strap(m,a1,b1,.181,.114,FE)
            strap(m,add(a1,Y,.093),add(b1,Y,.093),.061,.171,CUT)
        # Upright soleplates actually meet the masonry coping and container.
        m.plate(-30.1,6.401,z,.721,.726,.581,OXIDE,.031,.057)
        m.plate(-30.1,6.22,z,1.316,.139,.984,FE,.018)
        strap(m,(-30.14,4.367,z),(-28.07,6.754,z),.281,.244,OXIDE)
        m.plate(-29.93,4.49,z,.26,.83,.517,FE)
        m.plate(-9.023,5.254,z,1.41,.186,.631,OXIDE,.024)
        tip = (-5.97,5.67,sign*.741)
        toe = (-4.94,5.594,sign*.934)
        strap(m, tip, toe, .167,.128,FE)
        end = (-2.82,4.213,1.346) if sign == 1 else (-3.641,5.784,-.598)
        strap(m, toe,end,.128,.113,OXIDE, .526*sign)
    for i in range(27):
        x = -30.19 + i*.929
        if i in (10,12,24):
            continue
        if x < -19:
            y = 7.39 - .01465*(x+19)
            pitch = -.01465
        else:
            y = 7.39 - .13551*(x+19)
            pitch = -.1347
        m.plate(x,y+.074,0,.227,.172,3.04,OAK if i%5 else FE,turn=pitch)
    for k in range(6):
        x = -30.31 + k*1.998
        m.plate(x,7.97,1.41,.089,1.192,.092,OXIDE)
    strap(m,(-30.31,8.48,1.41),(-20.22,8.396,1.41),.099,.118,MINT)
    strap(m,(-20.22,8.396,1.41),(-18.791,7.515,1.919),.099,.106,OXIDE,.611)
    strap(m,(-18.79,7.515,1.919),(-17.69,5.664,1.469),.087,.089,OXIDE,.771)
    sag(m,(-24.95,6.93,1.338),(-16.32,6.63,1.323),2.336,.045)
    sag(m,(-24.99,6.87,1.353),(-16.38,6.56,1.391),1.828,.037,COPPER)
    sheet(m,-20.47,7.513,1.38,2.926,[1.85,1.78,1.51,1.83,1.27,1.3,
              1.404,.987,1.112,.64,.41,.85,.91],OXIDE,Random(36),-.04,.193)
    strap(m,(-6.344,5.542,1.259),(-5.911,3.465,1.721),.221,.116,FE,.806)
    return m


def tank(far=False):
    """Two-bogie service tanker on the dropped span.

    The long axis pitches down towards the broken rail. Offset yaw and
    a small transverse roll leave the leading wheels off their track.
    """
    m = Fitting(far)
    yaw, pitch, lean = -.104, -.156, .104
    side = (sin(yaw), 0, cos(yaw))
    up = (-cos(yaw)*sin(pitch), cos(pitch), sin(yaw)*sin(pitch))
    m.frame = ((cos(yaw)*cos(pitch), sin(pitch), -sin(yaw)*cos(pitch)),
               add(tuple(cos(lean)*v for v in up),side,sin(lean)),
               add(tuple(cos(lean)*v for v in side),up,-sin(lean)))
    rows = 12 if far else 22

    def section(x,r):
        return [(x,2.491+r*cos(tau*i/rows),r*sin(tau*i/rows)) for i in range(rows)]

    half = [(.0,1.321), (3.866,1.321), (4.132,1.276), (4.33,1.136),
            (4.491,.816), (4.572,.44), (4.588,.116)]
    form = [(-x,r) for x,r in half[:0:-1]] + half
    for k,(x,r) in enumerate(form):
        ring = section(x,r)
        if k == 0:
            m.face(ring[::-1], FE)
        else:
            m.band(last, ring, ENAMEL, .831, .986)
        last = ring
    m.face(last, FE)
    for sign in (-1,1):
        for centre,w,coat in ((1.434,.314,MINT),(3.337,.091,FE),(3.689,.103,OXIDE)):
            if far and coat == OXIDE:
                continue
            x = sign*centre
            a, b = x-w/2, x+w/2
            for u,v in (((a,1.312),(a,1.365)),((a,1.365),(b,1.365)),((b,1.365),(b,1.312))):
                m.band(section(*u),section(*v),coat)
        # Rolled cradle, centre sill, bumper and coupler.
        x = sign*3.306
        m.plate(x,1.236,0,.466,.494,2.284,OXIDE,.041)
        for z in (-1.076,1.076):
            m.plate(x,1.438,z,.483,.707,.203,MINT,.062)
        m.plate(sign*4.676,.937,0,.211,.456,2.708,OXIDE,.041)
        m.plate(sign*4.971,.872,0,.685,.228,.226,FE,.027)
        m.plate(sign*5.274,.868,0,.237,.311,.454,WIRE,.036)
        for z in (-.936,.936):
            m.plate(sign*4.953, .939, z, .442,.224,.219,WIRE)
            m.plate(sign*5.154, .937, z, .14,.384,.484,FE,.039,.066)
        # Bogie plates link the two flanged wheels on each side.
        for dx in (-.531,.531):
            m.plate(x+dx, .461, 0, .166, .166, 2.109, LINING)
        for z in (-1.066,1.066):
            for j in (-1,1):
                c = x + j*.531
                wheel(m,c,.46,z*.729,[(.419,-.198,FE),(.439,-.144,FE),(.418,.108,CUT),
                      (.373,.161,FE),(.265,.161,OXIDE),(.23,.066,LINING),(.089,.052,WIRE),
                      (.089,-.131,FE)],14)
                m.plate(c,.494,z,.279,.264,.316,FE,.036)
            m.plate(x,.612,z,1.434,.136,.176,OXIDE)
            m.plate(x,.727,z,.518,.171,.226,WIRE)
            if not far:
                for k in (-.12,0,.12):
                    m.plate(x+k,.725,z*1.133,.05,.218,.064,CUT)
    m.plate(0,1.006,0,9.426,.24,2.412,FE)
    for z in (-1.217,1.217):
        m.plate(0,1.047,z,9.31,.259,.173,OXIDE)
        m.plate(0,1.158,z,9.331,.052,.323,CUT)
        for k in range(4):
            m.plate(-3.99+k*2.459,1.038,z*1.084,1.082,.132,.038,STRIPE)
    # Fill dome, breather pipe and part of a maintenance railing.
    m.plate(-.36,3.856,0,4.374,.111,1.019,MINT)
    m.plate(-.327,4.018,0,.892,.296,.721,OXIDE,.043,.052)
    m.plate(-.327,4.185,0,1.098,.117,.854,FE,.027,.039)
    cable(m,[(.427,3.697,0),(.457,4.097,0),(.723,4.195,0),
             (1.189,4.18,0),(1.294,3.782,0)],.086,OXIDE,7)
    for x in (-2.348,-.731,.814):
        m.plate(x,4.237,-.451,.061,.728,.076,OCHRE)
    strap(m,(-2.414,4.586,-.45),(.827,4.591,-.45),.073,.062,OXIDE)
    strap(m,(.827,4.591,-.45),(1.952,4.117,-.711),.077,.071,OCHRE,.536)
    for x in (-2.311,-1.789):
        cable(m,[(x,1.099,1.321),(x,2.75,1.41),(x,3.32,1.248),
                 (x,3.89,.88),(x,4.033,.465)],.046,FE)
    for j in (0,1,2,3,4,6,7,8):
        y = 1.31+j*.303
        z = 1.332+.046*min(1,j*.327)-.63*max(0,y-3.012)
        strap(m,(-2.318,y,z),(-1.782,y,z),.049,.069,OXIDE)
    # Metal parcel mark. Keep it a pictogram, with no route text or signal.
    m.plate(.134,2.511,1.32,1.422,.861,.089,MINT,.023,.049,turn=.046)
    m.plate(.134,2.511,1.391,.684,.684,.083,OCHRE,.026,.033,turn=pi*.25)
    m.plate(.134,2.511,1.447,.462,.462,.061,FE,.022,.026,turn=pi*.25)
    m.plate(.134,2.511,1.485,.434,.119,.031,LIME)
    # Snapped brake line on the free end.
    cable(m,[(4.711,1.017,.711),(4.996,.712,.674),(5.19,.317,.743),
             (5.241,-.05,.59),(5.109,-.466,.659)],.049,WIRE)
    return m


def well(far=False):
    """Return strainer, flood staff and overhead lines in the archive side room.

    The four enemy entries use the open centre. Leave the west wall's
    positive Z half to the existing broken elbow and its falling water.
    """
    m = Fitting(far)
    m.mount((-2, 0, 0), pi/2)
    x, y = 1.39, 1.71
    m.plate(x, y, .009, 1.586, 1.68, .058, FE, .02, .31)
    m.plate(x, y, .039, 1.322, 1.322, .035, GLASS, .008, .349, ao=.42)
    wheel(m, x, y, 0, [(.713, .027, FE), (.791, .05, OXIDE),
                        (.791, .093, FE), (.761, .117, CUT),
                        (.638, .117, LIME), (.602, .093, COPPER),
                        (.602, .034, WIRE)], 24)
    for i in range(12):
        theta = tau*i/12
        m.stud(x+.706*cos(theta), y+.706*sin(theta), .116, .046, FE)
    for i in range(-5, 6):
        dx = .108*i
        rise = (.626**2-dx**2)**.5
        if i in (1, 2):
            strap(m, (x+dx, y+rise, .082), (x+dx+.067, y+.038*i, .141), .037, .044, OXIDE)
        else:
            m.plate(x+dx, y, .079, .038, 2*rise, .042, FE)
    m.plate(x, y-.224, .115, 1.296, .084, .04, OXIDE, turn=.062)
    # Old enamel marks on a copper staff, two lost where the paint lifted.
    m.plate(.297, 1.321, .018, .225, 2.278, .073, COPPER, .012, .031)
    m.plate(.286, 1.322, .061, .145, 2.153, .024, LIME)
    for i in range(22):
        if i in (5, 18) or (far and i % 5):
            continue
        span = .133 if i % 5 == 0 else .068
        m.plate(.215+span*.5, .30+i*.1, .078, span, .036, .013, WIRE)
    for u in (2.343, 2.603):
        cable(m, [(u, -.01, .092), (u, 3.21, .092)], .061, OXIDE, 8)
        for h in (.51, 2.81):
            m.plate(u, h, .073, .213, .113, .194, FE, .015, .024)
    # One full wall of grilles, one stripped wall with conduit and a
    # junction tray. Avoid a second handle or warm warning beacon.
    m.mount((0, 0, -3))
    service_panel(m, -.605, 1.896, 1.804, 1.19, MINT)
    service_panel(m, .936, 1.896, 1.119, 1.19, LIME)
    m.plate(.025, .991, .035, 3.101, .195, .099, OXIDE, .016, .032, turn=-.055)
    sag(m, (-1.299, 1.32, .085), (.491, 1.309, .095), .781, .034, WIRE)
    m.mount((0, 0, 3), pi)
    m.plate(-.733, 1.92, .059, 1.077, .916, .124, MINT, .025, .058)
    m.plate(-.732, 1.941, .127, .917, .744, .02, LINING)
    for i in range(4):
        u = -.982+.173*i
        cable(m, [(u, 1.917, .116), (u, 2.09, .148), (u+.184, 2.18, .126),
                  (u+.221, 2.801, .096), (u+.682, 3.043, .086),
                  (1.98, 3.052+.101*i, .091)], .032, WIRE if i % 2 else COPPER)
        m.plate(u, 1.827, .155, .117, .269, .038, FE)
    strap(m, (-1.26, 1.472, .12), (-.271, 1.193, .141), .243, .046, OXIDE)
    # Keep hangers and the sagging power pair above the door's sightline.
    m.mount((0, 0, 0))
    for u, h, r, skin in ((-.852, 3.097, .139, MINT), (-.463, 3.121, .093, OXIDE)):
        cable(m, [(u, h, -3.024), (u, h, 3.024)], r, skin, 10, X)
        for z in (-2.31, 1.52):
            cable(m, [(u, h, z-.067), (u, h, z+.067)], r+.041, FE, 10, X)
    for z in (-2.31, 1.52):
        m.plate(-.68, 2.902, z, 1.069, .081, .126, FE)
        for u in (-1.132, -.239):
            m.plate(u, 3.221, z, .055, .604, .073, OXIDE)
    for u, depth in ((.52, .522), (.615, .342)):
        sag(m, (u, 3.341, -3.008), (u+.1, 3.398, 3.009), depth, .033)
    return m


PARTS = {
    "ReturnWell": well,
    "Tanker": tank,
    "Siding": siding,
    "MailDock": dock,
    "Headshunt": tower,
    "Runway": ways,
    "CrabBridge": bridge,
    "Hoist": hoist,
    "LandingWall": abutment,
    "DockCheek": lambda far: stringers(2.4, 4., 1.2, far),
    "ServiceCheek": lambda far: stringers(2.6, 6.5, 2.4, far),
    "TowerCheek": lambda far: stringers(4., 12., 4., far),
    "BrakeCheek": lambda far: stringers(3.5, 14., 4., far),
}


def bake(check):
    for name, builder in PARTS.items():
        near, far = builder(False), builder(True)
        output = lod_text(near, far)
        path = OUT / (name + ".tres")
        if check:
            if not path.is_file() or path.read_text() != output:
                raise SystemExit(f"Rebuild {path}")
        else:
            path.write_text(output)
        print(f"{name:<16}{len(near.indices)//3:5d} / {len(far.indices)//3:5d} triangles")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    bake(parser.parse_args().check)

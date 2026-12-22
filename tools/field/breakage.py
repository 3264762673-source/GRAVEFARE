"""Bake the fractured station fittings, in metres, with no runtime generators.

    python3 -B tools/field/breakage.py [--check]

The shared line_fittings writer stores finish and cavity light in UV.xy.
+Z is the exposed face, Y is up. Anchors are on the wall or support,
not the centre of the bounding box. Keep the large pieces out of the
shootable volume. The field scenes own positions and distance limits.
"""
from __future__ import annotations

import argparse
import struct
from math import cos, pi, sin, tau
from random import Random

if __package__:
    from .line_fittings import ROOT, Mesh, cross, packet, sub, unit
else:
    from line_fittings import ROOT, Mesh, cross, packet, sub, unit

OUTPUT = ROOT.parent / "breakage"
SOOT, FE, OXIDE, MINT, STRIPE, LIME, GLASS, BULB, OAK, BONE, BRICK, SLATE, LEAF, WIRE, CUT, COPPER = range(16)
X, Y, Z = (1, 0, 0), (0, 1, 0), (0, 0, 1)


class Fitting(Mesh):
    """Distant silhouettes retain load-bearing steel, tears, cables and gaps."""

    def __init__(self, far):
        super().__init__()
        self.far = far

    def stud(self, *args, **kwargs):
        if not self.far:
            super().stud(*args, **kwargs)

    def plate(self, x, y, z, width, height, depth, enamel, bevel=0, clip=0, **kwargs):
        if self.far:
            bevel = clip = 0
        super().plate(x, y, z, width, height, depth, enamel, bevel, clip, **kwargs)


def add(p, axis, distance):
    return tuple(v + k * distance for v, k in zip(p, axis))


def lerp(a, b, t):
    return add(a, sub(b, a), t)


def strap(m, a, b, width, depth, finish, roll=0, normal=Z):
    """Rectangular rolled section between arbitrary attachment points."""
    d = unit(sub(b, a))
    u = unit(cross(normal, d))
    v = cross(d, u)
    side = add(add((0, 0, 0), u, cos(roll)), v, sin(roll))
    up = cross(d, side)

    def end(p):
        return [add(add(p, side, x * width), up, y * depth)
                for x, y in ((-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5))]

    lo, hi = end(a), end(b)
    m.band(lo, hi, finish, .76, .97)
    m.face(lo[::-1], finish, .6)
    m.face(hi, finish, 1.12)


def cable(m, path, r, finish=WIRE, sides=5, axis=Z):
    """Parallel transported sections through the bends, including the cut ends."""
    if m.far:
        sides = 3
    prev = None
    for i, p in enumerate(path):
        direction = unit(sub(path[min(i + 1, len(path) - 1)], path[max(i - 1, 0)]))
        right = unit(cross(axis, direction))
        axis = cross(direction, right)
        row = [add(add(p, right, r * cos(tau * j / sides)), axis, r * sin(tau * j / sides))
               for j in range(sides)]
        if prev is None:
            m.face(row[::-1], finish, .45)
        else:
            for j in range(sides):
                a, b, c, d = prev[j-1], prev[j], row[j], row[j-1]
                m.face([a, b, c], finish)
                m.face([a, c, d], finish)
        prev = row
    m.face(prev, CUT if finish == WIRE else finish)


def sag(m, a, b, drop, r=.031, finish=WIRE, steps=10):
    if m.far:
        steps = 6
    points = []
    for j in range(steps + 1):
        t = j / steps
        points.append(add(lerp(a, b, t), Y, -4 * t * (1-t) * drop))
    cable(m, points, r, finish, axis=X if abs(a[0]-b[0]) < .1 else Z)


def sheet(m, x, y, z, width, heights, finish, rand, slope=0, fold=.0):
    """Pressed roofing, torn across the flutes. Both skins and the cut edge
    share the same bend. Width follows X, the sheet hangs from its top hem."""
    prev = None
    count = len(heights) - 1
    for i, height in enumerate(heights):
        u = width * (i/count - .5)
        top = y + slope * u
        f = .047 if i % 4 in (1, 2) else 0
        dx = fold * height
        profile = [(x+u, top, z+f), (x+u+.035*dx, top-height, z+f+dx+rand.uniform(-.034,.034))]
        front = [add(p, Z, .022) for p in profile]
        if prev is None:
            m.face([profile[0], profile[1], front[1], front[0]], finish, .67)
        else:
            a, b = prev
            for quad, metal, shade in (
                    ((b[1],front[1],front[0],b[0]), finish, .82 if i%4==2 else 1),
                    ((a[0],profile[0],profile[1],a[1]), finish, .61),
                    ((a[1],profile[1],front[1],b[1]), CUT, .82),
                    ((b[0],front[0],profile[0],a[0]), CUT, 1.1)):
                m.face(quad[:3], metal, shade)
                m.face([quad[0],quad[2],quad[3]], metal, shade)
        prev = profile, front
    m.face([front[0],front[1],profile[1],profile[0]], finish, .9)


def shard(m, pts, height, finish):
    """Convex broken plate in the XY plane, positive-z front."""
    cap = [add(pt, Z, height) for pt in pts]
    m.face(pts[::-1], finish, .65)
    m.band(pts, cap, CUT if finish == GLASS else finish, .45, 1.17)
    m.face(cap, finish)


def light(m, x, y, z, fall, pitch):
    # The torn lamp hangs on two unequal cables. The guard is open at one end.
    c, s = cos(pitch), sin(pitch)
    def at(u, h):
        return (x + c*u - s*h, y - fall + s*u + c*h, z)
    for side in [-1,1]:
        strap(m, (x+.59*side,y,z), at(side*.62,0), .028, .036, OXIDE)
        strap(m, at(side*.68,0), at(side*.68,-.18), .068, .21, MINT)
    strap(m, at(-.78,.02), at(.73,.02), .109, .26, FE)
    strap(m, at(-.64,-.118), at(.64,-.118), .068, .091, BULB)
    strap(m, at(-.69,-.19), at(.44,-.19), .028, .19, OXIDE)
    if m.far:
        return
    for d in [-.53,-.12,.26]:
        strap(m, add(at(d,.04),Z,.124), add(at(d,-.19),Z,.116), .023,.024,SOOT)


def gallery(far=False):
    """Twisted mezzanine, one web still attached, corrugated apron peeled back."""
    m = Fitting(far)
    # Bearing saddle wraps the pier. Rear returns bridge the gap between
    # the architectural stone and the front of its applied sheet metal.
    m.plate(0,-.23,.36,.48,1.14,1.43,FE,.063,.051)
    strap(m,(0,-.7,.82),(1.36,-.12,.82),.106,.19,OXIDE)
    m.stud(0,-.51,1.076,.074,CUT)
    rand = Random(27)
    for z, k in ((.08,0), (1.03,.21)):
        run = [(0,0,z), (1.67,-.09,z), (3.12,-.56-k,z), (4.84-k,-1.63-k,z)]
        for i, (a,b) in enumerate(zip(run, run[1:])):
            strap(m,a,b,.34,.095,OXIDE)
            for dy in [-.18,.18]:
                strap(m,add(a,Y,dy),add(b,Y,dy),.059,.258,FE if dy<0 else STRIPE)
            if z > 1:
                for p in [lerp(a,b,.07),lerp(a,b,.86)]:
                    m.stud(*add(p,Z,.048),.046,CUT)
        strap(m,run[-1], (5.61,-2.61,z+.14), .086,.132, OXIDE, .53)
        strap(m,add(run[-1],Y,.17),(5.87,-1.81,z+.23),.066,.164,STRIPE,1.12)
    for j in range(13):
        x = .13 + j*.334
        y = .24 - .055*x - max(0,x-1.67)*.35 - max(0,x-3.12)*.21
        if j not in (6,10):
            strap(m,(x,y,.02),(x+.023,y-.035*x,1.11),.264,.074,FE if j%4 else OXIDE,normal=X)
    # Guard rail with an unsupported length bent across the torn end.
    legs = [(0,.14,1), (1.45,.08,1), (2.87,-.48,1.02), (4.36,-1.51,1.04)]
    tips = [(-.03,1.32,1), (1.51,1.25,1), (3.07,.69,1.19), (5.28,-1.02,1.42)]
    for a,b in zip(legs,tips):
        strap(m,a,b,.065,.071,OXIDE)
    for f in [.56,1.0]:
        cable(m,[lerp(a,b,f) for a,b in zip(legs,tips)], .052 if f==1 else .032, STRIPE, 6)
    sheet(m,1.21,-.08,1.18,2.31,[1.42,1.36,1.4,1.48,1.09,1.36,1.4,1.08,.85,.54,
                                      .67,.53,.75,.54,.21,.46,.32], MINT,rand,-.13,.15)
    sag(m,(.38,-.12,1.24),(4.4,-1.52,1.2),1.57,.04)
    sag(m,(1.87,-.24,.62),(4.8,-1.56,1.1),.68,.022,COPPER)
    light(m,2.96,-.65,1.13,1.32,-.36)
    return m


def transom(far=False):
    """Roof monitor with a missing middle bay, broken glazing and a fallen vent."""
    m = Fitting(far)
    rand = Random(73)
    for i in range(10):
        x = i*.97
        height = 2.64 if i<4 else (1.21 if i==4 else (.44 if i==5 else 2.46))
        tip = (x+.17 if i==4 else x, height, -.32*height)
        strap(m,(x,0,0),tip,.089,.14,FE)
        if i in [0,3,6,9]:
            strap(m,(x,0,-1.63),tip,.11,.11,OXIDE,normal=X)
            m.plate(x,.2,.09,.31,.46,.064,OXIDE,.018,.041)
            m.stud(x,.14,.126,.068,CUT)
        if i == 9 or i in [4,5]:
            continue
        for y in [1.26, 2.46]:
            if i==3 and y>2:
                continue
            strap(m,(x,y,-y*.32),(x+.97,y,-y*.32),.067,.094,MINT)
            # Local glazing plane pitches with the mullions.
            m.mount((x+.06, y, -y*.32), tilt=-.31)
            if (i,y) in [(0,1.26), (1,2.46), (6,1.26), (8,2.46)]:
                m.plate(.425,-.61,0,.86,1.19,.035,GLASS)
            else:
                h = rand.uniform(.18, .76)
                w = rand.uniform(.27, .83)
                # Break from a different edge on each lite. Shards retain a
                # strip of putty on the frame, never a free-floating triangle.
                if (i + int(y)) % 3 == 0:
                    shard(m, [(0,-h,0),(w*.72,-h*.59,0),(w,0,0),(0,0,0)],.019,GLASS)
                elif i != 7:
                    shard(m, [(.86,-h,0),(.86,0,0),(.86-w,0,0)],.019,GLASS)
                if i%2 and i!=3:
                    shard(m, [(0,-1.22,0),(.83,-1.22,0),(.17,-.97,0),(0,-.98,0)],.019,GLASS)
            m.mount((0,0,0))
    strap(m,(-.14,2.70,-.84),(3.38,2.70,-.84),.174,.41,OXIDE)
    strap(m,(3.38,2.70,-.84),(5.06,.46,-.49),.168,.38,FE,.49)
    strap(m,(5.82,2.54,-.79),(9.11,2.54,-.79),.157,.41,FE)
    strap(m,(3.18,1.67,-.52),(5.85,.28,.13),.083,.094,OXIDE)
    sheet(m,7.72,2.58,-.48,1.79,[.85,1.11,.7,.72,.41,.68,.83,.92,.76,1.38,1.32,1.49,1.5],
          OXIDE,rand,.05,.32)
    sag(m,(2.92,2.49,-.68),(6.82,2.42,-.69),1.69,.034)
    return m


def patch(far=False):
    """Punctured, improvised shutter. Two skins peel apart at the bottom."""
    m = Fitting(far)
    for x in [-.94,.93]:
        m.plate(x,1.22,-.04,.115,2.13,.44,OXIDE,.021,.032)
        m.plate(x,1.31,.22,.086,.25,.26,FE,.013)
    rand = Random(17)
    m.plate(-.16,1.23,.04,.103,2.46,.12,FE,.019,turn=-.12)
    sheet(m,-.29,2.42,.1,1.41,[2.13,2.34,2.25,2.17,2.18,1.65,1.49,1.53,1.2,1.32,
          1.17,1.33,1.29,.84,.71,.81,.52],LIME,rand,-.11,.069)
    sheet(m,.69,2.23,.19,.97,[.54,.81,1.0,1.46,1.31,1.93,1.69,2.06,1.94,2.08,2.11,1.98,2.03],
          MINT,rand,-.19,.11)
    for x,y,w,angle,material in [(.12,2.05,2.51,-.1,OXIDE),(-.07,.99,2.74,.43,OAK),(.21,.58,2.47,-.23,OAK)]:
        d = .345 if y>2 else (.412 if y>.7 else .51)
        m.plate(x,y,d,w,.19,.079,material,.014,.025,turn=angle,rim=CUT if material==OXIDE else BONE)
        for f in [-.39, .38]:
            m.stud(x+cos(angle)*w*f,y+sin(angle)*w*f,d+.04,.031,FE)
    return m


def leak(far=False):
    """Loose power lines and a dead end cut through a pair of steel conduits."""
    m = Fitting(far)
    for i in range(4):
        sag(m,(.07,-.14*i,.07),(7.36,-.29-.08*i,.18+.12*i),
            [1.12,1.86,1.41,2.66][i], [.032,.053,.025,.04][i], COPPER if i==2 else WIRE)
    cable(m,[(2.986,-3.018,.258),(3.01,-3.37,.45),(2.97,-3.86,.42),(3.06,-4.24,.52)],.044)
    for s in [-1,1]:
        cable(m,[(3.06,-4.22,.52),(3.03+s*.06,-4.38,.54),(3.04+s*.095,-4.5,.54)],.014,COPPER)
    for x, y in [(0,-.27),(7.34,-.45)]:
        m.plate(x,y,.155,.26,.82,.80,OXIDE,.03,.06)
        for h in [-.29,.29]:
            m.stud(x,y+h,.555,.052,FE)
    return m


def open_pipe(m, origin, direction, r, length, n=12):
    """Rolled insulation band, flange, exposed annular lip and visible bore."""
    v = unit(direction)
    u = unit(cross(Z, v))
    w = cross(v,u)
    profile = [(0,1,FE),(.19,1,MINT),(.19,1.12,FE),(.25,1.12,STRIPE),(.25,1,FE),
               (.68,1,MINT),(.68,1.44,OXIDE),(.77,1.44,FE),(.77,1,OXIDE),
               (.98,1,OXIDE),(1,.93,CUT),(1,.81,OXIDE),(.94,.79,SOOT),(.02,.79,SOOT)]
    if m.far:
        n = 7 if r > .1 else 5
        profile = [(0,1,FE),(.68,1,MINT),(.68,1.44,OXIDE),(.77,1.44,FE),(.77,1,OXIDE),
                   (1,1,OXIDE),(1,.79,CUT),(.03,.79,SOOT)]
    for i, (x, radius, finish) in enumerate(profile):
        center = add(origin,v,x*length)
        ring = [add(add(center,u,radius*r*cos(tau*j/n)),w,radius*r*sin(tau*j/n)) for j in range(n)]
        if i:
            m.band(last,ring,finish,.84,.95)
        last = ring
    if m.far:
        return
    for j in range(6):
        a = tau * (j+.5) / 6
        p = add(add(origin,u,1.19*r*cos(a)),w,1.19*r*sin(a))
        strap(m,add(p,v,length*.625),add(p,v,length*.825),r*.145,r*.145,OXIDE,a)


def burst(far=False):
    m = Fitting(far)
    strap(m,(-2.2,.24,0), (1.21,.24,0),.219,.24,FE)
    m.plate(.0,.264,-.056,.62,.58,.48,FE,.04,.05)
    for x in [-2.03,.89]:
        m.plate(x,.23,-.092,.33,.94,.48,FE,.04,.06)
        for h in [-.28,.28]:
            m.stud(x,.23+h,.158,.058,CUT)
        strap(m,(x,.45,0),(x,-.28,.53),.117,.13,OXIDE,normal=X)
    open_pipe(m,(-2.08,.03,.53),(1,-.17,.14),.244,2.12)
    open_pipe(m,(1.24,.06,.45),(-.78,-.68,.31),.218,1.06)
    cable(m,[(-2.16,.49,.3),(-1.04,.48,.31),(-.46,.44,.34),(.37,.16,.45),(.68,-.68,.58),(.45,-1.73,.69)],.081,OXIDE,7)
    cable(m,[(-.52,-.19,.61),(-.57,-.71,.69),(-.41,-1.51,.66),(-.49,-1.87,.64)],.035,WIRE)
    sag(m,(-1.78,.14,.32),(.98,.14,.39),1.03,.04)
    m.plate(-1.05,.19,.34,.12,1.04,.178,STRIPE,.013,.026,turn=.22)
    return m


def rubble(m, rand, width, deep, count, offset=0):
    """A chipped bevel and pitched top on each piece of broken masonry."""
    for i in range(count):
        x = rand.uniform(-.5,.5)*width
        z = rand.uniform(-.5,.5)*deep
        edge = max(abs(x/width),abs(z/deep)) * 2
        size = rand.uniform(.062,.394) * (1.0 - .71 * edge*edge)
        h = rand.uniform(.32,.85) * size
        m.mount((x, -.005, z+offset),rand.random()*tau)
        e = rand.uniform(.09,.42)
        w = rand.uniform(.52,1.01)
        pts = [(-.56,-w*.46),(-.46,w*.5),(.47-e,w*.5),(.5,w*.28),(.47,-w*.47)]
        a = [(u*size,0,v*size) for u,v in pts]
        b = [(u*size*.95,h*.66,v*size*.95) for u,v in pts]
        c = [(u*size*.73,h*(.94+.25*u),v*size*.73) for u,v in pts]
        stone = rand.choice([OXIDE, BRICK, SLATE, SLATE, BONE])
        if m.far:
            if size > .125:
                m.band(a, b, stone, .17, .8)
                m.face(b, stone, .91)
            continue
        m.band(a,b,stone,.17,.7)
        for i in range(len(c)):
            m.face([b[i-1], b[i], c[i]], stone, [.7,.7,.91])
            m.face([b[i-1], c[i], c[i-1]], stone, [.7,.91,.91])
        m.face(c,stone,.96)
    m.mount((0,0,0))


def footing(far=False):
    m = Fitting(far)
    rubble(m,Random(174),3.07,1.19,34,.37)
    # Insulation split, with a bent rebar hairpin protruding at the break.
    m.mount((-.46,.007,.29),.19,tilt=-pi/2)
    shard(m,[(-.8,-.32,0),(.36,-.21,0),(.82,.03,0),(.52,.28,0),(-.74,.33,0)],.232,SLATE)
    m.mount((0,0,0))
    for z, k in [(.23,1),(.44,.73)]:
        cable(m,[(-.39,.17,z),(.21,.16,z),(.51,.21*k,z),(.86,.12,z+.093),(1.19,.13,z+.08)],.027,OXIDE)
    for i in range(4):
        m.mount((.5+i*.174,.1,.401),.18)
        m.plate(0,0,0,.044,.038,.427,OXIDE,turn=.26)
    return m


def skid(far=False):
    """Skewed pallet, splintered top and exposed backing slat. Fits a shallow recess."""
    m = Fitting(far)
    rubble(m,Random(816),2.16,.94,24,.47)
    m.mount((0,.04,.48),.09,tilt=-.298)
    for x in [-.64,.01,.66]:
        m.plate(x,.61,.05,.099,1.22,.12,OAK,.009,.02)
    for y in [.089,.615,1.09]:
        m.plate(0,y,-.029,1.41,.129,.058,OAK,.006)
    for i, (x,w) in enumerate([(0,1.55),(.05,1.48),(-.46,.7),(.42,.67),(.03,1.33),(-.29,.91)]):
        h = i*.2+.113
        m.plate(x,h,.139,w,.152,.053,BONE if i==0 else OAK,.009,.012,turn=.067 if i==3 else -.026)
        for u in [-.64,.01,.66]:
            if abs(u-x)<w*.48:
                m.stud(u,h,.166,.013,FE,5)
    m.mount((0,0,0))
    strap(m,(-.95,.008,.88),(.63,.87,.35),.132,.045,OAK,-.16)
    strap(m,(-.84,.026,.7),(-.02,.64,.55),.066,.052,BONE)
    return m


def spill(far=False):
    m = Fitting(far)
    rand = Random(182)
    for i in range(39):
        x,z = rand.gauss(0,1.04),rand.gauss(0,.71)
        m.mount((x,.008+.00062*i,z),rand.random()*tau,tilt=-pi/2)
        w = rand.uniform(.065,.163)
        h = w*rand.uniform(.41,.97)
        if i%5:
            fold = rand.uniform(.003,.042)
            p = [(-w,-h,0),(.48*w,-h,0),(.48*w,h,0),(-w,h,0)]
            q = [(w,-h,fold),(w,h,fold)]
            m.face(p,LEAF,rand.uniform(.59,.99))
            m.face([p[1],q[0],q[1],p[2]],LEAF,.74)
            m.face([p[2],q[1],q[0],p[1]],BONE,.5)
        else:
            shard(m,[(-w,-h,0),(.92*w,-.5*h,0),(0,h,0)],.007,GLASS)
    return m


def lengths(far=False):
    m = Fitting(far)
    rand = Random(15)
    rubble(m,rand,3.78,1.45,24)
    for i,(x,z,run) in enumerate([(-.62,.4,1.88),(-1.45,-.07,2.38),(-.73,-.66,1.64)]):
        m.mount((x,.094,z),rand.uniform(-.26,.24))
        open_pipe(m,(0,0,0),(1,0,0),.067,run,7)
    m.mount((0,0,0))
    strap(m,(-1.06,.033,-.61),(.79,.047,.46),.092,.068,OXIDE,normal=Y)
    return m


def grille(far=False):
    """Collapsed window guard. Only the left lug still supports the frame."""
    m = Fitting(far)
    for x in (-1.33,1.33):
        m.plate(x,0,-.111,.34,.49,.412,OXIDE,.026,.063)
        m.stud(x,0,.097,.081,CUT)
    m.plate(0,.03,.126,3.16,.14,.119,MINT,.021,.018)
    strap(m,(-1.39,-.04,.19),(.96,-1.12,.31),.11,.102,FE)
    for i in range(11):
        x = -1.33+.222*i
        p = (x,-.06-i*.102,.19+i*.011)
        length = (1.34,1.31,.29,.19,.81,1.17,1.02,.43,.12,.45,.41)[i]
        end = add(add(p,X,.41*length),Y,-.91*length)
        strap(m,p,end,.054,.058,OXIDE if i%3 else FE)
        if i in [2,4,6,9]:
            strap(m,end,add(add(end,Y,-.22),Z,.35),.054,.058,OXIDE)
    strap(m,(-.82,-1.21,.2),(-.34,-1.43,.23),.093,.09,FE,.39)
    sag(m,(-1.26,-.02,.18),(1.34,-.13,.07),1.03,.023,COPPER)
    for i, x in enumerate([-.97,-.62,.78,1.13]):
        h = [.26,.51,.89,.39][i]
        shard(m,[(x,-h,.049),(x+.35,0,.049),(x,0,.049)],.019,GLASS)
    return m


def trays(far=False, second=False):
    """Index trays wrenched partly out of the register. Match its 705 mm pitch."""
    m = Fitting(far)
    rand = Random(947 if second else 941)
    drawers = [(-1.0575,.612,.17,-.1),(.3525,.612,.28,.08)] if second else [
        (-1.0575,1.37,.44,.19),(-.3525,.612,.55,.25),
        (.3525,1.37,.25,-.055),(1.0575,.612,.38,.11)]
    for i, (x, h, pull, pitch) in enumerate(drawers):
        m.mount((x,h,0),0,pitch)
        # Back disappears into the existing cast front. Three solid returns
        # keep an actual open cavity around the loose pressboard folders.
        m.plate(0,-.291,pull*.48,.63,.049,pull+.07,OAK)
        for side in [-1,1]:
            m.plate(side*.292,-.108,pull*.48,.055,.368,pull+.09,OXIDE,.008)
        for j in range(6):
            x0, y0 = rand.uniform(-.015,.015), rand.uniform(-.04,.19)
            height, turn = rand.uniform(.46,.63), rand.uniform(-.094,.084)
            if not far or j in (1, 3, 5):
                m.plate(x0, y0, .055+j*pull*.144, .49, height, .021,
                        LEAF if j%3 else OAK, turn=turn)
        m.plate(0,0,pull,.659,.686,.076,MINT if i%2 else OAK,.025,.048,rim=FE)
        m.plate(0,.128,pull+.052,.323,.137,.037,OXIDE,.012,.015)
        m.plate(0,.128,pull+.072,.269,.078,.011,LEAF)
        for sign in [-1,1]:
            m.plate(.107*sign,-.089,pull+.081,.038,.063,.106,COPPER,.008)
        m.plate(0,-.105,pull+.136,.262,.046,.041,COPPER,.006,.011,turn=.19 if i==2 else 0)
    return m


def concrete(far=False):
    """A smashed parapet on an existing parapet or wall. Exposed reinforcing rods."""
    m = Fitting(far)
    for shape in [
        [(-2.58,0),(-1.08,0),(-.77,.24),(-1.06,.71),(-2.57,.74)],
        [(-1.08,0),(-.49,0),(-.51,.14),(-.77,.24)],
        [(.8,0),(2.53,0),(2.49,.69),(1.91,.72),(1.51,.58)],
        [(.43,0),(.8,0),(1.51,.58),(.95,.48)]
    ]:
        shard(m,[(x,y,-.23) for x,y in shape],.41,SLATE)
    for k,x in enumerate([-2.33,-1.86,-1.38,1.92,2.31]):
        m.plate(x,.245,.21,.189,.377,.071,FE,.014,.033)
        m.stud(x,.34,.247,.048,OXIDE)
        strap(m,(x,.36,.21),(x+(-.24 if k==2 else .06),1.33 if k!=3 else .79,.31),.069,.071,OXIDE)
    strap(m,(-2.49,1.31,.31),(-1.56,1.31,.31),.076,.085,STRIPE)
    strap(m,(-1.56,1.31,.31),(-.23,.25,.69),.076,.085,OXIDE)
    strap(m,(2.35,1.32,.31),(1.47,.44,.36),.076,.085,STRIPE)
    for j in range(3):
        z = -.14+.115*j
        cable(m,[(-1.23,.48-j*.13,z),(-.63,.39,z),(-.12,.08+j*.078,z+.085),
                 (.47,.12+j*.086,z+.16),(1.36,.18+j*.086,z)],.023,OXIDE)
    return m


def extractor(far=False):
    """Seized tunnel exhaust. One broken vane and a torn half of the guard."""
    m = Fitting(far)
    sides = 16 if far else 28

    def ring(r, z):
        return [(r*cos(tau*i/sides), r*sin(tau*i/sides), z) for i in range(sides)]

    # A deep, black intake behind the impeller, bolted to a square flange.
    m.plate(0,0,-.14,2.38,2.38,.31,FE)
    m.plate(0,0,.058,2.74,2.74,.22,MINT,.033,.19)
    m.face(ring(1.246,.171),SOOT,.24)
    for x in (-1.19,1.19):
        for y in (-1.19,1.19):
            m.stud(x,y,.17,.091,CUT)
    m.band(ring(1.28,.166),ring(1.28,.425),OXIDE)
    m.band(ring(1.28,.425),ring(1.14,.425),FE)
    m.band(ring(1.14,.425),ring(1.14,.17),SOOT)
    m.band(ring(.238,.17),ring(.238,.431),FE)
    m.face(ring(.238,.431),OXIDE)
    m.stud(0,0,.431,.116,FE,8)
    for index in range(8):
        a = tau*(index+.19)/8
        # Twist the blade around its radial axis. Leave a visible stub below
        # the missing quadrant, where the cage has sprung out of the frame.
        length = .37 if index == 7 else (1.05 if index != 0 else .83)
        def vane(x, y):
            return (x*cos(a)-y*sin(a), y*cos(a)+x*sin(a), .262+y*.245)
        shape = [vane(.162,-.048), vane(length,-.092), vane(length,.106),
                 vane(length*.86,.285 if index != 7 else .114), vane(.16,.086)]
        shard(m,shape,.042,MINT if index % 3 else OXIDE)
        if index in (1, 2, 4, 5, 6):
            # A worn arc of paint on the exposed tips identifies the rotor.
            edge = [vane(x, y) for x,y in ((.868, -.062), (.984, -.062),
                                            (.984, .13), (.893, .223))]
            m.face([add(p,Z,.045) for p in edge], LIME if index == 4 else STRIPE)
        m.stud(1.209*cos(a),1.209*sin(a),.426,.044,CUT)
    # Buckled guard wires stand clear of the metal blades.
    for rad, begin, end in [(.63,.62,5.21),(.926,.31,5.65)]:
        m.arc(0,0,.494,rad,rad,begin*180/pi,end*180/pi,.034,.053,OXIDE,steps=12 if far else 21)
    for i in range(7):
        a = .75 + i*.716
        strap(m,(.18*cos(a),.18*sin(a),.442),(1.21*cos(a),1.21*sin(a),.463),.042,.047,FE)
    cable(m,[(1.187,.262,.415),(.876,.298,.531),(.664,.173,.741),
             (.551,-.18,.805),(.63,-.37,.979)],.023,OXIDE)
    cable(m,[(.85,-.85,.432),(.667,-.606,.591),(.436,-.677,.72)],.025,FE)
    return m


def service_floor(far=False):
    """Discarded air line, split grating and loose grate fixings, below ankle height."""
    m = Fitting(far)
    rubble(m,Random(609),3.58,1.48,21)
    m.mount((-.48,.057,.19),-.357,tilt=-pi/2)
    for x in [-.79,.79]:
        m.plate(x,0,0,.067,.89,.098,FE)
    for y in [-.41,.41]:
        m.plate(0,y,0,1.55,.063,.092,OXIDE)
    for i in range(11):
        x = -.66+i*.132
        if i in (6,7):
            strap(m,(x,-.419,0),(x-.073,.11,.168),.047,.057,OXIDE)
        elif i != 8:
            m.plate(x,0,.0,.039,.81,.041,FE)
    for x in (-.67,.67):
        m.stud(x,.41,.047,.036,OXIDE)
    m.mount((0,0,0))
    # Cable passes over the torn floor plate. Run the tail out to a brass
    # socket on the wet concrete. The two turns differ in radius and lift.
    path = [(-2.45,.042,.43),(-1.97,.042,.17),(-1.43,.043,.28),
            (-1.05,.159,.41),(-.56,.159,.58),(-.081,.118,.83)]
    steps = 18 if far else 32
    for i in range(steps+1):
        t = i/steps
        a = t*3.75*pi
        x = .63+(.78-.21*t)*sin(a)
        y = .045 + max(0, .124*(1-x*1.62)) + .027*t
        path.append((x, min(.183,y), .13+(.71-.2*t)*cos(a)))
    path.extend([(.63,.112,1.03),(1.27,.047,.94),(1.65,.069,.62)])
    cable(m,path,.045,WIRE,axis=Y)
    m.mount((-2.44,.069,.43),.407)
    open_pipe(m,(0,0,0),(-1,.009,0),.058,.22,7)
    m.mount((1.639,.071,.625),.781)
    open_pipe(m,(0,0,0),(1,.02,0),.059,.31,7)
    return m


def flue(far=False):
    """A cold boiler stack above the roofs. Shattered upper collar, iron stays."""
    m = Fitting(far)
    sides = 16
    def ring(h,r):
        return [(r*cos(tau*i/sides), h, -r*sin(tau*i/sides)) for i in range(sides)]
    foot=ring(0,2.55)
    for h,rad,finish in [(5,2.46,SLATE),(14,1.96,BRICK),(15,1.87,LIME),(16.7,1.75,BRICK),
                         (17.65,1.7,LIME),(19.7,1.62,BRICK),(19.84,1.69,OXIDE)]:
        row = ring(h,rad)
        m.band(foot,row,finish,.48,.87)
        foot=row
    fractures = [.19,.61,.74,1.28,.99,.81,.83,.36,0,.38,1.09,1.41,1.36,1.12,.88,.24]
    lip = [add(p,Y,d) for p,d in zip(ring(19.93,1.59),fractures)]
    inside = [add(p,Y,d) for p,d in zip(ring(19.93,1.38),fractures)]
    for a,b,code in [(foot,lip,BRICK),(lip,inside,SLATE),(inside,ring(17,1.33),SOOT)]:
        for i in range(sides):
            m.face([a[i-1],a[i],b[i]],code)
            m.face([a[i-1],b[i],b[i-1]],code)
    for y,r in [(6,2.45),(12.7,2.12),(18.9,1.734)]:
        m.band(ring(y,r),ring(y+.18,r),FE)
    for x in [-.38,.38]:
        strap(m,(x,3,2.61),(x,18.9,1.82),.083,.11,OXIDE)
    for i in range(0, 31, 2 if far else 1):
        z=2.61-.025*i
        strap(m,(-.39,3+i*.5,z),(.39,3+i*.5,z),.054,.062,FE)
    for sign in [-1,1]:
        strap(m,(sign*1.52,12.83,1.34),(sign*2.94,9.76,2.84),.135,.184,FE)
        strap(m,(sign*2.94,9.76,2.84),(sign*1.42,9.76,1.62),.16,.18,OXIDE)
    strap(m,(-3,9.84,2.83),(3,9.84,2.83),.22,.47,OXIDE)
    return m


PARTS = {
    "Extractor":extractor, "ServiceFloor":service_floor,
    "Grille":grille, "Trays":trays, "ShortFile":lambda far=False: trays(far, True), "Rim":concrete, "Stack":flue,
    "Gallery":gallery, "Monitor":transom, "Shutter":patch, "Leads":leak,
    "Burst":burst, "Spall":footing, "Skid":skid, "Spill":spill, "Offcuts":lengths,
}


def lod_text(mesh, distant):
    """Reuse the near surface's vertices when positions, basis and UVs agree."""
    def vertex(data, i):
        p = i * 8
        return (data.points[i], bytes(data.bases[p:p+8]), bytes(data.attributes[p:p+8]))

    match = {vertex(mesh, i): i for i in range(len(mesh.points))}
    remap = []
    for i in range(len(distant.points)):
        key = vertex(distant, i)
        if key not in match:
            match[key] = len(mesh.points)
            mesh.points.append(key[0])
            mesh.bases += key[1]
            mesh.attributes += key[2]
        remap.append(match[key])
    indices = [remap[i] for i in distant.indices]
    assert len(indices) < len(mesh.indices) and len(indices) % 3 == 0
    blob = packet(struct.pack(f"<{len(indices)}H", *indices))
    return mesh.text().replace('"primitive": 3', f'"lods": [0.032, PackedByteArray("{blob}")],\n"primitive": 3')


def bake(check):
    for name, build in PARTS.items():
        m = build()
        far = build(True)
        text = lod_text(m, far) if len(far.indices) < len(m.indices) * .8 else m.text()
        path = OUTPUT / (name + ".tres")
        if check:
            assert path.read_text() == text, path
        else:
            path.write_text(text)
        print(name, len(m.indices)//3, len(far.indices)//3, "triangles", " ".join(f"{min(v):.2f}..{max(v):.2f}" for v in zip(*m.points)))


if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("--check", action="store_true")
    bake(args.parse_args().check)

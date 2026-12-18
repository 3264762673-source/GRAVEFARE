"""Author the clinker works behind the Dawn tram.

These silhouettes replace solid backdrop blocks. One indexed surface per
district, no shadows, scripts, collision, lights or additional texture maps.
Dimensions are in metres. Local +Z faces the active railway. Rebuild with
python3 -B tools/field/station_works.py and repeat with --check.
"""
from __future__ import annotations

import argparse
from math import cos, pi, sin

if __package__:
    from .line_fittings import Mesh, ROOT
else:
    from line_fittings import Mesh, ROOT


SOOT, IRON, SLATE, OXIDE, STONE, LIP, SODIUM, FROST = range(8)


def cut(m: Mesh, profile, front, depth, finish, *, dark=.64, rear=True):
    """Extrude a solid convex cut. Front profiles wind counter-clockwise."""
    a = [(x, y, front-depth) for x, y in profile]
    b = [(x, y, front) for x, y in profile]
    if rear:
        m.face(a[::-1], finish, dark)
    m.band(a, b, finish, dark, .91)
    m.face(b, finish)


def panel(m, x, y, z, w, h, d, finish, rear=True):
    cut(m, [(x-w/2, y), (x+w/2, y), (x+w/2, y+h), (x-w/2, y+h)], z, d,
        finish, rear=rear)


def support(m, x, y, z, w, height, thickness, finish):
    a, b = w*.5, w*.385
    cut(m, [(x-a, y), (x+a, y), (x+b, y+height), (x-b, y+height)],
        z, thickness, finish)


def strap(m, a, b, front, width, material=IRON, thickness=.24):
    """Extrude a short brace in the face plane."""
    (ax, ay), (bx, by) = a, b
    span = ((bx-ax)**2 + (by-ay)**2)**.5
    dx, dy = (by-ay)*.5*width/span, (ax-bx)*.5*width/span
    cut(m, [(ax-dx, ay-dy), (ax+dx, ay+dy), (bx+dx, by+dy), (bx-dx, by-dy)],
        front, thickness, material)


def drum(m, x, z, profile, sides=10):
    previous = None
    for y, radius, finish in profile:
        ring = [(x+radius*cos(i*2*pi/sides), y, z-radius*sin(i*2*pi/sides))
                for i in range(sides)]
        if previous is not None:
            m.band(previous, ring, finish, .66, 1.0)
        previous = ring
    m.face(previous, SOOT, .65)


def stack(m, x, z, height, radius, clinker=True):
    """A vent stack with a stepped bonnet and an exposed duct lip."""
    r, h = radius, height
    skin = OXIDE if clinker else SLATE
    drum(m,x,z,[
        (-1.0, 1.48*r, SOOT), (.31*h, 1.32*r, IRON),
        (.34*h, 1.05*r, STONE), (.75*h, .79*r, skin),
        (.76*h, .88*r, SOOT), (.78*h, .88*r, IRON), (.79*h, .77*r, LIP),
        (.92*h, .73*r, skin), (.93*h, .92*r, SOOT), (.96*h, .92*r, IRON),
        (.97*h, .73*r, STONE), (h, .73*r, IRON),
    ], 9)


def terrace(m, x, roof, front, width, run, bays, hot=False):
    """Ribbed transfer hall, saw-tooth monitor roof and narrow clerestory."""
    start = x-width*.5
    panel(m, x, -1.2, front, width, roof+1.2, run, OXIDE if hot else IRON)
    panel(m, x, roof-3.14, front+.19, width+.3, .45, run+.38, SOOT)
    panel(m, x, roof-.45, front+.33, width+.56, .54, run+.6, LIP if hot else SLATE)
    for end in (start, start+width):
        panel(m, end, -.45, front+.35, .66, roof+1.18, run+.46, STONE)
    pitch = width/bays
    for i in range(bays):
        left = start + i*pitch
        slope = pitch*(.42 if i % 3 == 0 else .34)
        cut(m, [(left, roof), (left+pitch-.05, roof), (left+.22, roof+slope)],
            front-.10, run-.28, SLATE)
        strap(m, (left+.14,roof+slope), (left+pitch,roof), front+.17, .24, SOOT)
        base = left+pitch*.5
        panel(m, base, roof-2.66, front+.07, pitch-.62, 2.08, .16, SOOT, False)
        if (i + int(abs(x))) % 5 != 0:
            for sign in (-1,1):
                panel(m, base+sign*pitch*.186, roof-2.25, front+.16, pitch*.276,
                      1.40 if i % 3 else .89, .13, SODIUM if hot else FROST, False)
        if i:
            support(m, left, -.8, front+.42, .79, roof+.81, .63, STONE)


def crossing(m, start, front, width, count, top):
    """Deep arches with open intrados, shaded keystones and lamp pockets."""
    pitch = width/count
    span = (pitch-2.1)*.5
    spring = top - span*.86 - 1.84
    for i in range(count + 1):
        x = start + i*pitch
        support(m, x, -1.4, front+.16, 2.75, spring+1.44, 4.18, STONE)
        panel(m, x, spring-.46, front+.38, 2.72, .62, 4.64, IRON)
        panel(m, x, spring, front+.06, 2.12, top-spring, 4.12, STONE)
        panel(m, x, top-.5, front+.35, 1.41, 1.69, 1.32, IRON)
        panel(m, x, top+.34, front+.46, .82, .46, .37, SODIUM)
        if i == count:
            continue
        centre = x+pitch*.5
        def arch(t):
            return (centre-span*cos(t), spring+.86*span*sin(t))
        for j in range(10):
            a, b = arch(j*pi/10), arch((j+1)*pi/10)
            cut(m, [a, b, (b[0], top), (a[0], top)], front, 4, OXIDE)
            strap(m, a, b, front+.17, .5, STONE if j in (4,5) else IRON, .37)
    panel(m, start+.5*width, top-.63, front+.36, width+1.44, .68, 4.75, SLATE)
    panel(m, start+.5*width, top, front, width, .42, 3.9, IRON)


def tripper(m, x, front, high, handed):
    """Coal tippler on a trussed gantry. The suspended skip hangs vertically."""
    support(m, x, -1.0, front, 4.3, high, 4.2, IRON)
    panel(m, x, high-2.6, front+.4, 4.72, 2.13, 5.0, SLATE)
    panel(m, x, high-1.99, front+.47, 3.1, .69, .21, SODIUM, False)
    pivot = (x, high)
    end = (x+handed*13.3, high+6.2)
    mast = (x - handed*2.72, high+7.4)
    weight = (x - handed*5.4, high-1.1)
    def span(a,b,w,c):
        strap(m,a,b,front-1.3,w,c,.6)
    span(pivot,end,.78,SOOT)
    span(weight,pivot,1.12,IRON)
    span(weight,mast,.36,IRON)
    span(mast,pivot,.55,IRON)
    span(mast,end,.24,SOOT)
    span((x, high-2.27), (x+handed*5,high+2.47), .49, STONE)
    panel(m, weight[0], weight[1]-1.8, front-1.12, 2.26, 2.59, 1.13, OXIDE)
    cable = end[0]
    for sign in (-1,1):
        panel(m, cable+sign*.34, high-.9, front-1.42, .14, 7.13, .18, IRON)
    cut(m, [(cable-.85,high-2.6), (cable+.85,high-2.6),
            (cable+1.51,high-.83), (cable-1.51,high-.83)], front-.9, 1.94, OXIDE)


def cistern(m, x, z, h, r):
    """The narrow vents and domed roofs identify water return buildings."""
    drum(m,x,z,[(-1, r*.74, IRON), (h*.63, r*.74, IRON),
                (h*.68, r*1.03, SOOT), (h*.715,r*1.03,OXIDE),
                (h*.73,r,STONE),(h*.90,r,SLATE), (h*.92,r*1.12,SOOT),
                (h*.94,r*1.1,STONE),(h*.982,.6*r,SLATE),
                (h,r*.29,SLATE),(h+1.4,.27*r,IRON)],12)
    for i in range(6):
        t = (i-2.5)*pi/6
        px, pz = x+r*sin(t), z+r*cos(t)
        panel(m, px, .15, pz+.19, .42, h*.91, .46, IRON)


def bearing_hall(m):
    """Recessed louvres on the exposed south, east and west bell faces."""
    for yaw in (0, pi*.5, -pi*.5):
        m.mount((-13.5,0,16.0),yaw)
        panel(m, 0, 2.91, 5.79, 11.07, .24, .44, SLATE, False)
        panel(m, 0, 3.17, 5.66, 10.91, .15, .35, LIP, False)
        panel(m, 0, 4.24, 4.56, 8.47, .38, .6, IRON, False)
        panel(m, 0, 19.52, 4.52, 8.63, .69, .71, SLATE, False)
        panel(m, 0, 20.25, 4.61, 8.76, .17, .77, LIP, False)
        panel(m, 0, 21.1, 4.17, 6.72, 1.64, .35, SOOT, False)
        for i in range(13):
            panel(m, (i-6)*.495, 21.33, 4.24, .29, 1.19, .16,
                  SODIUM if i%4 else OXIDE, False)
        for sign in (-1,1):
            u = sign*3.6
            support(m, u, 2.85, 4.48, 1.11, 19.95, .74, STONE)
            panel(m,u,6.3,4.59,.18,12.86,.25,SLATE,False)
            for y in (5.46, 13.22, 18.43):
                panel(m,u,y,4.78,1.21,.39,1.38,IRON)
        for j in (-1, 0, 1):
            x = j*1.98
            z = 4.12
            crown = 17.22+(1-abs(j))*1.33
            cut(m, [(x-.79,5.21), (x+.79,5.21), (x+.79,crown-1.19),
                    (x,crown), (x-.79,crown-1.19)],z,.24,SOOT,rear=False)
            for sign in (-1,1):
                f = x+sign*.79
                panel(m, f,5.31,4.32,.23,crown-6.52,.43,SLATE,False)
                strap(m,(f,crown-1.25),(x,crown),4.36,.23,STONE,.45)
                panel(m, x+sign*.32, 6.32, 4.21,.41,crown-8.31,.18,
                      FROST if j else SODIUM,False)
            for y in (7.9,10.62,13.36,15.16):
                panel(m,x,y,4.37,1.54,.24,.34,IRON,False)
            panel(m,x,5.56,4.48,1.79,.34,.57,OXIDE)
            panel(m,x,5.24,4.34,1.61,.26,.37,STONE,False)


def culverts(m):
    """Conduits, coping stones and split drainage under the north arcade."""
    pitch = 107/8
    panel(m,-15.5, 10.98,1.58,109,.4,.58,SOOT)
    panel(m,-15.5, 11.38,1.56,109,.15,.4,LIP)
    for i in range(9):
        x=-69+i*pitch
        panel(m,x,-.56,1.94,3.69,1.73,4.92,IRON)
        panel(m,x,1.14,2.14,4.07,.38,5.33,SLATE)
        support(m,x,1.45,1.91,1.84,7.14,.88,SLATE)
        panel(m,x,2.27,2.03,.89,5.66,.27,SOOT,False)
        panel(m,x,2.57,2.1,.46,4.93,.24,OXIDE,False)
        panel(m,x,8.23,2.08,2.63,.72,.9,IRON)
        panel(m,x,8.95,2.28,2.85,.28,1.17,STONE)
        for sign in (-1,1):
            strap(m,(x+sign*.75,5.62),(x+sign*2.62,9.11),1.74,.37,SLATE,.84)
        if i<8:
            # Continuous shallow inset, anchored to the ledge below.
            panel(m,x+pitch*.5,9.6,1.43,pitch-.68,.31,.31,SOOT,False)


def rise() -> Mesh:
    m = Mesh()
    # The rail passes the empty spans before the left-hand tower. Keep
    # enough open sky over the viaduct for the story camera looking north.
    crossing(m,-69,1.3,107,8,10.6)
    culverts(m)
    m.mount((0,0,-8))
    terrace(m,-55,11,-1,30,9,5,True)
    stack(m,-53,-6,28,2.12)
    stack(m,-60,-9,24.5,1.7)
    cistern(m,-36,-7,15,4.8)
    terrace(m,6.7,7.5,-3,23,6.8,4)
    tripper(m,17.2,-3.3,15.2,-1)
    stack(m,28,-12,21,1.8,False)
    # A broken rail, never projected through a window as a continuous bar.
    m.mount((0,0,0))
    for x in (-66,-52,-36,-22,3,16,29):
        panel(m,x,10.6,1.51,.33,2.72,.41,SLATE)
    bearing_hall(m)
    return m


def terrace_bank() -> Mesh:
    m = Mesh()
    terrace(m,-7.5,10.75,1.5,24,8,4,True)
    cistern(m,8.7,-4,15.45,4.7)
    m.mount((-8,0,-9), .07)
    stack(m,1.4,-7,21.75,1.65)
    stack(m,-3.42,-9,19.65,1.53,False)
    stack(m,6.2,-8,22.36,1.62)
    terrace(m,15,7.65,.5,17,5,4)
    return m


def river() -> Mesh:
    m = Mesh()
    terrace(m,5.32,8.04,0,23,8,4)
    m.mount((-10.62,0,-2.2),-.32)
    cistern(m,-2,-2.56,14,4.4)
    terrace(m,-13.95,6.76,-.8,13.64,6,3,True)
    tripper(m,-11,-7.4,12.78,1)
    m.mount((21,0,-7),.41)
    terrace(m,1,5.88,0,13.6,6,3,True)
    return m


def bake(check):
    total = 0
    for label, factory in (("ClinkerRise", rise), ("ClinkerStacks", terrace_bank),
                           ("ClinkerRiver", river)):
        model = factory()
        content = model.text().encode()
        dest = ROOT/(label+".tres")
        triangles = len(model.indices)//3
        if check and dest.read_bytes()!=content:
            raise ValueError("Rebuild "+str(dest))
        if not check:
            dest.write_bytes(content)
        total += triangles
        print(label,triangles,len(content))
    if total>11000:
        raise ValueError("Distant casting budget exceeded")
    print(f"CLINKER_BAKE_RESULT checks=3 triangles={total} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    bake(parser.parse_args().check)

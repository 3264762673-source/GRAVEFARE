"""D04 hard-stop study. Bake once with python3 -B tests/cinematics/dispatch/forge.py.

Only the meshes in this directory are outputs. The locked drive, glove and
recorder are unmodified game resources. The wrist and shaft axes use metres.
"""
from __future__ import annotations

import argparse
import math
import struct
import sys
from math import atan2, cos, hypot, pi, sin, tau
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "tools" / "field"))
from mail_coach import Foundry
from line_fittings import FORMAT, cross, packet, sub

STEEL, CUT, INK, OXIDE, BRASS, LEATHER, TEAL, GREASE, FLAKE = range(9)
TIP = 0.290
CENTRE = -0.112
CHORD = 0.0151


class Casting(Foundry):
    """Keep the project's indexed meshes. Give front, sides and back separate
    metric UVs. UV2 encodes the surface family and exposure to wear.
    """

    def finish(self):
        raw = self.text()
        out = bytearray()
        for i, (x, y, z) in enumerate(self.points):
            part, wear = struct.unpack_from("<ff", self.attributes, i * 8)
            nx, ny = struct.unpack_from("<HH", self.bases, i * 8)
            u, v = nx / 32767.5 - 1, ny / 32767.5 - 1
            w = 1 - abs(u) - abs(v)
            if w < 0:
                u, v = math.copysign(1 - abs(v), u), math.copysign(1 - abs(u), v)
            if abs(w) >= max(abs(u), abs(v)):
                j, k = x, y + (0 if w > 0 else 0.851)
            elif abs(u) > abs(v):
                j, k = z + 1.05, y
            else:
                j, k = x, z + 1.9
            out += struct.pack("<ffff", j, k, part, min(1., max(0., wear - .24)))
        faces = set()
        for i in range(0, len(self.indices), 3):
            a, b, c = (self.points[n] for n in self.indices[i:i + 3])
            area = cross(sub(b, a), sub(c, a))
            assert sum(k*k for k in area) > 1e-20, (a, b, c)
            assert (a, b, c) not in faces
            faces.add((a, b, c))
        return raw.replace(packet(self.attributes), packet(out)).replace(
            f'"format": {FORMAT},', f'"format": {FORMAT | 32},')

    def roll(self, x, y, radii, part, steps=40):
        """A closed lathed tube with a real bore, dressed back and front."""
        loops = [[(x + r * cos(tau*i/steps), y + r * sin(tau*i/steps), z)
                  for i in range(steps)] for r, z in radii]
        for i, loop in enumerate(loops):
            self.band(loops[i-1], loop, part, 0.84, 1.06)


def inside(a, b, c):
    return (b[0]-a[0]) * (c[1]-a[1]) - (b[1]-a[1]) * (c[0]-a[0])


def close_plate(m, outline, face, rear=False):
    """Ear clip the open mouth, keeping the teeth gap through both faces."""
    poly = outline.copy()
    while len(poly) > 3:
        for i, b in enumerate(poly):
            a, c = poly[i-1], poly[(i+1) % len(poly)]
            if inside(a, b, c) <= 1e-10:
                continue
            if any(inside(a, b, p) >= -1e-12 and inside(b, c, p) >= -1e-12
                   and inside(c, a, p) >= -1e-12 for p in poly if p not in (a,b,c)):
                continue
            m.face([c,b,a] if rear else [a,b,c], face, 0.86)
            poly.pop(i)
            break
        else:
            raise ValueError("invalid bevel")
    m.face(poly[::-1] if rear else poly, face, .86)


def jaw(m):
    # Tooth 24 is a real 50 x 30 x 26 mm part on the 0.45 m wheel.
    # The closed face follows its tip with 0.1 mm cold allowance.
    p = [(-.020,-.051),(.019,-.051),(.028,-.048),(.039,-.038),
         (.045,-.026),(.047,-.015),(.046,-.001),(.042,.009),
         (.035,.016),(.027,.021),(.021,.021),(.0151,.017),
         (CHORD,-.0251),(-CHORD,-.0251),
         (-CHORD,.012),(-.021,.016),(-.027,.015),(-.036,.009),
         (-.043,-.001),(-.046,-.012),(-.045,-.023),(-.041,-.033),
         (-.034,-.042),(-.026,-.048)]

    def ring(z, inset):
        result = []
        for i, (x,y) in enumerate(p):
            a, c = p[i-1], p[(i+1)%len(p)]
            u, v = atan2(y-a[1], x-a[0]), atan2(c[1]-y, c[0]-x)
            q = inset / cos((v-u)/2)
            result.append((x - q*sin((u+v)/2), y+TIP + q*cos((u+v)/2), z))
        return result

    back, side = ring(-.042,.0017), ring(-.0403,0)
    lip, crown = ring(-.020,0), ring(-.0175,.0025)
    m.band(back,side,CUT,.76,.85)
    m.band(side,lip,STEEL,.55,.89)
    m.band(lip,crown,CUT,1.08,1.18)
    close_plate(m,crown,STEEL)
    close_plate(m,back,STEEL,True)


def wrench():
    m = Casting()
    jaw(m)
    # Offset neck clears the original guard. Closed returns on both sides.
    rows = [(-.087,.020,.011,0),(-.070,.018,.011,0),(-.048,.017,.010,0),
            (.085,.017,.010,0),(.143,.015,.010,0),(.197,.016,.011,0),
            (.215,.017,.011,0),(.228,.017,.011,-.005),
            (.242,.018,.011,-.014),(.248,.017,.011,-.024)]
    prev = None
    for y,r,d,z in rows:
        ring = [(x,y,z+h) for x,h in [(-r,d*.5),(-r,d*-.5),(-r*.77,-d),
                (r*.77,-d),(r,d*-.5),(r,d*.5),(r*.77,d),(-r*.77,d)]]
        # XY loops are XZ here. Reverse direction for +Y advance.
        ring.reverse()
        if prev:
            for j in range(len(ring)):
                m.face([prev[j-1],prev[j],ring[j]],STEEL,.96)
                m.face([prev[j-1],ring[j],ring[j-1]],STEEL,.96)
        else:
            m.face(ring[::-1],STEEL)
        prev = ring
    m.face(prev,STEEL)
    # Open ring at the heel. An independent fixed stud takes torque.
    m.roll(0,CENTRE,[(.031,-.013),(.035,-.009),(.035,.009),(.031,.013),
                     (.018,.013),(.0156,.010),(.0156,-.010),(.018,-.013)],STEEL,44)
    m.roll(0,CENTRE,[(.023,.0125),(.023,.0137),(.021,.0138),(.021,.0125)],BRASS,44)
    # Narrow raised die rib with a worn, dark red service finish.
    for s in (-1,1):
        m.pad(.0,.062,s*.0104,.0235,.280,.0021,OXIDE,.009,.0008,5,2)
    m.pad(.0,.136,.01155,.017,.124,.0011,INK,.007,.0005,4,2)
    m.pad(.0,.136,.01205,.013,.117,.00065,OXIDE,.005,.00029,5,2)
    for j in range(3):
        m.plate(0,.085+.009*j,.01252,.0128,.003,.00056,BRASS,.00022,.001,turn=-.23)
    # Wrapped handle with rolled ferrules. Flatten at the knuckle side.
    for y in (-.061,.057):
        m.plate(0,y,0,.043,.009,.030,BRASS,.002,.004)
    for i in range(12):
        y = -.0515 + i*.009
        m.plate(0,y,0,.040,.0083,.028,LEATHER,.0012,.002,turn=-.045)
        m.plate(0,y,.014,.033,.0048,.0016,OXIDE,.00075,.001,turn=-.045)
    for y in (-.071,.067,.207):
        m.screw(0,y,.0116,.004,BRASS,.19,True)
    return m


def blocker():
    m = Casting()
    m.pad(0,CENTRE,-.041,.136,.124,.051,TEAL,.022,.005,5,3)
    m.pad(0,CENTRE,-.015,.114,.112,.0032,INK,.015,.001)
    m.turn(0,CENTRE,0,STEEL,[(-.014,.0155,.4),(.021,.0155,.95),
                             (.022,.015,.98),(.024,.011,1.16)],28)
    m.stud(0,CENTRE,.023,.009,BRASS,6)
    m.plate(0,CENTRE,.029,.011,.0017,.001,INK,turn=.42)
    for side in (-1,1):
        for level in (-1,1):
            m.screw(side*.044,CENTRE+.040*level,-.013,.0075,STEEL,level*.36,True)
    return m


def link():
    m = Casting()
    # The load runs from the exposed dog on the wheel into a clevis pin.
    x1,y1 = .069,-.059
    x2,y2 = .0,-.269
    for x,y in ((x1,y1),(x2,y2)):
        m.turn(x,y,.009,INK,[(0,.030,.60),(.062,.030,.78),(.068,.026,1)],32)
        m.turn(x,y,.077,BRASS,[(0,.035,.59),(.005,.035,.96),(.009,.032,1.1)],32)
        m.turn(x,y,.086,STEEL,[(0,.026,.89),(.026,.026,1),
                               (.028,.023,1.2)],32)
        m.stud(x,y,.115,.014,BRASS)
        m.plate(x,y,.124,.012,.002,.0013,INK,.0004,turn=.8)
    a = atan2(y1-y2,x1-x2)
    x,y = (x1+x2)/2,(y1+y2)/2
    m.pad(x,y,.093,hypot(x1-x2,y1-y2)-.024,.036,.018,STEEL,
          .010,.002,5,3,turn=a)
    m.pad(x,y,.103,.164,.021,.004,TEAL,.009,.0015,5,2,turn=a)
    m.pad(x,y,.106,.144,.006,.003,BRASS,.0028,.0008,5,2,turn=a)
    # Bolted guide holds the oil catch under the tooth. No loose dynamics.
    m.plate(.028,-.058,.039,.077,.011,.032,STEEL,.002,.003)
    m.plate(.026,-.062,.019,.083,.027,.015,INK,.002,.004)
    # Forward return of the linkage, seated over the original crown key.
    m.turn(.0,-.269,.100,TEAL,[(0,.024,.75),(.010,.027,1),(.018,.026,.9),
                               (.026,.020,1.0),(.260,.020,.89),(.278,.023,1)],16)
    for depth in (.145,.313,.337):
        m.turn(0,-.269,depth,BRASS,[(0,.023,.86),(.003,.024,1.12),(.010,.024,.98)],20)
    m.mount((0,-.308,.382),tilt=-pi*.5)
    m.turn(0,0,0,TEAL,[(0,.063,.47),(.008,.063,.72),(.012,.058,1.06),
                         (.054,.058,.91),(.063,.047,1.05),(.065,.017,.84)],24)
    m.turn(0,0,.063,CUT,[(0,.033,.44),(.006,.032,.85),(.008,.026,1.12)],12)
    # Lower socket. It supports the heavy drum on the original axis.
    m.mount((0,-1.097,.382),tilt=-pi*.5)
    m.turn(0,0,0,INK,[(-.075,.328,.62),(-.023,.328,.84),(-.016,.311,1),
                       (-.011,.258,.58),(.002,.250,.98)],40)
    m.roll(0,0,[(.324,-.017),(.320,-.007),(.300,.001),(.293,.001),
                (.284,-.012),(.284,-.017)],BRASS,40)
    m.mount((0,0,0))
    m.pad(0,-1.158,.190,.518,.131,.344,TEAL,.032,.008,4,3)
    return m


def residue():
    m = Casting()
    # Six curls rest on the actual top face of the collection ledge.
    for i in range(6):
        x,z = -.004 + i*.008,.031 + .012*(.5 + .5*sin(i*2.07))
        radius = .0011 + .00027*(i%3)
        for j in range(11):
            angle = -.53 + j*.44
            xx,yy = cos(angle),sin(angle)
            height = -.0525+radius+radius*yy
            row = [(x+radius*xx,height,z+j*.00019+k*.0014) for k in (-.5,.5)]
            if j:
                m.face([prev[0],prev[1],row[1],row[0]],FLAKE,1.)
                m.face([prev[0],row[0],row[1],prev[1]],STEEL,.64)
            prev = row
    # Dark oil pools on the dressed front face and rises against one jaw.
    for i in range(4):
        m.mount((0,0,0))
        for j in range(10):
            s = j/9
            u = .0093 - .0022*sin(s*pi) + .00023*cos(14*s)
            v = -.018 + .032*s
            if i:
                u = -.005 + .002*(i-1) + .0004*sin(4*s)
                v = -.014 + .010*s + i*.0017
            x,y = .587785*u + .809017*v, -.809017*u + .587785*v
            r = (.00018 + .0018*sin(pi*s))*(1.0 if not i else .29)
            row = [m.smooth((x+.587785*r*k,y-.809017*r*k,.01308+.00052*(1-k*k)),
                            (.49*k,-.72*k,1.0),GREASE,1.0) for k in (-1,-.45,0,.45,1)]
            if j:
                for k in range(1,5):
                    m.indices.extend((prev[k-1],row[k-1],row[k],prev[k-1],row[k],prev[k]))
            prev = row
    return m


def bake():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check",action="store_true")
    check = parser.parse_args().check
    for name,make in (("OffsetJaw",wrench),("Stop",blocker),
                      ("Coupling",link),("Residue",residue)):
        mesh = make()
        target = HERE / (name + ".tres")
        data = mesh.finish().encode("ascii")
        if check:
            if target.read_bytes() != data:
                raise SystemExit(f"{name} differs")
        else:
            target.write_bytes(data)
        print(name,len(mesh.points),"vertices",len(mesh.indices)//3,"triangles")


if __name__ == "__main__":
    bake()

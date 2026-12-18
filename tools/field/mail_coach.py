"""Bake near-camera metalwork for the mail coach and its departure platform.

Authoring units are metres. Each opaque casting uses one indexed surface.
UV.x selects the enamel, UV.y carries cavity occlusion and exposed edges.
The continuous fillets have analytical normals including their end turns.
Bake with python3 -B tools/field/mail_coach.py and repeat with --check.
"""
from __future__ import annotations

import argparse
from math import cos, sin, pi, sqrt
import struct

if __package__:
    from .line_fittings import (BRONZE, GILT, GLAZE, GLASS, INK, IRON, ROOT, SALT,
                                TEAL, Mesh, cross, octahedral, sub, unit)
else:
    from line_fittings import (BRONZE, GILT, GLAZE, GLASS, INK, IRON, ROOT, SALT,
                               TEAL, Mesh, cross, octahedral, sub, unit)

RED, HIDE, IVORY, AMBER, MINT = 8, 9, 10, 11, 12


class Foundry(Mesh):
    """Profiles on a local XY plate with the dressed face looking along +Z."""

    def smooth(self, point, normal, finish, ao):
        axis = unit(sub(self.world(normal), self.origin))
        guide = (0, 1, 0) if abs(axis[1]) < 0.96 else (1, 0, 0)
        t = unit(cross(guide, axis))
        ox, oy = octahedral(axis)
        tx, ty = octahedral(t)
        self.points.append(self.world(point))
        self.bases += struct.pack("<HHHH", ox, oy, tx, 32768 + ty // 2)
        self.attributes += struct.pack("<ff", finish, ao)
        return len(self.points) - 1

    def join(self, a, b):
        assert len(a) == len(b)
        for j in range(len(a)):
            self.indices.extend((a[j-1], b[j], a[j], a[j-1], b[j-1], b[j]))

    def cap(self, indices):
        for i in range(1, len(indices) - 1):
            self.indices.extend((indices[0], indices[i+1], indices[i]))

    def pad(self, x, y, z, width, height, depth, finish, radius, fillet,
            segments=3, sections=3, turn=0.0, upper=1.13, centre=0.99):
        """Extruded, rounded rectangular gasket with a quarter-round front lip."""
        assert min(width, height) > 2 * radius and radius > fillet and depth > fillet
        outline = []
        c, s = cos(turn), sin(turn)
        for i, (dx, dy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for j in range(segments + 1):
                a = (i + j / segments) * pi / 2
                px = dx * (width / 2 - radius)
                py = dy * (height / 2 - radius)
                outline.append((x + px*c - py*s, y + px*s + py*c, cos(a+turn), sin(a+turn)))
        prev = []
        top = z + depth/2
        for j in range(-1, sections + 1):
            a = max(j, 0) * pi * .5 / sections
            r = radius - fillet * (1 - cos(a))
            at = z - depth/2 if j < 0 else top - fillet * (1 - sin(a))
            exposure = .46 if j < 0 else (.8 if j == 0 else upper if j < sections else centre)
            ring = [self.smooth((xx+r*nx, yy+r*ny, at), (nx*cos(a),ny*cos(a),sin(a)),
                                finish, exposure) for xx,yy,nx,ny in outline]
            if prev:
                self.join(prev, ring)
            prev = ring
        self.cap(prev)

    def turn(self, x, y, z, finish, profile, sides=16, across=False, closed=True, phase=0.0):
        """Revolve a lathe profile. Set across for a handrail along X."""
        prev = []
        for j, (at, radius, ao) in enumerate(profile):
            assert radius > 0
            left, right = profile[max(0,j-1)], profile[min(j+1,len(profile)-1)]
            u, v = right[0]-left[0], left[1]-right[1]
            if j == len(profile)-1 and closed:
                u, v = 0.0, 1.0
            ring = []
            for k in range(sides):
                a = k*pi*2/sides + phase
                xx, yy = cos(a), sin(a)
                if across:
                    point, normal = (x+at, y+radius*xx, z+radius*yy), (v, u*xx, u*yy)
                else:
                    point, normal = (x+radius*xx, y+radius*yy, z+at), (u*xx, u*yy, v)
                ring.append(self.smooth(point, normal, finish, ao))
            if prev:
                self.join(prev, ring)
            prev = ring
        if closed:
            self.cap(prev)

    def screw(self, x, y, z, r, finish=SALT, angle=0.0, large=False):
        """Dark socket, curled washer lip and flush slotted centre."""
        sides = 16 if large else 9
        self.turn(x,y,z,INK,[(-.055*r,1.3*r,.45),(.056*r,1.1*r,.62)],sides)
        self.turn(x,y,z,finish,[(0,r,.69),(.24*r,r*.97,1.12),(.39*r,r*.73,1.18),
                                (.415*r,r*.39,1)],sides)
        if large:
            self.plate(x,y,z+.416*r,r*1.32,r*.21,r*.037,INK,turn=angle,rear=False)

    def bearing(self, x, y, z, r, finish, size=24):
        self.turn(x,y,z,finish,[(at*r,rad*r,ao) for at,rad,ao in (
            (-.18,1.0,.43), (.07,1.0,.91), (.139,.965,1.2), (.159,.93,1.13),
            (.16,.79,.96), (.13,.756,.72),(.029,.74,.52))],size,closed=False)


def coach_side():
    """Symmetrical leather grabs, jointed handrail and six mechanical locks."""
    m = Foundry()
    # Outboard plane of the inherited RailL and RailR is at 1.300 metres.
    # Leave the moving express signal at -.228 .. -.185 clear end to end.
    m.pad(.032,-.076,1.303,4.191,.209,.037,INK,.026,.008,2)
    for i in range(6):
        x = (i-2.5)*.686 + .031
        m.pad(x,-.075,1.321,.679,.182,.025,BRONZE,.029,.009,2,2)
        m.pad(x,-.076,1.337,.657,.159,.024,RED,.025,.009,3)
        m.pad(x,-.074,1.348,.525,.114,.008,HIDE,.023,.003,2,2,centre=.74)
        m.pad(x,-.074,1.353,.513,.10,.009,RED,.021,.004,2,2,centre=.91)
        for s in (-1,1):
            m.screw(x+s*.289,-.075,1.349,.019,BRONZE,.41*i+s*.63,True)
        # Pair of planished strips along the die-stamped panel.
        for level in (-.109,-.04):
            m.plate(x,level,1.358,.468,.004,.003,BRONZE,.0008,rear=False,ao=.81)
    # Continuous polished tube stops under the end collars. Pairs of brass
    # slip rings lock the segments to the supports.
    m.turn(0,.05,1.301,IRON,[(-2.023,.048,.67),(-1.974,.054,.96),(2.028,.054,.96),
                              (2.055,.048,.72)],20,across=True,closed=False)
    for dx in (-1.754,-1.028,-.338,.348,1.045,1.73):
        m.pad(dx,.012,1.304,.097,.147,.092,IRON,.024,.018,2,2)
        m.turn(dx,.05,1.301,BRONZE,[(-.049,.052,.7),(-.038,.069,1.16),
               (-.028,.071,1.0),(.028,.071,1.),(.038,.069,1.16),(.049,.052,.67)],
               18,across=True,closed=False)
        m.turn(dx,.05,1.301,GILT,[(-.012,.071,.82),(-.008,.074,1.09),
               (.008,.074,1.09),(.012,.071,.85)],16,across=True,closed=False)
    for x in (-2.016,2.066):
        m.pad(x,-.050,1.308,.103,.252,.128,TEAL,.039,.017)
        m.pad(x,-.06,1.374,.064,.229,.022,BRONZE,.03,.007)
        m.screw(x,-.137,1.386,.0155,IRON,.54)
        m.screw(x,.017,1.386,.017,SALT,-.3)
    # Fine cast rims either side of the full-width moving signal lens.
    for y in (-.175, -.239):
        m.turn(.033,y,1.323,BRONZE,[(-2.054,.006,.52),(-1.972,.008,1.09),
               (1.972,.008,1.09),(2.054,.006,.73)],12,across=True,closed=False)
    # Cushion below the lamp. All hardware stays short of the end steps.
    m.pad(0,-.446,1.344,3.409,.367,.047,INK,.117,.016,4)
    m.pad(0,-.446,1.372,3.35,.346,.036,TEAL,.108,.014,5)
    for s in (-1,1):
        x = s*.7315
        m.pad(x,-.437,1.387,1.261,.248,.028,BRONZE,.056,.011,3)
        m.pad(x,-.437,1.412,1.242,.229,.028,INK,.063,.011,3)
        m.pad(x,-.436,1.424,1.183,.183,.021,IRON,.056,.008,3)
        for idx in range(9):
            m.plate(x+(idx-4)*.106,-.437,1.437,.023,.128,.014,INK,.004,.007,
                    turn=.27*s,rear=False)
        # A recessed grab runs between the armoured roller bearings.
        m.turn(x,-.434,1.459,GLAZE,[(-.625,.036,.45),(-.574,.037,.85),
               (.574,.037,.85),(.625,.036,.45)],16,True,False)
        m.turn(x,-.434,1.459,HIDE,[(-.487,.039,.75),(-.472,.049,.9),
               (.472,.049,.9),(.487,.039,.75)],16,True,False)
        for j in range(-5,6):
            m.turn(x+j*.078,-.434,1.459,BRONZE,[(-.006,.048,.76),
                   (-.002,.051,1.07),(.006,.049,.7)],12,True,False)
        for sign in (-1,1):
            for dx in (.483,.56):
                m.turn(x+sign*dx,-.434,1.459,GILT if dx>.5 else SALT,[
                       (-.018,.037,.66),(-.012,.055,1.12),(.012,.055,1.08),
                       (.018,.037,.66)],16,True,False)
        for j in range(3):
            m.screw(x+(j-1)*.484,-.592,1.39,.0098,BRONZE,large=False)
    for i,x in enumerate((-1.463,0,1.463)):
        m.pad(x,-.433,1.408,.246,.328,.067,BRONZE,.066,.028,4)
        m.pad(x,-.433,1.451,.211,.308,.069,TEAL,.056,.023,4)
        m.bearing(x,-.432,1.488,.092,SALT,24)
        m.turn(x,-.432,1.488,INK,[(0,.067,.45),(.006,.067,.85)],24)
        m.bearing(x,-.432,1.495,.059,GILT,20)
        m.screw(x,-.432,1.499,.029,BRONZE,-.82+.23*i,True)
        for y in (-.548,-.317):
            m.screw(x,y,1.486,.0125,GILT,2.13*x+y,True)
    return m


def colonnade():
    """Five glazed bays behind the south buffer, dressed toward the yard."""
    m, panes = Foundry(), Mesh()
    for station in range(-2, 3):
        x = 6 * station
        m.mount((x,0,0))
        # Bell-shaped fanlight, split cast rail and fan spokes. Leave the
        # middle of each window open to the several rooms behind the glass.
        spring, span, rise = 3.17, 2.245, 1.88
        arch = [(x-span,.923,.06), (x+span,.923,.06)]
        arch += [(x+span*cos(j*pi/24),spring+rise*sin(j*pi/24),.06) for j in range(25)]
        panes.face(arch, station + 2)
        for w,h,z,width,depth,coat,lip in (
            (2.379,2.04,.139,.355,.224,INK,IRON),
            (2.395,2.05,.195,.208,.142,TEAL,TEAL),
            (2.497,2.144,.234,.058,.087,BRONZE,SALT),
            (2.289,1.943,.242,.057,.061,IRON,GILT),
            (2.2,1.846,.15,.065,.16,IRON,SALT),
        ):
            m.arc(0,spring,z,w,h,0,180,width,depth,coat,lip,steps=24,rear=False)
            for s in (-1,1):
                m.plate(w*s,(spring+.899)/2,z,width,spring-.895,depth,coat,
                        min(width*.19,.045),rim=lip,rear=False)
        for slot in (-4,-3,-2,-1,1,2,3,4):
            a = slot * pi/10
            small = abs(slot)%2 == 1
            m.trace([(sin(a)*.61,spring+cos(a)*.503),
                     (sin(a)*2.191,spring+cos(a)*1.846)],.114,
                    .034 if small else .081,.104,INK,BRONZE if small else IRON,False)
        m.arc(0,spring,.145,1.506,1.262,0,180,.05,.115,INK,BRONZE,18,False)
        m.arc(0,spring,.162,.645,.539,0,180,.105,.165,TEAL,GILT,14,False)
        m.plate(0,spring,.145,4.50,.162,.193,IRON,.031,rim=TEAL,rear=False)
        m.plate(0,spring+.013,.245,4.59,.032,.043,BRONZE,.008,rim=GILT,rear=False)
        # The radial mullions meet the middle transom and turn into bronze
        # window sashes. Break their rhythm with shallow opening vents.
        for j in range(-3,4):
            w = .056 if j%2 else .117
            m.plate(.547*j,2.013,.131,w,2.142,.144,INK,.011,rim=IRON,rear=False)
            if not j%2:
                m.plate(.547*j,2.007,.205,.044,2.153,.048,TEAL,.015,rim=BRONZE,rear=False)
                for k in (.985,2.735,3.013):
                    m.plate(.547*j,k,.199,.163,.073,.093,IRON,.018,rim=BRONZE,rear=False)
        for h in (1.387,2.652):
            m.plate(0,h,.109,4.419,.046,.092,IRON,.014,rear=False)
        # Embossed pediment and slotted postal seal.
        m.pad(0,3.217,.204,.575,.683,.208,TEAL,.221,.039,3,2,turn=.785)
        m.bearing(0,3.216,.321,.235,BRONZE,22)
        m.turn(0,3.216,.315,INK,[(0,.18,.56),(.037,.18,.96)],20)
        m.plate(0,3.218,.356,.231,.149,.025,BRONZE,.012,.022,rim=GILT,rear=False)
        m.trace([(-.103,3.273),(0,3.201),(.103,3.273)],.37,.023,.016,INK,rear=False)
        m.plate(0,5.299,.24,.407,.448,.315,IRON,.054,.087,rim=BRONZE,rear=False)
        m.plate(0,5.299,.414,.196,.284,.057,TEAL,.013,.035,rim=GILT,rear=False)
        for j in (-3,-2,-1,1,2,3):
            a=j*pi/9
            m.plate(sin(a)*2.42, spring+cos(a)*2.07,.314,.138,.328,.095,IRON,
                    .016,.042,turn=-a,rim=BRONZE,rear=False)
        # Plinth under the shutters, drip lip and recessed panel ribs.
        m.plate(0,.472,.068,5.46,.923,.15,INK,.027,rear=False)
        for j in (-1,0,1):
            m.plate(j*1.651,.49,.156,1.61,.657,.076,TEAL,.031,.113,rim=BRONZE,rear=False)
            m.plate(j*1.651,.492,.185,1.47,.512,.034,IRON,.016,.104,rim=INK,rear=False)
            for ribs in (-1,1):
                m.plate(j*1.651+ribs*.579,.492,.205,.078,.438,.038,INK,.011,
                        turn=ribs*-.36,rim=BRONZE,rear=False)
        for y,depth,width,coat in ((.13,.225,.13,IRON),(.906,.243,.157,TEAL),
                                   (.934,.251,.042,BRONZE)):
            m.plate(0,y,depth/2,5.43,width,depth,coat,width*.24,rim=SALT,rear=False)
        m.plate(0,5.73,.172,5.99,.319,.379,INK,.046,rim=TEAL,rear=False)
        for y,coat in ((5.55,BRONZE),(5.929,IRON)):
            m.plate(0,y,.288,5.998,.153,.381,coat,.026,rim=SALT,rear=False)
        for side in (-1,1):
            for j in range(7):
                m.plate(side*(1.154+j*.248),5.71,.375,.144,.2,.061,TEAL,.016,
                        turn=side*.33,rim=BRONZE,rear=False)

    # Draw the structural piers once, in the joints between windows. Their
    # bases never project over the playable platform by more than .28 m.
    for i in range(6):
        m.mount((i*6-15,0,0))
        m.plate(0,2.845,.078,.834,5.674,.22,INK,.044,.071,rim=IRON,rear=False)
        m.plate(0,2.781,.179,.633,5.476,.123,TEAL,.042,.093,rim=BRONZE,rear=False)
        m.plate(0,2.796,.234,.371,5.222,.046,IRON,.021,.121,rim=INK,rear=False)
        for side in (-1,1):
            m.plate(side*.258,2.868,.236,.072,5.266,.076,BRONZE,.023,rim=SALT,rear=False)
            m.trace([(side*.27,3.505),(side*.429,4.476),(side*.963,5.198),
                     (side*1.294,5.441)],.175,.111,.182,IRON,BRONZE,False)
        for k, (y,width,h,z) in enumerate(((.244,.928,.327,.241),(.837,.814,.191,.271),
                 (2.916,.879,.21,.359),(4.79,.864,.145,.444),(5.423,1.304,.218,.521),
                 (5.719,1.535,.379,.66),(5.95,1.749,.075,.746))):
            m.plate(0,y,z*.51,width,h,z,TEAL if k%2 else BRONZE,min(h*.24,.043),
                    .062,rim=IRON if k%2 else SALT,rear=False)
        # Real pendant light boxes, facing out over the stone apron.
        m.pad(0,3.896,.328,.53,1.469,.329,BRONZE,.159,.037,2,2)
        m.pad(0,3.906,.487,.408,1.349,.146,INK,.165,.041,2,2)
        m.pad(0,3.923,.554,.251,1.148,.132,AMBER if i%2 else MINT,.108,.059)
        for y in (3.442,3.648,4.193,4.411):
            m.plate(0,y,.607,.376,.048,.099,IRON,.011,rim=BRONZE,rear=False)
    return m, panes


def buffer_stop():
    """Double stops on the existing 2.8 x 1.2 m block behind the cart."""
    m = Foundry()
    m.plate(0,.594,.021,2.79,1.16,.081,INK,.031,.131,rear=False)
    m.plate(0,.676,.078,2.728,.872,.088,TEAL,.041,.103,rim=BRONZE,rear=False)
    m.plate(0,.613,.118,2.621,.615,.041,IRON,.015,.043,rim=SALT,rear=False)
    m.plate(0,.612,.144,2.515,.523,.024,INK,.011,.049,rear=False)
    for j in range(-5,6):
        m.plate(.191*j,.61,.158,.093,.429,.013,HIDE if j%3 else BRONZE,.005,.014,
                turn=.369,rear=False)
    for s in (-1,1):
        m.pad(.864*s,.621,.167,.763,.968,.109,BRONZE,.143,.028)
        m.pad(.864*s,.621,.209,.694,.919,.136,TEAL,.128,.029)
        m.bearing(.864*s,.62,.287,.316,IRON,24)
        m.turn(.864*s,.62,.295,INK,[(0,.205,.76),(.058,.22,.95),(.092,.186,1)],18)
        m.turn(.864*s,.62,.349,IRON,[(.004,.187,.68),(.028,.246,.82),(.058,.247,1.13),
                                      (.069,.225,.95)],24)
        for dx in (-1,1):
            for dy in (-1,1):
                m.screw(.864*s+dx*.225,.623+dy*.321,.277,.032,BRONZE,large=True)
        m.plate(1.288*s,.625,.056,.098,1.054,.246,BRONZE,.042,.034,rim=SALT,rear=False)
    return m


def check_fit(meshes):
    """Keep all wall fasteners out of the usable aisle and signal lane."""
    limits = {'MailCoach': 17500, 'PostOffice': 21200, 'SortingGlass': 155,
              'MailBuffer': 3800}
    for name, part in meshes.items():
        if len(part.indices) > limits[name]*3:
            raise ValueError('Excess geometry at '+name)
        for i in range(0,len(part.indices),3):
            tri = [part.points[j] for j in part.indices[i:i+3]]
            # A valid winding gives nonzero area even at a rounded corner.
            unit(cross(sub(tri[2],tri[0]),sub(tri[1],tri[0])))
            if name == 'MailCoach':
                xs, ys, zs = zip(*tri)
                if min(ys) < -.185 and max(ys) > -.228 and max(zs) >= 1.31:
                    raise ValueError('Moving side signal obstructed')
        for x, y, z in part.points:
            if name == 'MailCoach':
                if not (-2.07 <= x < 2.13 and -.635 < y < .131 and 1.22 < z < 1.52):
                    raise ValueError('Overhanging grab or rolled edge')
            if name in ('PostOffice','SortingGlass'):
                if z > (.284 if y < 2.24 else .756) or y < 0 or abs(x) > 16.36:
                    raise ValueError('South pier outside the wall envelope')
            if name == 'MailBuffer' and (abs(x) > 1.4 or not (0 < y < 1.2) or z > .42):
                raise ValueError('Buffers must fit the underlying block')


def bake(check=False):
    hall, glass = colonnade()
    meshes = {'MailCoach':coach_side(), 'PostOffice':hall, 'SortingGlass':glass,
              'MailBuffer':buffer_stop()}
    check_fit(meshes)
    for name, part in meshes.items():
        artifact=ROOT/(name+'.tres')
        data=part.text().encode('ascii')
        if check:
            if not artifact.is_file() or artifact.read_bytes()!=data:
                raise ValueError('Rebake '+name)
        elif not artifact.is_file() or artifact.read_bytes()!=data:
            artifact.write_bytes(data)
        print(f'{name} vertices={len(part.points)} triangles={len(part.indices)//3} bytes={len(data)}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    bake(parser.parse_args().check)
    print('MAIL_COACH_BAKE_RESULT checks=4 failures=0')

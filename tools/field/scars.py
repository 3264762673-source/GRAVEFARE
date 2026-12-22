"""Bake marks on the surveyed flat receivers, one draw per chapter.

Run after editing the field ruin scenes. Placement of the low rubble is
read back from those scenes so its short contact shadow always follows it.
This never changes live-hit marks, character contacts or any collision.
    python3 -B tools/field/scars.py [--check]
"""
from __future__ import annotations

import argparse
from math import cos, pi, sin
from random import Random
import re
import struct

if __package__:
    from .breakage import Mesh, OUTPUT
else:
    from breakage import Mesh, OUTPUT

# Each tuple is x, ground height, z, width, length and yaw. Tyre pairs
# are only appropriate in the transport lanes.
OIL = {
    "Concourse": [(19.6,0,37.18,3.1,4.9,-.17), (24.81,0,36.1,2.9,4.06,.74),
                  (9.9,0,40.68,3.62,2.45,.41), (38.37,0,32.18,4.4,3.12,-.28),
                  (24.31,0,27.85,3.41,1.26,.05), (34.39,0,15.11,3.16,4.09,.72)],
    "Records": [(-4.81,0,20.26,4.46,6.68,-.33),(-2.1,0,25.71,3.05,3.3,.42),
                (3.56,0,15.84,3.61,4.3,.21),(7.17,-5,2.3,5.7,4.88,-.71)],
    "Viaduct": [(-4.39,4,23.91,5.27,4.01,.47), (-17.11,4,8.79,4.83,6.25,-.1),
                (-5.33,0,15.01,4.41,7.23,-.17), (11.82,0,12.31,6,5.15,.24),
                (18.97,0,-15,5.3,7.2,.35),(8.32,0,-17.19,7.09,4.48,-.7)],
    "Boiler": [(18.7,2,45.42,3.4,2.16,-.4), (23.1,0,34.5,4.2,6.41,.8),
               (13.73,0,38.3,4.2,7.8,1.3), (27.55,0,33.3,5.1,4.2,-.61),
               (-4.31,0,26.8,3.3,5.91,.18), (5.7,0,4.52,5,2.2,-.33),
               (35.3,5,31.3,4.67,5.1,.2), (11.9,0,17.05,6.9,4.6,-.8)],
    "Dispatch": [(-14.1,0,58.26,5.55,3.14,.91), (-4.86,0,56.79,6.72,3.77,-.8),
                 (-11.89,0,42.1,3.1,8.6,.41), (-1.6,0,69.39,4.5,2.78,-.64),
                 (9.35,0,49.3,5,6.1,.3), (20.17,0,4.14,6.9,8.7,-.18),
                 (2.92,0,-12.09,3.6,6.4,-.47), (-5.14,0,-40.1,7.3,4.2,.4)],
}
SKIDS = {
    "Viaduct": [(10,0,7,2.9,17,.08),(-6.86,0,-4.21,2.65,12.54,.28)],
    "Dispatch": [(-8.64,0,62.91,3.2,15.44,.33),(-5.71,0,67.13,2.53,11.8,.4),
                 (-10.65,0,41,3.2,16.73,-.026),(4.15,0,65,2.71,13.6,-.19),
                 (16.1,0,20.7,3.32,22.4,-.51),(-4.83,0,-31.9,3.6,17.14,.09)]
}
# Centre, yaw, grouping width and height of old bursts on vertical faces.
BURSTS = {
    "Concourse": [
                  ((14.991,.62,31.42),-pi/2,2.24,.44)],
    "Records": [((-2.76,1.38,13.013),0,1.06,1.9),((6.31,2.22,26.989),pi,.61,1.11)],
    "Viaduct": [((-21.384,5.61,13.74),pi/2,3.77,1.35),
                ((-13.988,1.69,17.66),pi/2,3.24,1.4),((11.28,1.65,14),-pi/2,1.25,1.9)],
    "Boiler": [((.014,1.58,43.8),pi/2,2.7,1.2), ((.014,1.17,34.84),pi/2,2.7,.9),
               ((-5.987,1.54,23),pi/2,3.15,1.4), ((39.987,6.35,33.09),-pi/2,3.2,1.7),
               ((19.3,2.95,49.988),pi,2.6,1.2)],
    "Dispatch": [((-15.982,1.74,49),pi/2,3.71,1.98), ((-15.982,1.28,35.3),pi/2,2.72,1.83),
                 ((-5.018,1.48,53),-pi/2,2.41,1.2), ((-4.683,1.27,43.66),pi/2,3.1,1.82),
                 ((-13.96,1.76,56.318),0,2.96,2.02), ((-9.53,1.81,-43.982),0,4.9,2.73)]
}
FIRE = {
    "Concourse": [((18.015,2.36,37.51),pi/2,2.93,4.7), ((18.015,2.52,43.53),pi/2,2.87,4.92),
                  ((22.49,2.4,36.064),0,2.91,4.71)],
    "Viaduct": [((-21.389,6.29,11.41),pi/2,5.27,4.42),((-13.989,1.77,5.31),pi/2,6.53,3.48)],
    "Boiler": [((.011,2.65,34.6),pi/2,5.61,5.3), ((-5.989,1.75,27.67),pi/2,4.6,3.5),
               ((39.99,8.28,22),-pi/2,5.68,6.5)],
    "Dispatch": [((-15.99,2.3,44.91),pi/2,5.4,4.6), ((-4.689,2.26,44.02),pi/2,5.75,4.52),
                 ((-13.92,2.31,56.311),0,4.1,4.6), ((-7.91,2.95,-43.989),0,5.71,5.9)]
}


def rectangle(mesh, point, yaw, width, height, mode, vertical=False):
    mesh.mount(point, yaw, 0 if vertical else -pi / 2)
    uv = [(0,0), (1,0), (1,1), (0,1)]
    mesh.face([((u-.5)*width,(v-.5)*height,0) for u,v in uv],0)
    mesh.attributes[-32:] = b''.join(struct.pack('<ff', mode*2+u, v) for u,v in uv)


def read_positions(text):
    for block in text.split('[node ')[1:]:
        k = re.search(r'mesh = ExtResource\("(Spall|Skid|Offcuts|ServiceFloor)"\)', block)
        if not k:
            continue
        def vector(key, default):
            match = re.search(key + r' = Vector3\((.*?)\)', block)
            return tuple(map(float,match[1].split(','))) if match else default
        x,y,z = vector('position',(0,0,0))
        sx,_,sz = vector('scale',(1,1,1))
        _,a,_ = vector('rotation',(0,0,0))
        w,h,dz = {"Skid":(3.3,1.98,.46),"Spall":(4.39,1.81,.35),"Offcuts":(5.33,2.66,0),
                  "ServiceFloor":(5.89,3.08,.18)}[k[1]]
        yield x + dz*sz*sin(a), y, z + dz*sz*cos(a), w*sx, h*sz, a


def build(chapter):
    mesh = Mesh()
    rand = Random(711)
    for mode, records in [(2,SKIDS.get(chapter,())),(1,OIL[chapter]),
                          (0,read_positions((OUTPUT / (chapter+'.tscn')).read_text()))]:
        for x,y,z,w,h,a in records:
            rectangle(mesh,(x,y+.007,z),a,w,h,mode)
    for center,a,w,h in FIRE.get(chapter,()):
        rectangle(mesh,center,a,w,h,4,True)
    for (x,y,z),a,w,h in BURSTS.get(chapter,()):
        for i in range(rand.randrange(9,20)):
            u = rand.uniform(-.46,.46)
            v = rand.uniform(-.33,.31) + u*.21
            d = rand.uniform(.084,.27)
            rectangle(mesh,(x+u*w*cos(a),y+v*h,z-u*w*sin(a)),a,d,d*1.15,3,True)
    return mesh.text()


if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    for label in OIL:
        path = OUTPUT / (label+'Marks.tres')
        if args.check:
            assert path.read_text() == build(label), path
        else:
            path.write_text(build(label))

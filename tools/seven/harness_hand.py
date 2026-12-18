"""Author Seven's articulated left glove, forearm cut and matching bind.

Run with the path to Godot after harness.py. Centimetres in the performer's
bind space. The wrist attachment transforms the local hand in one place.
"""

import sys

import numpy as np

from harness import (
    OUT,
    ROOT,
    Casing,
    bridge,
    write_mesh,
    wheel,
    box,
    facet,
    STEEL,
    POLISHED,
    SEAL,
    INK,
    RED,
    BRASS,
    OXIDE,
)

WRIST = np.array([71.0, 136.0, 8.2])
LEATHER = ("202839", 0.72)
GRIP = ("39414b", 0.63)
RUBBER = ("151e2a", 0.80)
EDGE = ("4a657a", 0.42)

# MCP pivot, lengths from MCP to PIP to DIP to fingertip, and lateral radius.
DIGITS = {
    "Index": ((79.83, 137.75, 12.54), (4.18, 3.15, 2.85), 1.37),
    "Middle": ((80.22, 137.83, 9.48), (4.61, 3.43, 3.04), 1.46),
    "Ring": ((79.87, 137.55, 6.46), (4.25, 3.16, 2.75), 1.35),
    "Little": ((79.27, 137.03, 3.72), (3.67, 2.64, 2.37), 1.19),
    "Thumb": ((74.17, 134.38, 13.09), (2.92, 2.91, 2.48), 1.57),
}


class Glove:
    def __init__(self):
        self.parts = []
        self.joints = [("Palm", -1, WRIST)]
        for name, (pivot, lengths, _) in DIGITS.items():
            parent = 0
            x, y, z = pivot
            for i, length in enumerate(lengths):
                self.joints.append((name + str(i + 1), parent, np.array([x, y, z])))
                parent = len(self.joints) - 1
                x += length

    def rig(self, wrist):
        def fmt(a):
            return ", ".join(f"{x:.9g}" for x in np.ravel(a))

        def transform(basis, position):
            return f"Transform3D({fmt(basis)}, {fmt(position)})"

        # Godot text resources write the basis by rows, the dump uses columns.
        attach = transform(wrist[:3].T, wrist[3])
        scene = [
            """[gd_scene format=3]

[ext_resource type="ArrayMesh" path="res://assets/models/Spanwatch/Glove.res" id="1_liner"]
[ext_resource type="Shader" path="res://game/seven/harness/livery.gdshader" id="2_coat"]

[sub_resource type="ShaderMaterial" id="Livery"]
shader = ExtResource("2_coat")

[sub_resource type="Skin" id="FingerBind"]""",
            f"bind_count = {len(self.joints)}",
        ]
        for i, (name, _, point) in enumerate(self.joints):
            scene.extend(
                [
                    f'bind/{i}/name = &"{name}"',
                    f"bind/{i}/bone = {i}",
                    f"bind/{i}/pose = {transform(np.eye(3), WRIST - point)}",
                ]
            )
        scene.extend(["", '[node name="Fingers" type="Skeleton3D"]', f"transform = {attach}"])
        for i, (name, parent, point) in enumerate(self.joints):
            local = point - (self.joints[parent][2] if parent >= 0 else WRIST)
            scene.extend(
                [
                    f'bones/{i}/name = "{name}"',
                    f"bones/{i}/parent = {parent}",
                    f"bones/{i}/rest = {transform(np.eye(3), local)}",
                    f"bones/{i}/enabled = true",
                    f"bones/{i}/position = Vector3({fmt(local)})",
                    f"bones/{i}/rotation = Quaternion(0, 0, 0, 1)",
                    f"bones/{i}/scale = Vector3(1, 1, 1)",
                ]
            )
        scene.append("""
[node name="Glove" type="MeshInstance3D" parent="."]
cast_shadow = 0
gi_mode = 0
material_override = SubResource("Livery")
mesh = ExtResource("1_liner")
skin = SubResource("FingerBind")
skeleton = NodePath("..")
""")
        (ROOT / "game/seven/harness/HandRig.tscn").write_text("\n".join(scene))


class Part(Casing):
    """Use one bone on metal, and blended influences over rubber flexures."""

    def __init__(self, hand, joint=0, center=(0, 0, 0), frame=np.eye(3), *, curve=(0, 0), flex=False):
        super().__init__(hand, hand.joints[joint][0], center, *frame)
        self.joint = joint
        self.curve = curve
        self.flex = flex

    def _place(self, points):
        return super()._place(points) - WRIST

    def _fit(self, xy):
        samples = np.zeros((len(xy), len(self.body.joints) + 1))
        samples[:, 0] = -np.sum(xy**2 * self.curve, axis=1)
        if self.flex:
            samples[:, 1] = 1
            for i in range(self.joint, self.joint + 3):
                _, parent, pivot = self.body.joints[i]
                t = np.clip((xy[:, 0] - pivot[0]) / 1.8 + 0.5, 0, 1)
                influence = t * t * (3 - 2 * t)
                samples[:, parent + 1] -= influence
                samples[:, i + 1] += influence
        else:
            samples[:, self.joint + 1] = 1
        return samples

    def tube(self, sections, segments=16):
        # A superelliptic loft keeps a broad grip and rounded flanks.
        theta = np.arange(segments) * 2 * np.pi / segments
        yz = np.column_stack((np.cos(theta), np.sin(theta)))
        prev = None
        for x, y, z, depth, width, squareness, material in sections:
            profile = np.sign(yz) * np.abs(yz) ** squareness
            ring = profile * [depth, width] + [y, z]
            current = self._row(np.column_stack((np.full(segments, x), ring[:, 0])), ring[:, 1], material)
            if prev is None:
                cap = self._row([[x, y]], z, material)[0]
                self.index.extend(np.column_stack((current, np.roll(current, 1), np.full(segments, cap))))
            else:
                self._bridge(prev, current)
            prev = current
        cap = self._row([[x, y]], z, material)[0]
        self.index.extend(np.column_stack((prev, np.roll(prev, -1), np.full(segments, cap))))
        self.finish()


TOP = ((0, 0, -1), (-1, 0, 0), (0, 1, 0))
BASE = ((0, 0, 1), (-1, 0, 0), (0, -1, 0))


def palm(hand):
    Part(hand).tube(
        [
            (70.92, 136.25, 8.45, 2.88, 3.62, 0.93, INK),
            (71.15, 136.16, 8.39, 4.43, 5.67, 0.89, RUBBER),
            (71.35, 136.07, 8.31, 5.24, 6.55, 0.84, RUBBER),
            (71.69, 136.08, 8.31, 5.37, 6.66, 0.83, SEAL),
            (72.03, 136.03, 8.28, 5.33, 6.58, 0.81, LEATHER),
            (72.26, 136.00, 8.26, 5.16, 6.43, 0.80, RUBBER),
            (72.63, 135.99, 8.23, 5.27, 6.45, 0.77, STEEL),
            (73.09, 135.96, 8.20, 5.19, 6.37, 0.75, SEAL),
            (73.44, 135.96, 8.21, 4.87, 6.18, 0.73, LEATHER),
            (74.53, 136.02, 8.24, 4.73, 6.04, 0.73, LEATHER),
            (75.78, 136.18, 8.34, 4.69, 6.04, 0.76, SEAL),
            (77.37, 136.69, 8.13, 4.03, 6.24, 0.70, LEATHER),
            (78.61, 136.91, 8.08, 3.63, 6.23, 0.68, LEATHER),
            (79.61, 137.19, 8.10, 3.12, 6.05, 0.74, SEAL),
            (80.02, 137.45, 8.09, 2.60, 5.86, 0.77, RUBBER),
            (80.57, 137.61, 8.01, 1.92, 5.48, 0.78, INK),
            (80.81, 137.62, 8.02, 1.61, 5.21, 0.77, RUBBER),
        ],
        20,
    )

    # A soft thenar mound carries the thumb's saddle under the rigid shell.
    Part(hand).tube(
        [
            (72.13, 134.15, 11.01, 0.94, 1.62, 0.96, LEATHER),
            (73.33, 134.18, 11.88, 2.15, 2.16, 0.89, SEAL),
            (74.51, 134.07, 12.19, 2.67, 2.46, 0.85, LEATHER),
            (75.62, 134.09, 12.29, 2.42, 2.31, 0.89, LEATHER),
            (76.45, 134.26, 12.11, 1.75, 1.94, 0.95, RUBBER),
            (77.11, 134.59, 11.85, 0.73, 0.84, 0.95, INK),
        ],
        14,
    )

    # Three enamel tongues echo the fixed glove's original livery.
    hood = Part(hand, center=(76.67, 140.86, 8.18), frame=TOP, curve=(0.039, 0.014))
    hood.relief(
        [
            (-5.77, 2.29),
            (-4.48, 3.72),
            (4.53, 3.72),
            (5.7, 2.27),
            (5.85, -2.67),
            (2.04, -5.12),
            (-2.13, -5.12),
            (-5.85, -2.68),
        ],
        0.27,
        STEEL,
        edge=EDGE,
        foot=-1.51,
        lip=0.29,
    )
    hood.relief(
        [
            (-4.94, 2.29),
            (-3.98, 3.31),
            (3.81, 3.31),
            (4.79, 2.46),
            (4.88, -2.62),
            (1.73, -4.55),
            (-1.81, -4.55),
            (-4.89, -2.64),
        ],
        0.85,
        SEAL,
        edge=BRASS,
        foot=0.02,
        lip=0.22,
    )
    for k in [-1, 0, 1]:
        x = 2.78 * k
        low = -3.76 if k == 0 else -2.62
        hood.relief(
            [(x - 1.18, 2.43), (x + 1.18, 2.43), (x + 1.13, low + 0.95), (x, low), (x - 1.13, low + 0.95)],
            1.24,
            STEEL if k else RED,
            edge=POLISHED if k else BRASS,
            foot=0.59,
            lip=0.18,
        )
        hood.relief(box(x, 1.58, 1.43, 0.32), 1.39, INK, edge=OXIDE, foot=1.07, lip=0.07)
    hood.finish()

    # A protective heel and separate pads leave the palm crease free to read.
    palm = Part(hand, center=(75.01, 131.43, 8.35), frame=BASE, curve=(0.074, 0.128))
    palm.relief(
        [(-4.07, 1.62), (0.36, 1.81), (0.1, 0.43), (-2.68, -2.38), (-4.31, -1.93)],
        0.47,
        GRIP,
        edge=SEAL,
        foot=-0.9,
        lip=0.25,
        step=1.45,
    )
    palm.relief(
        [(1.1, 1.82), (3.32, 1.17), (3.43, -1.73), (0.56, -2.31), (0.45, -0.39)],
        0.44,
        LEATHER,
        edge=SEAL,
        foot=-1.1,
        lip=0.23,
        step=1.45,
    )
    for n in range(3):
        palm.relief(
            facet((-3.54, 0.86 - 0.62 * n), (-2.04, 1.23 - 0.62 * n), 0.28),
            0.61,
            INK,
            edge=LEATHER,
            foot=0.22,
            lip=0.066,
        )
    palm.finish()


def digit(hand, name, first):
    pivot, lengths, width = DIGITS[name]
    x, y, z = pivot
    deep = width * 1.11
    sections = []
    for i, length in enumerate(lengths):
        # The continuous inner glove bends over the knuckles. Hard plates ride
        # one phalanx at a time so they retain their forged edges on closing.
        if i == 0:
            sections.extend(
                [
                    (x - 1.62, y, z, deep * 0.79, width * 0.78, 0.93, INK),
                    (x - 0.69, y, z, deep * 0.99, width * 0.94, 0.77, RUBBER),
                ]
            )
        sections.extend(
            [
                (x, y, z, deep * 1.02, width, 0.83, SEAL),
                (x + 0.45, y, z, deep * 0.96, width * 0.97, 0.79, RUBBER),
                (x + length * 0.45, y, z, deep * 0.89, width * 0.96, 0.76, LEATHER),
                (x + length * 0.72, y, z, deep * 0.91, width * 0.94, 0.80, SEAL),
                (x + length - 0.34, y, z, deep * 0.93, width * 0.96, 0.87, RUBBER),
            ]
        )
        center = x + length * 0.5
        cap = Part(hand, first + i, (center, y + deep * 0.91, z), TOP, curve=(0.152, 0.04))
        size = width * 1.86
        cap.relief(
            box(0, 0.05, size, length - 0.12, 0.44),
            0.41,
            STEEL if i == 0 else SEAL,
            edge=BRASS if i == 0 else POLISHED,
            wall=INK,
            foot=-0.76,
            lip=0.2,
            step=1.42,
        )
        if i == 0:
            cap.relief(
                box(0, -length * 0.23, size - 0.79, 0.39), 0.56, INK, edge=OXIDE, foot=0.29, lip=0.08
            )
        cap.finish()

        pad = Part(hand, first + i, (center, y - deep * 0.87, z), BASE, curve=(0.17, 0.045))
        pad.relief(
            box(0, -0.08, size * 0.82, length * 0.74, 0.36),
            0.29,
            GRIP if i != 1 else LEATHER,
            edge=SEAL,
            foot=-0.55,
            lip=0.145,
            step=1.65,
        )
        if i == 2:
            for n in [-1, 1]:
                pad.relief(
                    box(0, n * 0.29 - 0.12, width, 0.21), 0.38, RUBBER, edge=LEATHER, foot=0.09, lip=0.055
                )
        pad.finish()
        if i == 1 and name in ["Index", "Little", "Thumb"]:
            k = -1 if name == "Little" else 1
            side = Part(hand, first + i, (x + 0.37, y, z + width * k), ((1, 0, 0), (0, 1, 0), (0, 0, k)))
            side.relief(wheel(0, 0, 0.86, 10), 0.11, SEAL, edge=BRASS, foot=-0.61, lip=0.13)
            side.relief(wheel(0, 0, 0.47, 6), 0.26, STEEL, edge=POLISHED, foot=0.02, lip=0.11)
            side.finish()
        x += length
        width *= 0.975
        deep *= 0.96
    sections.extend(
        [
            (x, y, z, deep * 0.83, width * 0.82, 0.89, LEATHER),
            (x + 0.42, y, z, deep * 0.64, width * 0.61, 0.95, SEAL),
            (x + 0.64, y, z, deep * 0.34, width * 0.32, 1, LEATHER),
        ]
    )
    Part(hand, first, flex=True).tube(sections, 12)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Pass the path to the Godot executable")
    OUT.mkdir(parents=True, exist_ok=True)
    hand = Glove()
    palm(hand)
    for i, name in enumerate(DIGITS):
        digit(hand, name, 1 + 3 * i)
    write_mesh(hand.parts, OUT / "hand.bin", scale=1)
    bridge(True, hand=True)
    hand.rig(np.fromfile(OUT / "wrist.bin", "<f4").reshape(4, 3))

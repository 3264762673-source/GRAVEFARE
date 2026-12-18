"""Check the replacement glove across the six takes, including the seated pose.

Use hand.bin from harness_hand_check.gd. Requires NumPy. This is a sampled
triangle check rather than a runtime collision shape or simulation.
"""

from pathlib import Path
import sys
import numpy as np

from harness_contacts import Skin, integer, intersections


def read_name(file):
    return file.read(integer(file)).decode()


def transforms(file, count):
    return np.fromfile(file, "<f4", count * 12).reshape(count, 4, 3)


def posed(skin, matrices):
    p = np.column_stack((skin.rest, np.ones(len(skin.rest))))
    return np.einsum("ik,ikpq,ip->iq", skin.weights, matrices[skin.bones], p)


class Take:
    def __init__(self, file):
        self.count = integer(file)
        self.main = integer(file)
        self.digits = integer(file)
        fittings = integer(file)
        self.parts = {read_name(file): Skin(file) for _ in range(4 + fittings)}
        self.body, self.hand, self.trim, self.collar = list(self.parts.values())[:4]
        self.mounts = list(self.parts.items())[4:]
        # Distinguish the intended joins at the cuff and each finger base.
        self.suit = self.body.faces[(self.body.rest[self.body.faces, 0] < 0.545).all(axis=1)]
        self.armor = self.trim.faces[(self.trim.rest[self.trim.faces, 0] < 0.70).all(axis=1)]
        self.gasket = self.trim.faces[-42:]
        bones = np.take_along_axis(self.hand.bones, self.hand.weights.argmax(axis=1)[:, None], axis=1)[:, 0]
        groups = (bones + 2) // 3
        self.links = []
        self.ends = []
        for i in range(6):
            member = groups == i
            self.links.append(self.hand.faces[member[self.hand.faces].all(axis=1)])
            distal = member & (((bones - 1) % 3) > 0)
            self.ends.append(self.hand.faces[distal[self.hand.faces].all(axis=1)])

    def frames(self, file):
        for _ in range(self.count):
            name = read_name(file)
            body = transforms(file, self.main)
            glove = transforms(file, self.digits)
            rigid = transforms(file, len(self.mounts))
            yield name, body, glove, rigid

    def check(self, body, glove, rigid):
        h = posed(self.hand, glove)
        b = posed(self.body, body)
        t = posed(self.trim, body)
        c = posed(self.collar, body)
        all_faces = h[self.hand.faces]
        hits = {}
        if not intersections(h[self.links[0]], t[self.gasket]):
            hits["open_cuff"] = 1
        hits["suit"] = intersections(all_faces, b[self.suit])
        hits["armor"] = intersections(all_faces, t[self.armor])
        hits["collar"] = intersections(all_faces, c[self.collar.faces])
        for (path, mount), pose in zip(self.mounts, rigid):
            hits[path] = intersections(all_faces, posed(mount, pose[None])[mount.faces])
        for i in range(1, 6):
            hits[f"palm_{i}"] = intersections(h[self.ends[i]], h[self.links[0]])
            for j in range(i + 1, 6):
                hits[f"digits_{i}_{j}"] = intersections(h[self.links[i]], h[self.links[j]])
        return {key: count for key, count in hits.items() if count}


def run(file):
    take = Take(file)
    seen = set()
    errors = 0
    for label, arms, glove, mounts in take.frames(file):
        if label in seen or not np.isfinite(glove).all():
            raise ValueError(f"Bad hand sample {label}")
        seen.add(label)
        hits = take.check(arms, glove, mounts)
        if hits:
            print("HAND_CROSSING", label, hits)
            errors += 1
    if not seen or file.read(1):
        raise ValueError("Invalid glove capture")
    print(f"HAND_CONTACT_RESULT poses={len(seen)} failures={errors}")
    return 1 if errors else 0


if __name__ == "__main__":
    with Path(sys.argv[1]).open("rb") as stream:
        raise SystemExit(run(stream))

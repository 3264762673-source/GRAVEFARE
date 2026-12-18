"""Check the train fixture, English cab jaw tracks and two lighting states."""

import argparse
from collections import Counter
import math
from pathlib import Path
import re
import sys
import wave

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CAR = ROOT / "game/induction/last_train"


def require(ok, what):
    if not ok:
        raise ValueError(what)


def track(line, seconds, delay, resource):
    with wave.open(str(ROOT / f"audio/rail_english/{line}.wav"), "rb") as recording:
        require(recording.getnchannels() == 1 and recording.getsampwidth() == 2, line)
        rate = recording.getframerate()
        pcm = np.frombuffer(recording.readframes(recording.getnframes()), "<i2") / 32768.0
    raw = (resource / f"{line}.tres").read_text()
    keys = np.asarray(re.findall(r"Vector2\(([^,]+), ([^)]+)\)", raw), dtype=float)
    times = np.linspace(0, 1, math.ceil(seconds * 24) + 1)
    require(len(keys) == len(times) and np.allclose(keys[:, 0], times, atol=1e-7, rtol=0), line)
    # Independent 44 ms forward RMS and the opening / closing response in the baker.
    span = round(0.022 * rate)
    previous = 0.0
    reference = []
    for t in times:
        center = round((t * seconds - delay + 0.022) * rate)
        signal = pcm[max(0, center - span):max(0, center + span)]
        rms = np.sqrt(np.mean(signal ** 2)) if signal.size else 0.0
        gain = np.clip((20 * math.log10(max(rms, 1e-5)) + 35) / 23, 0, 1)
        target = gain ** 2 * (3 - 2 * gain)
        previous += (target - previous) * (0.86 if target > previous else 0.66)
        if previous < 0.025:
            previous = 0.0
        reference.append(previous)
    error = np.abs(keys[:, 1] - reference)
    print(line, len(keys), "keys, mean / peak absolute opening error", error.mean(), error.max())
    require(max(reference) > 0.5 and keys[0, 1] == keys[-1, 1] == 0, line + " rests")
    require(error.max() < 0.002, line + " English amplitude envelope")


def cab_clearance(train):
    """Sweep the shader pivots at 120 Hz, including both jaw endpoints."""
    train.verts.clear()
    train.indices.clear()
    train.cabin(train.box, train.face, train.bar, train.bridge)
    vertices = np.asarray(train.verts, dtype=np.float32)
    idx = np.asarray(train.indices).reshape(-1, 3)
    tags = vertices[:, 9]
    require(np.isfinite(vertices).all() and len(idx) <= 6500, "cab geometry budget")
    require((np.ptp(tags[idx], axis=1) == 0.0).all(), "mixed motion on a face")
    a, b, c = vertices[idx, :3].transpose(1, 0, 2)
    cross = np.cross(c - a, b - a)
    area = np.linalg.norm(cross, axis=1)
    require(area.min() > 1e-8, "collapsed cab triangle")
    require(((cross * vertices[idx[:, 0], 3:6]).sum(axis=1) / area).min() > 0.95,
            "reversed cab face")

    def points(tag):
        return np.unique(vertices[tags == tag, :3], axis=0).astype(float)

    def smooth(a, b, value):
        v = min(1.0, max(0.0, (value - a) / (b - a)))
        return v * v * (3.0 - 2.0 * v)

    def rotate(v, first, last, angle):
        cs, sn = math.cos(angle), math.sin(angle)
        x, y = v[:, first], v[:, last]
        v[:, first], v[:, last] = cs * x - sn * y, sn * x + cs * y

    glass, lip, hand = points(11.25), points(15), points(12)
    for half in (glass[:, 0] < 0.708, glass[:, 0] > 0.708):
        require(half.sum() >= 48 and np.ptp(glass[half, 2]) > 0.01, "convex goggles")
    opened = lip.copy()
    opened[:, 1] += 1.43 * np.minimum(0, opened[:, 1] - 3.097)
    opened[:, 2] += 0.005
    require(np.ptp(opened[:, 1]) > 1.8 * np.ptp(lip[:, 1]) > 0.01, "jaw opening")
    neck = np.array([0.71, 3.067, 0.156])
    elbow = np.array([0.509, 2.867, 0])
    head = np.vstack((points(11), glass, lip, opened)) - neck
    margins = np.full(3, np.inf)
    for t in np.linspace(0, 14.5, 1741):
        look = smooth(2.59, 3.33, t) - smooth(3.87, 4.67, t)
        up = smooth(6.84, 7.3, t) - smooth(7.44, 7.96, t)
        h = head.copy()
        rotate(h, 0, 2, 0.20 - 0.60 * look - 0.61 * up + 0.04 * math.sin(t * 3))
        rotate(h, 1, 2, 0.011 + 0.096 * look + 0.038 * math.cos(t * 6.35) - 0.18 * up)
        h += neck
        arm = hand - elbow
        raised = 1 - smooth(3.82, 4.44, t) + smooth(6.25, 6.94, t) - smooth(9.18, 9.91, t)
        rotate(arm, 0, 1, 1.092 * (1 - raised) + 0.012 * math.sin(t * 5.3) - 0.12 * raised)
        margins = np.minimum(margins, (0.383 - h[:, 2].max(), 0.383 - arm[:, 2].max(),
                                       3.391 - h[:, 1].max()))
    require((margins > [0.005, 0.020, 0.015]).all(), "cab clearance")
    print("cab", len(idx), "triangles, minimum head / hand / header mm", np.round(margins * 1000, 2))


def solid_geometry():
    sys.path.insert(0, str(ROOT / "tools/field"))
    import train_set as train

    from train_cab import surround

    cab_clearance(train)
    pieces = {
        "window surround": lambda: surround(0.694, train.bridge),
        "headlamp": lambda: train.lamp_housing(0, 0, 0, 0.225),
        "signal": lambda: train.lamp_housing(0, 0, 0, 0.204, channel=3),
        "buffer": lambda: train.buffer_block(0.98),
        "vent": lambda: train.pressing(0, 0, 0, 0.064, 0.243, 0.037, 0.022, 0.012, "112233", "553311"),
        "shield": lambda: train.badge(0.181, 2.014, 0.845),
        "left plate": lambda: train.skirt_plate(-1),
        "right plate": lambda: train.skirt_plate(1),
        "lead": lambda: train.wheel(-1.04, sides=26),
        "trailing": lambda: train.wheel(-2.44, sides=20),
    }
    for name, emit in pieces.items():
        train.verts.clear()
        train.indices.clear()
        emit()
        vertices = np.array(train.verts, np.float32)
        idx = np.array(train.indices).reshape(-1, 3)
        if name in ("lead", "trailing"):
            axle = -1.04 if name == "lead" else -2.44
            require(train.axle is None and (vertices[:, 9] == 10).all(), name + " rotation tag")
            require(np.allclose(vertices[:, 10], axle), name + " axle")
            # Only the camera-facing wheels use the close-up profile.
            idx = idx[vertices[idx[:, 0], 0] > 0]
            radius = np.hypot(vertices[idx, 1] - 0.705, vertices[idx, 2] - axle)
            require(abs(radius.max() - 0.605) < 1e-6, name + " rolling radius")
            require(1100 < len(idx) < 1600, name + " triangle budget")
        triangles = vertices[idx, :3]
        normals = vertices[idx[:, 0], 3:6]
        a, b, c = np.swapaxes(triangles, 0, 1)
        cross = np.cross(c - a, b - a)
        area = np.linalg.norm(cross, axis=1)
        require(np.isfinite(vertices).all() and area.min() > 1e-8, name + " collapsed face")
        require(((cross * normals).sum(axis=1) / area).min() > 0.999, name + " clockwise")
        # Weld positions only for the edge census. The paint and normals remain split.
        _, welded = np.unique(vertices[:, :3], axis=0, return_inverse=True)
        edges = Counter((a, b) for tri in welded.reshape(-1)[idx] for a, b in zip(tri, np.roll(tri, 1)))
        require(all(n == edges[b, a] == 1 for (a, b), n in edges.items()), name + " open edge")
        nz = np.abs(normals[:, 2])
        slopes = np.count_nonzero((nz > 0.08) & (nz < 0.98))
        require(slopes >= 8, name + " bevel")
        print(name, len(triangles), "triangles", slopes, "inclined", len(edges), "paired half-edges")
    return len(pieces)


def pictures(folder, baseline):
    cases = {
        "00_042": [(440, 82), (384, 216), (509, 212), (616, 116), (620, 165)],
        "09_016": [(431, 72), (378, 219), (505, 211), (626, 82), (630, 147)],
    }

    def verify(path):
        options = (path / "options").read_text().split()
        require(options[options.index("--resolution") + 1] == "844x390" and
                options[options.index("--fixed-fps") + 1] == "60", "driver settings")
        log = (path / "log").read_text()
        require(re.search(r"^FIELD_DRIVER_RESULT checks=268 failures=0 draws=17 triangles=\d+$", log, re.M),
                "driver marker")
        require(not any(s in log for s in ("ERROR:", "WARNING:", "leaked", "FIELD_DRIVER_FAIL")), "driver log")
        require(len(list(path.glob("cab_*.png"))) == 32, "driver frames")
        return options

    def load(path, take):
        with Image.open(path / f"cab_{take}.png") as image:
            require(image.size == (844, 390), "driver frame size")
            return np.asarray(image, dtype=float)[:, :, :3]

    args = verify(folder)
    if baseline:
        require(args == verify(baseline), "driver settings changed")
    y, x = np.ogrid[:390, :844]
    for take, points in cases.items():
        disks = [(x - cx) ** 2 + (y - cy) ** 2 <= 16 ** 2 for cx, cy in points]
        current = load(folder, take)
        old = load(baseline, take) if baseline else None
        for i, disk in enumerate(disks[:3]):
            luma = current[disk] @ [0.2126, 0.7152, 0.0722]
            hot = np.count_nonzero(luma > 234.6)
            require(5 < hot < 240 and np.percentile(luma, 95) > 225, take + " lamp core")
            require(np.median(luma) < 180 and np.std(luma) > 38, take + " legible rim")
            older = None
            if baseline:
                older = np.count_nonzero(old[disk] @ [0.2126, 0.7152, 0.0722] > 234.6)
                require(hot < older * 0.38, take + " highlight area")
            print(take, i, "hot area", older, hot)
        red, cyan = [current[disk].mean(axis=0) for disk in disks[3:]]
        if take == "00_042":
            require(red[0] > 150 and red[1] < 60 and cyan.max() < 60, "stop")
        else:
            require(cyan[1:].min() > 160 and cyan[0] < 60 and red.max() < 60, "release")

    # Fixed driver-only lens. The enamel scale is recessed inside the lip.
    # Count dark markings in an annulus away from the central needle hub.
    cab = load(folder, "00_069") @ [0.2126, 0.7152, 0.0722]
    for cx, cy in ((450, 235), (535, 234), (624, 233)):
        radius = np.hypot(x - cx, y - cy)
        dial = cab[(radius > 7) & (radius < 12)]
        ink = (dial < 95).sum()
        require(25 < ink < 95 and 130 < np.median(dial) < 170, "dial scale")
        print("gauge", cx, "marks", ink, "median", round(np.median(dial), 1))
    glass = cab[145:167, 520:579]
    pane = cab[128:203, 438:479]
    require(95 < np.median(pane) < 155 and np.percentile(pane, 98) < 190, "hood falloff")
    require(45 < np.median(glass) < 90 and np.count_nonzero(glass < 16) < 90, "goggle lift")
    require(np.percentile(glass, 90) - np.percentile(glass, 10) > 70, "goggle contrast")
    print("window and goggles P10/50/90", np.round(np.percentile(pane, [10, 50, 90]), 1),
          np.round(np.percentile(glass, [10, 50, 90]), 1))

    # These are fixed projected samples in the low-angle shot at 42%.
    luma = load(folder, "05_042") @ [0.2126, 0.7152, 0.0722]
    lead = ((x - 461) / 110) ** 2 + ((y - 182) / 100) ** 2 < 1
    trailing = ((x - 724) / 74) ** 2 + ((y - 180) / 88) ** 2 < 1
    cover = (x > 127) & (x < 214) & (y > 66) & (y < 256)
    tread = (x > 436) & (x < 481) & (y > 277) & (y < 290)
    for label, mask in (("lead", lead), ("trailing", trailing), ("cover", cover)):
        sample = luma[mask]
        p10, middle, p90 = np.percentile(sample, [10, 50, 90])
        require(20 < middle < 50 and p90 - p10 > 25 and p90 < 100, label + " contrast")
        print(label, len(sample), "P10/50/90", np.round([p10, middle, p90], 2),
              "below 12", np.count_nonzero(sample < 12))
    require(np.median(luma[tread]) < 18 and np.count_nonzero(luma[tread] < 12) > 100,
            "wheel contact")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("--baseline", type=Path)
    args = parser.parse_args()
    pieces = solid_geometry()
    track("flood", 4.5, 0.11, CAR)
    track("escape", 4.7, 0.50, CAR)
    pictures(args.capture, args.baseline)
    print(f"COACH_EXPOSURE_RESULT pieces={pieces} tracks=2 lamps=6 signals=2 failures=0")

#!/usr/bin/env python3
"""Manage a single native camera check. No game or editor settings are edited."""
from pathlib import Path
import argparse
import csv
import hashlib
import json
import os
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[3]
WORK = ROOT / "tmp/checks/CG-TRANSIT-1226"
DOC = ROOT / "docs/execution/CG-TRANSIT/engine"
SRC = Path("tests/cinematics/transit")
INCLUDE = """addons assets audio client cover.png cover.png.import default_bus_layout.tres
editions effects examples/rooms export_presets.cfg game gamewave.lock.json localization
manifest.json project.godot scenes server tests themes tools tuning ui web
.godot/.gdignore .godot/imported .godot/editor .godot/extension_list.cfg
.godot/global_script_class_cache.cfg .godot/scene_groups_cache.cfg
.godot/uid_cache.bin tmp/.gdignore""".split()


def sha(p):
    hasher = hashlib.sha256()
    with p.open("rb") as fp:
        while block := fp.read(1048576):
            hasher.update(block)
    return hasher.hexdigest()


def prepare(take):
    if take.exists() or take.is_symlink():
        raise FileExistsError(take)
    if str(take) + "/" not in (DOC / "result.md").read_text():
        raise RuntimeError("Register the exact work directory before starting.")
    if not (ROOT / "tmp/.gdignore").is_file():
        raise RuntimeError("Missing tmp guard")
    take.mkdir(parents=True)
    (take / ".native-camera").write_text(str(take))
    for folder in ("project", "frames"):
        (take / folder).mkdir()
    project = take / "project"
    for name in INCLUDE:
        dst = project / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["cp", "-cpR", str(ROOT / name), str(dst)], check=True)
    print("APFS native camera", project)
    verify(take)


def verify(take):
    project = take / "project"
    files = list((ROOT / SRC).glob("*.gd"))
    for f in files:
        other = project / f.relative_to(ROOT)
        if other.is_symlink() or sha(other) != sha(f):
            raise ValueError("Changed camera source " + str(f))
    print(len(files), "camera scripts match")
    for uid in (project / SRC).glob("*.gd.uid"):
        target = ROOT / SRC / uid.name
        if not target.exists():
            target.write_bytes(uid.read_bytes())
        if target.read_bytes() != uid.read_bytes():
            raise RuntimeError("Different UID " + str(target))


def sync(take):
    project = take / "project"
    if (take / ".native-camera").read_text() != str(take):
        raise ValueError("Unknown project copy")
    for f in (ROOT / SRC).glob("*.gd"):
        shutil.copy2(f, project / f.relative_to(ROOT))
    verify(take)


def inspect_camera(take):
    """Recheck the continuous camera and extract numbers without copying profile logs."""
    label = take.name.split("-")[1]
    checks = take / "project/.godot/checks"
    frames = take / "frames/film--1"
    start = (frames / "lens.csv").stat().st_mtime_ns
    films = [p for p in checks.glob("*-transit-*-film-*/result.json")
             if p.stat().st_mtime_ns >= start]
    if len(films) != 1:
        raise ValueError(films)
    receipt = json.loads(films[0].read_text())
    data = receipt["data"]
    with (frames / "lens.csv").open(newline="") as rows:
        poses = list(csv.DictReader(rows))
    if not receipt["ok"] or data["frames"] != 720 or data["errors"]:
        raise ValueError("Invalid camera receipt")
    if [int(row["f"]) for row in poses] != list(range(720)):
        raise ValueError("Missing or duplicated camera observation")
    lenses = [str(data["shot%d" % i]["mm"]) for i in range(3)]
    for i, pose in enumerate(poses):
        if float(pose["mm"]) != float(lenses[i // 240]):
            raise ValueError("Unexpected focal length " + str(i))
        if i >= 600:
            for key in ("x", "y", "z", "dx", "dy", "dz"):
                if pose[key] != poses[600][key]:
                    raise ValueError("Camera drift at frame " + str(i))
    for i in range(600, 660):
        if poses[i]["phase"] != poses[i + 60]["phase"]:
            raise ValueError("Phase drift at frame " + str(i))
    for shot in range(3):
        person = data["shot%d" % shot].get("person")
        if not person:
            continue
        for value, limit in zip(person["limits_mm"], [10, 10, 3, 3, 5, 5, 5], strict=True):
            if not 0 <= value <= limit:
                raise ValueError("Contact outside tolerance " + str(value))
        if not person["muzzle_mm"] > 0:
            raise ValueError("Muzzle overlap")
        if not 0 <= person.get("toe_mm", 0.) <= 10.:
            raise ValueError("Push-off point outside tolerance")
    if label == "T34":
        with (frames / "toe.csv").open(newline="") as rows:
            feet = list(csv.DictReader(rows))
        if [int(row["f"]) for row in feet] != list(range(240)):
            raise ValueError("Missing point observation")
        if not (float(feet[16]["heel_y"]) > float(feet[15]["heel_y"]) and
                float(feet[25]["heel_y"]) > .25 and float(feet[25]["toe_y"]) <= .01 and
                float(feet[30]["toe_y"]) > .04):
            raise ValueError("Incorrect heel and toe release")
        if any(float(row["plant_error_mm"]) > 10. for row in feet[:26]):
            raise ValueError("Toe slid during release")
        if set(data["shot1"]["upper"]) != {"NightStation/SortingOffice"}:
            raise ValueError("Expected an unobstructed sightline to the upper lamp")
        lift = data["shot1"]
        with (frames / "freight.csv").open(newline="") as rows:
            coverage = list(csv.DictReader(rows))
        if ([int(r["f"]) for r in coverage] != list(range(240, 480))
                or any(r["excluded_by"] not in ("screen", "masonry") for r in coverage)
                or lift.get("risk")):
            raise ValueError("An empty part of the parking space may be visible")
        required = {"LampL", "LampR", "RunningGear/Drums", "LetterBox/Coach/Gear/Wheelsets",
                    "LetterBox/Coach/Gear/Frame", "LetterBox/Body", "Cab", "Chassis", "Plow"}
        if len(lift["terminal_members"]) != 22 or not required <= set(lift["terminal_members"]):
            raise ValueError("Inadequate terminal survey")
        for r in coverage:
            if r["excluded_by"] == "screen":
                if float(r["min_screen_x"]) <= 854.0:
                    raise ValueError("Projected car overlaps the picture")
            elif (not -31.0 < float(r["west_min_x"]) <= float(r["west_max_x"]) < -2.8
                  or not 0.0 < float(r["west_min_y"]) <= float(r["west_max_y"]) < 6.0):
                raise ValueError("Incomplete west wall coverage")
        if lift["F320_brace_exposed"] != "Ruin/SouthExit" or lift["F345_brace_exposed"] != "Ruin/SouthExit":
            raise ValueError("Unexpected foreground fitting")
        for key, hidden, visible in [
            ("F240_Band_34", "YardDoor/LeafW/Band_34", "LiftRoom/LiftDeck"),
            ("F285_Band_20", "YardDoor/LeafW/Band_20", "LiftRoom/LiftDeck"),
            ("F300_Band_6", "YardDoor/LeafW/Band_6", "LiftRoom/LiftDeck"),
            ("F320_Plank", "YardDoor/LeafW/Plank", "Track/Bed/Ballast"),
            ("F320_register", "Register/Body", "Walls/N_dw")
        ]:
            seen = lift[key + "_exposed"]
            if (hidden not in lift["masked"] or seen in lift["masked"] or
                    not seen.endswith(visible) or lift[key][hidden] >= lift[key][seen]):
                raise ValueError("Unexpected surface " + key)
    if label == "T45":
        with (take / "exposure.csv").open(newline="") as rows:
            exposure = list(csv.DictReader(rows))
        if [int(row["f"]) for row in exposure] != list(range(240)):
            raise ValueError("Expected 240 paired exposure readings")
        statistics = {}
        for part in ("shoulder", "collar", "forehead", "helmet", "background", "frame"):
            raw = [float(row[part + "_raw"]) for row in exposure]
            decoded = [float(row[part + "_decoded"]) for row in exposure]
            steps = [abs(a-b) for a, b in zip(decoded[1:], decoded)]
            index = steps.index(max(steps))
            diff = max(abs(a-b) for a, b in zip(raw, decoded))
            statistics[part] = {"peakDecodedStep": round(steps[index], 4),
                                "fromFrame": index, "maxEncodeDelta": round(diff, 4)}
            if diff > 5. or (part in ("helmet", "frame") and max(steps) > 6.):
                raise ValueError("Exposure discontinuity in " + part)
        data["exposure"] = statistics
        with (frames / "crest.csv").open(newline="") as rows:
            path = list(csv.DictReader(rows))
        if [int(row["f"]) for row in path] != list(range(240)):
            raise ValueError("Missing helmet follow")
        for number, row in enumerate(path):
            for foot in ("r", "l"):
                if not 2. < float(row[foot+"x"]) < 10. or not 7. < float(row[foot+"z"]) < 10.:
                    raise ValueError("Step off P0 " + str(number))
        for shot in (1, 2):
            with (frames / ("window%d.csv" % shot)).open(newline="") as rows:
                fold = list(csv.DictReader(rows))
            if [int(row["f"]) for row in fold] != list(range(240 * shot, 240 * shot + 240)):
                raise ValueError("Missing aperture trace")
            mark = data["shot%d" % shot]
            if (mark["initial"] != [False, False, False] or
                    mark["pins"] != 51 or mark["perimeter"] != 18 or mark["pinned_mm"] != 0.):
                raise ValueError("Invalid initial bridge or glass")
            if any(float(row["eye_gap_m"]) <= .38 for row in fold):
                raise ValueError("Camera left the car")
            if shot == 1:
                z = [float(row["hem_z"]) for row in fold]
                if max(z)-min(z) < .025 or z[:60] * 4 != z:
                    raise ValueError("Binding is not moving on phase")
    native = json.loads((take / (label + ".json")).read_text())
    if native["raw"]["equalPairs"] != 60:
        raise ValueError("Unmatched repeat")
    for sample, expected in zip(native["decoded"], (720, 60), strict=True):
        if sample["samples"] != expected or sample["exactDurations"] != expected:
            raise ValueError("Unexpected sample count")
    native.update({
        "engine": data,
        "run": films[0].parent.name,
        "filmHashes": {m.name: sha(m) for m in take.glob(label + "*.mp4")},
        "rawHashes": {m.name: sha(m) for m in frames.glob("*.rgba")},
        "scriptHashes": {p.name: sha(p) for p in (take / "project" / SRC).glob("*.gd")},
        "cameraLock": [600, 719],
    })
    print("TRANSIT_CAPTURE_CHECK", label, native["filmHashes"])
    return native


def clamp_replay(take, run, previous, report):
    """Validate the two unaffected views against a new exposure from the old sources.

    The original T12 platform sensor did not repeat bitwise on this run. Require
    an independent matching platform and the historical kiln AND clamp sensors.
    The standard film, trace, previous-master and retained-tail checks still apply.
    """
    m = re.fullmatch(r"\d+-\d+-transit-t12-([a-z])-film-[a-z0-9]+", run)
    if not m or report["id"] != "T12":
        raise ValueError("Expected an isolated T12 comparison")
    replay = WORK / ("engine-T12-" + m.group(1))
    if take == replay or replay.is_symlink() or (replay / ".native-camera").read_text() != str(replay):
        raise ValueError("Need an independent comparison")
    project = replay / "project"
    prior = replay / "frames/film--1"
    current = take / "frames/film--1"
    path = project / ".godot/checks" / run / "result.json"
    receipt = json.loads(path.read_text())
    if not receipt["ok"] or receipt["data"] != previous["engine"]:
        raise ValueError("The replay did not reproduce the old 720-frame camera report")
    for name, digest in previous["scriptHashes"].items():
        if sha(project / SRC / name) != digest:
            raise ValueError("Historical camera source changed " + name)
    for name in ("lens.csv", "walk.csv", "F105.png", "F600.png"):
        if not sha(prior / name) == sha(current / name) == sha(DOC / "T12" / name):
            raise ValueError("Different platform, kiln or actor witness " + name)
    raw = {name: sha(prior / name) for name in previous["rawHashes"]}
    if raw["shot0.rgba"] != report["rawHashes"]["shot0.rgba"]:
        raise ValueError("Different platform between the two material treatments")
    for part in ("shot1.rgba", "shot2.rgba"):
        if raw[part] != previous["rawHashes"][part]:
            raise ValueError("Failed to reproduce the archived insert " + part)
    stride = 854 * 480 * 4
    deltas = []
    with (prior / "shot2.rgba").open("rb") as a, (current / "shot2.rgba").open("rb") as b:
        for i in range(240):
            x, y = a.read(stride), b.read(stride)
            if len(x) != stride or len(y) != stride or (i >= 120 and x != y):
                raise ValueError("Different locked kiln or frame size")
            if x == y:
                continue
            # At most one raster sample in a moving frame, never in the loop.
            if len(deltas) == 3:
                raise ValueError("Unexpected movement in the independent kiln")
            at = next(j for j in range(stride) if x[j] != y[j]) // 4
            pos = at * 4
            if x[pos + 3:] != y[pos + 3:]:
                raise ValueError("Kiln change extends beyond one RGB pixel")
            old, new = list(x[pos:pos + 3]), list(y[pos:pos + 3])
            if max(abs(u - v) for u, v in zip(old, new)) > 14:
                raise ValueError("Kiln change exceeds the reviewed pixel difference")
            deltas.append(dict(frame=i + 480, x=at % 854, y=at // 854, old=old, new=new))
    report["clampReplay"] = dict(
        run=run, oldSourceRawHashes=raw, archivedPlatformHash=previous["rawHashes"]["shot0.rgba"],
        kilnDeltas=deltas, unchangedEndFrames=120,
    )


def tail_slices(movie):
    """Inspect the camera's own single-track AVC file, without editing the media."""
    data = movie.read_bytes()
    volatile = set()
    for key in (b"mvhd", b"tkhd", b"mdhd"):
        header = data.index(key) + 4
        if data[header] != 0:
            raise ValueError("Unexpected timestamp layout")
        volatile.update(range(header + 4, header + 12))
    pos = data.index(b"mdat")
    if int.from_bytes(data[pos - 4:pos], "big") == 1:
        pos += 8
    pos += 4
    slices = []
    while pos < len(data):
        length = int.from_bytes(data[pos:pos + 4], "big")
        end = pos + 4 + length
        if length < 2 or end > len(data):
            raise ValueError("Invalid camera NAL")
        kind = data[pos + 4] & 31
        if kind == 6 and data[pos + 5] == 5:
            # User data follows the SEI header and UUID.
            volatile.update(range(pos + 23, end - 1))
        elif kind == (5 if not slices else 1):
            slices.append(data[pos:end])
        else:
            raise ValueError("Unexpected tail packet")
        pos = end
    if len(slices) != 60:
        raise ValueError("Expected 60 coded tail pictures")
    return data, volatile, b"".join(slices)


def rail_replay(take, run, previous, report):
    """Retain an old mail tail only if the new shot and old packets agree."""
    match = re.fullmatch(r"\d+-\d+-transit-t23-([a-z])-film-[a-z0-9]+", run)
    if not match or report["id"] != "T23" or previous["engine"]["shot2"] != report["engine"]["shot2"]:
        raise ValueError("Expected the same T23 mail-car setup")
    replay = WORK / ("engine-T23-" + match.group(1))
    if take == replay or replay.is_symlink() or (replay / ".native-camera").read_text() != str(replay):
        raise ValueError("Expected an independent T23 project")
    receipt = json.loads((replay / "project/.godot/checks" / run / "result.json").read_text())
    if not receipt["ok"] or receipt["data"] != report["engine"]:
        raise ValueError("Independent mail camera receipt mismatch")
    other = replay / "frames/film--1-independent"
    current = take / "frames/film--1"
    for name in ("lens.csv", "F480.png", "F600.png"):
        if not sha(other / name) == sha(current / name) == sha(DOC / "T23" / name):
            raise ValueError("Different mail camera or reference frame")
    for part in ("shot0.rgba", "shot1.rgba"):
        if sha(other / part) != report["rawHashes"][part]:
            raise ValueError("Different coach or rail repeat")
    stride = 854 * 480 * 4
    motion = []
    loop = hashlib.sha256()
    with (other / "shot2.rgba").open("rb") as a, (current / "shot2.rgba").open("rb") as b:
        for i in range(240):
            x, y = a.read(stride), b.read(stride)
            if len(x) != stride or len(y) != stride:
                raise ValueError("Invalid sensor size")
            if i >= 120:
                if x != y:
                    raise ValueError("Different locked mail cycle")
                loop.update(x)
            elif x != y:
                changed = sum(u != v for u, v in zip(memoryview(x).cast("I"), memoryview(y).cast("I")))
                peak = max(abs(u - v) for u, v in zip(x, y))
                if changed > 102 or peak > 17 or len(motion) >= 3:
                    raise ValueError("Mail approach exceeds the reviewed variation")
                motion.append(dict(frame=i + 480, pixels=changed, maxChannelDelta=peak))
    filename = "T23_tail.mp4"
    old, vol, old_slices = tail_slices(DOC / filename)
    new, extra, slices = tail_slices(take / filename)
    if vol != extra or len(old) != len(new) or old_slices != slices:
        raise ValueError("Different mail tail or stream shape")
    offsets = [i for i, (u, v) in enumerate(zip(old, new)) if u != v]
    if set(offsets) - vol or previous["decoded"][1] != report["decoded"][1]:
        raise ValueError("Mail tail differences outside metadata")
    report["railReplay"] = dict(
        run=run, approachDeltas=motion, oldYardHash=previous["rawHashes"]["shot2.rgba"],
        locked120Hash=loop.hexdigest(), encoded60Hash=hashlib.sha256(slices).hexdigest(),
        metadataOffsets=offsets, newTailHash=report["filmHashes"][filename],
    )


def archive(take, previous_sha=None, sky=False, clamp=None, rail=None):
    """Retain only review media and traces. Keep all temporary frames local to this job."""
    verify(take)
    report = inspect_camera(take)
    label = report["id"]
    folder = DOC / label
    inputs = {take / m: DOC / m for m in report["filmHashes"]}
    frames = take / "frames/film--1"
    inputs.update({p: folder / p.name for p in frames.glob("*.csv")})
    if label == "T45":
        inputs[take / "exposure.csv"] = folder / "exposure.csv"
    if previous_sha:
        previous = json.loads((folder / "camera.json").read_text())
        name = label + ".mp4"
        if previous["filmHashes"][name] != previous_sha:
            raise ValueError("Unexpected earlier master")
        if sky and label != "T45":
            raise ValueError("Only T45 has a separate helmet and dawn study")
        retained = [folder]
        for movie, digest in previous["filmHashes"].items():
            if sha(DOC / movie) != digest:
                raise ValueError("Existing review file changed: " + movie)
            retained.append(DOC / movie)
        if subprocess.check_output(["git", "status", "--porcelain", "--", *retained], cwd=ROOT):
            raise ValueError("Commit the earlier take and retain local edits")
        for p in frames.glob("*.csv"):
            if label == "T34" and p.name == "freight.csv":
                continue
            if label == "T34" and p.name == "lens.csv":
                old = (folder / p.name).read_bytes().splitlines()
                current = p.read_bytes().splitlines()
                if old[:241] != current[:241] or old[481:] != current[481:]:
                    raise ValueError("Boot or wire camera changed")
                continue
            if sha(p) != sha(folder / p.name):
                raise ValueError("The camera or animation trace changed " + p.name)
        keep = ("shot1.rgba",) if sky else ("shot0.rgba", "shot2.rgba")
        if clamp:
            clamp_replay(take, clamp, previous, report)
            keep = ()
        elif rail:
            rail_replay(take, rail, previous, report)
            keep = ("shot0.rgba",)
        for part in keep:
            if report["rawHashes"][part] != previous["rawHashes"][part]:
                raise ValueError("Different protected insert " + part)
        if not sky:
            # A new file may carry a different container date or encoder
            # timing message. The already verified independent tail stays.
            tail = label + "_tail.mp4"
            inputs.pop(take / tail)
            report["filmHashes"][tail] = previous["filmHashes"][tail]
            report["decoded"][1] = previous["decoded"][1]
            report["retainedTailFrom"] = previous.get("retainedTailFrom", previous["run"])
        for still in folder.glob("F???.png"):
            if (240 <= int(still.stem[1:]) < 480) != sky:
                inputs[frames / still.name] = still
        if sky:
            for retained in ("front008.png", "side016.png", "full008.png"):
                inputs[frames / retained] = folder / retained
        report["lightRevisionOf" if sky else "middleRevisionOf"] = previous_sha
    for source, dst in inputs.items():
        if not source.is_file() or source.is_symlink() or dst.is_symlink():
            raise ValueError("Unverified capture " + str(source))
        if dst.exists() and sha(source) != sha(dst) and not previous_sha:
            raise ValueError("Different retained output " + str(dst))
    folder.mkdir(exist_ok=True)
    for source, dst in inputs.items():
        if not dst.exists() or sha(source) != sha(dst):
            shutil.copyfile(source, dst)
        if sha(source) != sha(dst):
            raise ValueError(dst)
    (folder / "camera.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")


def finish(take):
    if take.is_symlink() or take.resolve().parent != WORK.resolve():
        raise ValueError(take)
    if (take / ".native-camera").read_text() != str(take):
        raise ValueError("Unknown project copy")
    for row in subprocess.check_output(["ps", "-axo", "pid=,command="], text=True).splitlines():
        if str(take) in row and int(row.split()[0]) != os.getpid():
            raise RuntimeError("Camera still in use " + row.split()[0])
    shutil.rmtree(take)
    if take.exists():
        raise IOError(take)
    print("Closed", take)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = dict(prepare=prepare, verify=verify, finish=finish, sync=sync,
                   inspect=inspect_camera, archive=archive)
    parser.add_argument("action", choices=actions)
    parser.add_argument("id")
    revision = parser.add_mutually_exclusive_group()
    revision.add_argument("--revise-middle", metavar="PREVIOUS_MASTER_SHA256")
    revision.add_argument("--revise-light-sky", metavar="PREVIOUS_MASTER_SHA256")
    repeat = parser.add_mutually_exclusive_group()
    repeat.add_argument("--clamp-replay", metavar="OLD_SOURCE_CAMERA_RUN")
    repeat.add_argument("--rail-replay", metavar="INDEPENDENT_CAMERA_RUN")
    args = parser.parse_args()
    if (args.clamp_replay or args.rail_replay) and not args.revise_middle:
        parser.error("A material comparison needs its prior master hash")
    if not re.fullmatch("T(12|23|34|45)-[a-z]", args.id):
        raise ValueError("Expected T12-a etc.")
    job = WORK / ("engine-" + args.id)
    digest = args.revise_middle if args.revise_middle is not None else args.revise_light_sky
    if digest is not None:
        if args.action != "archive" or not re.fullmatch("[a-f0-9]{64}", digest):
            parser.error("A camera revision requires archive and the prior master SHA-256")
        return archive(job, digest, args.revise_light_sky is not None, args.clamp_replay, args.rail_replay)
    actions[args.action](job)


if __name__ == "__main__":
    main()

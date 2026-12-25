#!/usr/bin/env python3
"""Offline conform and measured checks for the Lowbank acting study."""
import argparse
import csv
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

COUNT = 408
OUT = Path("docs/execution/CG-AFTER/lowbank")
TMP = Path("tmp/checks/CG-AFTER-ACT")
SRC = TMP / "plate"
MOVIE = OUT / "Lowbank_clean.mp4"
KEY = (8, 114, 181, 279, 292, 324, 349, 407)
CUTS = (114, 279)
POINTS = {"grip": [951, 2431, 2732, 3745, 4468], "support": [1041, 1482, 2156, 2856, 4468], "stock": [192]}


def demand(ok, reason):
    if not ok:
        raise ValueError(reason)


def digest(path):
    with path.open("rb") as fp:
        return hashlib.sha256(fp.read()).hexdigest()


def shot(n, directory=SRC):
    return directory / f"B{n:03d}.png"


def encode(ff):
    demand(len(list(SRC.glob("B*.png"))) == COUNT, "Expected exactly 408 picture frames")
    demand(all(shot(n).is_file() for n in range(COUNT)), "Sequence gap")
    # Godot supplies the final SDR display values. Preserve their appearance
    # while converting full RGB to limited 709 Y'CbCr, with no second look.
    subprocess.run([
        ff, "-nostdin", "-hide_banner", "-loglevel", "warning", "-n",
        "-framerate", "30", "-start_number", "0", "-i", str(SRC / "B%03d.png"),
        "-map", "0:v:0", "-an", "-frames:v", "408", "-r", "30",
        "-fps_mode", "cfr", "-enc_time_base", "1:30",
        "-vf", "scale=in_range=full:out_range=tv:out_color_matrix=bt709:flags=lanczos+accurate_rnd,setsar=1,format=yuv420p",
        "-c:v", "libx264", "-preset", "medium", "-crf", "12",
        "-g", "60", "-sc_threshold", "0", "-force_key_frames", "3.8,9.3",
        "-color_range", "tv", "-color_primaries", "bt709", "-color_trc", "bt709",
        "-colorspace", "bt709", "-video_track_timescale", "30000",
        "-movflags", "+faststart", str(TMP / "display.mp4"),
    ], check=True)
    # The PNG transfer tag can propagate into the AVC VUI on the first
    # pass. Author both the display master VUI and MP4 colr without
    # re-encoding or changing any picture samples.
    subprocess.run([
        ff, "-v", "error", "-n", "-i", str(TMP / "display.mp4"),
        "-map", "0:v:0", "-an", "-c:v", "copy",
        "-bsf:v", "h264_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1",
        "-color_range", "tv", "-color_primaries", "bt709", "-color_trc", "bt709",
        "-colorspace", "bt709", "-movflags", "+faststart+write_colr", str(MOVIE),
    ], check=True)
    subprocess.run([
        sys.executable, "docs/handoff/cg-1223/qc/cg_qc.py", str(MOVIE),
        "--profile", "master", "--kind", "shot", "--frames", "408",
        "--ffmpeg", ff, "--strict-review", "--json", str(OUT / "qc.json")
    ], check=True)
    video = json.loads((OUT / "qc.json").read_text())["video"]
    demand(all(video[k] == "bt709" for k in ["color_primaries", "color_transfer", "color_space"]), "Colour tags")
    print("LOWBANK_QC", digest(MOVIE), MOVIE.stat().st_size)


def distances():
    body = np.genfromtxt(SRC / "track.csv", delimiter=",", names=True)
    demand(np.array_equal(body["n"], np.arange(COUNT)), "Clock")
    demand(np.max(np.abs(body["t"] - (np.arange(COUNT) + 0.5) / 30)) < 1e-7, "Exposure centre")
    demand(np.array_equal(np.where(np.diff(body["green"]))[0] + 1, [8]), "Clearance")
    demand(np.array_equal(np.where(np.abs(body["ring_gap"]) <= 0.003)[0], [8]), "Single contact")
    demand(np.min(body["ring_gap"]) >= -0.003, "Clapper clearance")
    demand(np.all(np.diff(body["train_m"]) >= 0), "Train direction")
    demand(np.max(np.abs(body["give"][292:306] - 0.31)) < 1e-5, "Caught gesture")
    demand(body["give"][324] == 1 and body["give"][349] == 0, "Grip reset")

    def xyz(prefix):
        return np.stack([body[prefix + k] for k in "xyz"], axis=1)

    def travel(prefix):
        p = xyz(prefix)
        return float(np.max(np.linalg.norm(p - p[0], axis=1)) * 1000)

    report = {
        "max_tread_centroid_excursion_mm": {s: travel(s) for s in "rl"},
        "max_tread_plane_error_mm": {s: float(np.max(np.abs(body["sole_" + s])) * 1000) for s in "rl"},
        "max_wrist_error_mm": {s: float(np.max(body[s + "_wrist"]) * 1000) for s in ("right", "left")},
        "clapper_clearance_mm": {str(n): float(body["ring_gap"][n] * 1000) for n in range(6, 11)},
        "single_impact_frame": 8,
        "single_green_transition_frame": 8,
        "b09_helmet_sweep_deg": float(body["look"][407] - body["look"][279]),
        "b09_shoulder_span_deg": float(np.ptp(body["shoulders"][279:])),
        "b08_largest_muzzle_drop_mm": float((body["muzzle_y"][114] - min(body["muzzle_y"][114:279])) * 1000),
        "cut_motion_mm": {},
        "bearing": {},
    }
    for cut in CUTS:
        report["cut_motion_mm"][f"{cut-1}/{cut}"] = {
            key: float(1000 * np.linalg.norm(xyz(key)[cut] - xyz(key)[cut - 1]))
            for key in ("cam_", "head_", "hips_", "muzzle_", "stock_")
        }
    for key, limit in [("max_tread_centroid_excursion_mm", 10), ("max_tread_plane_error_mm", 10), ("max_wrist_error_mm", 3)]:
        demand(max(report[key].values()) <= limit, key)
    with (SRC / "surfaces.csv").open() as f:
        contacts = list(csv.DictReader(f))
    demand(len(contacts) == COUNT * 13, "Probe coverage")
    for part, ids in POINTS.items():
        target = [row for row in contacts if row["part"] == part and int(row["vertex"]) in ids]
        demand(len(target) == COUNT * len(ids), "Bearing count")
        gap = max(1000 * float(r["distance"]) for r in target)
        drift = max(1000 * float(r["drift"]) for r in target)
        demand(gap <= 3 and drift <= 5, part)
        report["bearing"][part] = dict(vertices=ids, max_gap_mm=gap, max_drift_mm=drift)
    for label, key, index in [("free_index_mm", "grip", "1772"), ("yielding_pad_mm", "support", "3469")]:
        rows = [r for r in contacts if r["part"] == key and r["vertex"] == index]
        values = [float(r["distance"]) * 1000 for r in rows]
        report[label] = {str(n): values[n] for n in (278, 279, 292, 306, 324, 327, 349, 407)}
        report[label].update(minimum=min(values), maximum=max(values))
    demand(report["free_index_mm"]["minimum"] > 3, "Index still clear")
    demand(report["yielding_pad_mm"]["349"] < 3, "Regrip")
    for log in ["track.csv", "surfaces.csv"]:
        shutil.copyfile(SRC / log, OUT / log)
    return report


def review(ff):
    report = distances()
    seen = set()
    repeat = {}
    stills = OUT / "frames"
    stills.mkdir(exist_ok=True)
    for n in KEY:
        p = shot(n)
        q = shot(n, TMP / "repeat")
        # Compare unmodified Godot pixels. Hashes below refer to the files.
        with Image.open(p) as im1, Image.open(q) as im2:
            a, b = np.asarray(im1, dtype=np.int16), np.asarray(im2, dtype=np.int16)
            diff = np.abs(a - b)
            repeat[str(n)] = dict(max_code=int(diff.max()), mean_abs=float(diff.mean()),
                                  changed_pixels=int((diff.max(axis=2) > 0).sum()), check_sha256=digest(q))
        if n in [8, 114, 324, 407]:
            shutil.copyfile(p, stills / p.name)
    warm = {str(n): digest(shot(n, TMP / "warm")) for n in (0, *KEY)}
    demand(all(h == digest(shot(int(k))) for k, h in warm.items()), "Reverse seek after initial exposure")
    report.update(repeat=repeat, matched_sha256=warm, film_sha256=digest(MOVIE), film_bytes=MOVIE.stat().st_size)
    audit = subprocess.Popen([
        ff, "-nostdin", "-loglevel", "error", "-i", str(MOVIE), "-map", "0:v:0", "-an",
        "-vf", "scale=640:360:flags=area:in_range=tv:in_color_matrix=bt709:out_range=full,format=rgb24",
        "-fps_mode", "passthrough", "-f", "rawvideo", "-"
    ], stdout=subprocess.PIPE)
    previous = None
    with (OUT / "photometry.csv").open("w", newline="") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["n", "source_png_sha256", "Yp05", "Ymean", "Yp95", "Yp99", "Ysd",
                    "Y01_pct", "Y254_pct", "frame_delta", "warm_x", "warm_y", "cool_x", "cool_y"])
        for n in range(COUNT):
            raw = audit.stdout.read(640 * 360 * 3)
            demand(len(raw) == 640 * 360 * 3, "Full decode")
            pixel = np.frombuffer(raw, dtype=np.uint8).reshape(360, 640, 3).astype(np.float32)
            y = pixel @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
            delta = 0.0 if previous is None else float(np.abs(previous - y).mean())
            demand(n == 0 or delta > 0, f"Repeated picture {n}")
            previous = y
            h = digest(shot(n))
            demand(h not in seen, f"Repeated source frame {n}")
            seen.add(h)
            r, g, b = pixel.transpose(2, 0, 1)
            points = []
            for mask in [(r > 173) & (r > b + 63), (b > 165) & (b > r + 41)]:
                ys, xs = np.where(mask)
                points.extend([float(xs.mean()), float(ys.mean())] if len(xs) else [-1.0, -1.0])
            lo, hi, top = np.percentile(y, [5, 95, 99])
            metrics = [lo, y.mean(), hi, top, y.std(), (y <= 1).mean() * 100, (y >= 254).mean() * 100, delta, *points]
            w.writerow([n, h, *[f"{value:.6f}" for value in metrics]])
    demand(not audit.stdout.read(1) and audit.wait() == 0, "Picture length")
    report["unique_negatives"] = len(seen)
    register = [[] for n in range(COUNT)]
    with (SRC / "surfaces.csv").open() as f:
        for row in csv.DictReader(f):
            register[int(row["n"])].append([round(float(row["px"])), round(float(row["py"])),
                                             round(float(row["distance"]) * 1000, 3)])
    with (SRC / "track.csv").open() as f:
        traces = [[round(float(row[k]), 5) for k in [
            "ring_gap", "look", "shoulders", "muzzle_y", "give", "hips_y",
            "sole_r", "sole_l", "ring_x", "ring_y"]] for row in csv.DictReader(f)]
    with (OUT / "photometry.csv").open() as f:
        for n, row in enumerate(csv.DictReader(f)):
            traces[n].extend(round(float(row[k]), 2) for k in ["Yp05", "Ymean", "Yp95"])
    data = {"contact": register, "trace": traces}
    (OUT / "registration.js").write_text("const body = " + json.dumps(data, separators=(",", ":")) + "\n")
    report["source_sha256"] = {p.name: digest(p) for p in sorted(OUT.glob("*.gd"))}
    text = json.dumps(report, indent=2, allow_nan=False)
    (OUT / "motion.json").write_text(text + "\n", encoding="utf-8")
    print("LOWBANK_REVIEW", len(seen), report["film_sha256"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("task", choices=["encode", "review"])
    parser.add_argument("--ffmpeg", required=True)
    args = parser.parse_args()
    {"encode": encode, "review": review}[args.task](args.ffmpeg)

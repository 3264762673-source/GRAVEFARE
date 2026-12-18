"""Summarize a repeated Godot rehearsal or trim one uninterrupted take.

The game writes both rounds.jsonl and a marker. Do not combine movie or
fixed-step traces with pacing results from an ordinary uncaptured run.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re
import subprocess
import wave

ROOT = Path(__file__).resolve().parents[2]


def stats(series):
    values = sorted(x for x in series if math.isfinite(x) and x >= 0)
    if not values:
        return {}
    return dict(n=len(values), mean=round(sum(values) / len(values), 3), **{
        k: round(values[math.ceil(p * len(values)) - 1], 3)
        for k, p in (("p50", .5), ("p95", .95), ("p99", .99), ("max", 1.0))
    })


def inspect(directory: Path):
    raw = (directory / "run.log").read_text(errors="replace")
    marker = re.search(r"^SPANWATCH_RIDE_RESULT checks=([1-9]\d*) failures=0$", raw, re.M)
    if not marker or any(s in raw for s in ("ERROR:", "objects leaked", "CHECK FAILED")):
        raise ValueError(f"Incomplete or noisy run {directory}")
    result = json.loads((directory / "result.json").read_bytes())
    rows = [json.loads(line) for line in
            (directory / "rounds.jsonl").read_text().splitlines() if line.strip()]
    data = result["data"]
    if not (rows and len(rows) == data["loops"] and result["ok"]
            and all(row["gaps"] for row in rows)):
        raise ValueError("Need a complete rendered trace")
    return data, rows


def window(rows):
    samples = []
    overlaps = {}
    handoffs = {}
    tracked = []
    total, passes = 0, 0
    for row in rows:
        samples.extend(row["gaps"])
        angles = row.get("bearing", [])
        if len(angles) > 1:
            tracked.append(abs(math.remainder(angles[-1] - angles[0], 360.0)))
        seen = set()
        for mark in row["markers"]:
            what = mark["what"]
            if what in seen:
                continue
            seen.add(what)
            after = row["gaps"][mark["sample"]:mark["sample"] + 3]
            if after:
                overlaps.setdefault(what, []).append(max(after))
        for event in row["timing"]:
            total += 1
            if "post_draw" in event and event["input"] <= event["logic"] <= event["pose"] <= event["post_draw"]:
                passes += 1
                handoffs.setdefault(event["kind"], []).append(
                    (event["post_draw"] - event["input"]) / 1000.0)
    pairs = [("input", "logic"), ("logic", "pose"), ("pose", "post_draw"),
             ("input", "post_draw")]
    return dict(
        rounds=len(rows), seconds=round(sum(samples)/1000, 2), frame_ms=stats(samples),
        memory_mib=stats(row["memory"]/1048576 for row in rows),
        nodes=stats(row["nodes"] for row in rows),
        orphans=stats(row["orphans"] for row in rows),
        inputs=total, observed=passes,
        by_action_ms={k: stats(v) for k, v in handoffs.items()},
        yaw_change_deg=stats(abs(r["turn"]) for r in rows if "turn" in r),
        yaw_drift_deg=stats(abs(r["drift"]) for r in rows if "drift" in r),
        bearing_travel_deg=stats(tracked),
        times_ms={a+"_to_"+b: stats((entry[b]-entry[a])/1000 for r in rows
                    for entry in r["timing"] if a in entry and b in entry) for a,b in pairs},
        three_frame_peaks_ms={k: stats(v) for k,v in overlaps.items()},
        counts={k: sum(r[k] for r in rows) for k in
                ("shots", "sweeps", "contacts", "armor_hits", "blade_hits", "lamps", "broken")},
        camera_max_deg=round(max(r["peak"] for r in rows), 5),
    )


def report(directory):
    data, rows = inspect(directory)
    all_ = window(rows)
    envelope = {key: data[key] for key in
                ("device","viewport","seconds","limit","camera","before")}
    for key in ("zone", "tier", "chapter"):
        if key in data:
            envelope[key] = data[key]
    envelope["all"] = all_
    envelope["cold"] = window(rows[:1])
    envelope["first120"] = window([r for r in rows if r["elapsed"] <= 120] or rows[:1])
    envelope["last120"] = window([r for r in rows if r["elapsed"] > rows[-1]["elapsed"] - 120])
    (directory/"stats.json").write_text(json.dumps(envelope, ensure_ascii=False, indent=2)+"\n")
    print("SPANWATCH_PACING_RESULT",directory.name,all_["rounds"],all_["seconds"],
          all_["frame_ms"],all_["counts"],all_["camera_max_deg"])


def extract(directory, ffmpeg, dest):
    data, rows = inspect(directory)
    if len(rows) != 1:
        raise ValueError("One take per movie")
    source = directory / "run.avi"
    first, end = int(data["start"]), int(data["last"])
    inventory = subprocess.run([ffmpeg, "-hide_banner", "-i", str(source)],
                               text=True, capture_output=True).stderr
    rate = float(re.search(r"([.\d]+) fps",inventory).group(1))
    if rate not in (24,30,60) or not 8 <= (end-first) / rate < 18:
        raise ValueError((first, end, rate))
    commands = [ffmpeg, "-nostdin", "-v", "error", "-xerror",
                "-ss", str(first/rate), "-i", str(source), "-t", str((end-first)/rate)]
    subprocess.run(commands+["-vf","scale=in_range=pc:out_range=tv,setsar=1",
        "-c:v","libx264","-pix_fmt","yuv420p","-preset","veryfast","-threads","4",
        "-crf","16","-c:a","aac","-b:a","192k","-movflags","+faststart",str(dest)],check=True)
    subprocess.run(commands+["-vn","-c:a","pcm_s16le",str(directory/"mix.wav")],check=True)
    with wave.open(str(directory/"mix.wav")) as stream:
        length = stream.getnframes() / stream.getframerate()
        assert abs(length - (end-first)/rate) < .05 and stream.getnchannels()==2
    verify(dest, ffmpeg)
    print("SPANWATCH_TAKE_RESULT", dest, round(length, 2), "seconds", rate, "fps")


def verify(movie, ffmpeg):
    subprocess.run([ffmpeg, "-v", "error", "-xerror", "-i", str(movie),
                    "-map", "0", "-f", "null", "-"], check=True)


def compare(earlier, current, ffmpeg, dest):
    # Keep real timing. Freeze the last frame only if the takes differ in length.
    font = "assets/fonts/noto-sans-sc/font.ttf"
    labels = ["A    /    PREVIOUS", "B    /    SPANWATCH"]
    text = ["Before the mobile pass", "Impact pass     +     Relay"]
    filters=[]
    for i in range(2):
        filters.append(
            f"[{i}:v]scale=1280:-2:flags=lanczos,setsar=1,pad=iw:ih+76:0:76:0x071118,"
            f"drawbox=x=25:y=22:w=5:h=32:color=0x{'869895' if not i else 'f4b55c'}:t=fill,"
            f"drawtext=fontfile={font}:text='{labels[i]}':fontcolor=0xffedcc:fontsize=28:x=47:y=20,"
            f"drawtext=fontfile={font}:text='{text[i]}':fontcolor=0xbdcec9:fontsize=26:x=w-tw-32:y=21,"
            f"tpad=stop_mode=clone:stop_duration=1[v{i}]")
    filters.append("[v0][v1]vstack=shortest=1[v]")
    subprocess.run([ffmpeg, "-v", "error", "-xerror", "-i", str(earlier), "-i", str(current),
            "-filter_complex",";".join(filters), "-map", "[v]", "-map", "1:a", "-map", "0:a",
            "-metadata:s:a:0","title=Spanwatch", "-metadata:s:a:1","title=Previous",
            "-disposition:a:0", "default", "-disposition:a:1", "0", "-c:a", "copy",
            "-c:v", "libx264", "-threads", "4", "-preset","veryfast", "-crf","18",
            "-pix_fmt","yuv420p","-movflags","+faststart","-shortest",str(dest)],
            cwd=ROOT, check=True)
    verify(dest, ffmpeg)
    print("SPANWATCH_COMPARISON_RESULT",dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory",type=Path)
    parser.add_argument("--movie",type=Path)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    parser.add_argument("--compare",nargs=2,type=Path,metavar=("PREVIOUS","STACKED"))
    args=parser.parse_args()
    report(args.directory)
    if args.movie:
        extract(args.directory,args.ffmpeg,args.movie)
        if args.compare:
            compare(args.compare[0], args.movie, args.ffmpeg, args.compare[1])

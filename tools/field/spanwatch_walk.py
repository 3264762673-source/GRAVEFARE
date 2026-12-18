"""Trim matched Godot rehearsal takes without changing the internal timeline."""
import argparse
import json
from pathlib import Path
import re
import subprocess


def review(path):
    raw = path.with_suffix(".log").read_text()
    if not re.search(r"SPANWATCH_WALK_RESULT checks=[1-9]\d* failures=0",raw) or "ERROR:" in raw:
        raise ValueError(f"Unverified rehearsal file {path}")
    data = json.loads((path / "result.json").read_text())
    if not data["ok"]:
        raise ValueError("Missing passing result")
    d = data["data"]
    phases = [s["phase"] for s in d["contacts"]]
    if any(k not in phases for k in ("released", "bounce", "pulse", "windup", "contact", "hurt")):
        raise ValueError("Required interaction missing")
    return d


def trim(run, converter):
    data = review(run)
    source = run / "run.avi"
    first, last = data["first"], data["last"]
    info = subprocess.run([converter, "-hide_banner", "-i", str(source)],
                          text=True, capture_output=True).stderr
    if "30 fps" not in info or not 222 <= last-first <= 225:
        raise ValueError("Expected a 30 Hz, 448-tick rehearsal")
    output = run / "approach.mp4"
    subprocess.run([converter, "-loglevel", "error", "-xerror", "-y", "-ss", str(first/30),
        "-i", str(source), "-t", str((last-first)/30), "-vf", "scale=in_range=pc:out_range=tv,setsar=1",
        "-c:v", "libx264", "-preset", "veryfast", "-threads", "3", "-crf", "16", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(output)], check=True)
    subprocess.run([converter, "-v", "error", "-xerror", "-i", str(output), "-f", "null", "-"], check=True)
    print("SPANWATCH_TRIM_RESULT", output, last-first)
    return data


def timeline(data):
    contacts = data["contacts"]
    anchor = contacts[0]["frame"]
    return [(c["phase"], c["frame"] - anchor, c["result"]) for c in contacts]


def stack(first_dir,second_dir,destination,converter):
    first, second = [review(x) for x in (first_dir,second_dir)]
    if first["setup"] != second["setup"] or first["marks"] != second["marks"]:
        raise ValueError("The capture configuration or player path changed")
    if timeline(first) != timeline(second):
        raise ValueError("The relative contact or signal times changed")
    for k in ("first", "last"):
        if first[k]-first["first"] != second[k]-second["first"]:
            raise ValueError("Mismatched frame counts")
    font = "assets/fonts/noto-sans-sc/font.ttf"
    tier = first["setup"]["tier"].upper()
    right = "HUD OFF     /     FIXED EXPOSURE" if first["setup"]["clean"] else "TOUCH     /     GAME AUDIO"
    filters = []
    for index, (label,colour) in enumerate((("BEFORE","9cbbc1"), ("SPANWATCH","ffbe70"))):
        filters.append(f"[{index}:v]pad=iw:ih+62:0:62:0x09151b,"
                       f"drawtext=fontfile={font}:text='{label}    /    {tier}':fontsize=24:"
                       f"fontcolor=0x{colour}:x=30:y=17,"
                       f"drawtext=fontfile={font}:text='{right}':fontsize=21:"
                       f"fontcolor=0xb5cbd0:x=w-tw-30:y=20[v{index}]")
    filters.append("[v0][v1]vstack=inputs=2[stack]")
    subprocess.run([converter,"-v","error","-xerror","-y","-i",str(first_dir/"approach.mp4"),
        "-i",str(second_dir/"approach.mp4"),"-filter_complex",";".join(filters),"-map","[stack]","-map","1:a",
        "-c:v","libx264","-threads","4","-crf","17","-preset","veryfast","-c:a","copy","-movflags","+faststart",
        str(destination)],check=True)
    subprocess.run([converter,"-v","error","-xerror","-i",str(destination),"-f","null","-"],check=True)
    print("SPANWATCH_WALK_AB_RESULT", destination)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("run",type=Path)
    p.add_argument("--ffmpeg",default="ffmpeg")
    p.add_argument("--against",type=Path)
    p.add_argument("--out",type=Path)
    args = p.parse_args()
    trim(args.run,args.ffmpeg)
    if args.against and args.out:
        stack(args.against,args.run,args.out,args.ffmpeg)

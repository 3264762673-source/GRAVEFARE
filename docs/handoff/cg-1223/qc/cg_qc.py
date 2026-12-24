#!/usr/bin/env python3
"""Offline technical checks for one CG shot or one stereo film. No source edits."""
import argparse
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
from fractions import Fraction
from pathlib import Path

FPS = 30
PROFILES = {"review": (1920, 1080), "master": (2560, 1440)}
PROBE = (
    "format=format_name,size,duration,bit_rate:"
    "stream=index,codec_type,codec_name,width,height,sample_aspect_ratio,"
    "display_aspect_ratio,r_frame_rate,avg_frame_rate,nb_frames,pix_fmt,"
    "color_space,color_transfer,color_primaries,color_range,field_order,"
    "start_time,duration,bit_rate,sample_rate,channels,channel_layout:"
    "stream_disposition=attached_pic:stream_side_data=rotation"
)
CLOCK = r"(\d{2,}):([0-5]\d):([0-5]\d),(\d{3})"
STAMP = re.compile(CLOCK + r"\s+-->\s+" + CLOCK)
LOCAL = ["-protocol_whitelist", "file,pipe"]


def parse_args():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("media", type=Path)
    p.add_argument("--profile", required=True, choices=PROFILES)
    p.add_argument("--kind", required=True, choices=("shot", "film"))
    budget = p.add_mutually_exclusive_group()
    budget.add_argument("--frames", type=int, help="Exact decoded frame count including any handles")
    budget.add_argument("--duration", help="Decimal seconds rounded to the nearest frame, halves up")
    p.add_argument("--srt", type=Path, action="append", default=[], help="Repeat for each language")
    p.add_argument("--require-srt", action="store_true", help="Fail if a sidecar has not been provided")
    p.add_argument("--strict-review", action="store_true", help="Exit 3 on unresolved visual flags")
    p.add_argument("--json", type=Path, help="Save UTF-8 report here instead of stdout")
    p.add_argument("--ffmpeg", default=os.environ.get("FFMPEG") or "ffmpeg")
    p.add_argument("--ffprobe", default=os.environ.get("FFPROBE") or "ffprobe")
    a = p.parse_args()
    if a.duration is not None:
        if not re.fullmatch(r"\d+(?:\.\d+)?", a.duration):
            p.error("--duration needs decimal seconds")
        a.frames = int(Fraction(a.duration) * FPS + Fraction(1, 2))
    if a.frames is not None and a.frames < 1:
        p.error("expected length must be at least one frame")
    if a.json:
        targets = [a.media, *a.srt, Path(__file__)]
        if a.json.suffix.lower() != ".json" or a.json.is_symlink() or any(
            a.json.resolve() == f.resolve() or (f.exists() and a.json.exists() and a.json.samefile(f))
            for f in targets
        ):
            p.error("--json must name a separate, non-symlink .json report")
    return a


def fingerprint(path):
    data = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            data.update(block)
    return {"file": path.name, "bytes": path.stat().st_size, "sha256": data.hexdigest()}


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True, errors="replace",
                          stdin=subprocess.DEVNULL, env={**os.environ, "LC_ALL": "C",
                                                        "AV_LOG_FORCE_NOCOLOR": "1"})


def issue(report, code, *, review=False, **evidence):
    report["review" if review else "failures"].append({"code": code, **evidence})


def number(raw):
    try:
        value = float(raw)
    except (TypeError, ValueError):
        return None
    return value if math.isfinite(value) else None


def ms(parts):
    h, m, s, f = map(int, parts)
    return ((h * 60 + m) * 60 + s) * 1000 + f


def subtitles(path, length, report):
    if not path.is_file():
        issue(report, "srt_missing", file=path.name)
        return
    info = dict(fingerprint(path), cues=0, end_ms=0)
    report["subtitles"].append(info)
    try:
        contents = path.read_text(encoding="utf-8-sig").strip()
    except UnicodeError:
        issue(report, "srt_encoding", file=path.name)
        return
    if not contents:
        issue(report, "srt_empty", file=path.name)
        return
    for i, block in enumerate(re.split(r"\n[ \t]*\n+", contents), 1):
        lines = block.splitlines()
        loc = {"file": path.name, "block": i}
        timing = STAMP.fullmatch(lines[1].strip()) if len(lines) >= 2 else None
        if not timing or any("-->" in row for row in lines[2:]):
            issue(report, "srt_syntax", **loc)
            continue
        if lines[0].strip() != str(i):
            issue(report, "srt_sequence", **loc)
        start, end = ms(timing.groups()[:4]), ms(timing.groups()[4:])
        if end <= start or start < info["end_ms"]:
            issue(report, "srt_order_or_overlap", start_ms=start, end_ms=end, **loc)
        if length is not None and end > length * 1000 + 0.5:
            issue(report, "srt_overrun", end_ms=end, **loc)
        visible = [re.sub(r"<[^>]+>", "", row).strip() for row in lines[2:]]
        if not any(visible):
            issue(report, "srt_empty_text", **loc)
        elif len(visible) > 2 or max(map(len, visible)) > 42 or 0 < end - start < 500:
            issue(report, "srt_legibility", review=True, **loc)
        info["cues"] += 1
        info["end_ms"] = max(info["end_ms"], end)


def scan_streams(streams, args, report):
    video = [s for s in streams if s["codec_type"] == "video"
             and not s.get("disposition", {}).get("attached_pic")]
    audio = [s for s in streams if s["codec_type"] == "audio"]
    if len(video) != 1:
        issue(report, "video_count", found=len(video))
    if len(audio) > 1 or (args.kind == "film" and not audio):
        issue(report, "audio_count", found=len(audio))
    if not video:
        return None, None
    v = report["video"] = video[0]
    width, height = v["width"], v["height"]
    low_x, low_y = PROFILES[args.profile]
    if width < low_x or height < low_y:
        issue(report, "resolution", required=[low_x, low_y], found=[width, height])
    if (width * 9 != height * 16 or v.get("sample_aspect_ratio") not in (None, "1:1")
            or v.get("display_aspect_ratio") not in (None, "16:9")
            or any(abs(d.get("rotation", 0)) % 360 for d in v.get("side_data_list", []))):
        issue(report, "aspect_or_rotation")
    if v.get("field_order") not in (None, "unknown", "progressive"):
        issue(report, "interlaced")
    for field in ("avg_frame_rate", "r_frame_rate"):
        rate = v.get(field)
        if rate and rate != "0/0" and Fraction(rate) != FPS:
            issue(report, "fps", field=field, found=rate, required=FPS)
    if not audio:
        return v, None
    a = report["audio"] = audio[0]
    if (str(a.get("sample_rate")) != "48000" or a.get("channels") != 2
            or a.get("channel_layout") not in (None, "stereo")):
        issue(report, "audio_format", review=args.kind == "shot", required="48000 Hz stereo")
    return v, a


def decode(args, stream, report):
    """Decode tracks independently so concurrently written FFmpeg logs cannot interleave."""
    flags = ["-hide_banner", "-nostdin", "-nostats", "-xerror", "-copyts",
             "-err_detect", "explode", *LOCAL, "-i", str(args.media.resolve()),
             "-map", "0:%d" % stream["index"]]
    if stream["codec_type"] == "video":
        vf = ("showinfo=checksum=0,setpts=PTS-STARTPTS,"
              "scale=640:-2:flags=area:out_range=tv,format=yuv420p,"
              "blackframe=amount=98:threshold=26,freezedetect=n=0.001:d=0.5")
        flags += ["-vf", vf, "-fps_mode", "passthrough"]
    else:
        af = "ashowinfo"
        if args.kind == "film":
            af += ",loudnorm=I=-16:TP=-1:LRA=11:print_format=json"
        flags += ["-af", af]
    result = run([args.ffmpeg] + flags + ["-f", "null", "-"])
    if result.returncode:
        issue(report, "decode", stream=stream["index"], diagnostics=result.stderr[-850:])
        return ""
    return result.stderr


def inspect_video(log, v, expected, report):
    clocks = re.findall(r"\[Parsed_showinfo_[^\]]+\]\s+config in time_base: (\d+/\d+)", log)
    frame = r"\[Parsed_showinfo_[^\]]+\]\s+n:\s*(\d+)\s+pts:\s*(-?\d+)\s+pts_time:[^\n]+"
    records = list(re.finditer(frame, log))
    if not records or not clocks:
        raise RuntimeError("Missing decoded frame data. Check the FFmpeg showinfo filter.")
    tick = Fraction(clocks[0])
    count = len(records)
    if int(records[-1].group(1)) + 1 != count and len(clocks) == 1:
        raise RuntimeError("Incomplete frame diagnostics in FFmpeg output")
    start = int(records[0].group(2))
    tolerance = max(float(tick) * 0.501, 1e-6)
    worst, bad, interlaced = 0.0, [], False
    for i, row in enumerate(records):
        drift = abs((int(row.group(2)) - start) * float(tick) - i / FPS)
        worst = max(worst, drift)
        if (drift > tolerance or int(row.group(1)) != i) and len(bad) < 8:
            bad.append(i)
        if re.search(r"\bi:[TB] ", row.group()):
            interlaced = True
    if bad or len(set(clocks)) > 1:
        issue(report, "non_cfr", first_off_grid_frames=bad)
    if interlaced:
        issue(report, "interlaced_frames")
    duration = (int(records[-1].group(2)) - start) * float(tick) + 1 / FPS
    report["timeline"] = {"frames": count, "seconds": round(duration, 6),
                          "start_s": round(start * float(tick), 6), "max_grid_error_ms": round(1000 * worst, 4)}
    if expected is not None and count != expected:
        issue(report, "frame_budget", found=count, required=expected)
    if number(v.get("nb_frames")) not in (None, count):
        issue(report, "incomplete_decode", declared=v["nb_frames"], decoded=count)
    metadata_duration = number(v.get("duration"))
    if metadata_duration is not None and abs(metadata_duration - count / FPS) > tolerance + 1e-5:
        issue(report, "video_duration", declared_s=metadata_duration, expected_s=round(count / FPS, 6))
    return duration


def picture_flags(log, duration, report):
    black = []
    for n in map(int, re.findall(r"\[(?:Parsed_)?blackframe[^\]]+\]\s+frame:(\d+)\s+pblack:", log)):
        if black and black[-1][1] == n:
            black[-1][1] = n + 1
        else:
            black.append([n, n + 1])
    for start, end in black:
        issue(report, "black_frames", review=True, start_frame=start, end_frame_exclusive=end,
              head=start == 0, tail=end == report["timeline"]["frames"])
    pending = None
    for key, value in re.findall(r"lavfi\.freezedetect\.freeze_(start|end):\s*([0-9.eE+-]+)", log):
        if key == "start":
            pending = float(value)
        elif pending is not None:
            issue(report, "freeze", review=True, start_s=pending, end_s=float(value), tail=False)
            pending = None
    if pending is not None:
        issue(report, "freeze", review=True, start_s=pending, end_s=round(duration, 6), tail=True)


def inspect_audio(log, args, duration, report):
    rows = re.findall(r"\[Parsed_ashowinfo_[^\]]+\]\s+n:\d+ pts:-?\d+ pts_time:(\S+)"
                      r".*?rate:(\d+) nb_samples:(\d+)", log)
    if not rows:
        issue(report, "empty_audio")
        return
    rate = int(rows[0][1])
    start = float(rows[0][0])
    end = float(rows[-1][0]) + int(rows[-1][2]) / int(rows[-1][1])
    offset = start - report["timeline"]["start_s"]
    skew = end - (report["timeline"]["start_s"] + duration)
    expected = sum(int(row[2]) for row in rows) / rate
    report["sync"] = {"start_delta_ms": round(offset * 1000, 3), "end_delta_ms": round(skew * 1000, 3),
                      "decoded_audio_seconds": round(expected, 6)}
    if max(abs(offset), abs(skew), abs(expected - duration)) > 1 / FPS + 1e-5:
        issue(report, "av_mismatch", review=args.kind == "shot")
    if args.kind == "shot":
        return
    match = re.search(r'\{\s*"input_i"\s*:[^{}]*\}', log)
    if not match:
        raise RuntimeError("Missing loudnorm input measurements")
    raw = json.loads(match.group())
    loud, peak = number(raw["input_i"]), number(raw["input_tp"])
    report["mix"] = {"integrated_lufs": loud, "true_peak_dbtp": peak, "range_lu": number(raw["input_lra"])}
    if loud is None or abs(loud + 16) > 1:
        issue(report, "loudness", found=loud, allowed=[-17, -15])
    if peak is None or peak > -1:
        issue(report, "true_peak", found=peak, ceiling_dbtp=-1)


def check(args, report):
    if not args.media.is_file():
        issue(report, "missing_input")
        return
    report["source"] = fingerprint(args.media)
    stamp = args.media.stat().st_mtime_ns
    for name, binary in (("ffmpeg", args.ffmpeg), ("ffprobe", args.ffprobe)):
        if not shutil.which(binary):
            raise RuntimeError(f"Missing {name}. Set --{name} to its executable path.")
        version = run([binary, "-version"])
        if version.returncode or not version.stdout.strip():
            raise RuntimeError(f"Cannot run {name} -version")
        report["tools"][name] = version.stdout.splitlines()[0]
    meta = run([args.ffprobe, "-v", "error", *LOCAL, "-show_entries", PROBE,
                "-of", "json", str(args.media.resolve())])
    if meta.returncode or meta.stderr.strip():
        issue(report, "probe", diagnostics=meta.stderr[-700:])
        return
    payload = json.loads(meta.stdout)
    report["format"] = payload.get("format", {})
    v, a = scan_streams(payload.get("streams", []), args, report)
    duration = None
    if v:
        required = {"showinfo", "setpts", "scale", "format", "blackframe", "freezedetect"}
        if a:
            required.add("ashowinfo")
            if args.kind == "film":
                required.add("loudnorm")
        features = run([args.ffmpeg, "-hide_banner", "-filters"])
        supported = {row.split()[1] for row in features.stdout.splitlines() if len(row.split()) > 1}
        missing = sorted(required - supported)
        if missing:
            raise RuntimeError("Full FFmpeg required. Missing filters: " + ", ".join(missing))
        log = decode(args, v, report)
        if log:
            duration = inspect_video(log, v, args.frames, report)
            picture_flags(log, duration, report)
            if a:
                voice = decode(args, a, report)
                if voice:
                    inspect_audio(voice, args, duration, report)
    if args.media.stat().st_mtime_ns != stamp:
        raise RuntimeError("Source changed during measurement. Audit a stable file.")
    if args.require_srt and not args.srt:
        issue(report, "srt_required")
    for path in args.srt:
        subtitles(path, duration, report)
    if not args.srt:
        report["unchecked"].append("SRT sidecar not supplied")
    if args.frames is None:
        report["unchecked"].append("No external frame budget supplied")


def main():
    args = parse_args()
    report = {
        "schema": "gravefare-cg-qc/1", "profile": args.profile, "kind": args.kind,
        "target": {"min_size": PROFILES[args.profile], "fps": FPS, "frames": args.frames},
        "tools": {}, "failures": [], "review": [], "subtitles": [], "unchecked": [],
        "art_approval": "human_review_required"
    }
    try:
        check(args, report)
    except (OSError, KeyError, IndexError, ValueError, ZeroDivisionError, RuntimeError) as exc:
        report["tool_error"] = str(exc)
    if "tool_error" in report:
        code, status = 2, "BLOCKED"
    elif report["failures"]:
        code, status = 1, "FAIL"
    elif report["review"]:
        code, status = (3 if args.strict_review else 0), "REVIEW"
    else:
        code, status = 0, "TECHNICAL_PASS"
    report.update(status=status, exit_code=code)
    text = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    if args.json:
        try:
            args.json.parent.mkdir(parents=True, exist_ok=True)
            args.json.write_text(text, encoding="utf-8")
        except OSError as exc:
            print(str(exc), file=sys.stderr)
            return 2
        print(f"{status}  failures={len(report['failures'])}  review={len(report['review'])}  {args.json}")
    else:
        sys.stdout.write(text)
    return code


if __name__ == "__main__":
    sys.exit(main())

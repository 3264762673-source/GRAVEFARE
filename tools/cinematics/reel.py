#!/usr/bin/env python3
"""Assemble real cg_reel captures. Uses Python's standard library and local FFmpeg."""
from __future__ import annotations

import argparse
import csv
from fractions import Fraction
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
FONT = "assets/fonts/noto-sans-sc/font.ttf"
START, END, RATE, HANDLES = 1533, 1680, 30, 8
COUNT = END - START
MARKS = (53680, 54690, 54740)
CONTACTS = (77, 108)
WINDOW = tuple(i + j for i in CONTACTS for j in range(-2, 3))
POSES = (0, 72, 77, 82, 103, 108, 116, 146)
VIEWS = ("clean", "clay", "side", "front", "plain")
TRANSFORM = ("format=gbrp16le,zscale=pin=709:tin=iec61966-2-1:min=gbr:rin=full:"
             "p=709:t=709:m=709:r=limited:d=error_diffusion")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha(path):
    with path.open("rb") as fp:
        digest = hashlib.sha256()
        for chunk in iter(lambda: fp.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as fp:
        json.dump(value, fp, ensure_ascii=False, indent=2, allow_nan=False)
        fp.write("\n")


def put(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    with src.open("rb") as original, dst.open("xb") as target:
        shutil.copyfileobj(original, target)


def run(args):
    result = subprocess.run([str(v) for v in args], cwd=ROOT, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, text=True, check=False)
    if result.returncode or result.stderr.strip():
        raise RuntimeError(f"{args[0]} failed or logged errors: {result.stderr[-2500:]}")
    return result.stdout


def binary(path):
    resolved = shutil.which(path)
    require(resolved, f"Missing executable {path}")
    return str(Path(resolved).absolute())


def dimensions(path):
    with path.open("rb") as fp:
        start = fp.read(24)
    require(start[:8] == b"\x89PNG\r\n\x1a\n" and start[12:16] == b"IHDR", f"Bad PNG {path}")
    return struct.unpack(">II", start[16:24])


def frames(path, start):
    return ["-framerate", RATE, "-start_number", start, "-i", path / "%06d.png"]


def inspect_capture(folder, preview, track):
    meta = json.loads((folder / "capture.json").read_text(encoding="utf-8"))
    name = meta["view"]
    require(name == folder.name, f"View name mismatch in {folder}")
    require(meta["renderer"] == "gl_compatibility" and meta["scale_3d"] == 1 and meta["fps"] == RATE,
            f"Unexpected renderer, sampling or scale for {name}")
    rows = meta["samples"]
    require(rows, f"No source frames for {name}")
    raster = meta["width"], meta["height"]
    require(raster[0] * 9 == raster[1] * 16, f"Wrong shape for {name}")
    if track:
        require(name == "track" and meta["event"] in (0, 53), "Expected a single continuous track")
        expected = range(rows[0]["frame"], rows[-1]["frame"] + 1)
    else:
        require(meta["event"] == 0 and (name in VIEWS or (preview and name == "baseline")),
                f"Unsupported P15 source {name}. Old POV requires --preview")
        expected = range(START - HANDLES, END + HANDLES)
        if not preview:
            require(raster[0] >= (2560 if name == "clean" else 1920), f"Undersized {name} raster")
    require([v["frame"] for v in rows] == list(expected), f"{name} needs a contiguous {len(expected)}-frame run")
    for row in rows:
        n = row["frame"]
        require(abs(row["clock_s"] - (n + .5) / RATE) < .000001, f"Wrong clock at {name} {n}")
        path = folder / f"{n:06}.png"
        require(row["file"] == path.name and dimensions(path) == raster, f"Frame mismatch at {path}")
        if not track and name != "baseline" and START <= n < END:
            validate_contact(row["contact"], row["clock_s"])
    if not track and name != "baseline":
        require([m["event_ms"] for m in meta["instants"]] == list(MARKS), f"Missing exact markers in {name}")
        for marker in meta["instants"]:
            validate_contact(marker["contact"], marker["event_ms"] / 1000)
    if name in ("side", "front"):
        for key in ("eye_m", "rotation_xyzw", "projection", "size_m", "fov"):
            require(all(row[key] == rows[0][key] for row in rows), f"Unlocked {name} camera: {key}")
    return meta


def validate_contact(contact, clock):
    require(contact.get("phase") and abs(contact["clock_s"] - clock) <= .00005,
            f"Missing contact sample at {clock}")
    require(all(math.isfinite(contact[k]) for k in ("gap_mm", "brace_mm")), f"Bad measurement at {clock}")


def probe(prober, path, size, count, audio=False):
    """Decode every frame, including audio, and check individual PTS, not just stream metadata."""
    report = json.loads(run([prober, "-v", "error", "-show_frames", "-show_streams",
        "-show_entries", "frame=media_type,pts,interlaced_frame,nb_samples:stream=codec_name,"
        "codec_type,width,height,pix_fmt,color_range,color_space,color_transfer,color_primaries,"
        "sample_aspect_ratio,field_order,avg_frame_rate,time_base,nb_frames,sample_rate,channels,duration_ts",
        "-of", "json", path]))
    streams = report["streams"]
    require([s["codec_type"] for s in streams] == (["video", "audio"] if audio else ["video"]),
            f"Unexpected streams in {path.name}")
    video = streams[0]
    decoded = [f for f in report["frames"] if f["media_type"] == "video"]
    require(len(decoded) == int(video["nb_frames"]) == count, f"Frame count in {path.name}")
    require((video["width"], video["height"]) == tuple(size) and video["sample_aspect_ratio"] == "1:1",
            f"Raster / SAR in {path.name}")
    require(video["field_order"] == "progressive" and video["avg_frame_rate"] == "30/1", f"Scan / rate in {path.name}")
    require(video["color_range"] == "tv" and all(video[k] == "bt709" for k in
            ("color_space", "color_transfer", "color_primaries")), f"Color tags in {path.name}")
    step = Fraction(video["time_base"])
    pts = [f["pts"] for f in decoded]
    require(all(Fraction(i, RATE) == p * step for i, p in enumerate(pts))
            and all(f["interlaced_frame"] == 0 for f in decoded), f"Nonuniform PTS or interlace in {path.name}")
    require(video["duration_ts"] * step == Fraction(count, RATE), f"Video duration in {path.name}")
    result = {"sha256": sha(path), "streams": streams, "decoded_frames": count, "pts": pts}
    if audio:
        soundtrack = streams[1]
        sound = [f for f in report["frames"] if f["media_type"] == "audio"]
        require(soundtrack["sample_rate"] == "48000" and soundtrack["channels"] == 2,
                "Expected stereo audio at 48 kHz")
        samples = sum(f["nb_samples"] for f in sound)
        require(sound[0]["pts"] == 0 and abs(samples - count * 1600) <= 1600,
                "Audio start or decoded length outside one frame")
        require(abs(soundtrack["duration_ts"] * Fraction(soundtrack["time_base"])
                    - Fraction(count, RATE)) <= Fraction(1, RATE), "Audio stream duration outside one frame")
        result["decoded_audio_samples"] = samples
    return result


class Reel:
    def __init__(self, args):
        self.args = args
        self.out = args.out.resolve()
        self.ff = binary(args.ffmpeg)
        self.prober = binary(args.ffprobe)
        self.font = ROOT / FONT
        filters = run([self.ff, "-v", "error", "-filters"])
        require(all(n in filters for n in ("zscale", "drawtext", "tile", "drawbox")),
                "A full FFmpeg build with zscale, drawtext, drawbox and tile is required. Pass --ffmpeg PATH")
        self.prefix = ("preview_" if args.preview else "") + "P15_" + args.version
        self.products = {}
        self.views = {}
        self.contact_tables = {}
        self.diagnostics = []
        self.qc = self.out / "qc" / self.prefix
        self.capture_info = {}
        self.controls = {}

    def ffmpeg(self, *args):
        run([self.ff, "-v", "error", "-xerror", "-nostdin", "-n", "-filter_threads", "3", *args])

    def load(self):
        for check in self.args.capture:
            check = check.resolve()
            report = json.loads((check / "result.json").read_text(encoding="utf-8"))
            log = (check / "log.txt").read_text(encoding="utf-8", errors="replace")
            require(report["ok"] is True and re.search(r"CG_REEL_RESULT checks=\d+ failures=0", log),
                    f"Failed check or missing result marker in {check}")
            for name in report["data"]["views"]:
                require(name in (*VIEWS, "baseline", "track") and name not in self.views, f"Unexpected view {name}")
                folder = check / name
                meta = inspect_capture(folder, self.args.preview, self.args.track)
                self.views[name] = (folder, meta)
                self.capture_info[name] = {"run_id": check.name, "engine": meta["engine"],
                    "renderer": meta["renderer"], "size": [meta["width"], meta["height"]],
                    "source_sha256": meta["source_sha256"]}
        if not self.args.track:
            if not self.args.preview:
                require(set(VIEWS[:4]) <= self.views.keys(), "Require clean, clay, side and front for P15")
            if "baseline" in self.views:
                require(len(self.views) == 1, "Do not mix the old baseline and integrated views")
            first = next(iter(self.views.values()))[1]
            for name, (_, meta) in self.views.items():
                require(meta["source_sha256"] == first["source_sha256"], "Inconsistent source revisions")
                if name == "baseline":
                    continue
                self.compare_takes(meta, first)
        else:
            meta = self.views["track"][1]
            self.prefix = "event%d_%06d_%06d" % (meta["event"], meta["samples"][0]["frame"],
                                                 meta["samples"][-1]["frame"] + 1)
            self.qc = self.out / "qc" / self.prefix
        for folder in self.args.controls:
            folder = folder.resolve()
            report = json.loads((folder / "result.json").read_text(encoding="utf-8"))
            log = (folder / "log.txt").read_text(encoding="utf-8", errors="replace")
            require(report["ok"] is True and re.search(r"CG_REEL_RESULT checks=\d+ failures=0", log),
                    f"Failed controls check in {folder}")
            data = report["data"]["controls"]
            mode = data["exit"]
            require(mode in ("return", "skip") and mode not in self.controls, "Expected distinct controls runs")
            require(0 < data["first_motion_frame"] <= 10, "No post-film response")
            take = report["data"]["views"][0]
            require(take in (*VIEWS, "track", "baseline"), "Unknown controls view")
            checked = json.loads((folder / take / "capture.json").read_text(encoding="utf-8"))
            runtime = {k: v for k, v in first["source_sha256"].items() if k.startswith("game/")}
            require(all(checked["source_sha256"].get(k) == v for k, v in runtime.items()),
                    "Different film source in controls check")
            self.controls[mode] = (folder, data)
        if self.args.mix:
            require("clean" in self.views or "baseline" in self.views, "Mix requires a POV")
            info = json.loads(run([self.prober, "-v", "error", "-show_streams", "-of", "json",
                                   self.args.mix.resolve()]))["streams"]
            require(len(info) == 1 and info[0]["sample_rate"] == "48000" and info[0]["channels"] == 2
                    and info[0]["duration_ts"] * Fraction(info[0]["time_base"]) == Fraction(COUNT, RATE),
                    "Supply exactly 235200 samples of 48 kHz stereo audio")
        require(not self.qc.exists(), f"Output already exists: {self.qc}. Use fresh destination or version")

    def compare_takes(self, meta, first):
        maxima = {"gap_mm": 0.0, "brace_mm": 0.0}
        for row, other in zip(meta["samples"], first["samples"]):
            if START <= row["frame"] < END:
                a, b = row["contact"], other["contact"]
                for key in maxima:
                    maxima[key] = max(maxima[key], abs(a[key] - b[key]))
        self.capture_info[meta["view"]]["max_delta_from_first_view_mm"] = maxima
        if max(maxima.values()) > .1:
            self.diagnostics.append({"view": meta["view"], "delta_mm": maxima,
                                     "review": "Compare measurements across cameras"})
        by_frame = {r["local"]: r for r in meta["samples"] if "contact" in r}
        self.contact_tables[meta["view"]] = by_frame
        if len(self.contact_tables) == 1:
            for marker in meta["instants"][:2]:
                gap = marker["contact"]["gap_mm"]
                if abs(gap) > 3:
                    self.diagnostics.append({"event_ms": marker["event_ms"], "gap_mm": gap,
                                             "review": "Contact gap exceeds 3 mm"})
            # Keep geometric warnings visible even when editorial encoding succeeds.
            for local in CONTACTS:
                gap = by_frame[local]["contact"]["gap_mm"]
                if abs(gap) > 3:
                    self.diagnostics.append({"frame": local, "gap_mm": gap, "review": "Review sampled contact"})

    def product(self, area, suffix):
        path = self.out / area / f"{self.prefix}_{suffix}"
        path.parent.mkdir(parents=True, exist_ok=True)
        return path

    def verified(self, path, size, count, audio=False):
        data = probe(self.prober, path, size, count, audio)
        self.products[str(path.relative_to(self.out))] = data
        print(f"{path.name}  {count} frames  {size[0]}x{size[1]}  {'stereo' if audio else 'silent'}", flush=True)

    def movie(self, name, master=False, timecode=False):
        folder, meta = self.views[name]
        width, height = meta["width"], meta["height"]
        start = meta["samples"][0]["frame"] if self.args.track else START
        count = len(meta["samples"]) if self.args.track else COUNT
        label = "timecode" if timecode else name
        path = self.product("master" if master else "review", f"{label}.mp4")
        fmt = "yuv444p10le" if master else "yuv420p"
        graphics = []
        if timecode:
            size = max(14, height // 36)
            options = (f"drawtext=fontfile={FONT}:fontsize={size}:fontcolor=white:"
                       "borderw=1:bordercolor=white@0.35:box=1:boxcolor=black@0.80:boxborderw=8")
            graphics = [options + r":text='P15    L%{eif\:n\:d\:3}    M%{eif\:n+1533\:d\:4}':x=w*.035:y=h*.91",
                        options + r":timecode='00\:00\:51\:03':timecode_rate=30:x=w-tw-w*.035:y=h*.91"]
        vf = ",".join(graphics + [TRANSFORM, f"format={fmt}", "setsar=1"])
        self.ffmpeg(*frames(folder, start), "-vf", vf, "-frames:v", count, "-an",
                    "-c:v", "libx264", "-threads", 4, "-preset", self.args.preset,
                    "-crf", 9 if master else self.args.crf, "-pix_fmt", fmt,
                    "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                    "-color_range", "tv", "-video_track_timescale", 30000, "-movflags", "+faststart", path)
        self.verified(path, (width, height), count)
        return path

    def mux(self, video, size):
        path = self.product("review", "mix.mp4")
        self.ffmpeg("-i", video, "-i", self.args.mix.resolve(), "-map", "0:v:0", "-map", "1:a:0",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", path)
        self.verified(path, size, COUNT, audio=True)


    def panel(self, name, indices, columns, kind):
        """Annotated reference copies. Every tile comes from a named original PNG."""
        folder, meta = self.views[name]
        cell = min(meta["width"], 560 if columns == 5 else 640)
        high = cell * 9 // 16
        h = high + 54
        path = self.product("review", f"{name}_{kind}.png")
        inputs, layers = [], []
        for idx, local in enumerate(indices):
            n = local + START
            inputs.extend(["-i", folder / f"{n:06d}.png"])
            contact = self.contact_tables.get(name, {}).get(local, {}).get("contact")
            chain = [f"[{idx}:v]scale={cell}:{high}:flags=lanczos", "format=rgb24",
                     f"pad={cell}:{h}:0:0:color=0x111923"]
            left = 14
            text = f"{name.upper()}    M{n:04d}   L{local:03d}"
            if kind == "continuity":
                text = ("P14" if local < 0 else "P16" if local >= COUNT else "P15") + f"    M{n:04d}"
            if contact:
                text += f"    {contact['gap_mm']:+.2f} mm"
                point, span = contact.get("contact_px"), contact.get("ruler_10mm_px")
                if point and span and name in ("side", "front"):
                    factor = cell / meta["width"]
                    x, y, ruler = round(point[0] * factor), round(point[1] * factor), round(span * factor)
                    if 0 <= x < cell and 0 <= y < high:
                        # Draw a ring-shaped square around the contact instead of obscuring it.
                        chain.append(f"drawbox=x={x-9}:y={y-9}:w=19:h=19:t=2:color=0x9EFFDC")
                    if 3 <= ruler <= cell // 4:
                        origin = cell - ruler - 18
                        chain.append(f"drawbox=x={origin}:y={high-18}:w={ruler}:h=3:t=fill:color=0x9EFFDC")
                        chain.append(f"drawtext=fontfile={FONT}:fontsize=14:text='10 mm':"
                                     f"x={origin-54}:y={high-26}:box=1:boxcolor=black@0.65:fontcolor=0x9EFFDC")
            highlight = "0xFFBF73" if local in CONTACTS else "0xF0F5FA"
            chain.append(f"drawtext=fontfile={FONT}:fontsize={min(20,cell//19)}:borderw=1:bordercolor={highlight}@0.40:"
                         f"text='{text}':fontcolor={highlight}:x={left}:y={high+14}[tile{idx}]")
            layers.append(",".join(chain))
        layout = "|".join(f"{i % columns * cell}_{i // columns * h}" for i in range(len(indices)))
        tiles = "".join(f"[tile{i}]" for i in range(len(indices)))
        layers.append(f"{tiles}xstack=inputs={len(indices)}:layout={layout}[panel]")
        self.ffmpeg(*inputs, "-filter_complex_threads", "3", "-filter_complex", ";".join(layers),
                    "-map", "[panel]", "-frames:v", 1, "-update", 1, path)
        require(dimensions(path) == (columns * cell, (len(indices) // columns) * h), "Unexpected panel extent")

    def evidence(self, name):
        folder, meta = self.views[name]
        audit = self.qc / f"{name}_capture.json"
        put(folder / "capture.json", audit)
        table = self.qc / f"{name}_frames.csv"
        with table.open("x", newline="", encoding="utf-8") as stream:
            writer = csv.writer(stream)
            writer.writerow(("frame", "local", "clock_s", "region", "phase", "gap_mm", "brace_mm",
                             "eye_x_m", "eye_y_m", "eye_z_m", "fov_deg", "projection", "png_sha256"))
            previous = None
            for row in meta["samples"]:
                n = row["frame"]
                origin = folder / row["file"]
                area = "track" if self.args.track else "head" if n < START else "tail" if n >= END else "cut"
                fingerprint = sha(origin)
                contact = row.get("contact", {})
                writer.writerow((n, row.get("local", ""), row["clock_s"], area, contact.get("phase", ""),
                    contact.get("gap_mm", ""), contact.get("brace_mm", ""), *row["eye_m"],
                    row["fov"], row["projection"], fingerprint))
                if previous == fingerprint:
                    self.diagnostics.append({"view": name, "frame": n, "review": "Consecutive identical PNGs"})
                previous = fingerprint
                if area in ("head", "tail"):
                    put(origin, self.out / "master" / "handles" / name / area / origin.name)
                if area == "cut" and n - START in WINDOW:
                    put(origin, self.out / "review" / "contacts" / name / f"L{n-START:03d}_M{n:04d}.png")
        if not self.args.track:
            self.panel(name, POSES, 4, "poses")
            self.panel(name, WINDOW, 5, "contacts")
            if name in ("clean", "baseline", "side"):
                self.panel(name, (-1, 0, COUNT-1, COUNT), 2, "continuity")

    def control_evidence(self):
        """Pair frame -1 with +0, -2 with +1, ... in a separate QC-only sheet."""
        for mode, (folder, _) in self.controls.items():
            put(folder / "handoff.json", self.qc / f"{mode}.json")
            if mode == "return" or "return" not in self.controls:
                put(folder / "visor_54950.png", self.qc / "game_visor_54950.png")
            if mode != "return":
                continue
            handoff = folder / "handoff"
            for i in range(10):
                for name in (f"before_{i+1:02d}.png", f"after_{i:02d}.png"):
                    put(handoff / name, self.qc / "handoff" / name)
            labels = (f"drawtext=fontfile={FONT}:fontsize=16:fontcolor=white:"
                      r"text='FILM -%{eif\:n+1\:d\:2}     PLAY +%{eif\:n\:d\:2}':"
                      "x=12:y=h-28:borderw=1:bordercolor=white@0.35")
            chain = ("[0:v][1:v]blend=all_expr='(A+B)/2':shortest=1,scale=480:270:flags=lanczos,"
                     f"pad=480:306:0:0:color=0x111923,{labels},tile=5x2[panel]")
            self.ffmpeg("-start_number", 1, "-i", handoff / "before_%02d.png",
                        "-start_number", 0, "-i", handoff / "after_%02d.png",
                        "-filter_complex_threads", 2, "-filter_complex", chain,
                        "-map", "[panel]", "-frames:v", 1, "-update", 1, self.qc / "handoff.png")
            require(dimensions(self.qc / "handoff.png") == (2400, 612), "Missing handoff overlay")

    def assemble(self):
        self.load()
        self.control_evidence()
        for name, (folder, meta) in self.views.items():
            self.evidence(name)
            video = self.movie(name)
            if name in ("clean", "baseline"):
                self.movie(name, master=True)
                self.movie(name, timecode=True)
                if self.args.mix:
                    self.mux(video, (meta["width"], meta["height"]))
        report = {
            "id": self.prefix, "review_state": "human_review_required",
            "preview": self.args.preview, "source": self.capture_info,
            "color": {"input": "Full-range sRGB / BT.709 primaries, native Godot PNG",
                      "output": "SDR BT.709 transfer, matrix and primaries, TV range",
                      "filter": TRANSFORM, "panels": "sRGB PNG, for inspection only"},
            "editorial": {"fps": RATE, "frame_sampling": "midpoint", "cut": None if self.args.track else [START, END],
                          "marker_ms": [] if self.args.track else list(MARKS)},
            "settings": {"ffmpeg": run([self.ff, "-v", "error", "-version"]).splitlines()[0],
                         "ffprobe": run([self.prober, "-v", "error", "-version"]).splitlines()[0],
                         "tool_sha256": sha(Path(__file__)), "font": FONT, "font_sha256": sha(self.font),
                         "crf": self.args.crf, "preset": self.args.preset, "master_crf": 9},
            "mix_sha256": sha(self.args.mix) if self.args.mix else None,
            "controls": {k: dict(run_id=f.name, **d) for k, (f, d) in self.controls.items()},
            "products": self.products, "review": self.diagnostics,
        }
        save(self.qc / "decode.json", report)
        print(f"CG_REEL_ENCODE videos={len(self.products)} review_notes={len(self.diagnostics)} "
              f"report={self.qc / 'decode.json'}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", action="append", type=Path, required=True,
                        help="Complete CHECK_OUT folder. Repeat for independent view runs")
    parser.add_argument("--out", type=Path, required=True, help="Version folder. Never overwrites output files")
    parser.add_argument("--controls", type=Path, action="append", default=[],
                        help="Optional verify=1 or verify=return CHECK_OUT. Repeat to include both")
    parser.add_argument("--ffmpeg", default=os.getenv("FFMPEG", "ffmpeg"))
    parser.add_argument("--ffprobe", default=os.getenv("FFPROBE", "ffprobe"))
    parser.add_argument("--mix", type=Path, help="Optional separate 48 kHz stereo mix, exactly 235200 samples")
    parser.add_argument("--version", default="v001")
    parser.add_argument("--preset", default="fast", choices=["veryfast", "fast", "medium", "slow"])
    parser.add_argument("--crf", type=int, default=15, choices=range(0, 24))
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--preview", action="store_true", help="Explicitly allow low-resolution and baseline runs")
    mode.add_argument("--track", action="store_true", help="Encode a contiguous non-P15 event range")
    args = parser.parse_args()
    require(re.fullmatch(r"v[0-9]{3,}", args.version), "Expected version v001 or later")
    require(not (args.track and args.mix), "P15 mix cannot be used on a different timeline")
    require(not (args.track and args.controls), "Controls require a P15 capture")
    Reel(args).assemble()


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError, RuntimeError, IndexError) as exc:
        sys.exit(f"CG_REEL_ERROR {exc}")

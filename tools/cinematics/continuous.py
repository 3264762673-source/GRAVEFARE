#!/usr/bin/env python3
"""Assemble native event plates, applying only the sampled House Shutter in linear light."""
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
import struct
import subprocess
import sys
import tempfile

from reel import FONT, RATE, ROOT, binary, dimensions, probe, put, require, run, save, sha

BOUNDS = {
    0: (0, 94, 166, 210, 329, 414, 542, 702, 882, 1034, 1110, 1242, 1323, 1419, 1533, 1680, 1792, 1914),
    53: (0, 51, 102, 210, 339, 432, 501),
}
POSES = {
    0: (72, 126, 195, 295, 357, 514, 654, 760, 950, 1091, 1200, 1310, 1380, 1500,
        1610, 1641, 1734, 1913),
    53: (27, 75, 156, 274, 385, 450),
}
CLOCK = r"(\d{2,}):([0-5]\d):([0-5]\d),(\d{3})"
TIMES = re.compile(CLOCK + r"\s+-->\s+" + CLOCK)
TO_LINEAR = ("format=gbrp16le,zscale=pin=709:tin=iec61966-2-1:min=gbr:rin=full:"
             "p=709:t=linear:m=gbr:r=full,format=gbrp16le")
TO_VIDEO = ("zscale=pin=709:tin=linear:min=gbr:rin=full:p=709:t=709:m=709:"
            "r=limited:d=error_diffusion,format=yuv444p10le,setsar=1")


def tc(n):
    return f"{n // 108000:02}:{n // 1800 % 60:02}:{n // 30 % 60:02}:{n % 30:02}"


def caption_check(path, count):
    def ms(groups):
        h, m, s, tail = map(int, groups)
        return ((h * 60 + m) * 60 + s) * 1000 + tail

    end = 0
    for i, part in enumerate(re.split(r"\n[ \t]*\n+", path.read_text(encoding="utf-8-sig").strip()), 1):
        lines = part.splitlines()
        stamp = TIMES.fullmatch(lines[1].strip()) if len(lines) > 2 else None
        require(stamp and lines[0].strip() == str(i) and "-->" not in "".join(lines[2:])
                and re.sub(r"<[^>]+>", "", "".join(lines[2:])).strip(), f"Invalid SRT block {i}")
        start, stop = ms(stamp.groups()[:4]), ms(stamp.groups()[4:])
        require(end <= start < stop <= round(count * 1000 / RATE), f"SRT outside picture or overlaps at {i}")
        end = stop
    return {"sha256": sha(path), "cues": i, "end_ms": end}


def check_source(table, event):
    required = ["tests/induction/cg_track.gd", "tests/induction/cg_reel.gd",
                "game/induction/orders.gd", "game/induction/FilmTrack.tscn"]
    required += (["game/induction/FrontLine.tscn", "game/induction/front_line.gd",
                  "game/induction/cg/knock_study.gd"] if event == 0 else
                 ["game/greyline/coach/LastSeat.tscn", "game/greyline/through/ThroughOrders.tscn"])
    require(all(name in table for name in required), "Missing scene or clock fingerprint")
    for name, digest in table.items():
        path = (ROOT / name).resolve()
        require(path.is_relative_to(ROOT) and path.is_file() and sha(path) == digest,
                f"Capture source changed or missing: {name}")


def check_row(row, n, event, first_draw):
    t = (n + .5) / RATE
    require(row["frame"] == n and row["draw"] == first_draw + n and abs(row["clock_s"] - t) < 1e-7,
            f"Check master frame, render draw or sample clock at {n}")
    rgba = row["shutter_rgba"]
    require(len(rgba) == 4 and all(math.isfinite(v) for v in rgba)
            and all(0 <= v <= 1 for v in rgba[:3]) and row["alpha"] == min(max(rgba[3], 0), 1),
            f"Bad shutter at {n}")
    require(row["projection"] == 0 and 0 < row["fov"] < 180 and 0 < row["near_m"] < row["far_m"]
            and len(row["eye_m"]) == 3 and all(math.isfinite(v) for v in row["eye_m"])
            and len(row["rotation_xyzw"]) == 4 and abs(math.hypot(*row["rotation_xyzw"]) - 1) < .0001
            and row["mask"] > 0, f"Invalid camera at {n}")
    if event == 53:
        require(abs(row["rain_s"] - 14.6 - t) < .0001, f"Carriage clock at {n}")
        require(row["Key_energy"] > 0 and row["Rim_energy"] > 0, f"Missing coach light at {n}")
    elif t < 59.72:
        require(max(abs(row[k] - t) for k in ("foam_s", "mist_s")) < .0001, f"Sea clock at {n}")


def read_check(path):
    check = json.loads((path / "result.json").read_text(encoding="utf-8"))
    log = (path / "log.txt").read_text(encoding="utf-8", errors="replace")
    require(check["ok"] is True and check["data"]["views"] == ["track"] and not check["data"]["failures"]
            and re.search(r"CG_REEL_RESULT checks=\d+ failures=0", log)
            and not re.search(r"(?:SCRIPT )?ERROR:", log), f"Unsuccessful Studio check {path.name}")
    folder = path / "track"
    data = json.loads((folder / "capture.json").read_text(encoding="utf-8"))
    rows = data["samples"]
    event = data["event"]
    start, width, height = data["preroll_frames"], data["width"], data["height"]
    require(event in BOUNDS and check["data"]["event"] == event and data["view"] == "track"
            and data["renderer"] == "gl_compatibility" and data["scale_3d"] == 1 and data["fps"] == RATE
            and data["storage"] in ("raw", "png") and data["pixel_format"] == "rgb24"
            and width >= 320 and width * 9 == height * 16 and width % 32 == 0, "Invalid track or native raster")
    require(rows and check["data"]["frames_per_view"] == len(rows)
            and 0 <= start < start + len(rows) <= BOUNDS[event][-1], "Bad capture interval")
    if start:
        check_row(data["previous"], start - 1, event, data["first_draw"])
    stride = width * height * 3
    if data["storage"] == "raw":
        require((folder / "plate.rgb").stat().st_size == len(rows) * stride, "Raw plate length mismatch")
    for i, row in enumerate(rows):
        n = i + start
        check_row(row, n, event, data["first_draw"])
        if data["storage"] == "raw":
            require(row["byte_offset"] == i * stride, f"Wrong byte offset at {n}")
        else:
            require(row["file"] == f"{n:06}.png" and dimensions(folder / row["file"]) == (width, height),
                    f"Invalid PNG at {n}")
    return folder, data


def check_seam(a, b):
    keys = ("clock_s", "frame", "rgb_sha256", "alpha", "shutter_rgba", "eye_m", "rotation_xyzw",
            "mask", "projection", "fov", "near_m", "far_m", "foam_s", "mist_s", "rain_s",
            "Key_energy", "Rim_energy")
    for key in keys:
        require(a.get(key) == b.get(key),
                f"Pre-roll mismatch at frame {a['frame']} ({key}). Re-capture in one pass.")


def cards(path, event):
    section = "P" if event == 0 else "R"
    bounds = BOUNDS[event]
    with path.open(encoding="utf-8-sig") as stream:
        selected = [r for r in csv.DictReader(stream) if r["section"] == section]
    require(len(selected) == len(bounds) - 1, "Missing card(s) in shot table")
    output = {}
    for i, row in enumerate(selected):
        span = bounds[i:i + 2]
        require(row["id"] == f"{section}{i + 1:02}" and int(row["sequence"]) == event
                and row["type"] == "continuous_film"
                and (int(row["frame_in"]), int(row["frame_out_exclusive"])) == span,
                f"Incorrect event or range in card {row['id']}")
        require(re.fullmatch(r"[\w ]+", row["title"]), "Unexpected title characters")
        for n in range(*span):
            output[n] = row["id"], row["title"]
    return output


def linear(value):
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


def layer(path, rows, alpha):
    # Tiny planar, full-range 16-bit fields. Only the two uniform fields are
    # expanded. Every source RGB frame keeps its own native camera raster.
    with path.open("xb") as fp:
        for row in rows:
            fields = ([row["alpha"]] * 3 if alpha else
                      [linear(row["shutter_rgba"][index]) for index in (1, 2, 0)])
            for value in fields:
                fp.write(struct.pack("<H", round(65535 * value)) * 4)


def raw_frames(ff, folder, data):
    stride = data["width"] * data["height"] * 3
    rows = data["samples"]
    if data["storage"] == "raw":
        with (folder / "plate.rgb").open("rb") as plate:
            for row in rows:
                yield row, plate.read(stride)
        return
    command = [ff, "-v", "error", "-xerror", "-nostdin", "-framerate", "30",
               "-start_number", str(rows[0]["frame"]), "-i", folder / "%06d.png",
               "-frames:v", str(len(rows)), "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as reader:
        try:
            for row in rows:
                yield row, reader.stdout.read(stride)
        finally:
            reader.stdout.close()
        require(reader.wait() == 0, "Failed to decode PNG plate")


class Continuous:
    def __init__(self, args):
        self.args = args
        self.ff = binary(args.ffmpeg)
        self.prober = binary(args.ffprobe)
        self.out = args.out.resolve()
        self.chunks = [read_check(path.resolve()) for path in args.capture]
        first = self.chunks[0][1]
        self.event = first["event"]
        self.width, self.height = first["width"], first["height"]
        self.start = first["preroll_frames"]
        self.cards = cards(args.shots, self.event)
        self.rows, self.boundaries = [], []
        self.report = {"event": self.event, "shots_sha256": sha(args.shots),
                       "source_sha256": first["source_sha256"], "products": {}, "chunks": [],
                       "review": [], "exposure": "House Shutter RGBA, linear 16-bit RGB composite",
                       "assembly_sha256": sha(Path(__file__)), "library_sha256": sha(Path(__file__).with_name("reel.py"))}
        required = ("event", "engine", "renderer", "width", "height", "msaa_3d", "adapter", "seed", "source_sha256")
        for folder, data in self.chunks:
            require(all(data[k] == first[k] for k in required), f"Inconsistent capture in {folder.parent.name}")
            if self.rows:
                check_seam(self.rows[-1], data["previous"])
                self.boundaries.append(data["preroll_frames"])
            self.report["chunks"].append({"run_id": folder.parent.name,
                                          "preroll": data["preroll_frames"],
                                          "frames": len(data["samples"]),
                                          "trace_sha256": sha(folder / "capture.json")})
            self.rows.extend(data["samples"])
        self.count = len(self.rows)
        self.end = self.start + self.count
        self.report["range"] = [self.start, self.end]
        require([r["frame"] for r in self.rows] == list(range(self.start, self.end)), "Missing or overlapping chunks")
        if not args.preview:
            require(self.start == 0 and self.end == BOUNDS[self.event][-1] and self.width >= 2560,
                    "Production assembly needs the entire event and native 2560x1440 or greater")
        check_source(first["source_sha256"], self.event)
        name = "Prologue" if self.event == 0 else "LastSeat_offline"
        self.prefix = ("preview_" if args.preview else "") + name + "_" + args.version
        self.qc = self.out / "qc" / self.prefix
        require(not self.qc.exists(), f"Choose a fresh output directory or version. Found {self.qc}")
        if args.srt:
            self.report["english"] = caption_check(args.srt, self.count)
        if args.mix:
            details = json.loads(run([self.prober, "-v", "error", "-show_streams", "-show_format",
                                      "-of", "json", args.mix.resolve()]))
            streams = details["streams"]
            require(details["format"]["format_name"] == "wav" and len(streams) == 1
                    and streams[0]["codec_name"].startswith("pcm_") and streams[0]["channels"] == 2
                    and streams[0]["sample_rate"] == "48000" and
                    streams[0]["duration_ts"] * Fraction(streams[0]["time_base"]) == Fraction(self.count, RATE),
                    f"Supply a stereo PCM WAV at 48000 Hz with exactly {1600 * self.count} samples per channel")
            self.report["mix_sha256"] = sha(args.mix)
        filters = run([self.ff, "-v", "error", "-filters"])
        require(all(f in filters for f in ("zscale", "maskedmerge", "drawtext", "tile", "signalstats")),
                "Full FFmpeg with zscale, maskedmerge, drawtext, tile and signalstats required")

    def path(self, name, area="review"):
        return self.out / area / f"{self.prefix}_{name}"

    def ffmpeg(self, *args):
        return run([self.ff, "-v", "error", "-xerror", "-n", "-nostdin", "-filter_threads", 3, *args])

    def encode(self, label, target, master=False):
        return ["-map", label, "-an", "-c:v", "libx264", "-threads", 4, "-preset", self.args.preset,
                "-crf", 9 if master else 15, "-pix_fmt", "yuv444p10le" if master else "yuv420p",
                "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                "-color_range", "tv", "-fps_mode", "passthrough", "-video_track_timescale", 30000,
                "-movflags", "+faststart", target]

    def movies(self):
        w, h = self.width, self.height
        text = (f"drawtext=fontfile={FONT}:fontsize={max(14, h // 31)}:fontcolor=white:borderw=1:bordercolor=white@0.55:"
                "box=1:boxcolor=black@0.80:boxborderw=8")
        code = tc(self.start).replace(":", r"\:")
        number = rf"M%{{eif\:n+{self.start}\:d\:4}}"
        graph = (f"[0:v]{TO_LINEAR}[lit];"
                 f"[1:v]scale={w}:{h}:flags=neighbor,format=gbrp16le[ink];"
                 f"[2:v]scale={w}:{h}:flags=neighbor,format=gbrp16le[mask];"
                 f"[lit][ink][mask]maskedmerge=planes=7,{TO_VIDEO},split=2[m][review];"
                 f"[review]format=yuv420p,split=2[v][ref];"
                 f"[ref]{text}:text='E{self.event:02}    {number}':x=w*.035:y=h*.91,"
                 f"{text}:timecode='{code}':timecode_rate=30:x=w-tw-w*.035:y=h*.91[tc]")
        command = [self.ff, "-v", "error", "-nostdin", "-xerror", "-n", "-filter_complex_threads", 4,
                   "-f", "rawvideo", "-pixel_format", "rgb24", "-video_size", f"{w}x{h}",
                   "-framerate", RATE, "-i", "pipe:0"]
        for name in ("ink", "alpha"):
            path = self.qc / (name + ".gbrp16le")
            layer(path, self.rows, name == "alpha")
            command += ["-f", "rawvideo", "-pixel_format", "gbrp16le", "-video_size", "2x2",
                        "-framerate", RATE, "-i", path]
        command += ["-filter_complex", graph]
        command += self.encode("[m]", self.path("clean.mp4", "master"), True)
        command += self.encode("[v]", self.path("clean.mp4"))
        command += self.encode("[tc]", self.path("timecode.mp4"))
        with tempfile.TemporaryFile(dir=self.qc) as errors, subprocess.Popen(
                list(map(str, command)), cwd=ROOT, stdin=subprocess.PIPE, stderr=errors) as movie:
            try:
                for folder, data in self.chunks:
                    for row, rgb in raw_frames(self.ff, folder, data):
                        n = row["frame"]
                        require(len(rgb) == w * h * 3 and hashlib.sha256(rgb).hexdigest() == row["rgb_sha256"],
                                f"Raw RGB checksum error at {n}")
                        if n in (self.start, self.end - 1):
                            require(len(set(rgb[::997])) > 8, f"Empty raw picture at {n}")
                        movie.stdin.write(rgb)
                        if (n + 1) % 150 == 0:
                            print(f"Encoded input through M{n:04}", flush=True)
                movie.stdin.close()
            except BrokenPipeError:
                pass
            finally:
                if not movie.stdin.closed:
                    movie.stdin.close()
            code = movie.wait()
            errors.seek(0)
            message = errors.read().decode("utf-8", "replace")
            require(code == 0 and not message.strip(), f"FFmpeg stopped ({code}) {message[-2000:]}")

    def sheet(self, name, frames, columns, cell):
        # Select each frame directly from the decoded review copy. Labels and
        # timecodes stay on the dark gutters, outside the photographic raster.
        cell = min(self.width, cell)
        high = 9 * cell // 16
        strip, gap, margin = 58, 10, 18
        columns = min(columns, len(frames))
        wide = columns * cell + (columns - 1) * gap + margin * 2
        deep = math.ceil(len(frames) / columns)
        title = min(38, wide // 26)
        label = min(23, cell // 22)
        select = "+".join(f"eq(n,{n - self.start})" for n in frames)
        chain = [f"select='{select}'",
                 f"zscale=pin=709:tin=709:min=709:rin=limited:p=709:t=iec61966-2-1:m=gbr:r=full:"
                 f"d=error_diffusion:w={cell}:h={high}:f=lanczos", "format=gbrp", "format=rgb24",
                 f"pad={cell}:{high + strip}:0:0:color=0x15212C"]

        def caption(text, color, size, x, y, index=None):
            guard = "" if index is None else f":enable='eq(n,{index})'"
            chain.append(f"drawtext=fontfile={FONT}:text='{text}':fontcolor=0x{color}:"
                         f"fontsize={size}:borderw=1:bordercolor=0x{color}@0.48:x={x}:y={y}{guard}")

        for i, n in enumerate(frames):
            key, title_zh = self.cards[n]
            if n in (1610, 1641):
                title_zh += "   第一击" if n == 1610 else "   第二击"
            accent = "F8B457" if key == "P15" else "8BD6DE"
            caption(key, accent, label + 1, 16, high + 16, i)
            caption(title_zh, "F1F4F6", label, label * 3 + 8, high + 16, i)
            caption(f"M{n:04}", "BDD3E3", label, "w-tw-16", high + 16, i)
        chain += [f"tile={columns}x{deep}:nb_frames={len(frames)}:padding={gap}:margin={margin}:color=0x09121B",
                  "pad=iw:ih+104:0:104:color=0x09121B", "drawbox=x=18:y=20:w=6:h=62:color=0xF8B457:t=fill"]
        title_zh = "南岸防线" if self.event == 0 else "末座车厢"
        note = "动作分解" if name == "poses" else "镜头衔接"
        if self.args.preview:
            note = "取帧短测"
        caption(f"LAST TRAIN OUT   /   {title_zh}    {note}", "EFF6FA", title, 42, 14)
        info = f"{self.args.version.upper()}     {self.width} x {self.height}     30 FPS     M{self.start:04} - M{self.end-1:04}"
        caption(info, "89B3C5", min(21, wide // 34), 42, 63)
        if wide >= 1220:
            heading = "SOUTH BANK" if self.event == 0 else "OFFLINE TIMING"
            caption(heading, "F8B457", 23, "w-tw-22", 30)
        raster = wide, deep * (high + strip) + (deep - 1) * gap + margin * 2 + 104
        return ",".join(chain), raster

    def inspect(self):
        if self.args.preview:
            poses = sorted({self.start, (self.start + self.end) // 2, self.end - 1})
        else:
            poses = list(POSES[self.event])
        joins = sorted(set(BOUNDS[self.event][1:-1]).union(self.boundaries))
        edges = [n for edge in joins if self.start < edge < self.end for n in (edge - 1, edge)]
        sheets = [("poses", poses, 3, 736)]
        if edges:
            sheets.append(("boundaries", sorted(set(edges)), 4, 544))
        graphics, outputs, sizes = [], [], {}
        self.report["sheets"] = {}
        for name, indices, columns, cell in sheets:
            chain, size = self.sheet(name, indices, columns, cell)
            target = self.path(name + ".png")
            self.report["sheets"][name] = indices
            graphics.append(f"[{name}]{chain}[{name}_out]")
            outputs.extend(["-map", f"[{name}_out]", "-frames:v", 1, "-update", 1, target])
            sizes[target] = size
        labels = "".join(f"[{s[0]}]" for s in sheets)
        graphics.insert(0, f"[0:v]split={len(sheets)+1}{labels}[analysis]")
        graphics.append("[analysis]scale=640:360:flags=area,signalstats,metadata=mode=print:file=-[signals]")
        metadata = self.ffmpeg("-i", self.path("clean.mp4"), "-filter_complex_threads", 3,
                               "-filter_complex", ";".join(graphics), *outputs, "-map", "[signals]", "-f", "null", "-")
        for target, size in sizes.items():
            require(dimensions(target) == size, f"Unexpected sheet size in {target.name}")
            self.report["products"][str(target.relative_to(self.out))] = {"sha256": sha(target), "pixels": size}
        signals = []
        for line in metadata.splitlines():
            if line.startswith("frame:"):
                require(int(line.split()[0][6:]) == len(signals), "Non-consecutive signal trace")
                signals.append({})
            elif line.startswith("lavfi.signalstats."):
                key, value = line.split("=")
                signals[-1][key.rsplit(".", 1)[1]] = float(value)
        require(len(signals) == self.count, "Incomplete signal trace")
        self.trace(signals, joins)

    def trace(self, signals, joins):
        report = self.report
        report["seams"] = []
        report["identical_raw_frame_pairs"] = []
        with (self.qc / "frames.csv").open("x", newline="", encoding="utf-8") as fp:
            table = csv.writer(fp)
            table.writerow(("master", "card", "tc_30", "clock_s", "x_m", "y_m", "z_m", "fov_deg",
                            "step_m", "turn_deg", "shutter_r", "shutter_g", "shutter_b",
                            "shutter_raw", "alpha", "foam_s", "mist_s", "rain_s", "YMIN", "YAVG",
                            "YMAX", "YDIF", "raw_rgb_sha256"))
            for i, (row, stats) in enumerate(zip(self.rows, signals)):
                n = row["frame"]
                last = self.rows[max(0, i - 1)]
                shift = math.dist(row["eye_m"], last["eye_m"])
                a, b = row["rotation_xyzw"], last["rotation_xyzw"]
                cosine = sum(x * y for x, y in zip(a, b)) / (math.hypot(*a) * math.hypot(*b))
                angle = math.degrees(2 * math.acos(min(1, abs(cosine))))
                if i and last["rgb_sha256"] == row["rgb_sha256"]:
                    report["identical_raw_frame_pairs"].append([n - 1, n])
                if i and n in joins:
                    report["seams"].append({"at": n, "chunk": n in self.boundaries,
                                            "step_m": shift, "turn_deg": angle, "YAVG": stats["YAVG"],
                                            "YDIF": stats["YDIF"], "alpha": row["alpha"]})
                if (shift > 1 or angle > 10 or abs(last["fov"] - row["fov"]) > 4 or stats["YDIF"] > 35):
                    report["review"].append({"frame": n, "reason": "inspect camera or luminance step",
                                             "card_boundary": n in BOUNDS[self.event], "alpha": row["alpha"]})
                table.writerow([n, self.cards[n][0], tc(n), row["clock_s"], *row["eye_m"], row["fov"],
                                shift, angle, *row["shutter_rgba"], row["alpha"],
                                *[row.get(k, "") for k in ("foam_s", "mist_s", "rain_s")],
                                *[stats[k] for k in ("YMIN", "YAVG", "YMAX", "YDIF")], row["rgb_sha256"]])
        report["ends"] = {k: {"clock_s": self.rows[i]["clock_s"], "alpha": self.rows[i]["alpha"],
                              "YAVG": signals[i]["YAVG"], "rgb_sha256": self.rows[i]["rgb_sha256"]}
                          for k, i in (("first", 0), ("last", -1))}

    def assemble(self):
        clean = self.path("clean.mp4")
        movies = [clean, self.path("clean.mp4", "master"), self.path("timecode.mp4")]
        if self.args.mix:
            movies.append(self.path("mix.mp4"))
        sidecar = (self.path("mix.en.srt") if self.args.mix else self.path("clean.en.srt"))
        targets = movies + [self.path("poses.png"), self.path("boundaries.png")]
        if self.args.srt:
            targets.append(sidecar)
        for target in targets:
            require(not target.exists(), f"Refusing overwrite of {target}")
            target.parent.mkdir(parents=True, exist_ok=True)
        self.qc.mkdir(parents=True)
        for folder, data in self.chunks:
            put(folder / "capture.json", self.qc / ("capture_%06d.json" % data["preroll_frames"]))
        with (self.qc / "cards.csv").open("x", newline="", encoding="utf-8") as fp:
            table = csv.writer(fp)
            table.writerow(("card", "title", "start", "end_exclusive", "with_handles_start",
                            "with_handles_end_exclusive"))
            for left, right in zip(BOUNDS[self.event], BOUNDS[self.event][1:]):
                if left < self.end and right > self.start:
                    table.writerow([*self.cards[left], max(self.start, left), min(self.end, right),
                                    max(self.start, left - 8), min(self.end, right + 8)])
        print(f"{self.prefix}   M{self.start:04} - M{self.end - 1:04}   {self.width} x {self.height}", flush=True)
        self.movies()
        if self.args.mix:
            self.ffmpeg("-i", clean, "-i", self.args.mix.resolve(), "-map", "0:v:0", "-map", "1:a:0",
                        "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", movies[-1])
        if self.args.srt:
            put(self.args.srt, sidecar)
            self.report["english"]["file"] = str(sidecar.relative_to(self.out))
        for video in movies:
            info = probe(self.prober, video, (self.width, self.height), self.count, video == self.path("mix.mp4"))
            require(info["streams"][0]["pix_fmt"] == ("yuv444p10le" if video == movies[1] else "yuv420p"),
                    f"Unexpected pixel format in {video}")
            self.report["products"][str(video.relative_to(self.out))] = info
            print(f"{video.parent.name}/{video.name}   {self.count} frames verified", flush=True)
        self.inspect()
        save(self.qc / "manifest.json", self.report)
        print(f"CG_TRACK_RESULT frames={self.count} chunks={len(self.chunks)} "
              f"review_steps={len(self.report['review'])} failures=0")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", required=True, type=Path, action="append",
                        help="Studio CHECK_OUT. Repeat in increasing event order for consecutive chunks")
    parser.add_argument("--out", required=True, type=Path, help="Fresh version folder, may contain external stems")
    parser.add_argument("--shots", type=Path, default=ROOT / "docs/handoff/cg-1223/shots/shots.csv")
    parser.add_argument("--mix", type=Path, help="Optional 48 kHz stereo PCM WAV for this exact interval")
    parser.add_argument("--srt", type=Path, help="Optional separate English subtitle file, relative to this interval")
    parser.add_argument("--ffmpeg", default=os.environ.get("FFMPEG") or "ffmpeg")
    parser.add_argument("--ffprobe", default=os.environ.get("FFPROBE") or "ffprobe")
    parser.add_argument("--preset", default="veryfast",
                        choices=("ultrafast", "superfast", "veryfast", "faster", "fast", "medium", "slow"))
    parser.add_argument("--version", default="v001")
    parser.add_argument("--preview", action="store_true", help="Allow short or reduced-raster technical tests")
    args = parser.parse_args()
    require(re.fullmatch(r"v[0-9]{3}", args.version), "Expected a version such as v001")
    Continuous(args).assemble()


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, KeyError, IndexError, TypeError, ZeroDivisionError) as error:
        print(f"CG_TRACK_ERROR {error}", file=sys.stderr)
        sys.exit(1)

#!/usr/bin/env python3
"""Cut, caption and verify both Last Train Out chapters from one uninterrupted engine take.

Run in the project root with Python 3.11+, NumPy, SciPy and imageio-ffmpeg.
The supplied FFMPEG path takes precedence over imageio-ffmpeg. Use a build
with zscale, libx264, mov_text and ebur128. See docs/field-study/seven/48h.md.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import shutil
import subprocess
import sys
import tempfile

import numpy as np
from scipy import signal
from scipy.io import wavfile

ROOT = Path.cwd()
PROOFS = ROOT / "tmp" / "seven" / "night-service"
TEMPLATE = Path(__file__).with_suffix(".html")


def ffmpeg_path() -> Path:
    exe = os.environ.get("FFMPEG")
    if not exe:
        try:
            import imageio_ffmpeg

            exe = imageio_ffmpeg.get_ffmpeg_exe()
        except ImportError:
            exe = shutil.which("ffmpeg")
    if not exe:
        raise FileNotFoundError("Set FFMPEG or install imageio-ffmpeg")
    return Path(shutil.which(exe) or exe).resolve()


FF = ffmpeg_path()
FPS, RATE = 30, 48000
SPF = RATE // FPS
NAME = "Night-Service"
TITLE = "Last Train Out | Night Service"
STORY = ROOT / "game/induction/last_train_story.gd"
CATALOG = ROOT / "localization/messages.json"
MOVIE_WARNING = re.compile(
    r"WARNING: Current available space on disk is low \(\d+(?:\.\d+)? [KMGT]iB\)\. "
    r"MovieWriter will fail during movie recording if the disk runs out of available space\."
)
DELAY = {"listen": 0.8, "escape": 0.5}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def save(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")


def load(path):
    return json.loads(path.read_bytes())


def fingerprints(paths):
    result = {}
    for p in paths:
        with p.open("rb") as reader:
            result[p.name] = hashlib.file_digest(reader, "sha256").hexdigest()
    return result


def cues():
    catalog = load(CATALOG)["messages"]
    line_re = re.compile(
        r'Beat\.new\("(\w+)", ([0-9.]+), &"\w+", &"(\w+)", &"\w*", "([^"]+)", '
        r'preload\("res://audio/rail_english/(\w+)\.wav"\)\)'
    )
    lines = {}
    for key, duration, role, body, wav in line_re.findall(STORY.read_text(encoding="utf-8")):
        labels = catalog["train." + role]["translations"]
        words = catalog["train.line." + key]["translations"]
        speaker = (
            labels["en"].rsplit("/", 1)[-1].strip().title().replace("Young Passenger", "Young passenger")
        )
        speaker_zh = labels["zh"].rsplit("·", 1)[-1].strip()
        require(key == wav and words["en"] == body, f"script and catalog disagree for {key}")
        require((ROOT / "audio/rail_english" / (key + ".wav")).is_file(), f"missing source for {key}")
        require(key not in lines, f"duplicate beat {key}")
        lines[key] = (
            round(float(duration) * FPS),
            {"en": body, "zh": words["zh"], "speaker": speaker, "speaker_zh": speaker_zh},
        )
    # Preserve story order. The second branch uses the alternate pair.
    expected = [key for key in lines if key not in {"steel", "above"}]
    require(len(lines) == 32 and len(expected) == 30, "story count")
    return lines, expected


def inspect_log(log, play):
    text = log.read_text(encoding="utf-8")
    notices = []
    for message in text.splitlines():
        if re.search(
            r"WARNING:|ERROR:|SCRIPT ERROR|CHECK FAILED|leaked at exit|\[(?:WARN|ERROR)\]", message, re.I
        ):
            require(
                play and MOVIE_WARNING.fullmatch(message.strip()),
                f"Unexpected {log.name} diagnostic: {message}",
            )
            notices.append(message.strip())
            print("SOURCE NOTICE", message.strip(), flush=True)
    require(len(notices) <= 1, "unexpected number of MovieWriter notices")
    markers = re.findall(r"^FIELD_THROUGH_RESULT checks=([1-9]\d*) failures=0$", text, re.M)
    require(len(markers) == 1, f"{log} missing a unique successful marker")
    return text, int(markers[0]), notices


def plan(src):
    receipt = load(src / "summary.json")
    result = load(src / "play/result.json")
    play = result["data"]
    require(receipt["ok"] and receipt["phase"] == "done" and result["ok"], "through run was not accepted")
    require(play["phase"] == "play" and not play["failures"], "unsuccessful play run")
    opt = receipt["options"]
    require(
        opt["lang"] == "en" and opt["movie"] and opt["cuts"] == "watch" and not opt["headless"],
        "expected an English MovieWriter run with all scenes",
    )
    require(
        opt["fps"] == FPS and opt["size"] == "1280x720" and play["viewport"] == [1280, 720],
        "expected a 1280x720 take at 30 fps",
    )
    require(receipt["levels"] == play["levels"] == ["field_belfry", "field_foundry"], "chapter receipt")
    require(not receipt["deaths"] and not play["deaths"], "the two-chapter take must be uninterrupted")
    text, checks, notices = inspect_log(src / "play/run.log", True)
    require(checks == play["passes"], "play marker disagrees with result")
    _, restart_checks, _ = inspect_log(src / "restart/run.log", False)
    require(receipt["checks"] >= checks + restart_checks, "incomplete summary")
    require("Movie Maker mode enabled, recording movie in 1280×720 @ 30 FPS..." in text, "movie settings")
    require(re.search(r"^FIELD_MOVIE_AUDIO nodes=[1-9]\d* driver=Dummy$", text, re.M), "no movie mixer")
    ends = re.findall(r"^Done recording movie at path: .*run\.avi\s*\n(\d+) frames at 30 FPS ", text, re.M)
    require(len(ends) == 1, "MovieWriter did not report completion")
    total = int(ends[0])
    entries = play["timeline"]
    require(
        entries == [json.loads(m) for m in re.findall(r"^THROUGH (\{.*\})$", text, re.M)],
        "timeline log mismatch",
    )
    frames = [row["render"] for row in entries]
    require(frames == sorted(frames) and 0 <= min(frames) <= max(frames) < total, "bad render clock")
    marks = {row["event"]: row["render"] for row in entries}
    require(len(marks) == len(entries), "unexpected duplicate render marker")
    require(
        marks["menu"]
        < marks["tap InductionButton"]
        < marks["report1"]
        < marks["tap Next"]
        <= marks["cut 20"]
        < marks["report2"]
        < marks["tap Menu"]
        < marks["returned"],
        "chapter order",
    )
    lines, expected = cues()
    if "cut 22" in marks:
        expected = [{"vent": "steel", "down": "above"}.get(k, k) for k in expected]
    keys = [k.removeprefix("voice ") for k in marks if k.startswith("voice ")]
    require(keys == expected == receipt["voices"] == play["voices"], "dialogue order or count")
    # The driver waits 36 physics ticks after boot before marking the menu.
    # Keep at most 12 of those rendered frames, never the loading screen.
    start = max(0, marks["menu"] - 12, marks["tap InductionButton"] - 51)
    end = marks["tap Menu"]
    count = end - start
    require(count > 0 and end - marks["report2"] > 12, "invalid trim or report hold")
    events = []
    timings = {}
    for key in keys:
        marker = marks["voice " + key] - start
        # The log marks AudioStreamPlayer.playing. Captions appear on the
        # shot boundary before the authored radio or station lead-in.
        frame = marker - round(DELAY.get(key, 0.11) * FPS)
        length, event = lines[key]
        stop = min(count, frame + length)
        for name, tick in marks.items():
            if tick > marker + start and name.startswith(("play ", "report", "cut ")):
                stop = min(stop, tick - start)
        if events:
            events[-1]["end"] = min(events[-1]["end"], frame)
        events.append({"frame": frame, "end": stop, **event})
        timings[key] = {"voice": marker, "shot": frame}
    for key, event in zip(keys, events):
        length = lines[key][0]
        span = event["end"] - event["frame"]
        require(
            0 <= event["frame"] < event["end"] <= count and length - 3 <= span <= length,
            f"unexpected span for {key}, got {span} frames, expected {length}",
        )
        timings[key]["end"] = event["end"]
    chapters = []

    def chapter(marker, en, zh, kind):
        local = marks[marker] - start if isinstance(marker, str) else marker
        require(0 <= local < count and (not chapters or local > chapters[-1]["frame"]), f"chapter order {en}")
        chapters.append({"frame": local, "en": en, "zh": zh, "type": kind})

    chapter(0, "Belfry", "钟楼", "story")
    chapter("play 1", "First contact", "初次交锋", "action")
    chapter("cut 5", "Raise the bridge", "升起吊桥", "story")
    chapter("play 8", "Hold the relay", "守住中继站", "action")
    chapter("cut 9", "The bell", "钟声", "story")
    chapter("play 10", "South bank", "南岸", "action")
    chapter("report1", "Belfry report", "钟楼战报", "report")
    chapter("cut 20", "Foundry", "铸造厂", "story")
    chapter(timings["asks"]["end"], "Two valves", "两道阀门", "action")
    chapter(timings["welcome"]["end"], "Central door", "中央大门", "action")
    chapter("cut 24", "A window seat", "靠窗的座位", "story")
    chapter("report2", "Foundry report", "铸造厂战报", "report")
    info = {"fps": FPS, "frames": count, "chapters": chapters, "events": events}
    raw = {
        "total": total,
        "first": start,
        "last": end,
        "menu_frames": marks["tap InductionButton"] - start,
        "stills": still_frames(marks, start, end),
        "timing": timings,
        "checks": checks,
        "source_notices": notices,
        "revision": receipt.get("base"),
    }
    return info, raw


def timecode(frame):
    seconds, ms = divmod(round(frame * 1000 / FPS), 1000)
    minutes, sec = divmod(seconds, 60)
    hour, minute = divmod(minutes, 60)
    return f"{hour:02d}:{minute:02d}:{sec:02d},{ms:03d}"


def subtitles(events, lang):
    return "".join(
        f"{num}\n{timecode(row['frame'])} --> {timecode(row['end'])}\n{row[lang]}\n\n"
        for num, row in enumerate(events, 1)
    )


def write_sidecars(out, info):
    save(out / "service.json", info)
    for lang in ("en", "zh"):
        (out / f"{NAME}.{lang}.srt").write_text(subtitles(info["events"], lang), encoding="utf-8")


def ffmpeg(label, args, proof, progress=False, frames=None):
    cmd = [
        str(FF),
        "-nostdin",
        "-n",
        "-hide_banner",
        "-loglevel",
        "level+info",
        "-nostats",
        "-xerror",
        "-stats_period",
        "5",
    ]
    progress_path = proof / f"{label}.progress"
    if progress:
        cmd.extend(["-progress", str(progress_path)])
    cmd.extend(str(arg) for arg in args)
    save(proof / f"{label}.command.json", cmd)
    run = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    log = run.stderr.decode(errors="replace")
    logfile = proof / f"{label}.log"
    logfile.write_text(log, encoding="utf-8")
    diagnostics = re.findall(r"^.*\[(?:error|warning|fatal|panic)\].*$", log, re.M | re.I)
    require(
        run.returncode == 0 and not diagnostics,
        f"{label} failed or warned. Review {logfile}\n" + "\n".join(diagnostics[:4] or log.splitlines()[-4:]),
    )
    status = {}
    if progress:
        changes = progress_path.read_text().strip().splitlines()
        require(changes[-1] == "progress=end", f"{label} incomplete")
        final = dict(line.split("=", 1) for line in changes if "=" in line)
        status = {key: int(final[key]) for key in ("frame", "dup_frames", "drop_frames", "out_time_us")}
        require(
            status["frame"] == frames and not status["dup_frames"] and not status["drop_frames"],
            f"{label} expected {frames} unique frames, got {status}",
        )
        # MP4 progress can end on the last subtitle. Verify duration on decode.
        if label != "encode":
            require(abs(status["out_time_us"] - frames / FPS * 1e6) <= 42000, f"{label} duration disagrees")
    return log, run.stdout, status


def avi_input(movie):
    # MovieWriter PCM carries a channel count but no speaker mask. Validate
    # that stereo header before declaring FL/FR to avoid a guessed layout.
    with movie.open("rb") as f:
        header = f.read(65536)
    require(header.startswith(b"RIFF") and header[8:12] == b"AVI ", "expected a RIFF AVI")
    chunks = header.split(b"movi", 1)[0]
    require(
        b"auds" in chunks and struct.pack("<HHIIHH", 1, 2, RATE, 4 * RATE, 4, 16) in chunks,
        "expected uncompressed stereo PCM, 16-bit at 48000 Hz",
    )
    return ["-ch_layout:a:0", "stereo", "-i", movie]


def decode(movie, frames, proof, avi):
    kind = "raw" if avi else "delivery"
    print(f"{kind.upper()}_DECODE_START frames={frames}", flush=True)
    inputs = avi_input(movie) if avi else ["-i", movie]
    filters = "[0:a:0]asplit=2[all][pcm];[all]ebur128=peak=true:framelog=verbose[meter]"
    log, audio, status = ffmpeg(
        kind,
        [
            "-threads:v",
            4,
            *inputs,
            "-filter_complex_threads",
            2,
            "-filter_complex",
            filters,
            "-map",
            "0:v:0",
            "-map",
            "[meter]",
            "-fps_mode",
            "passthrough",
            "-f",
            "null",
            os.devnull,
            "-map",
            "[pcm]",
            "-ac",
            1,
            "-ar",
            RATE,
            "-f",
            "f32le",
            "pipe:1",
        ],
        proof,
        True,
        frames,
    )
    header = log.split("Stream mapping:", 1)[0]
    streams = [ln.strip() for ln in header.splitlines() if "Stream #0:" in ln]
    require(len(streams) == (2 if avi else 4), f"{kind} unexpected streams {streams}")
    status["streams"] = streams
    require("1280x720" in streams[0] and "30 fps" in streams[0], f"{kind} video format")
    require("48000 Hz, stereo" in streams[1], f"{kind} sample format")
    if avi:
        require(
            "Video: mjpeg" in streams[0] and "yuvj420p(pc, bt470bg" in streams[0],
            "expected full-range 601 MJPEG",
        )
        require("Audio: pcm_s16le" in streams[1], "expected PCM")
    else:
        require(
            "Video: h264" in streams[0] and "yuv420p(tv, bt709" in streams[0], "expected AVC, limited 709"
        )
        require("(eng): Audio: aac" in streams[1], "English AAC label")
        for stream, lang in zip(streams[2:], ("eng", "zho")):
            require(
                f"({lang}): Subtitle: mov_text" in stream
                and "(default)" not in stream
                and "(forced)" not in stream,
                f"subtitle disposition or language {stream}",
            )
        with movie.open("rb") as reader:
            require(reader.read(1 << 16).find(b"moov") > 0, "missing front-loaded MP4 index")
    pcm = np.frombuffer(audio, dtype="<f4")
    require(np.isfinite(pcm).all(), f"{kind} non-finite audio")
    expected = frames * SPF
    require(
        0 <= len(pcm) - expected <= (0 if avi else 1024),
        f"{kind} audio length {len(pcm)} expected {expected} samples plus at most one AAC pad",
    )
    status["audio_frames"] = len(pcm)
    summary = log.rsplit("Summary:", 1)[-1]
    for key, tag, unit in (("lufs", "I", "LUFS"), ("lra", "LRA", "LU"), ("dbtp", "Peak", "dBFS")):
        value = re.search(rf"^\s*{tag}:\s*([-+0-9.]+) {unit}", summary, re.M)
        require(value is not None, f"{kind} EBU {tag} missing")
        status[key] = float(value.group(1))
    save(proof / f"{kind}.json", status)
    print(
        f"{kind.upper()}_DECODE_RESULT frames={frames} drops=0 duplicates=0 samples={len(pcm)} "
        f"LUFS={status['lufs']} dBTP={status['dbtp']}",
        flush=True,
    )
    return status, pcm[:expected]


def boxes(data, lo, hi):
    pos = lo
    while pos + 8 <= hi:
        size, name = struct.unpack_from(">I4s", data, pos)
        header = 8
        if size == 1:
            size = struct.unpack_from(">Q", data, pos + 8)[0]
            header = 16
        require(header <= size <= hi - pos, f"invalid {name!r} atom length")
        yield name, pos + header, pos + size
        pos += size
    require(pos == hi, "incomplete atom")


def finish_mux(path, count, proof):
    # FFmpeg 7.1's MP4 muxer marks the first text track enabled even with
    # both dispositions explicitly cleared. Do not alter timing or payload.
    # Operate only on the MP4 just written to the new destination.
    with path.open("r+b") as fp:
        fsize = os.fstat(fp.fileno()).st_size
        pos = 0
        while pos + 8 <= fsize:
            size, kind = struct.unpack(">I4s", fp.read(8))
            require(8 <= size <= fsize - pos, "invalid front atom")
            if kind == b"moov":
                break
            require(kind != b"mdat", "index not before media")
            pos += size
            fp.seek(pos)
        require(kind == b"moov" and size < 16 * 1024 * 1024, "missing or excessive MP4 index")
        buf = fp.read(size - 8)

        def child(parent, name):
            heads = [(x, y) for k, x, y in boxes(buf, *parent) if k == name]
            require(len(heads) == 1, f"expected a single {name!r} in track")
            return heads[0]

        tracks = []
        edits = []
        for k, x, y in boxes(buf, 0, len(buf)):
            if k != b"trak":
                continue
            at = child((x, y), b"tkhd")[0] + 3
            media = child((x, y), b"mdia")
            handler = child(media, b"hdlr")[0] + 8
            kind = buf[handler : handler + 4]
            flags = buf[at]
            upd = flags
            if kind in (b"sbtl", b"subt", b"text"):
                upd &= ~1
                if flags != upd:
                    edits.append((at, upd))
            elif kind == b"vide":
                mdhd = child(media, b"mdhd")[0]
                if buf[mdhd] == 0:
                    scale, units = struct.unpack_from(">II", buf, mdhd + 12)
                else:
                    scale, units = struct.unpack_from(">IQ", buf, mdhd + 20)
                stbl = child(child(media, b"minf"), b"stbl")
                timing, limit = child(stbl, b"stts")
                entries = struct.unpack_from(">I", buf, timing + 4)[0]
                require(limit - timing == 8 + entries * 8 and scale > 0, "invalid sample time table")
                samples = list(struct.iter_unpack(">II", buf[timing + 8 : limit]))
                require(
                    sum(n for n, dt in samples) == count and all(dt * FPS == scale for n, dt in samples),
                    "video time table is not constant 30 FPS",
                )
                require(units * FPS == count * scale, "video track duration")
            tracks.append({"handler": kind.decode("ascii"), "before": flags, "after": upd})
        require(
            [t["handler"] for t in tracks[:2]] == ["vide", "soun"]
            and len(tracks) == 4
            and all(t["handler"] in ("text", "sbtl", "subt") for t in tracks[2:]),
            "MP4 track order",
        )
        require([t["after"] & 1 for t in tracks] == [1, 1, 0, 0], "track selection")
        for at, new in edits:
            fp.seek(pos + 8 + at)
            fp.write(bytes([new]))
    save(proof / "tracks.json", tracks)
    print(f"TRACK_RESULT samples={count} fps=30 disabled_text_flags={len(edits)}", flush=True)


def encode(movie, out, raw, proof):
    begin, end = raw["first"], raw["last"]
    n = end - begin
    print(f"ENCODE_START raw=[{begin},{end}) frames={n} length={n / FPS:.3f}s", flush=True)
    # Full-range JPEG luma uses BT.601 coefficients. Convert matrix and
    # range while retaining the original transfer function and primaries.
    video = (
        f"trim=start_frame={begin}:end_frame={end},setpts=PTS-STARTPTS,"
        "zscale=matrixin=470bg:matrix=709:rangein=full:range=limited,"
        "format=yuv420p,setsar=1,"
        "setparams=range=tv:colorspace=bt709:color_primaries=bt709:color_trc=bt709,"
        f"fade=t=in:s=0:n=6,fade=t=out:s={n - 7}:n=6"
    )
    audio = (
        f"atrim=start_sample={begin * SPF}:end_sample={end * SPF},asetpts=PTS-STARTPTS,"
        f"afade=t=in:ss=0:ns={6 * SPF},afade=t=out:ss={(n - 6) * SPF}:ns={6 * SPF - 1}"
    )
    _, _, status = ffmpeg(
        "encode",
        [
            "-threads:v",
            4,
            *avi_input(movie),
            "-i",
            out / f"{NAME}.en.srt",
            "-i",
            out / f"{NAME}.zh.srt",
            "-map",
            "0:v:0",
            "-map",
            "0:a:0",
            "-map",
            "1:s:0",
            "-map",
            "2:s:0",
            "-map_metadata",
            "-1",
            "-filter_threads",
            2,
            "-vf",
            video,
            "-af",
            audio,
            "-fps_mode",
            "cfr",
            "-r:v",
            FPS,
            "-c:v",
            "libx264",
            "-threads:v",
            4,
            "-preset",
            "fast",
            "-crf",
            20,
            "-g",
            45,
            "-color_range",
            "tv",
            "-colorspace",
            "bt709",
            "-color_primaries",
            "bt709",
            "-color_trc",
            "bt709",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-b:a",
            "192k",
            "-metadata:s:a:0",
            "language=eng",
            "-c:s",
            "mov_text",
            "-metadata:s:s:0",
            "language=eng",
            "-metadata:s:s:1",
            "language=zho",
            "-disposition:s:0",
            "0",
            "-disposition:s:1",
            "0",
            "-movflags",
            "+faststart",
            "-metadata",
            f"title={TITLE}",
            "-metadata",
            "comment=Continuous two-chapter engine capture. Scripted play with English dialogue and optional subtitles.",
            out / f"{NAME}.mp4",
        ],
        proof,
        True,
        n,
    )
    finish_mux(out / f"{NAME}.mp4", n, proof)
    print(f"ENCODE_RESULT frames={status['frame']} drops=0 duplicates=0", flush=True)
    return status


def verify_subs(movie, out, events, proof):
    for i, lang in enumerate(("en", "zh")):
        expected = subtitles(events, lang)
        require(
            (out / f"{NAME}.{lang}.srt").read_text(encoding="utf-8") == expected, f"{lang} sidecar changed"
        )
        _, content, _ = ffmpeg(lang, ["-i", movie, "-map", f"0:s:{i}", "-f", "srt", "pipe:1"], proof)
        actual = content.decode("utf-8").replace("\r\n", "\n")
        (proof / f"{lang}.parsed.srt").write_text(actual, encoding="utf-8")
        require(actual.strip() == expected.strip(), f"{lang} muxed timing or text mismatch")
    print(f"MUXED_TEXT_RESULT tracks=2 cues={2 * len(events)} default=off", flush=True)


def correlation(u, v):
    # Float64 accumulation per short block, independent of the encoded gain.
    x = np.asarray(u, dtype=np.float64)
    y = np.asarray(v, dtype=np.float64)
    x = x - x.mean()
    y = y - y.mean()
    return float(np.dot(x, y) / math.sqrt(max(1e-30, np.dot(x, x) * np.dot(y, y))))


def compare_mix(source, encoded):
    # Compare the same samples after removing both authored fades and AAC edges.
    left = 8 * SPF
    right = len(source) - left
    stats = []
    for start in range(left, right, 4 * RATE):
        end = min(start + 4 * RATE, right)
        a = source[start:end].astype(np.float64)
        b = encoded[start:end].astype(np.float64)
        energy = np.mean(a * a)
        if len(a) >= RATE // 2 and energy > 1e-6:
            stats.append(
                {
                    "start": round(start / RATE, 3),
                    "r": round(correlation(a, b), 5),
                    "delta_db": round(10 * math.log10(max(1e-16, float(np.mean(b * b) / energy))), 4),
                }
            )
    require(len(stats) > 0, "no active mix blocks")
    return {
        "blocks": stats,
        "min_correlation": min(rec["r"] for rec in stats),
        "max_delta_db": max(abs(rec["delta_db"]) for rec in stats),
    }


def spoken_lines(pcm, timings):
    # Search around the first observation of playback in the captured mix.
    sample_rate = RATE // 2
    sound = signal.resample_poly(pcm, 1, 2).astype(np.float32)
    results = {}
    for name, times in timings.items():
        fs, original = wavfile.read(ROOT / "audio/rail_english" / f"{name}.wav")
        require(
            fs == sample_rate and original.ndim == 1 and original.dtype == np.int16,
            f"voice properties {name}",
        )
        line = original.astype(np.float64) / 32768.0
        marker = times["voice"] * (SPF // 2)
        begin = max(0, marker - int(0.25 * fs))
        segment = sound[begin : marker + len(line) + int(0.25 * fs)].astype(np.float64)
        require(len(segment) >= len(line), f"missing {name} audio window")
        dots = signal.correlate(segment, line, mode="valid", method="fft")
        pos = int(np.argmax(dots))
        conf = correlation(segment[pos : pos + len(line)], line)
        results[name] = {
            "r": round(conf, 5),
            "offset_from_voice_ms": round((begin + pos - marker) * 1e3 / fs, 2),
            "offset_from_caption_ms": round((begin + pos - times["shot"] * (SPF // 2)) * 1e3 / fs, 2),
        }
    return results


def boot_matches(pcm, asks):
    # The child speaks over the first step. Score each physical source against
    # a small window around its own authored contact, allowing for the game
    # resampler's fixed-point pitch. The same procedure runs on both mixes.
    results = []
    for foot, speed, seconds in (("01", 0.81, 1.1333333333), ("04", 0.86, 2.5)):
        fs, source = wavfile.read(ROOT / f"audio/sfx/world/footstep_metal_{foot}.wav")
        require(source.ndim == 1 and source.dtype == np.int16, "footstep source")
        source = source.astype(float) / 32768.0
        center = int(round(asks["shot"] * SPF + seconds * RATE))
        radius, length = round(0.225 * RATE), round(0.18 * RATE)
        block = pcm[center - radius : center + radius + length].astype(float)
        require(len(block) == 2 * radius + length, "missing footsteps window")
        candidates = []
        for cutoff in (0, 1200, 3500):
            sos = signal.butter(3, cutoff, btype="highpass", fs=RATE, output="sos") if cutoff else None
            y = signal.sosfilt(sos, block) if cutoff else block
            energy = signal.fftconvolve(y * y, np.ones(length), mode="valid")
            for delta in np.linspace(-0.00045, 0.00045, 19):
                ref = np.interp(
                    np.arange(length) * (speed + delta) * fs / RATE, np.arange(len(source)), source
                )
                if cutoff:
                    ref = signal.sosfilt(sos, ref)
                dots = signal.correlate(y, ref, mode="valid", method="fft")
                # FFT roundoff can make normalized silent windows win by
                # accident. Only match non-silent audio and re-score it on
                # the actual samples with a direct dot product.
                active = energy > length * 1.0e-10
                if not active.any():
                    continue
                cc = np.full(len(dots), -np.inf)
                cc[active] = dots[active] / np.sqrt(energy[active] * np.dot(ref, ref))
                idx = int(np.argmax(cc))
                measured = y[idx : idx + length]
                score = float(np.dot(measured, ref)) / math.sqrt(
                    float(np.dot(measured, measured) * np.dot(ref, ref))
                )
                candidates.append((score, idx, cutoff, float(delta)))
        best, index, cutoff, delta = max(candidates, default=(0.0, radius, 0, 0.0))
        results.append(
            {
                "source": f"footstep_metal_{foot}.wav",
                "pitch": speed,
                "r": round(best, 5),
                "pitch_adjustment": round(delta, 6),
                "highpass_hz": cutoff,
                "seconds_after_asks": round(seconds + (index - radius) / RATE, 5),
                "offset_ms": round((index - radius) * 1e3 / RATE, 2),
            }
        )
    return results


def listen(pcm, raw):
    return {"voice": spoken_lines(pcm, raw["timing"]), "steps": boot_matches(pcm, raw["timing"]["asks"])}


def review_audio(raw, source, encoded, proof):
    evidence = {
        "source": listen(source, raw),
        "delivery": listen(encoded, raw),
        "mix": compare_mix(source, encoded),
    }
    errors = []
    for key, item in evidence["delivery"]["voice"].items():
        before = evidence["source"]["voice"][key]
        print(
            f"VOICE {key:<12} raw={before['r']:.3f} aac={item['r']:.3f} "
            f"lag_vs_voice_ms={item['offset_from_voice_ms']:+.1f}",
            flush=True,
        )
        for stage, obs in (("raw", before), ("aac", item)):
            if obs["r"] < 0.50 or abs(obs["offset_from_voice_ms"]) > 180:
                errors.append(f"{stage} voice {key}")
        if abs(item["offset_from_voice_ms"] - before["offset_from_voice_ms"]) > 3.0:
            errors.append(f"voice moved at {key}")
    for before, item in zip(evidence["source"]["steps"], evidence["delivery"]["steps"]):
        print(
            f"STEP {item['source']} raw={before['r']:.3f} aac={item['r']:.3f} "
            f"after_asks={item['seconds_after_asks']:.3f}s",
            flush=True,
        )
        for stage, obs in (("raw", before), ("aac", item)):
            if obs["r"] < 0.25 or abs(obs["offset_ms"]) > 165:
                errors.append(f"{stage} contact {item['source']}")
        if abs(item["offset_ms"] - before["offset_ms"]) > 3.0:
            errors.append(f"contact moved at {item['source']}")
    if len(evidence["delivery"]["voice"]) != 30 or len(evidence["delivery"]["steps"]) != 2:
        errors.append("incomplete speech or contact count")
    m = evidence["mix"]
    if m["min_correlation"] < 0.94 or m["max_delta_db"] > 0.4:
        errors.append("AAC mix correlation or level shift")
    evidence["issues"] = errors
    save(proof / "mix.json", evidence)
    require(not errors, f"review {proof / 'mix.json'} for {errors}")
    print(
        f"AUDIO_RESULT lines=30 contacts=2 min_mix_r={m['min_correlation']:.4f} "
        f"max_delta_dB={m['max_delta_db']:.3f}",
        flush=True,
    )


def run(src, out, proof):
    require(FF.is_file() and os.access(FF, os.X_OK) and STORY.is_file(), "run from the repository root")
    require(src.is_dir() and (src / "play/run.avi").is_file(), f"missing play/run.avi under {src}")
    require(src != out and not out.is_relative_to(src), "the export must be outside the capture directory")
    out.mkdir(parents=True, exist_ok=True)
    require(not any(out.iterdir()), "choose an empty output directory, partial files are never overwritten")
    info, raw = plan(src)
    save(proof / "source.json", raw)
    source = src / "play/run.avi"
    initial = source.stat()
    print(
        f"TAKE first={raw['first']} last_exclusive={raw['last']} original={raw['total']} "
        f"menu={raw['menu_frames']} result={info['frames']}",
        flush=True,
    )
    avi_stats, pcm = decode(source, raw["total"], proof, True)
    write_sidecars(out, info)
    encoded = encode(source, out, raw, proof)
    target = out / f"{NAME}.mp4"
    mp4_stats, aac = decode(target, info["frames"], proof, False)
    verify_subs(target, out, info["events"], proof)
    review_audio(raw, pcm[raw["first"] * SPF : raw["last"] * SPF], aac, proof)
    final = source.stat()
    require(
        (initial.st_ino, initial.st_size, initial.st_mtime_ns)
        == (final.st_ino, final.st_size, final.st_mtime_ns),
        "capture changed during encoding",
    )
    require(load(out / "service.json") == info, "navigation or transcript altered")
    files = fingerprints(sorted(out.iterdir()))
    require(len(files) == 4, "unexpected output inventory")
    add_player(out, info, raw, source, proof)
    files = fingerprints(sorted(out.iterdir()))
    require(len(files) == 12, "unexpected published files")
    save(
        proof / "ok.json",
        {
            "original": avi_stats,
            "encode": encoded,
            "delivery": mp4_stats,
            "files": files,
            "notices": raw["source_notices"],
        },
    )
    print(
        f"NIGHT_SERVICE_RESULT frames={info['frames']} seconds={info['frames'] / FPS:.2f} "
        f"chapters={len(info['chapters'])} lines=30 subtitles=60 contacts=2 failures=0",
        flush=True,
    )


def player_html(info):
    src = TEMPLATE.read_text(encoding="utf-8")
    token = "@@SERVICE@@"
    require(src.count(token) == 1, "player needs one data block")
    payload = json.dumps(info, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c")
    return src.replace(token, payload)


def still_frames(marks, start, end):
    """Use the replay's actual events so the opening load time never shifts the selected frames."""
    second = "voice down" if "voice down" in marks else "voice above"

    def point(event, offset, until):
        at = marks[event]
        stop = marks[until]
        require(at < stop, f"invalid still interval {event} .. {until}")
        return min(at + offset, stop - 1)

    frames = {
        "Platform": min(start + 23, marks["tap InductionButton"] - 1),
        "Seven": point("voice promise", 96, "voice route"),
        "South-Bank": point("voice rear", 29, "play 9"),
        "Belfry": point("play 10", 489, "cut 11"),
        "Foundry": point(second, 165, "cut 23"),
        "Valve": point(second, 477, "cut 23"),
        "Seat": point("voice home", 37, "report2"),
    }
    require(frames["Platform"] >= start + 6 and frames["Seat"] < end - 6, "still in edit fade")
    require(list(frames.values()) == sorted(set(frames.values())), "captures need a new still selection")
    return frames


def add_player(out, info, raw, source, proof):
    """Copy the actual engine JPEGs. Inspect the selected poses again after changing the route."""
    (out / "index.html").write_text(player_html(info), encoding="utf-8")
    evidence = {}
    for label, frame in raw["stills"].items():
        _, packet, _ = ffmpeg(
            f"image-{label}",
            [
                "-ss",
                f"{frame / FPS:.7f}",
                *avi_input(source),
                "-map",
                "0:v:0",
                "-frames:v",
                "1",
                "-c:v",
                "copy",
                "-f",
                "image2pipe",
                "pipe:1",
            ],
            proof,
        )
        require(packet.startswith(b"\xff\xd8\xff") and packet.endswith(b"\xff\xd9"), f"bad JPEG at {frame}")
        (out / f"{label}.jpg").write_bytes(packet)
        evidence[label] = {"source_frame": frame, "sha256": hashlib.sha256(packet).hexdigest()}
    save(proof / "stills.json", evidence)


def review(src, out, proof):
    """Audit the published screening again using the logs after retiring the source AVI."""
    info, raw = plan(src)
    require(load(out / "service.json") == info, "timeline differs from the source log")
    require(
        (out / "index.html").read_text(encoding="utf-8") == player_html(info), "player or captions changed"
    )
    for label in raw["stills"]:
        image = (out / f"{label}.jpg").read_bytes()
        require(image.startswith(b"\xff\xd8\xff") and image.endswith(b"\xff\xd9"), f"invalid still {label}")
    film = out / f"{NAME}.mp4"
    before = fingerprints([film])
    stats, mix = decode(film, info["frames"], proof, False)
    verify_subs(film, out, info["events"], proof)
    evidence = listen(mix, raw)
    require(len(evidence["voice"]) == 30 and len(evidence["steps"]) == 2, "incomplete cue count")
    save(proof / "sound.json", evidence)
    for name, match in evidence["voice"].items():
        require(match["r"] >= 0.5 and abs(match["offset_from_voice_ms"]) <= 180, f"missing voice {name}")
    for contact in evidence["steps"]:
        require(
            contact["r"] >= 0.25 and abs(contact["offset_ms"]) <= 165, f"missing step {contact['source']}"
        )
    require(before == fingerprints([film]), "film changed during verification")
    save(proof / "ok.json", {"delivery": stats, "film": before})
    print(f"NIGHT_SERVICE_REVIEW_RESULT frames={info['frames']} lines=30 contacts=2 captions=60 failures=0")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("through_tag_directory", type=Path)
    parser.add_argument(
        "directory", type=Path, help="Empty staging directory or existing screening for --review"
    )
    parser.add_argument(
        "--review",
        action="store_true",
        help="Read only. Compare an existing MP4, captions and player to the engine log.",
    )
    args = parser.parse_args()
    PROOFS.mkdir(parents=True, exist_ok=True)
    proof = Path(tempfile.mkdtemp(prefix="verify-", dir=PROOFS))
    print(f"Verification records {proof}", flush=True)
    try:
        action = review if args.review else run
        action(args.through_tag_directory.resolve(), args.directory.resolve(), proof)
    except Exception as exc:
        save(proof / "failed.json", {"error": str(exc)})
        print(
            f"NIGHT_SERVICE_FAILED {exc}\nAll intermediate files preserved. Details in {proof}",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

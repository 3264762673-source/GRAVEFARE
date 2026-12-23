"""CPU-only turnover for the private ride and isolated insert studies."""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import wave
from pathlib import Path
from types import SimpleNamespace

import numpy as np
from scipy import ndimage, signal

from audit import RATE, ROOT, require, sha
from mix import FFMPEG, SCALE, db, ffmpeg, gain, meter, receiver
from turnover import Package, clock, decode24, digest, pcm24

MIX = "master/stems/mix.wav"
AB = "review/audio/mix_bypass.wav"
TAKES = "audio/field_takes/"
SFX = "audio/field_score/mail/"
TRAIN = "audio/last_train/train.wav"


def ramp(length: int) -> np.ndarray:
    return np.sin(np.linspace(0, np.pi / 2, length))[:, None]**2


def tail(block: np.ndarray, ms: int, opening: int = 5) -> np.ndarray:
    block[:opening * 48] *= ramp(opening * 48)
    block[-ms * 48:] *= ramp(ms * 48)[::-1]
    return block


def rms(block: np.ndarray) -> float:
    return db(float(np.sqrt(np.mean(block**2))))


def curve(length: int, points: list[tuple[int, float]]) -> np.ndarray:
    """Automation in dB with breakpoints in integer milliseconds."""
    ms, levels = zip(*points)
    return np.power(10, np.interp(np.arange(length), np.array(ms)*48, levels)/20)[:, None]


def linked(planes: dict[str, np.ndarray], trim_db: float) -> tuple[dict, dict]:
    """Protect both A/B paths with one lookahead envelope and no delay."""
    bed = sum(v for k, v in planes.items() if not k.startswith("dialogue"))
    variants = [bed + v for k, v in planes.items() if k.startswith("dialogue")] or [bed]
    ceiling = gain(-2.15)
    top = np.maximum.reduce([np.max(abs(voice), axis=1) for voice in variants + list(planes.values())])
    reduction = np.minimum(1, ceiling / np.maximum(top * gain(trim_db), 1e-10))
    minimum = ndimage.minimum_filter1d(reduction, 481, mode="nearest", origin=72)
    smooth = ndimage.uniform_filter1d(minimum, 239, mode="nearest")
    fader = smooth[:, None] * gain(trim_db)
    pcm = {name: np.ascontiguousarray(pcm24(block * fader)) for name, block in planes.items()}
    return pcm, {"trim_db": trim_db, "max_reduction_db": -db(smooth.min()),
                 "fraction_reduced": round(float(np.mean(smooth < .999)), 5),
                 "linked_ab_ceiling_dbfs": -2.15, "lookahead_delay_samples": 0}


def wheels(pkg: Ride, origin_ms: int = 0) -> tuple[np.ndarray, np.ndarray]:
    """Extract wheel pairs after the horn ends, retaining their existing cadence."""
    train = pkg.clip(TRAIN)
    require(len(train) == 134400, "Railway master length")
    pkg.inputs.update(digest(["tools/field/last_train_audio.py"]))
    # The second horn is over by 1.499 s. Keep three pairs (1.790, 2.065, 2.310 s)
    # and avoid the next one at 2.530. Partly counter the baked end fade.
    period = 750 * 48
    cross = 75 * 48
    cell = train[1600*48:1600*48 + period + cross].copy()
    cell *= curve(len(cell), [(0, 0), (190, 0), (465, 2.25), (710, 6), (825, 8)])
    xfade = np.linspace(0, np.pi/2, cross)[:, None]
    cell[:cross] = cell[:cross]*np.sin(xfade) + cell[period:]*np.cos(xfade)
    wheel = np.tile(cell[:period], (int(np.ceil(48 * (origin_ms + 2000)/period +
                                                    pkg.length/period)), 1))
    # Split the low body of the same recording onto a separately controllable cabin stem.
    lower = signal.sosfilt(signal.butter(2, 145, fs=RATE, output="sos"), wheel, axis=0)
    outer = signal.sosfilt(signal.butter(2, 2850, fs=RATE, output="sos"), wheel-lower, axis=0)
    first = (origin_ms + 1500) * 48
    inside, outside = [v[first:first+pkg.length].copy() for v in (lower, outer)]
    outside[:, 1] *= gain(-2.8)
    return inside, outside


class Ride(Package):
    def __init__(self, args, chapter: str, name: str, frames: int):
        super().__init__(args, chapter, name, frames)
        self.edits: list[dict] = []
        self.timing: list[dict] = []
        self.dry = self.blank()
        self.parts: dict[str, np.ndarray] = {}
        self.recipe: dict = {}
        self.inputs.update(digest(["tools/cg_sound/" + f + ".py"
                                   for f in ("ride", "audit", "mix", "turnover")]))
        self.inputs.update(digest(["docs/execution/CG-1223/v001/direction.md"]))

    def blank(self) -> np.ndarray:
        return np.zeros((self.length, 2), dtype=np.float64)

    def clip(self, path: str) -> np.ndarray:
        require(path.startswith("audio/") and ".." not in Path(path).parts, "Local sources only")
        if path.startswith("audio/rail_english/"):
            require(path in self.inputs and self.inputs[path] == sha(ROOT / path),
                    "Speech must already have passed binding and casting review")
        if path.startswith(TAKES):
            book = TAKES + "sources.json"
            item = json.loads((ROOT/book).read_bytes())[Path(path).stem]
            require(sha(ROOT/item["source"]) == item["sha256"], f"Changed archive {path}")
            self.inputs.update(digest([book, item["source"]]))
        self.inputs[path] = sha(ROOT / path)
        if path.endswith(".ogg"):
            pcm = ffmpeg(["-v", "error", "-i", str(ROOT/path), "-ar", str(RATE), "-ac", "2",
                          "-f", "f64le", "-"]).stdout
            return np.frombuffer(pcm, dtype="<f8").reshape(-1, 2).copy()
        with wave.open(str(ROOT/path), "rb") as file:
            require(file.getparams()[:2] == (1, 2), f"Mono source expected for {path}")
            hz = file.getframerate()
            source = np.frombuffer(file.readframes(file.getnframes()), "<i2") / 32768.
        audio = signal.resample_poly(source, RATE, hz, window=("kaiser", 9.0))
        return np.repeat(audio[:, None], 2, axis=1)

    def hit(self, stem: str, file: str, ms: int, trim_db: float, note: str) -> None:
        original = self.clip(file)
        start, end = ms*48, ms*48 + len(original)
        require(0 <= start < end <= self.length, f"Foley overrun {file}")
        if stem not in self.parts:
            self.parts[stem] = self.blank()
        self.parts[stem][start:end] += gain(trim_db)*original
        self.edits.append({"stem": stem, "source": file, "start": start, "end_exclusive": end,
                           "peak": int(start + np.argmax(abs(original[:, 0]))),
                           "gain_db": trim_db, "purpose": note})

    def script(self, seq: int, first_ms: int, lines: list[tuple], bound: dict[str, int]) -> None:
        """Match story text, actual stream or null, durations, casting, approved delays and native length."""
        path = "game/greyline/through/mail_run.gd" if seq == 53 else "game/induction/last_train_story.gd"
        self.inputs.update(digest([path]))
        section = (ROOT/path).read_text().split(f"{seq}: [", 1)[1].split("],", 1)[0]
        story = re.findall(r'Beat.new\("(\w+)", ([0-9.]+), &"\w+", &"(\w+)", &"[^"]*", "([^"]+)", (.+)\)', section)
        require(len(story) == 4, "Reconfirm all event bindings")
        ledger = {r["cue_id"]: r for r in self.cues if r["sequence"] == str(seq)}
        start = 0
        for key, duration, speaker, en, value in story:
            row = ledger[key]
            end = start + int(round(1000*float(duration)))
            stream = ('preload("res://' + row["bound_path"] + '")') if row["bound_path"] else "null"
            require((start, end, speaker, en, value) ==
                    (int(row["in_ms"]), int(row["out_ms"]), row["speaker"], row["en"], stream),
                    f"Story change {key}")
            start = end
        require([k for k, _, _, _ in lines] == [r["cue_id"] for r in ledger.values()
                if first_ms <= int(r["in_ms"]) < first_ms + self.length//48], "Incorrect local edit")
        subtitles = []
        dry = self.blank()
        for key, local_in, local_out, text in lines:
            row = ledger[key]
            a, b = int(row["in_ms"])-first_ms, int(row["out_ms"])-first_ms
            blocks = [(local_in, local_out, text)] if isinstance(text, str) else text
            require(a <= local_in < local_out <= b <= self.length//48
                    and blocks[0][0] == local_in and blocks[-1][1] == local_out
                    and " ".join(" ".join(s.splitlines()) for _, _, s in blocks) == row["en"],
                    f"SRT {key}")
            for start_ms, stop_ms, words in blocks:
                require(local_in <= start_ms < stop_ms <= local_out
                        and len(words.splitlines()) <= 2 and max(map(len, words.splitlines())) <= 42
                        and len(words.replace("\n", ""))*1000 <= (stop_ms-start_ms)*17, f"Reading time {key}")
                subtitles.append(f"{len(subtitles)+1}\n{clock(start_ms)} --> {clock(stop_ms)}\n{words}\n")
            record = {"cue": key, "speaker": row["speaker"], "line_start": a*48,
                      "line_end_exclusive": b*48, "caption_ms": [local_in, local_out]}
            if len(blocks) > 1:
                record["subtitle_segments_ms"] = [[s, e] for s, e, _ in blocks]
            if key in bound:
                self.approved(row, "bound")
                lead = 110 if seq == 53 else 100
                require(int(row["play_in_ms"]) == first_ms+a+lead and row["file_seek_ms"] == "0"
                        and row["bound_path"] == "audio/rail_english/" + key + ".wav", key)
                voice = self.clip(row["bound_path"])
                with wave.open(str(ROOT/row["bound_path"])) as src:
                    require(src.getparams()[:4] == (1, 2, 24000, bound[key]), f"Original {key}")
                begin = (a+lead)*48
                end = begin+len(voice)
                require(end <= b*48 and len(voice) == 2*bound[key], "Truncated dialogue")
                self.dry[begin:end] = voice
                dry[begin:end] = gain(-18.0-rms(voice))*voice
                frames = np.pad(voice[:, 0], (0, -len(voice) % 480)).reshape(-1, 480)
                active = np.sqrt(np.mean(frames**2, axis=1)) > gain(-50)
                edges = np.flatnonzero(np.diff(np.r_[False, active, False])).reshape(-1, 2)
                record.update(native_samples_24k=bound[key], start=begin, end_exclusive=end,
                              dialogue_gain_db=round(-18-rms(voice), 4),
                              activity_10ms_dbfs_minus50=[(x*480+begin).tolist() for x in edges])
            else:
                require(key in self.blocked and not row["bound_path"] and not row["play_in_ms"],
                        f"Reconfirm subtitle-only {key}")
                record.update(subtitle_only=True)
            self.timing.append(record)
        if bound:
            self.parts.update(dialogue_dry=dry, dialogue_wet=receiver(dry))
        self.put(self.sub, ("\n".join(subtitles)).encode())

    def check_print(self, name: str) -> dict:
        if self.name == "LastSeat":
            return self.check_manual(name)
        path = self.root/name
        fields = "stream=index,codec_type,codec_name,sample_rate,channels,bits_per_sample,time_base,duration_ts"
        stream, = json.loads(subprocess.check_output([os.environ.get("FFPROBE", "ffprobe"),
                             "-v", "error", "-show_entries", fields, "-of", "json", str(path)]))["streams"]
        require((stream["codec_name"], int(stream["sample_rate"]), stream["channels"],
                 stream["bits_per_sample"], stream["time_base"], stream["duration_ts"]) ==
                ("pcm_s24le", RATE, 2, 24, f"1/{RATE}", self.length), f"Format {name}")
        settings = SimpleNamespace(media=path, kind="shot", ffmpeg=FFMPEG)
        checks = {"failures": [], "review": [], "subtitles": [], "audio": stream,
                  "timeline": {"start_s": 0, "reference_frames": self.frames, "fps": 30}}
        log = self.qc["decode"](settings, stream, checks)
        self.qc["inspect_audio"](log, settings, self.frames / 30, checks)
        if self.timing:
            self.qc["subtitles"](self.root/self.sub, self.frames / 30, checks)
        require(not checks["failures"] and not checks["review"], f"Manual checks failed {checks}")
        return checks

    def print_tracks(self, trim_db: float) -> dict:
        pcm, controls = linked(self.parts, trim_db)
        self.recipe["fader"] = controls
        for name, data in pcm.items():
            self.wav(f"master/stems/{name}.wav", data)
        bed = sum(decode24(self.root/f"master/stems/{stem}.wav", self.length)
                  for stem in pcm if not stem.startswith("dialogue"))
        if "dialogue_wet" in pcm:
            self.wav("source/audio/dialogue_as_supplied_48k.wav", pcm24(self.dry))
            self.wav(AB, bed + pcm["dialogue_dry"])
            self.wav(MIX, bed + pcm["dialogue_wet"])
            self.recipe["mix_exclusions"] = ["dialogue_dry"]
            self.recipe["bypass"] = "Substitute dialogue_dry for dialogue_wet. Keep identical bed and gain."
        else:
            self.wav(MIX, bed)
        return pcm

    def report(self, details: dict) -> None:
        reviews = [key for key in (MIX, AB) if key in self.hashes]
        objective = {name: self.check_print(name) for name in reviews}
        path = self.root/MIX
        process = subprocess.run([sys.executable, "-B", str(self.args.audio_cli), "analyze",
                                  str(path)], stdout=subprocess.PIPE, check=False)
        mono = json.loads(process.stdout)
        require(mono["analysis_status"] == "completed" and mono["sha256"] == sha(path),
                "Incomplete mono analysis")
        if self.name == "D06":
            measured = mono["analysis"]
            require(not mono["ok"] and process.returncode == 1
                    and measured["duration_s"] == measured["head_silence_s"] == measured["tail_silence_s"] == 4.2
                    and measured["peak_dbfs"] == measured["rms_dbfs"] == float("-inf")
                    and measured["warnings"] == ["very quiet (peak below -30 dBFS)",
                        "silence before the sound starts (late trigger feel)"]
                    and not np.any(decode24(path, self.length)), "Investigate the reading track")
            # Preserve the analyser result while keeping the receipt valid RFC 8259 JSON.
            measured["peak_dbfs"] = measured["rms_dbfs"] = "-Infinity"
            details["one_shot_warnings"] = "Required 4.2 s digital silence. Reject any nonzero PCM."
        else:
            require(mono["ok"] and process.returncode == 0, f"Check mono analysis {mono}")
        self.document("source/audio/inputs.json", {
            "project_files_sha256": dict(sorted(self.inputs.items())), "manual_shots_sha256": self.tables,
            "scope": "Existing local project use. Internal editorial review only. No new rights granted."})
        self.document("source/audio/mix.json", {
            "name": self.name, "fps": 30, "frames": self.frames, "sample_rate_hz": RATE,
            "origin": "Local zero. Per-channel boundaries, half-open intervals.",
            "samples": self.length, "dialogue": self.timing, "spots": self.edits, **self.recipe})
        self.document("review/audio/signals.json", {
            "format": "stereo PCM24 48 kHz", "reconstruction_max_error_lsb": 0,
            "tracks": self.measurements, **details})
        self.document("review/audio/local_print.json", {
            "scope": f"{self.name} v001 private timing reference. Picture and listening review pending.",
            "assets": {f"CG-FOLEY-{self.name}": {
                "status": "delivered", "final_path": path.relative_to(ROOT).as_posix(),
                "sha256": sha(path), "recipe": "source/audio/mix.json",
                "objective_check": {"ok": True, "profile": "offline edit with source, length and PCM checks",
                                    "audio_cli_status": process.returncode,
                                    "audio_cli_mono_check": mono["analysis"],
                                    "manual_qc_sha256": sha(self.qc_file), "audio_srt": objective},
                "output_license": {"status": "unknown"}, "listening_review": "not_run",
                "runtime_check": "not_run"}},
            "delivery_sha256": dict(sorted(self.hashes.items()))})
        data = self.measurements[MIX]["meter"]
        print(f"{self.name.upper()}_SOUND prints={len(self.measurements)} samples_per_channel={self.length} "
              f"LUFS={data['lufs']} dBTP={data['dbtp']} sha256={sha(path)} failures=0", flush=True)

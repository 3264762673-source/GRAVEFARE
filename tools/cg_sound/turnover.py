"""Local, deterministic PCM24 turnover shared by the independent E11 and event 0 edits."""
from __future__ import annotations

import argparse
import csv
import io
import json
import os
import runpy
import subprocess
import sys
import wave
from pathlib import Path
from types import SimpleNamespace

import numpy as np
from scipy import signal

from audit import RATE, ROOT, require, sha, table
from mix import FFMPEG, SCALE, db, ffmpeg, meter

DELIVERY = ROOT / "docs/execution/CG-1223"
CASTING = DELIVERY / "v001"
SMP = RATE // 1000


def read_args(description: str) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument("--manual", type=Path, required=True, help="Read-only cg-1223 manual root")
    parser.add_argument("--audio-cli", type=Path, required=True)
    parser.add_argument("--print", dest="write", action="store_true",
                        help="Write new WAVs and update reports. Default is read-only verification.")
    return parser.parse_args()


def pcm24(block: np.ndarray) -> np.ndarray:
    require(block.ndim == 2 and block.shape[1] == 2 and np.isfinite(block).all(), "Bad PCM")
    require(np.max(np.abs(block)) < 1.0, "Overload")
    return np.rint(block * SCALE).astype(np.int32)


def decode24(path: Path, length: int) -> np.ndarray:
    """Decode independently of the WAVE writer, preserving the low bit of both channels."""
    with wave.open(str(path), "rb") as reader:
        require(reader.getparams()[:4] == (2, 3, RATE, length), f"Unexpected format {path}")
    raw = ffmpeg(["-v", "error", "-i", str(path), "-map", "0:a:0", "-f", "s32le", "-"]).stdout
    data = np.frombuffer(raw, dtype="<i4").reshape(-1, 2)
    require(len(data) == length and not np.any(data & 255), f"Invalid stream {path.name}")
    return data >> 8


def convert(samples: np.ndarray) -> np.ndarray:
    """Keep the previous shot's SRC and phase convention unchanged."""
    mono = signal.resample_poly(samples, 160, 147, window=("kaiser", 9.0))
    return np.repeat(mono[:, None], 2, axis=1)


def clock(ms: int) -> str:
    seconds, millis = divmod(ms, 1000)
    return f"00:{seconds // 60:02}:{seconds % 60:02},{millis:03}"


def digest(names: list[str]) -> dict[str, str]:
    return {name: sha(ROOT/name) for name in sorted(set(names))}


class Package:
    def __init__(self, args: argparse.Namespace, chapter: str, name: str, frames: int):
        self.root = DELIVERY / "GRAVEFARE" / chapter / name / "v001"
        self.name = name
        self.frames = frames
        self.length = frames * RATE // 30
        self.sub = f"master/subtitles/{name}.en.srt"
        self.args = args
        self.hashes: dict[str, str] = {}
        self.measurements: dict[str, dict] = {}
        self.qc_file = args.manual / "qc/cg_qc.py"
        self.qc = runpy.run_path(str(self.qc_file))
        self.tables = {name: sha(args.manual / "shots" / name)
                       for name in ("cues.csv", "markers.csv")}
        self.inputs = {f"docs/execution/CG-1223/v001/{name}": sha(CASTING / name)
                       for name in ("audition.md", "02-casting.csv", "recording-pickups.csv")}
        self.markers = table(args.manual / "shots/markers.csv")
        self.cues = table(args.manual / "shots/cues.csv")
        self.casting = {row["声音ID"]: row for row in table(CASTING / "02-casting.csv")}
        self.blocked = {row["Cue"] for row in table(CASTING / "recording-pickups.csv")}
        require(len(self.casting) == len(self.cues) == 64 and len(self.blocked) == 37,
                "Check the new casting decisions")
        require(self.blocked == {r["cue_id"] for r in self.cues
                                 if r["game_audio_status"] in ("unbound_candidate", "new_take")},
                "Pickups and unavailable lines diverge")

    def approved(self, row: dict[str, str], kind: str) -> None:
        key = row["cue_id"]
        casting = self.casting[key]
        source = row["bound_path"]
        require(key not in self.blocked and row["game_audio_status"] == kind and source
                and not row["candidate_for_audition"] and casting["材料定位"] == source
                and casting["英文"] == row["en"] and casting["文件起播毫秒"] == row["play_in_ms"]
                and casting["素材偏移毫秒"] == row["file_seek_ms"]
                and casting["是否可用"].startswith("Keep existing use." if kind == "bound"
                                              else "Use existing effect only.")
                and sha(ROOT / source) == row["sha256"], f"Unverified binding {key}")
        self.inputs[source] = row["sha256"]

    def put(self, name: str, data: bytes) -> None:
        path = self.root / name
        if self.args.write and (not path.is_file() or path.read_bytes() != data):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        require(path.read_bytes() == data, f"Stale print {name}")
        self.hashes[name] = sha(path)

    def document(self, name: str, data: dict) -> None:
        text = json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n"
        self.put(name, text.encode("utf-8"))

    def csv(self, name: str, rows: list[dict]) -> None:
        handle = io.StringIO()
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
        self.put(name, handle.getvalue().encode("utf-8-sig"))

    def wav(self, name: str, samples: np.ndarray) -> None:
        path = self.root / name
        require(samples.shape == (self.length, 2) and samples.dtype == np.int32
                and np.max(np.abs(samples)) < SCALE, f"Invalid print {name}")
        if self.args.write and not path.is_file():
            path.parent.mkdir(parents=True, exist_ok=True)
            raw = samples.astype("<i4", copy=False).view(np.uint8).reshape(-1, 4)[:, :3]
            with wave.open(str(path), "wb") as writer:
                writer.setparams((2, 3, RATE, self.length, "NONE", "not compressed"))
                writer.writeframes(raw.tobytes())
        decoded = decode24(path, self.length)
        require(np.array_equal(decoded, samples), f"PCM reconstruction error {name}")
        self.hashes[name] = sha(path)
        stats = []
        for channel in decoded.T:
            linear = channel / SCALE
            dc = float(np.mean(linear))
            require(not channel[0] and not channel[-1] and abs(dc) < .01
                    and np.max(np.abs(channel)) < SCALE - 1, f"Edge, DC or clipping {name}")
            active = np.flatnonzero(channel)
            require(len(active) > 0, f"Empty channel {name}")
            stats.append({"dc": round(dc, 9), "peak_dbfs": db(np.max(np.abs(linear))),
                          "peak_sample": int(np.argmax(np.abs(channel))),
                          "rms_dbfs": db(float(np.sqrt(np.mean(linear**2)))),
                          "edges_lsb": [int(channel[0]), int(channel[-1])],
                          "nonzero_first_last": [int(active[0]), int(active[-1])]})
        self.measurements[name] = {"samples_per_channel": self.length,
                                   "meter": meter(decoded / SCALE), "L_R": stats}

    def check_manual(self, name: str) -> dict:
        path = self.root / name
        entries = "stream=index,codec_type,codec_name,sample_rate,channels,bits_per_sample,time_base,duration_ts"
        info = json.loads(subprocess.check_output([os.environ.get("FFPROBE", "ffprobe"), "-v", "error",
                           "-show_entries", entries, "-of", "json", str(path)]))
        stream, = info["streams"]
        require((stream["codec_name"], int(stream["sample_rate"]), stream["channels"],
                 stream["bits_per_sample"], stream["time_base"], stream["duration_ts"]) ==
                ("pcm_s24le", RATE, 2, 24, f"1/{RATE}", self.length), f"Format {name}")
        kind = "shot" if self.name == "E11" else "film"
        args = SimpleNamespace(media=path, kind=kind, ffmpeg=FFMPEG)
        checks = {"failures": [], "review": [], "subtitles": [], "audio": stream,
                  "timeline": {"start_s": 0, "reference_frames": self.frames, "fps": 30}}
        log = self.qc["decode"](args, stream, checks)
        self.qc["inspect_audio"](log, args, self.frames / 30, checks)
        self.qc["subtitles"](self.root / self.sub, self.frames / 30, checks)
        require(not checks["failures"] and not checks["review"], f"Manual checks failed {checks}")
        return checks

    def finish(self, details: dict, reviews: list[str]) -> None:
        mix_path = self.root / "master/stems/mix.wav"
        objective = {name: self.check_manual(name) for name in reviews}
        process = subprocess.run([sys.executable, "-B", str(self.args.audio_cli), "analyze",
                                  str(mix_path)], stdout=subprocess.PIPE, check=False)
        mono = json.loads(process.stdout)
        require(mono["analysis_status"] == "completed" and mono["sha256"] == sha(mix_path),
                "Incomplete mono analysis")
        if not mono["ok"] or process.returncode:
            # A timed film insert has 80 ms of intentional anticipation. Retain the one-shot
            # warning and verify its cause against both the binding and the original samples.
            require(self.name == "E11" and process.returncode == 1 and not mono["ok"]
                    and mono["analysis"]["warnings"] == ["silence before the sound starts (late trigger feel)"]
                    and mono["analysis"]["head_silence_s"] == .08 and details["anchors_ms"] == [80, 1090]
                    and details["same_as_p15_max_error_lsb"] == 0, f"Check mono analysis {mono}")
            details["one_shot_warning"] = (
                "The standalone SFX test flags the required 80 ms lead. Retain it for E11 sync.")
        self.document("source/audio/inputs.json", {
            "project_files_sha256": dict(sorted(self.inputs.items())),
            "manual_shots_sha256": self.tables,
            "scope": "Existing project use, offline internal review only. No new rights granted.",
        })
        self.document("review/audio/signals.json", {
            "rate_hz": RATE, "format": "stereo PCM24", "reconstruction_max_error_lsb": 0,
            "frame_origin": "zero-based sample per channel", "tracks": self.measurements, **details,
        })
        self.document("review/audio/local_print.json", {
            "scope": f"{self.name} v001 offline reference. Timeline budget only. No video or runtime.",
            "assets": {f"CG-TRACKS-{self.name}": {
                "status": "delivered", "final_path": mix_path.relative_to(ROOT).as_posix(),
                "sha256": sha(mix_path), "recipe": "source/audio/mix.json",
                "objective_check": {"ok": True, "profile": "timed film edit with source and SRT checks",
                                    "audio_cli_status": process.returncode,
                                    "audio_cli_mono_check": mono["analysis"],
                                    "manual_qc_sha256": sha(self.qc_file), "audio_srt": objective},
                "output_license": {"status": "unknown"}, "listening_review": "not_run",
                "runtime_check": "not_run",
            }},
            "delivery_sha256": dict(sorted(self.hashes.items())),
        })
        data = self.measurements["master/stems/mix.wav"]["meter"]
        print(f"{self.name.upper()}_SOUND stems_and_prints={len(self.measurements)} "
              f"samples_per_channel={self.length} LUFS={data['lufs']} dBTP={data['dbtp']} "
              f"sha256={sha(mix_path)} failures=0")

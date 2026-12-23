#!/usr/bin/env python3
"""Compare the shot tables with the actual game takes. No acquisition or editing."""
from __future__ import annotations

import argparse
import array
import csv
import hashlib
import json
import math
import sys
import wave
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VERSION = ROOT / "docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001"
SOURCE = VERSION / "source/audio"
REVIEW = VERSION / "review/audio"
STEMS = VERSION / "master/stems"
SUB = VERSION / "master/subtitles/P15.en.srt"
TAPS = "audio/field_takes/reply.wav"
VOICE = "audio/rail_english/prologue/knockback.wav"
AIR = "audio/last_train/shore_air.ogg"
SCORE = "audio/last_train/shore_score.ogg"
START_MS = 51_100
END_MS = 56_000
LEAD_MS = 110
RATE = 48_000
SAMPLES = (END_MS - START_MS) * RATE // 1000


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path: Path, content: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(content, ensure_ascii=False, indent=2, allow_nan=False) + "\n",
                    encoding="utf-8")


def table(path: Path) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def write_table(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def check_cue(row: dict[str, str]) -> dict:
    status = row["game_audio_status"]
    path = row["bound_path"] or row["candidate_for_audition"]
    cue = row["cue_id"]
    slot = int(row["out_ms"]) - int(row["in_ms"])
    require(int(row["duration_ms"]) == slot, f"Window changed for {cue}")
    require(bool(row["candidate_for_audition"]) == (status == "unbound_candidate")
            and bool(row["bound_path"]) == (status in {"fx", "bound"}),
            f"Status and source disagree for {cue}")
    item = {
        "cue_id": cue, "shot_ids": row["shot_ids"], "sequence": row["sequence"],
        "status": status, "audition": "not_run" if path else "not_applicable",
        "path": path, "window_ms": slot, "play_in_ms": row["play_in_ms"],
        "seek_ms": row["file_seek_ms"], "source_ms_table": row["source_duration_ms"],
        "frames": "", "rate_hz": "", "channels": "", "bits": "", "sha256": "",
        "source_ms_measured": "", "end_ms_uninterrupted": "", "overrun_ms": "",
        "hypothetical_plus_110_overrun_ms": "", "check": status,
    }
    if not path:
        require(status in {"new_take", "text_only"} and not row["sha256"], cue)
        return item
    file = ROOT / path
    require(file.resolve().is_relative_to(ROOT / "audio"), f"Non-local take {cue}")
    with wave.open(str(file), "rb") as wav:
        frames, rate, channels = wav.getnframes(), wav.getframerate(), wav.getnchannels()
        bits = 8 * wav.getsampwidth()
        require(len(wav.readframes(frames)) * 8 == frames * channels * bits, f"Short file {cue}")
    duration = frames * 1000.0 / rate
    digest = sha(file)
    require(digest == row["sha256"] and abs(int(row["source_duration_ms"]) - duration) <= .501
            and (rate, channels, bits) == tuple(int(row[k]) for k in ("wav_sample_rate", "channels", "bits")),
            f"WAV or metadata changed for {cue}")
    item.update(frames=frames, rate_hz=rate, channels=channels, bits=bits,
                source_ms_measured=round(duration, 6), sha256=digest)
    if status == "unbound_candidate":
        # Neither a runtime trigger nor a promise to bind these files.
        require(not row["play_in_ms"] and not row["file_seek_ms"], f"Unexpected trigger for {cue}")
        item.update(overrun_ms=round(max(0.0, duration - slot), 6),
                    hypothetical_plus_110_overrun_ms=round(max(0.0, duration + LEAD_MS - slot), 6))
        item["check"] = ("candidate_too_long" if duration > slot else
                         "candidate_delay_risk" if duration + LEAD_MS > slot else "candidate_unheard")
    else:
        end = int(row["play_in_ms"]) + duration - int(row["file_seek_ms"])
        overrun = max(0.0, end - int(row["out_ms"]))
        item.update(end_ms_uninterrupted=round(end, 6), overrun_ms=round(overrun, 6))
        item["check"] = "fits" if not overrun else "check_tail"
        require(not overrun or cue == "field.taps", f"Active voice overrun for {cue}")
    return item


def read_pcm(name: str) -> tuple[array.array, int]:
    with wave.open(str(ROOT / name), "rb") as source:
        require((source.getnchannels(), source.getsampwidth(), source.getframerate()) ==
                (1, 2, 44_100), f"Expected mono PCM16 at 44.1 kHz for {name}")
        pcm = array.array("h", source.readframes(source.getnframes()))
    if sys.byteorder != "little":
        pcm.byteswap()
    return pcm, 44_100


def analyse(rows: dict[str, dict], markers: list[dict]) -> dict:
    line = rows["knockback"]
    seek = int(rows["field.taps"]["file_seek_ms"])
    require((int(line["in_ms"]), int(line["play_in_ms"]), int(line["out_ms"])) ==
            (START_MS, START_MS + LEAD_MS, END_MS), "Unexpected knockback timing")
    require(line["bound_path"] == VOICE and rows["field.taps"]["bound_path"] == TAPS,
            "Wrong WAV binding")
    require(seek == 2500, "Unexpected E11 offset")
    knocks, rate = read_pcm(TAPS)
    speech, _ = read_pcm(VOICE)
    width = rate // 100
    # Follow the supplied validator's 10 ms absolute peak gate, then refine to samples.
    peaks = [max(map(abs, knocks[i:i+width])) for i in range(0, len(knocks), width)]
    active = [index for index, value in enumerate(peaks) if value >= .02 * max(peaks)]
    groups: list[list[int]] = []
    for index in active:
        if not groups or index > groups[-1][-1] + 10:
            groups.append([])
        groups[-1].append(index)
    anchors = [group[0] * 10 for group in groups]
    p15 = [int(m["local_ms"]) for m in markers if m["shot_id"] == "P15"]
    e11 = [int(m["local_ms"]) for m in markers if m["shot_id"] == "E11"]
    require(anchors == [2580, 3590] and anchors + [3640] == p15, f"P15 contacts {anchors}")
    require([t - seek for t in anchors] == e11 == [80, 1090], f"E11 offsets {e11}")
    tail_index = round((seek + int(rows["field.taps"]["duration_ms"])) * rate / 1000)
    require(not any(knocks[tail_index:]), "E11 cuts active signal")
    contacts = []
    for anchor in anchors:
        first = round(anchor * rate / 1000)
        region = range(first, first + 12 * width)
        peak = max(region, key=lambda i: abs(knocks[i]))
        nonzero = [i for i in region if knocks[i]]
        contacts.append({
            "event_ms": START_MS + anchor, "local_ms": anchor,
            "anchor_44100": first, "anchor_48000": anchor * 48,
            "first_nonzero_44100": nonzero[0], "last_nonzero_44100": nonzero[-1],
            "sample_peak_44100": peak, "sample_peak_event_ms": round(START_MS + peak*1000/rate, 6),
            "sample_peak_dbfs": round(20 * math.log10(abs(knocks[peak]) / 32768), 3),
            "frame_nearest_event": round((START_MS + anchor) * .03),
            "frame_containing_local": anchor * 30 // 1000,
        })
    require(contacts[1]["sample_peak_44100"] - contacts[0]["sample_peak_44100"] ==
            round(rate * 1.01), "Peak spacing differs")
    voice_in = START_MS + LEAD_MS
    voice_out = voice_in + len(speech) * 1000 / rate
    def rms_db(chunk: array.array) -> float:
        return 10 * math.log10(max(1e-20, sum(x*x for x in chunk) / (len(chunk) * 32768**2)))
    voice_rms = [rms_db(speech[i:i+width]) for i in range(0, len(speech), width)]
    voice_active = [i for i, value in enumerate(voice_rms) if value >= -50]
    visual = round(p15[2] * rate / 1000)
    return {
        "sample_unit": "zero-based frame per channel", "rate_hz": rate,
        "analysis": "10 ms windows, 2% of global peak for attacks, -50 dBFS RMS for speech activity",
        "dialogue": {
            "id": line["cue_id"], "cue_in_ms": START_MS, "play_in_ms": voice_in,
            "game_delay_ms": LEAD_MS, "physical_end_ms": round(voice_out, 6),
            "first_active_ms": voice_in + voice_active[0]*10,
            "last_active_end_exclusive_ms": voice_in + (voice_active[-1]+1)*10,
            "gap_to_first_hit_ms": round(START_MS + anchors[0] - voice_out, 6),
        },
        "contacts": contacts, "spacing_ms": anchors[1] - anchors[0],
        "visor_only": {"event_ms": START_MS + p15[2], "new_audio_events": 0,
                       "original_second_decay_10ms_dbfs": round(rms_db(knocks[visual:visual+width]), 3)},
        "e11_reference_only": {"seek_ms": seek, "relative_ms": e11,
                               "unused_silent_samples": len(knocks) - tail_index},
    }


def run(manual: Path) -> dict:
    shots = manual / "shots"
    rows = table(shots / "cues.csv")
    cues = {row["cue_id"]: row for row in rows}
    require(len(cues) == len(rows) == 64, "Expected 64 distinct cues")
    checks = [check_cue(r) for r in rows]
    timings = analyse(cues, table(shots / "markers.csv"))
    # These three anchors identify the supplied voice, the impact recording and its selector.
    refs = {row["id"]: row for row in table(shots / "sources.csv")}
    for key in ("taps", "intro", "score"):
        require(sha(ROOT / refs[key]["path"]) == refs[key]["sha256"], f"Source drift {key}")
    counts = dict(Counter(r["status"] for r in checks))
    require(counts == {"bound": 25, "new_take": 12, "unbound_candidate": 25, "text_only": 1, "fx": 1},
            f"Reconfirm scope after status changes {counts}")
    e11 = next(r for r in checks if r["cue_id"] == "field.taps")
    e11["check"] = "silent_tail_outside_window"
    risks = [r for r in checks if r["overrun_ms"] or r["hypothetical_plus_110_overrun_ms"]]
    write_table(REVIEW / "cues.csv", checks)
    write_table(REVIEW / "duration_exceptions.csv", risks)
    write_json(REVIEW / "timing.json", timings)
    write_json(SOURCE / "inputs.json", {
        "tables": {name: sha(shots/name) for name in ("cues.csv", "markers.csv", "sources.csv")},
        "cue_status_counts": counts,
        "inputs": {name: sha(ROOT/name) for name in (
            TAPS, VOICE, AIR, SCORE, "audio/field_takes/sources.json",
            "audio/last_train/TrainRadio.tscn", "audio/last_train/train_radio.gd",
            "audio/field_score/FieldScore.tscn", "audio/field_score/field_score.gd",
            "game/induction/last_train_story.gd", "game/induction/field_transmission.gd",
            "game/induction/FieldChannel.tscn", "game/induction/FrontLine.tscn",
            "game/induction/front_line.gd", "game/induction/orders.gd",
        )},
    })
    # One editorial subtitle, from beat entry to frame 76, leaving over one frame before the first impact.
    words = cues["knockback"]["en"].split("? ", 1)
    require(len(words) == 2 and len(" ".join(words)) + 1 <= 17 * 2.533, "Review SRT wording")
    SUB.parent.mkdir(parents=True, exist_ok=True)
    SUB.write_text(f"1\n00:00:00,000 --> 00:00:02,533\n{words[0]}?\n{words[1]}\n", encoding="utf-8")
    print(f"P15_AUDIT cues={len(checks)} wav={sum(bool(r['sha256']) for r in checks)} "
          f"exceptions={len(risks)} attacks={len(timings['contacts'])} failures=0")
    return timings


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manual", type=Path, default=ROOT / "docs/handoff/cg-1223")
    run(parser.parse_args().manual)

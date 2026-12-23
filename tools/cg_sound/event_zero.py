"""Bind the event 0 sound edit to the reviewed script, scene players and sample clocks."""
from __future__ import annotations

import ast
import json
import re
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from audit import AIR, RATE, ROOT, SCORE, TAPS, VERSION, read_pcm, require, sha
from mix import db, gain
from turnover import Package, SMP, convert, digest

FRONT = "game/induction/front_line.gd"
STORY = "game/induction/last_train_story.gd"
ORDERS = "game/induction/orders.gd"
SOURCES = "audio/field_takes/sources.json"
COMMS = "audio/last_train/shore_comms.ogg"
PACK = "audio/last_train/shore_pack.ogg"
WAKE = "audio/last_train/seven_wake.wav"
SCORE_ARCHIVE = "tools/seven/score_sources/234849.mp3"
FRAMES = 1914
LENGTH = FRAMES * RATE // 30
P15 = slice(51100*SMP, 56000*SMP)
P15_PATH = VERSION.relative_to(ROOT)
# Start, end and line breaks are editorial. Compare every word to both binding tables.
CAPTIONS = [
    ("contact", 110, 2100, "Seven! On your left!"),
    ("command", 3110, 6800, "Seventh, hold ten more minutes.\nConvoy's still moving."),
    ("hit", 7110, 8700, "Copy. We can hold."),
    ("vitals", 17870, 18567, "Finn?"),
    ("vitals", 19060, 20220, "Come in, Finn."),
    ("link", 29510, 33800, "South Bank. Six dead.\nRequesting pickup."),
    ("lost", 37110, 40033, "Mercer Depot, do you copy?"),
    ("call", 44100, 45833, "Grey Line calling South Bank."),
    ("call", 45833, 47233, "This is Natalie Shaw."),
    ("flood", 47300, 50733, "We got a freight train running.\nForty-seven of us aboard."),
    ("knockback", 51100, 53633, "Still alive?\nIf you can't talk, tap twice."),
    ("field_takes/reply", 53680, 55500, "[Two taps]"),
    ("route", 56000, 59467, "Lowbank's flooding.\nWe need a green light at the belfry."),
    ("promise", 59710, 63667, "Seven here. I'm alive.\nI'm heading to the station."),
]


def captions(lines: list[dict[str, str]]) -> tuple[bytes, list[dict]]:
    from turnover import clock
    for line in lines:
        key = line["cue_id"]
        words = " ".join(text.replace("\n", " ") for name, _, _, text in CAPTIONS if name == key)
        require(words == line["en"], f"Changed wording {key}")
    blocks, report = [], []
    for i, (name, start, end, words) in enumerate(CAPTIONS, 1):
        cps = len(words.replace("\n", " "))*1000/(end-start)
        longest = max(map(len, words.splitlines()))
        require(cps <= 17 and len(words.splitlines()) <= 2 and longest <= 42, f"Check {name}")
        blocks.append(f"{i}\n{clock(start)} --> {clock(end)}\n{words}\n")
        report.append({"block": i, "cue": name, "start_ms": start, "end_ms": end,
                       "duration_ms": end-start, "longest_line": longest, "cps": round(cps, 4)})
    return "\n".join(blocks).encode("utf-8"), report


def sources(package: Package) -> dict:
    catalog = json.loads((ROOT/SOURCES).read_text())
    fields = ("body0", "rifle0", "clank", "step1", "latch", "dry", "key", "wood", "swing",
              "fabric", "ground", "steel0", "steel1", "steel2", "stone", "debris", "step0", "step2")
    for key in fields:
        item = catalog[key]
        require(sha(ROOT/item["source"]) == item["sha256"], f"Changed archive {key}")
    archive = [catalog[name]["source"] for name in fields]
    package.inputs.update(digest([
        FRONT, STORY, ORDERS, SOURCES, "default_bus_layout.tres", "game/induction/FrontLine.tscn",
        "game/induction/FieldChannel.tscn", "game/induction/FilmTrack.tscn",
        "game/induction/visor_telemetry.gd", "audio/field_score/FieldScore.tscn",
        "audio/field_score/field_score.gd", "audio/seven_foley/Signals.tscn",
        "audio/seven_foley/signals.gd", "audio/last_train/TrainRadio.tscn",
        "audio/last_train/train_radio.gd", "tools/seven/field_recordings.py",
        "tools/seven/south_bank_mix.py", SCORE_ARCHIVE, AIR, PACK, COMMS, SCORE, TAPS, WAKE,
        *archive, *[f"audio/field_takes/{f}.wav" for f in fields],
        *[str(P15_PATH / f"master/stems/{stem}.wav")
          for stem in ("dialogue_wet", "dialogue_dry", "music", "environment", "knocks", "mix")],
        str(P15_PATH / "source/audio/mix.json"), str(P15_PATH / "master/subtitles/P15.en.srt"),
    ]))
    return {
        "archive_metadata": {name: catalog[name] for name in fields},
        "knocks": catalog["reply"],
        "score": {"print": SCORE, "archived_user_supplied_source": SCORE_ARCHIVE,
                  "source_in_ms": 0, "rebuild_reference_only": "tools/seven/south_bank_mix.py",
                  "rights": "Existing internal project use. Distribution rights unverified."},
        "shore_prints": {AIR: "Strides and harbour edits", COMMS: "Physical keys and releases",
                         PACK: "Creature landings and metal steps"},
        "voices": "Project-supplied English performances. See v001/02-casting.csv and audition.md.",
        "breath": {"print": WAKE, "history": "docs/handoff/sessions/02-音效.md",
                   "note": "Existing nonverbal ElevenLabs excerpt. Prior session only."},
        "rights": "Archive labels are reported provenance. New uses and distribution are unapproved.",
    }


def dialogue(package: Package) -> list[dict[str, str]]:
    lines = [r for r in package.cues if r["sequence"] == "0"]
    story = (ROOT/STORY).read_text().split("0: [", 1)[1].split("],", 1)[0]
    bindings = re.findall(r'Beat.new\("(\w+)", ([\d.]+), &"\w+", &"(\w+)", &"(\w*)", '
                          r'"([^"]*)", preload\("res://([^"]+)"\)\)', story)
    require(len(lines) == len(bindings) == len({r["cue_id"] for r in lines}) == 11, "Changed beat count")
    cursor = 0
    for row, (cue, duration, role, fx, words, path) in zip(lines, bindings):
        package.approved(row, "bound")
        expected = (row["cue_id"], row["speaker"], row["en"], row["bound_path"])
        require((cue, role, words, path) == expected, f"Script drift for {cue}")
        require(cursor == int(row["in_ms"]) and int(row["file_seek_ms"]) == 0, "Wrong clock")
        require(int(row["play_in_ms"]) == cursor + (2680 if cue == "vitals" else 110),
                f"Wrong delay for {cue}")
        row["rail"] = fx
        cursor += round(float(duration)*1000)
        require(cursor == int(row["out_ms"]), f"Changed end {cue}")
    require(cursor*SMP == LENGTH and 'Story.FINN_DELAY if part.id == "vitals" else 0.11'
            in (ROOT/ORDERS).read_text(), "Check film length and delays")
    return lines


def vocal(row: dict[str, str]) -> tuple[np.ndarray, dict]:
    """Measure the supplied file before any filter, gain, channel duplication or SRC."""
    samples, rate = read_pcm(row["bound_path"])
    mono = np.asarray(samples) / 32768.0
    width = rate//100
    rms = np.mean(mono[:len(mono)//width*width].reshape(-1, width)**2, axis=1)**.5
    active = np.flatnonzero(rms >= gain(-50.0))
    start = int(row["play_in_ms"])
    runs = np.split(active, np.flatnonzero(np.diff(active) > 6)+1)
    windows = [(start+int(a[0])*10, start+int(a[-1])*10+10) for a in runs]
    if row["cue_id"] == "vitals":
        require(windows == [(16560, 17230), (17870, 18540), (19060, 19980)], "Check pickup")
    track = convert(mono)
    require(start*SMP+len(track) <= int(row["out_ms"])*SMP, "Voice overrun")
    return track, {
        "cue": row["cue_id"], "speaker": row["speaker"], "path": row["bound_path"],
        "beat_ms": int(row["in_ms"]), "file_start_ms": start,
        "source_samples_44100": len(mono), "file_end_ms": round(start+len(mono)*1000/rate, 6),
        "sample_in_48000": start*SMP, "sample_out_48000_exclusive": start*SMP+len(track),
        "activity_windows_ms": " ".join(f"{i}-{j}" for i, j in windows),
        "strongest_10ms_start": start+int(np.argmax(rms))*10,
        "strongest_10ms_rms_dbfs": db(float(np.max(rms))),
        "last_active_10ms_end": windows[-1][1],
        "end_margin_to_next_beat_ms": round(int(row["out_ms"])-start-len(mono)*1000/rate, 6),
        "sha256": row["sha256"],
    }


@dataclass(frozen=True)
class Event:
    player: str
    at_ms: float
    stem: str
    path: str
    pitch: float
    trim_db: float
    pan: float = 0.0
    lane: int = -1

    @property
    def index(self) -> int:
        return round(self.at_ms*SMP)


def event_list(lines: list[dict[str, str]]) -> list[Event]:
    """Ideal trigger crossings of a continuous, unpaused clock after silent preparation."""
    front = (ROOT/FRONT).read_text()
    def values(name: str) -> list[float]:
        match = re.search(r"const "+name+r"[^=]*=\s*(\[[^\]]+\])", front)
        require(match is not None, f"Missing timing {name}")
        return ast.literal_eval(match[1])
    def field(name: str) -> str:
        return f"audio/field_takes/{name}.wav"
    events = [Event("Sweep", 0, "mechanics", field("swing"), .76, -11),
              Event("Crash", 11910, "impacts", field("clank"), 1, 5.5),
              Event("Breath", 13800, "breath", WAKE, 1, 1.5)]
    rail = {"radio": ("radio", "key", -5), "reply": ("radio", "dry", -6),
            "gate": ("mechanics", "latch", -11), "knock": ("knocks", "reply", 2.75)}
    for line in lines:
        fx = line["rail"]
        if fx in rail:
            stem, name, trim = rail[fx]
            events.append(Event(f"Rail/{fx.title()}", int(line["in_ms"]), stem, field(name), 1, trim))
    for t in values("BURSTS"):
        trim = -17 if t < 3.12 else -16 if t < 8.56 else -8
        events.append(Event("Shots", round(t*1000), "weapons", field("rifle0"), 1, trim))
    # Cycle < 0.14 excludes the two visual tracer substeps at 145 and 290 ms.
    # The initial hidden sample has already set _clock to zero. No trigger at t=0.
    for lane, down in enumerate(values("DOWN")):
        period = 690+31*lane
        limit = min(round(down*1000)-260, 12240)
        for t in range(-190*lane, limit, period):
            if t > 0:
                pan = (.24, -.6, .6, -.35, .38, -.67)[lane]*(-1 if t < 3120 else 1)
                events.append(Event("Volley", t, "squad", field("rifle0"),
                                    round(.78+.063*lane, 3), -25, pan, lane))
    for t in values("IMPACTS"):
        events.append(Event("Impact", round(t*1000), "impacts", field("body0"), 1, -8))
    barrage = front.split("for hit: Vector3 in [", 1)[1].split("]:", 1)[0]
    for x, t in re.findall(r"Vector3\(([-\d.]+),([\d.]+),", barrage):
        events.append(Event("Counterfire", round(float(t)*1000), "impacts", field("clank"),
                            .78, -4, .35 if float(x)>0 else -.35))
    for i, t in enumerate(values("BOOTS")):
        events.append(Event("Boots", round(t*1000), "boots", field("step1"),
                            round(.92+.068*(i%3), 3), -9, (-1)**i*.08))
    promise = lines[-1]
    signals = (ROOT/"audio/seven_foley/signals.gd").read_text().split('&"promise": [', 1)[1].split("]", 1)[0]
    for fraction, take, pitch, db_gain in re.findall(
            r"Vector4\(([\d.]+), Take\.(\w+), ([\d.]+), ([-\d]+)\)", signals):
        at = int(promise["in_ms"]) + int(promise["duration_ms"])*float(fraction)
        events.append(Event("Signals/"+take, round(at, 4), "armor", field("fabric"),
                            float(pitch), -4+float(db_gain)))
    events.sort(key=lambda e: e.index)
    require([e.at_ms for e in events if e.player == "Counterfire"] == [570,2390,4030,6440,9130]
            and [e.at_ms for e in events if e.player.startswith("Signals/")] == [61107.8,62989.4]
            and [e.at_ms for e in events if e.player == "Rail/Knock"] == [51100]
            and [e.at_ms for e in events if e.player == "Rail/Radio"] == [3000,44100],
            "Missing or extra event")
    return events

"""Private 501-frame continuous ride. Read the original clips and film clock, never a shorter edit."""
from __future__ import annotations

import hashlib
import subprocess

import numpy as np

from audit import RATE, ROOT, require
from mix import SCALE, gain, meter
from ride import AB, MIX, SFX, TAKES, Ride, curve, rms, tail, wheels
from turnover import digest, read_args

SCORE = SFX+"present.ogg"
BENCH = "39785f07"
CUES = [
    ("lastcall", 0, 3400, "Sit down, Jack.\nI put two braces under it."),
    ("answerme", 3400, 6950, "Forty-six. Forty-seven.\nPassenger forty-eight?"),
    ("fortyeight", 7000, 10200, "Passenger forty-eight. Present."),
    ("spring", 11300, 14330, "Look. The sun's coming in\nthrough your window."),
]


def clocks(pkg: Ride) -> dict:
    inputs = ["game/induction/orders.gd", "game/greyline/dawn/departure_road.gd",
              "audio/field_score/FieldScore.tscn", "audio/field_score/field_score.gd",
              "audio/seven_foley/Signals.tscn", "audio/seven_foley/signals.gd",
              "audio/last_train/TrainRadio.tscn", "audio/last_train/train_radio.gd",
              "audio/field_takes/sources.json", "tools/seven/mail_score.py",
              "tools/cg_sound/last_ride.py"]
    pkg.inputs.update(digest(inputs))
    orders, road, score = [(ROOT/path).read_text() for path in inputs[:3]]
    require('else 0.11' in orders and '_signals.frame(&"home", clampf(at / 6.0' in orders
            and 'answer_seconds = 1.5' in road and 'light_seconds: float = 0.62' in road
            and '53: ExtResource("53_present")' in score
            and f'path="res://{SCORE}" id="53_present"' in score
            and '&"fortyeight": [[1.50, ExtResource("fx_pane_lamp")]]' in score,
            "Reconfirm picture, cue and reply clocks")
    baseline = {}
    for path in ["docs/execution/CG-BENCH/result.md", "game/greyline/coach/seat_actor.gd",
                 "game/greyline/coach/last_seat.gd", "tests/induction/cg_bench_check.gd"]:
        source = subprocess.check_output(["git", "show", f"{BENCH}:{path}"], cwd=ROOT)
        baseline[path] = hashlib.sha256(source).hexdigest()
        if path.endswith("result.md"):
            require(b"57,600" in source and b"1.400 s" in source and b"16 mm" in source,
                    "Seat rehearsal changed")
    # Sample the exact passenger branch at audio rate. This is a visual reference, no chime.
    t = np.arange(pkg.length)/RATE
    u = t/16.7
    roll = .005*np.sin(9.6*u) + .0019*np.sin(25.4*u)
    sway = roll*3.83 + .031*np.sin(3.5*(14.6 + t))
    turns = np.flatnonzero(np.diff(np.sign(np.diff(sway))))+1
    return {"bench_revision": BENCH, "bench_sha256": baseline,
            "seat_contact_maximum_settle": [57600, 67200, 81600],
            "depression_mm": [0, 23, 16], "ring_direction_changes": turns.tolist(),
            "ring_sound": "Continuous sway. No discrete impact or approved separate take.",
            "listening": [225600, 333600], "breath_before_file": [333600, 341280],
            "nod": [426240, 476160], "single_low_hold": [443520, 450240],
            "shoulders_release": 459360, "window_look_chest": [555840, 577440],
            "fade": [734400, 801600], "added_breath_or_voice": False}


def build(pkg: Ride) -> None:
    pkg.sub = "master/subtitles/LastSeat_offline.en.srt"
    pkg.script(53, 0, CUES, {"fortyeight": 70486, "spring": 64597})
    require([v["start"] for v in pkg.timing[2:]] == [341280, 547680], "Voice placements")
    score = pkg.clip(SCORE)
    require(len(score) >= pkg.length, "Missing score tail")
    score_db = [(0, -4.5), (4150, -4.5), (5900, -8), (6780, -13), (10070, -13),
                (11000, -9), (11500, -11), (13970, -11), (14970, -4.5)]
    pkg.parts["score"] = tail(score[:pkg.length].copy(), 1400)*curve(pkg.length, score_db)
    room, wheel = wheels(pkg)
    near_db = [(0, 0), (5950, 0), (6920, -4), (8700, -5), (9050, -8), (10080, -8),
               (11000, -3), (14000, -3), (14950, 0)]
    for name, block, target in (("room", room, -36.), ("wheels", wheel, -32.)):
        pkg.parts[name] = tail(block*gain(target-rms(block)), 1400)*curve(pkg.length, near_db)
    pkg.hit("chair", TAKES+"fabric.wav", 1272, -2, "Live home cushion tick after contact")
    pkg.hit("chair", "audio/seven_foley/cushion.wav", 1272, -7.0,
            "Local archival spring under the live fabric. Same clock, independent editorial layer")
    pkg.hit("armour", TAKES+"fabric.wav", 3642, -5.5, "Home palm release")
    pkg.hit("armour", TAKES+"latch.wav", 4488, -13.0, "Home escapement")
    pkg.hit("reply", TAKES+"dry.wav", 7000, -9, "Rail reply ends before first word")
    pkg.hit("light", SFX+"pane_lamp.wav", 8500, -14, "DepartureRoad lamp, 0.620 s rise")
    pkg.parts["light"] *= curve(pkg.length, [(8500, 0), (8700, -3), (8980, -24)])
    pkg.recipe.update(
        score={"file": SCORE, "start": 0, "decoded_samples": len(score),
               "gain_ms_db": score_db, "fade_ms": [15300, 16700]},
        ride={"source": "audio/last_train/train.wav", "source_start_ms": 1600, "cell_ms": 750,
              "overlap_ms": 75, "split_hz": 145, "outer_lowpass_hz": 2850, "outer_right_db": -2.8,
              "room_wheels_rms_dbfs_before_rides": [-36, -32], "gain_ms_db": near_db,
              "origin": "Editorial wheel tail. The original train tag does not start a train player."},
        perspective="Light receiver on the two complete files only. One common dry/wet gain curve.",
        omitted="No glass_code on answerme. Old 6.020 s glass phrase and two null markers excluded.",
        lamp_automation_ms_db=[[8500, 0], [8700, -3], [8980, -24]])


def main() -> None:
    pkg = Ride(read_args(__doc__), "SC06", "LastSeat", 501)
    require(pkg.length == 801600, "Unexpected duration")
    picture = clocks(pkg)
    build(pkg)
    pcm = pkg.print_tracks(3.15)
    chair = np.flatnonzero(pcm["chair"][:, 0])
    require(chair[0] > 57600 and chair[-1] > 81600, "Chair onset or premature release")
    require(not np.any(pcm["reply"][341280:]), "Opening click over line")
    for mix in [MIX, AB]:
        data = pkg.measurements[mix]["meter"]
        require(-17 <= data["lufs"] <= -15 and data["dbtp"] <= -1, f"Mix {mix} {data}")
    voice = pcm["dialogue_wet"]
    bed = sum(block for name, block in pcm.items() if not name.startswith("dialogue"))
    word = slice(9000*48, 9760*48)
    margin = round(rms(voice[word]/SCALE) - rms(bed[word]/SCALE), 3)
    require(margin > 12 and not np.any(voice[10090*48:11410*48]), "Inspect the answer")
    pkg.report({"picture": picture, "chair_first_last": [int(chair[0]), int(chair[-1])],
                "reply_margin_db_rms": margin, "margin_interval": [word.start, word.stop],
                "method": "10 ms activity gate. No listening judgement or word recognition."})


if __name__ == "__main__":
    main()

"""Six independent internal timing references. No gameplay, buses or automatic journal access."""
from __future__ import annotations

import hashlib
import io
import json
import subprocess
import wave

import numpy as np
from scipy import signal

from audit import RATE, ROOT, require, sha
from mix import SCALE, ffmpeg, gain
from ride import MIX, TAKES, Ride, curve, rms, tail, wheels
from turnover import decode24, digest, read_args

COACH = {
    "F08": (0, 111, "returning", 3700, [(0, 1300, "Dean Cole, rear coach."),
                                        (1300, 3700, "I can see you through\nthis busted window.")]),
    "F09": (3700, 123, "here", 2880, "Over here! By the window.\nI moved my bag."),
    "F10": (7800, 120, "ticket", 4000, "Main line's gone. We'll have to\ncut through South Yard."),
    "F11": (11800, 90, "late", 3000, "Ellie, save that seat for me."),
}
# Directly from crossing.gd. These are the times that the sole stops moving, not lift times.
PLANTS = {"F08": [514*i for i in range(1, 8)],
          "F10": [1673, 2613, 3193], "F11": [1645, 2287, 2826]}
SUPPORT = {"F08": [15, 31, 46, 62, 77, 93, 108], "F10": [50, 78, 96], "F11": [49, 69, 85]}
FOOT = {"F08": [1, 2, 0, 1, 2, 1, 0], "F10": [1, 0, 2], "F11": [2, 1, 0]}
ANCHOR = {
    "F09": ("22049149", "tests/cinematics/mercer/window/window.gd"),
    "walk": ("cb3e72b9", "tests/cinematics/mercer/coach/crossing.gd"),
    "dispatch": ("a852a237", "docs/execution/CG-ARCHIVE/result.md"),
}
BED = "audio/ambience/_source/c1_tunnel.mp3"


def picture(key: str) -> dict:
    revision, name = ANCHOR[key]
    source = subprocess.check_output(["git", "show", f"{revision}:{name}"], cwd=ROOT)
    assertions = {"F09": ["1.05, 1.13", "1.69, 2.50", "1.61, 1.97", "2.08, 3.26"],
                  "walk": ["CADENCE := 0.514", "1.673", "2.613", "3.193", "1.645", "2.287", "2.826"],
                  "dispatch": ["0.22 mm at f98", "126 editorial frames", "explicit read"]}
    require(all(token in source.decode() for token in assertions[key]), f"Pose clock {key}")
    return {"revision": revision, "file": name, "sha256": hashlib.sha256(source).hexdigest()}


def set_coach(pkg: Ride) -> None:
    name = pkg.name
    origin, _, cue, end, text = COACH[name]
    trigger = ["game/induction/orders.gd", "game/induction/field_transmission.gd",
               "game/induction/FieldChannel.tscn", "audio/field_takes/sources.json",
               "tools/cg_sound/ride_inserts.py"]
    pkg.inputs.update(digest(trigger))
    orders, transmit, scene = [(ROOT/name).read_text() for name in trigger[:3]]
    require("call_in(next)" in orders and "transmission.transmit(_story.sequences[next]" in orders
            and "_voice_at = 0.10" in transmit and "if not _on_air" in transmit
            and '_pending_clip = part.stream' in transmit and '_speaker.play()' in transmit
            and 'path="res://audio/field_takes/key.wav" id="click"' in scene
            and 'stream = ExtResource("click")' in scene, "Radio route changed")
    pkg.script(24, origin, [(cue, 0, end, text)], {"here": 60994} if name == "F09" else {})
    inside, outside = wheels(pkg, origin)
    # A common reference gain and running phase avoid a reset or a level jump between inserts.
    # Each independent handoff has an 8 ms taper at both edges.
    near = [(0, -4), (2540, -4), (2860, 0)] if name == "F09" else [(0, 0)]
    for lane, block, trim in [("room", inside, -11.0), ("wheels", outside, -13.5)]:
        pkg.parts[lane] = tail(block*gain(trim), 8, opening=8)*curve(pkg.length, near)
    pkg.recipe.update(event=24, event_origin_ms=origin, event_cut_ms=[0, 3700, 7800, 11800, 14800],
                      radio="One on-air click with the first line. Clip delay 100 ms where bound.",
                      ride={"source": "audio/last_train/train.wav", "source_start_ms": 1600,
                            "period_ms": 750, "crossfade_ms": 75, "edge_ms": 8, "phase_ms": origin,
                            "room_wheels_db": [-11.0, -13.5], "automation_ms_db": near,
                            "use": "Offline wheel tail only. No inferred score or film effects."})
    if name == "F09":
        pkg.recipe.update(picture=picture("F09"),
                          anchors={"strap_hook": 54240, "weight_shift": 61440, "bag_lift": 81120,
                                   "taut": 94560, "cushion_free": 120000, "hold_from": 172800})
        # The grip precedes the audible rub. Place the fabric peak within the measured voice trough.
        pkg.hit("cloth", TAKES+"fabric.wav", 1280, -8.0, "Tension after the silent hook")
        pkg.hit("strap", "audio/seven_foley/webbing.wav", 1690, -17.0,
                "Lift under load, well below the actor")
        pkg.hit("cloth", TAKES+"fabric.wav", 2600, -7.0, "Loose cloth settles as the bag gathers")
        require(pkg.timing[0]["start"] == 4800 and pkg.timing[0]["end_exclusive"] == 126788,
                "Here timing")
        return
    if name == "F08":
        pkg.hit("squelch", TAKES+"key.wav", 100, -9.0, "Radio opens once")
    pkg.recipe.update(picture=picture("walk"), first_supported_frame=SUPPORT[name],
                      step_source="Original project floor impacts. Exterior, editorial and individually mutable.")
    for i, (contact, foot) in enumerate(zip(PLANTS[name], FOOT[name], strict=True)):
        require(abs(contact*30/1000 - SUPPORT[name][i]) <= 0.5, "Step outside support frame")
        trim = (-8-i*.95 if name == "F11" else -9.5 if name == "F08" else -10.5)
        pkg.hit("boots", TAKES+f"step{foot}.wav", contact, trim,
                "Exterior contact " + ("left" if (i % 2 == 0) == (name == "F08") else "right"))
    # The observer hears the boots through the coach, including the intact pane in F11.
    if name != "F10":
        pkg.parts["boots"] = signal.sosfilt(signal.butter(2, 2500 if name == "F08" else 1450,
                                                   fs=RATE, output="sos"), pkg.parts["boots"], axis=0)
        pkg.parts["boots"][-240:] *= np.linspace(1, 0, 240)[:, None]


def coach(pkg: Ride) -> None:
    set_coach(pkg)
    pcm = pkg.print_tracks(0.0)
    details = {}
    if pkg.name == "F09":
        activity = np.flatnonzero((pcm["strap"] | pcm["cloth"])[:, 0])
        quiet = slice(1300*48, 1500*48)
        bound = pcm["dialogue_wet"]/SCALE
        trough = rms(bound[quiet])
        require(1300*48 <= pkg.edits[0]["peak"] < 1500*48 and activity[0] >= 1280*48
                and activity[-1] < 3600*48 and trough < -50, "Inspect hook and cloth clearance")
        require(not np.any(pcm["dialogue_wet"][3600*48:]), "Vacant seat hold")
        details.update(first_last_cloth_samples=[int(activity[0]), int(activity[-1])],
                       dialogue_trough={"samples": [quiet.start, quiet.stop], "rms_dbfs": trough},
                       tail="Only existing room and wheel edit during final hold.")
    pkg.report(details)


def archive(pkg: Ride) -> None:
    pkg.inputs.update(digest(["tools/cg_sound/ride_inserts.py"]))
    pkg.recipe.update(picture=picture("dispatch"))
    require(not (pkg.root/pkg.sub).exists(), "Unexpected subtitle for a clean insert")
    if pkg.name == "D06":
        # Silence is a hard sample-level contract for this gated picture, including all channel bits.
        require(pkg.length == 201600, "Reading reference length")
        block = io.BytesIO()
        with wave.open(block, "wb") as writer:
            writer.setparams((2, 3, RATE, pkg.length, "NONE", "not compressed"))
            writer.writeframes(bytes(6*pkg.length))
        pkg.put(MIX, block.getvalue())
        decoded = decode24(pkg.root/MIX, pkg.length)
        require(not np.any(decoded), "Audible material in gated reading study")
        pkg.recipe.update(condition="Cylinder held and journal explicitly opened. Close cancels at once.",
                          purpose="Silence only. No text, playback, timeout, actor, or automatic reveal.")
        pkg.measurements[MIX] = {"samples_per_channel": pkg.length, "nonzero_samples": 0,
                                 "meter": {"lufs": None, "dbtp": None, "reason": "Full digital silence."}}
        pkg.report({"all_zero_bytes": int(pkg.length*6)})
        return
    source = "audio/ambience/amb_manifest.json"
    clip = json.loads((ROOT/source).read_bytes())["sources"]["recalled"]["c1_tunnel"]
    require(clip["path"] == BED and clip["sha256"] == sha(ROOT/BED)
            and clip["license_code"] == "CC0-1.0", "Stored room tone source")
    pkg.inputs.update(digest([source, BED, "audio/seven_foley/signals.gd"]))
    decoded = ffmpeg(["-v", "error", "-i", str(ROOT/BED), "-ar", str(RATE),
                      "-ac", "2", "-f", "f64le", "-"]).stdout
    room = np.frombuffer(decoded, "<f8").reshape(-1, 2)
    require(len(room) > 8*RATE+pkg.length, "Short passive room")
    low = signal.sosfilt(signal.butter(2, 495, fs=RATE, output="sos"), room, axis=0)
    excerpt = low[8*RATE:8*RATE+pkg.length]
    pkg.parts["room"] = tail(excerpt*gain(-34-rms(excerpt)), 40, opening=25)
    pkg.hit("glove", "audio/seven_foley/curl.wav", 3030, -5.5,
            "One archival finger creak on the approach. No tool or metal impact.")
    pkg.recipe.update(room={"source": BED, "author": clip["author"], "license_reported": clip["license_code"],
                            "start_sample_48k": 384000, "rms_dbfs": -34, "lowpass_hz": 495,
                            "role": "Existing project ambience excerpt for a still space. No running motor."},
                      glove="Archive curl used as soft glove friction. No separate live trigger.")
    pcm = pkg.print_tracks(0.)
    rub = np.flatnonzero(pcm["glove"][:, 0])
    require(rub[0] >= 3030*48 and rub[-1] < 158400 and len(pkg.edits) == 1, "Unexpected contact")
    pkg.report({"measured_last_frame_gap_mm": .22, "glove_first_last": [int(rub[0]), int(rub[-1])]})


def main() -> None:
    args = read_args(__doc__)
    for name in ("F09", "F08", "F10", "F11"):
        coach(Ride(args, "SC02", name, COACH[name][1]))
    for name, frames in (("D04", 99), ("D06", 126)):
        archive(Ride(args, "SC04", name, frames))


if __name__ == "__main__":
    main()

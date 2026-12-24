#!/usr/bin/env python3
"""Validate the shot package offline, or compare it against the working Godot project."""

import argparse
import base64
import array
import csv
import hashlib
import json
import re
import sys
import wave
from collections import Counter, defaultdict
from pathlib import Path


HERE = Path(__file__).resolve().parent
BASE = "6849d8f7e964f788ff432ab87289fbc7f4980e67"


def check(condition, details):
    if not condition:
        raise ValueError(details)


def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def getpath(root, relative):
    p = (root / relative).resolve()
    check(p.is_relative_to(root), f"Reference escapes project: {relative}")
    return p


def frame(ms):
    return (ms * 30 + 500) // 1000


def compare_csv(name, rows):
    with (HERE / name).open(encoding="utf-8-sig", newline="") as stream:
        result = list(csv.DictReader(stream))
    check(len(rows) == len(result), f"Row count differs in {name}")
    for n, (data, table) in enumerate(zip(rows, result), 2):
        source = {k: " │ ".join(map(str, v)) if isinstance(v, list) else str(v) for k, v in data.items()}
        check(source == table, f"Stale row {name}#{n}")


def package(data):
    check(data["schema"] == "gravefare.cg.shots.v1", "Wrong schema")
    check(data["fps"] == 30 and data["baseline"] == BASE, "Wrong review base")
    shots = data["shots"]
    vals = data["cues"]
    index = {s["id"]: s for s in shots}
    cues = {c["cue_id"]: c for c in vals}
    assets = {a["id"]: a for a in data["assets"]}
    check(len(index) == len(shots) == 78, "Missing or duplicated shot")
    check(len(assets) == len(data["assets"]) == 113, "Reference count")
    check(len(cues) == len(vals) == 64, "Cue count")
    check([s["id"] for s in data["chapters"]] == list("PBFYDER"), "Chapter order")
    check(Counter(s["section"] for s in shots) == dict(P=17, B=10, F=14, Y=8, D=10, E=13, R=6),
          "Chapter split")
    check(Counter(s["type"] for s in shots) == dict(continuous_film=23, gameplay_capture=47,
          optional_insert=6, engine_only=2), "Incorrect shot classes")
    check(Counter(c["kind"] for c in vals) == dict(story=52, radio=10, fx=1, journal=1),
          "Story, conditional audio, effects or journal count")
    check(Counter(c["game_audio_status"] for c in vals) == dict(bound=25, unbound_candidate=25,
          new_take=12, fx=1, text_only=1), "Voice status count")
    check(sum(c["kind"] == "story" and c["game_audio_status"] == "bound" for c in vals) == 23,
          "Bound story voice count")
    check(data["branches"] == {"high_low": ["F04H","F05L","F06L"],
          "low_high": ["F04L","F05H","F06H"],
          "after_access_only": ["F07","F08","F09","F10","F11"],
          "west_first": ["Y03W"],"east_first": ["Y03E"]}, "Branch wiring")
    times = defaultdict(int)
    marks = []
    for s in shots:
        sid, seq, t, u = s["id"], s["sequence"], s["in_ms"], s["out_ms"]
        check(sid.startswith(s["section"]), f"Section mismatch {sid}")
        check(times[seq] == t and u > t and u - t == s["duration_ms"], f"Tick continuity {sid}")
        times[seq] = u
        check((s["frame_in"],s["frame_out_exclusive"],s["frame_count"]) ==
              (frame(t),frame(u),frame(u)-frame(t)), f"Frame mismatch {sid}")
        expected = [a["cue_id"] for a in vals
                    if a["sequence"] == seq and a["in_ms"] < u and a["out_ms"] > t]
        check(expected == s["cue_ids"], f"Misplaced cue {sid} {expected}")
        check(len(s["asset_ids"]) == len(set(s["asset_ids"])) and
              [assets[a]["path"] for a in s["asset_ids"]] == s["paths"], f"References {sid}")
        for k in ("opening_frame","performance","closing_frame","camera","lighting","effects",
                  "sound","acceptance","trigger","condition","prompt_zh","prompt_en"):
            check(bool(s[k].strip()), f"Missing {k} {sid}")
        check(len(s["prompt_en"].split()) > 35 and len(s["prompt_zh"]) > 100, f"Short direction {sid}")
        check(not re.search(r"[\u4e00-\u9fff]",s["prompt_en"]), f"English brief mixed {sid}")
        if s["clock"] == "fixed_film":
            check(seq in ("0","53"), f"Unexpected film takeover {sid}")
        for mark in s["markers"]:
            x = mark["event_ms"]
            check(t <= x <= u and x - t == mark["local_ms"] and frame(x) == mark["event_frame"],
                  f"Bad marker {sid}")
            marks.append(dict(shot_id=sid,sequence=seq,**mark))
    check(len(marks) == 73, "Sync point count")
    check(dict(times) == data["sequence_durations_ms"] and times["0"] == 63800 and times["53"] == 16700,
          "Runtime length or continuity")
    for key, expected in (("P15",[53680,54690,54740]),("E11",[80,1090]),
                          ("F06L",[0,110,120,310,740,1360]),("F06H",[0,110,120,310,740,1360])):
        check([v["event_ms"] for v in index[key]["markers"]] == expected, f"Critical timing {key}")
    for sid in ("F06L","F06H"):
        s = index[sid]
        check(s["type"] == "engine_only" and s["dispatch"] == "engine_capture_only"
              and s["access"] == "before_access" and s["duration_ms"] == 1360
              and not s["cue_ids"], f"Unsafe realtime-only shot {sid}")
    check(all(index[i]["access"] == "after_access" for i in data["branches"]["after_access_only"]),
          "Missing access guard")
    check(cues["cool"]["shot_ids"] == ["F07"] and cues["field.taps"]["file_seek_ms"] == 2500,
          "Unexpected early cooling or shifted knock")
    for entry in vals:
        k=entry["cue_id"]
        check(entry["shot_ids"] == [s["id"] for s in shots if k in s["cue_ids"]] != [],
              f"Missing cue mapping {k}")
        check(not (entry["bound_path"] and entry["candidate_for_audition"]),
              f"Ambiguous recording {k}")
        if entry["game_audio_status"] == "bound":
            check(entry["play_in_ms"] + entry["source_duration_ms"] <= entry["out_ms"],
                  f"Voice overrun {k}")
    for a in assets.values():
        check(a["shot_ids"] == [s["id"] for s in shots if a["id"] in s["asset_ids"]],
              f"Reference usage {a['id']}")
        check(re.fullmatch(r"[0-9a-f]{64}",a["sha256"]), f"Invalid checksum {a['id']}")
    compare_csv("cues.csv", vals)
    compare_csv("sources.csv", data["assets"])
    compare_csv("markers.csv",marks)
    compare_csv("shots.csv",[dict(s,markers=[str(m["event_ms"])+" ms "+m["label"] for m in s["markers"]])
              for s in shots])
    book = (HERE/"shotbook.md").read_text(encoding="utf-8")
    web = (HERE/"index.html").read_text(encoding="utf-8")
    block = re.search(r'<script id="data" type="application/json">(.+?)</script>', web, re.S)
    check(block and json.loads(block[1]) == data, "Stale web reader")
    images = re.search(r'<script id="photos" type="application/json">(.+?)</script>', web, re.S)
    check(images, "Image bundle is missing")
    photos = json.loads(images[1])
    check(list(photos) == list("PBFYDER"),"Image index changed")
    by_path = {a["path"]: a["sha256"] for a in assets.values()}
    for unit in data["chapters"]:
        jpeg = base64.b64decode(photos[unit["id"]],validate=True)
        check(jpeg[:2] == b"\xff\xd8" and hashlib.sha256(jpeg).hexdigest() == by_path[unit["image_reference"]],
              f"Review photo differs from source {unit['id']}")
    for s in shots:
        check(book.count('### '+s["id"]+' · ') == 1 and s['prompt_en'] in book and
              s["prompt_zh"] in book, f"Stale shotbook {s['id']}")
    return f"shots={len(shots)} cues={len(cues)} markers={len(marks)} refs={len(assets)}"


def check_taps(wav):
    with wave.open(str(wav),"rb") as f:
        check(f.getsampwidth()==2,"Tap sample type")
        n=f.getframerate()//100*f.getnchannels()
        samples=array.array("h",f.readframes(f.getnframes()))
    if sys.byteorder != "little":
        samples.byteswap()
    signal=[max(abs(s) for s in samples[i:i+n]) for i in range(0,len(samples),n)]
    threshold=max(signal)*0.02
    has=[i for i,v in enumerate(signal) if v>=threshold]
    starts=[v for i,v in enumerate(has) if i==0 or v-has[i-1]>10]
    check(starts == [258,359],f"Two-hit waveform changed {starts}")
    check(has[-1] < 440,"Non-silent content at end of tap sample")


def project(data, root, strict=False):
    root=root.resolve()
    req=prior=skipped=audio=0
    drift=[]
    for a in data["assets"]:
        p=getpath(root,a["path"])
        if a["source_class"] == "prior_local_reference":
            if not p.is_file():
                skipped+=1
                continue
            prior+=1
        else:
            check(p.is_file(),f"Missing project source {p}")
            req+=1
        if digest(p) != a["sha256"]:
            drift.append(a["path"])
    check(not(strict and drift),"Reference changes: "+", ".join(drift))
    read=lambda path:getpath(root,path).read_text(encoding="utf-8")
    loc=json.loads(read("localization/messages.json"))["messages"]
    story={}
    for src in ("game/induction/last_train_story.gd","game/greyline/through/mail_run.gd"):
        for line in read(src).splitlines():
            seq=re.match(r'\s*(\d+): \[',line)
            if seq:
                sequence=seq[1]
                t=0
            m=re.search(r'Beat.new\("([^"]+)", ([.0-9]+), &"[^"]*", &"([^"]*)", &"[^"]*", "([^"]*)", (.*)\)',line)
            if m:
                k,d,who,words,binding=m.groups()
                path=re.search(r'res://([^"]+)',binding)
                dur=round(float(d)*1000)
                story[k]=[sequence,t,t+dur,who,words,path[1] if path else ""]
                t+=dur
    check(len(story)==52,"Updated script requires editorial review")
    radio=read("game/induction/field_transmission.gd")
    radio_waves=dict(re.findall(r'"(field\.[a-z_]+)": preload\("res://([^"]+)"\)',radio))
    for c in data["cues"]:
        k,tag=c["cue_id"],c["localization_key"]
        check([c["en"],c["zh"]] == [loc[tag]["translations"][lang] for lang in ("en","zh")],
              f"Changed locale lines {k}")
        if c["kind"]=="story":
            check(story.get(k)==[c["sequence"],c["in_ms"],c["out_ms"],c["speaker"],
                  c["en"],c["bound_path"]],f"Changed story cue {k}")
        if c["kind"]=="radio":
            check(c["bound_path"]==radio_waves.get(k,""),f"Changed field binding {k}")
        p=c["bound_path"] or c["candidate_for_audition"]
        if p:
            file=getpath(root,p)
            check(file.is_file() and digest(file)==c["sha256"],f"Missing or changed audio {p}")
            with wave.open(str(file),"rb") as f:
                check(f.getframerate()==c["wav_sample_rate"] and f.getnchannels()==c["channels"]
                      and f.getsampwidth()*8==c["bits"]
                      and abs(c["source_duration_ms"]-f.getnframes()*1000/f.getframerate()) <= 0.501,
                      f"Audio metadata {p}")
            audio+=1
    check_taps(getpath(root,"audio/field_takes/reply.wav"))
    checks={
      "game/induction/front_line.gd":["HELMET := 5.53","HIT := 11.91","WAKE := 13.8"],
      "game/induction/last_train_story.gd":["FINN_DELAY := 2.68","FINN_FIRST_WORD := 1.39"],
      "game/induction/visor_telemetry.gd":["53.68","54.69","45.7"],
      "game/induction/orders.gd":["59.72","53.68","54.69"],
      "game/greyline/dawn/FieldDawn.tscn":["bridge_seconds = 7.8","board_hold = 2.35"],
      "game/greyline/dawn/field_dawn.gd":["assisted_seconds: float = 4.6","field.taps","field.reached","field.safe"],
      "game/greyline/yard/yard_mission.gd":["field.switch_west","east_first"],
      "game/seven/quest/quest_log.gd":["quest.dispatch"],
      "audio/last_train/TrainRadio.tscn":["audio/field_takes/reply.wav"],
      "effects/foundry_surge/surge.gd":["1.36","0.12","0.31"],
      "game/greyline/foundry/pressure_cue/release.gd":["0.31","play_once"]}
    for rel,needles in checks.items():
        src=read(rel)
        for word in needles:
            check(word in src,f"Missing reference {word} in {rel}")
    if drift:
        print("Review source digest changes: "+", ".join(drift),file=sys.stderr)
    return f"project_refs={req} optional_present={prior} optional_missing={skipped} wav={audio} reference_drift={len(drift)}"


def main():
    p=argparse.ArgumentParser(description=__doc__)
    mode=p.add_mutually_exclusive_group()
    mode.add_argument("--root",type=Path,help="Project root containing project.godot")
    mode.add_argument("--portable",action="store_true",help="Skip external assets and game scripts")
    p.add_argument("--strict",action="store_true",help="Require all available source digests to match")
    p.add_argument("--show",help="Print one shot for handoff")
    p.add_argument("--lang",choices=("en","zh","json"),default="json")
    args=p.parse_args()
    try:
        data=json.loads((HERE/"shots.json").read_text(encoding="utf-8"))
        details=package(data)
        root=args.root
        if not args.portable and root is None:
            root=next((p for p in HERE.parents if (p/"project.godot").is_file()),None)
        if root:
            details+=" "+project(data,root,args.strict)
        else:
            check(not args.strict,"Strict mode requires a project directory")
            details+=" portable_only"
        if args.show:
            s=next((s for s in data["shots"] if s["id"] == args.show),None)
            check(s,f"Unknown shot {args.show}")
            if args.lang=="json":
                print(json.dumps(dict(shot=s,cues=[c for c in data["cues"] if c["cue_id"] in s["cue_ids"]]),
                                      ensure_ascii=False,indent=2))
            else:
                print(s["prompt_"+args.lang])
        print(f"CG_SHOTBOOK_RESULT {details} failures=0",file=sys.stderr if args.show else sys.stdout)
    except (ValueError, OSError, KeyError, TypeError, csv.Error, wave.Error) as err:
        print("CG_SHOTBOOK_RESULT failures=1 "+str(err),file=sys.stderr)
        return 1
    return 0


if __name__=="__main__":
    raise SystemExit(main())


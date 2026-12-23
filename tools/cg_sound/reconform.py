"""Read-only CG-TRACKS comparison after separately reviewed camera, rig and contact changes.

A strict legacy failure remains a failure in the report. A second result requires exact reviewed
source bytes, intact sound projections, a fresh PCM render and unchanged archived evidence.
"""
from __future__ import annotations

import argparse
import difflib
import hashlib
import json
import re
import subprocess
import sys
import wave
from pathlib import Path

OWNER = Path(__file__).resolve().parents[2]
BASE = Path("docs/execution/CG-1223/GRAVEFARE")
EVIDENCE = OWNER/"docs/execution/CG-FOLEY"
P15 = "b739ba2f276b20d069f90620510df2bca0e9ff50"
TRACKS = "f7af91390599bf6957f941beb2ce57357afdee37"
MARCH = "a5656b124afd907ff3f3ecbcd8e26285588eb283"
STRIKE = "4b5d44ec0117525bf7099f63dd12bfa758ce0921"
SHOTS = {
    "P15": ("SC00", 235200, 8, 15, 17, P15),
    "Prologue": ("SC00", 3062400, 17, 83, 27, TRACKS),
    "E11": ("SC05", 91200, 2, 12, 7, TRACKS),
}
SCENE = "game/induction/FrontLine.tscn"
FRONT = "game/induction/front_line.gd"
ORDERS = "game/induction/orders.gd"
VISOR = "game/induction/visor_telemetry.gd"
TOOLS = ["audit", "mix", "turnover", "score_map", "eastgate", "event_zero", "prologue", "check_tracks"]
# Only these entire, individually reviewed revisions can qualify. Input snapshots remain immutable.
REVIEWED = {
    SCENE: "Shore surfaces, environment, Ward and hand rig instances. Retain every stream and player block.",
    FRONT: "Crane, stance, rifle fit, spray visibility and hand pose after weapon placement.",
    ORDERS: "P15 camera rise, attention, response pitch and pose reset. Same speech, flow and film clock.",
    VISOR: "Only the fracture drawing changes. A projected nick at Front.HIT replaces the screen wash.",
}


def demand(test: bool, message: str) -> None:
    if not test:
        raise ValueError(message)


def digest(content: bytes) -> str:
    return hashlib.sha256(content).hexdigest()


def stored(rev: str, path: str | Path) -> bytes:
    return subprocess.check_output(["git", "show", f"{rev}:{path}"], cwd=OWNER)


def local(root: Path, path: str | Path) -> bytes:
    file = root/path
    demand(file.resolve().is_relative_to(root) and file.is_file(), f"Missing local file {path}")
    return file.read_bytes()


def significant(script: str, names: tuple[str, ...]) -> list[str]:
    bodies = re.split(r"(?m)(?=^func )", script)
    found = []
    for name in names:
        function, = [body for body in bodies if body.startswith(f"func {name}(")]
        if name == "sample":
            function = function.split("\n\tif not sound:", 1)[1]
        found.extend(s for s in function.splitlines() if s.startswith("\t") and s.strip())
    return found


def triggers(name: str, data: bytes) -> list[str]:
    """Independently assert the whole audio player declarations and the controlling functions."""
    text = data.decode()
    if name == SCENE:
        sections = re.split(r"(?m)(?=^\[)", text)
        blocks = [s.strip() for s in sections if "AudioStream" in s.split("\n", 1)[0]]
        demand(sum(s.startswith("[node ") for s in blocks) == 10, "Player count")
        return blocks
    controls = [s for s in text.splitlines() if re.search(
        r"AudioStream|\.play\(|\.stop\(|\.stream|\.pitch_scale|\.volume_db|_shore_time|"
        r"_breathing|_impact\b|_heard\b|_events\b|_steps\b|_next_voice\b|_line_end\b", s)]
    if name == VISOR:
        demand(not controls and not re.search(r"AudioServer|\.(wav|mp3|ogg)", text), "Visor sound")
        return text.split("func _fracture()", 1)[0].splitlines()
    if name == FRONT:
        constants = re.findall(r"(?m)^const (?:BURSTS|DOWN|HELMET|IMPACTS|PTT|FAILURES|BOOTS|HIT|SWEEP|WAKE|"
                               r"FIRST_STEP|CADENCE)\b[^=]*=\s*(?:\[[^\n]*(?:\n\t[^\n]*)*|[^\n]+)", text)
        demand(len(constants) == 12, "Front clock constants")
        # Compare the full original functions. Only the reviewed, byte-exact FX changes in the
        # STRIKE commit can be inverted. No other source can use this projection.
        if data == stored(STRIKE, FRONT):
            for old, new in (
                ("flash.visible = hot > 0.0", "flash.visible = hot > 0.0 and $ImpactFX.gain > 0.0"),
                ("tracer.visible = firing and since < 0.079",
                 "tracer.visible = firing and since < 0.079 and $ImpactFX.gain > 0.0"),
                ("\t$BlastLight.light_energy = 18.0*(1.0-smoothstep(0.04,0.53,age))",
                 "\tif t - age >= HELMET:\n\t\t$ImpactFX.battery(at,age)\n"
                 "\t$BlastLight.light_energy = 18.0*(1.0-smoothstep(0.04,0.53,age))*$ImpactFX.gain"),
                ('\t\t_smoke.set_shader_parameter(&"age",age)',
                 '\t\t# Keep the plume but sample the unlit smoke when flashes are disabled.\n'
                 '\t\t_smoke.set_shader_parameter(&"age",lerpf(maxf(age,0.82),age,$ImpactFX.gain))'),
                ("chip.visible = age < 0.91 and pos.y > 0.0",
                 "chip.visible = age < 0.91 and pos.y > 0.0 and $ImpactFX.gain > 0.0 and (t < HELMET or $ImpactFX.detail)"),
            ):
                demand(text.count(new) == 1, "Unrecognised strike projection")
                text = text.replace(new, old)
        return controls + constants + significant(text, ("hold", "footsteps", "sample", "_line", "_barrage"))
    demand(name == ORDERS, f"No reviewed trigger analysis {name}")
    return controls + significant(text, ("_sample_timeline", "_begin_beat", "_pause_cues",
                                         "_stop_cues", "_process", "_direct_scene"))


def changes(name: str, old: bytes, now: bytes) -> dict:
    diff = list(difflib.unified_diff(old.decode().splitlines(), now.decode().splitlines(), n=0))
    projected = triggers(name, old)
    actual = triggers(name, now)
    demand(projected == actual, f"Changed audio triggers or routes {name}")
    return {"review": REVIEWED[name], "patch_sha256": digest("\n".join(diff).encode()),
            "removed": sum(s.startswith("-") for s in diff[2:]),
            "added": sum(s.startswith("+") for s in diff[2:]),
            "audio_projection_sha256": digest("\n".join(actual).encode())}


def picture(root: Path, report: dict) -> str:
    revisions = [rev for rev in (MARCH, STRIKE)
                 if all(stored(rev, path) == local(root, path) for path in REVIEWED)]
    demand(len(revisions) == 1, "Unreviewed picture or trigger edits. Review the complete revision first.")
    rev, = revisions
    report["reviewed_revision"] = rev
    names = subprocess.check_output(["git", "ls-tree", "-r", "--name-only", rev, "--",
                                     "game/induction/cg"], cwd=OWNER, text=True).splitlines()
    deps = [name for name in names if name.endswith((".gd", ".tscn")) and not name.endswith("/forge.gd")]
    if rev == STRIKE:
        effects = subprocess.check_output(["git", "ls-tree", "-r", "--name-only", rev, "--",
                                           "effects/cg_shore"], cwd=OWNER, text=True).splitlines()
        deps.extend(name for name in effects if not name.endswith(".uid"))
        report["strike"] = ("IK runs from 122 ms before to 96 ms after HIT 11.910 s. "
                            "The ImpactFX instance adds rendered light, steam, splash, tracers and chips. "
                            "The camera scratch calls Front.HIT. All audio branches and triggers match.")
    report["reviewed_picture_dependencies"] = {}
    for name in deps:
        data = local(root, name)
        demand(stored(rev, name) == data and
               not re.search(rb"AudioStream|AudioServer|\.(wav|ogg|mp3)|\.play\(", data),
               f"New or changed media path in {name}")
        report["reviewed_picture_dependencies"][name] = digest(data)
    pose = local(root, "game/induction/cg/knock_study.gd")
    demand(b"const FIRST := 53.680" in pose and b"const SECOND := 54.690" in pose, "Pose timing")
    return rev


def edition(root: Path, name: str) -> Path:
    return root/BASE/SHOTS[name][0]/name/"v001"


def baseline(root: Path, manual: Path, report: dict) -> None:
    report["original_tools_sha256"] = {}
    for tool in TOOLS:
        path = f"tools/cg_sound/{tool}.py"
        data = local(root, path)
        demand(stored(TRACKS, path) == data, f"Original checker changed {path}")
        report["original_tools_sha256"][tool] = digest(data)
    strict = subprocess.run([sys.executable, "-B", "tools/cg_sound/check_tracks.py",
                             "--manual", str(manual)], text=True, capture_output=True, cwd=root)
    report["original_check_tracks"] = {"exit": strict.returncode, "stdout": strict.stdout.strip(),
                                      "last_error": strict.stderr.strip().splitlines()[-1] if strict.stderr else ""}
    unreviewed = []
    report["snapshots"] = {}
    for name, (_, length, wavs, inputs, outputs, revision) in SHOTS.items():
        folder = edition(root, name)
        stamp = local(folder, "review/audio/local_print.json")
        demand(stamp == stored(TRACKS, folder.relative_to(root)/"review/audio/local_print.json"),
               f"Archived receipt changed {name}")
        record = json.loads(stamp)
        asset, = record["assets"].values()
        files = record["delivery_sha256"]
        demand(len(files) == outputs and asset["sha256"] == files["master/stems/mix.wav"]
               and asset["final_path"] == str(folder.relative_to(root)/"master/stems/mix.wav"),
               f"Archived mix path {name}")
        observed = {}
        for rel, expected in files.items():
            raw = local(folder, rel)
            demand(digest(raw) == expected, f"Delivery changed {name}/{rel}")
            if rel.endswith(".wav"):
                with wave.open(str(folder/rel), "rb") as stream:
                    demand(stream.getparams()[:4] == (2, 3, 48000, length), f"Header {rel}")
                observed[rel] = expected
            elif rel.endswith((".json", ".csv", ".srt")):
                demand(all(item not in raw for item in (b"/Users/", b"/private/tmp/", b"tmp/wt/")),
                       f"Nonportable receipt {rel}")
        demand(len(observed) == wavs, f"Track count {name}")
        snapshot = json.loads(local(folder, "source/audio/inputs.json"))
        tables = snapshot.get("manual_shots_sha256", snapshot.get("tables"))
        for table, expected in tables.items():
            demand(digest(local(manual/"shots", table)) == expected, f"Manual table changed {table}")
        sources = snapshot.get("project_files_sha256", snapshot.get("inputs"))
        demand(len(sources) == inputs, f"Input count {name}")
        review = {"frozen_receipt_sha256": digest(stamp), "files": len(files),
                  "verified_audio_sha256": observed, "reference": revision,
                  "inputs": len(sources), "different": {}, "identical": {}}
        report["snapshots"][name] = review
        for rel, expected in sorted(sources.items()):
            current = digest(local(root, rel)) if (root/rel).is_file() else None
            if current == expected:
                review["identical"][rel] = current
            else:
                review["different"][rel] = {"expected": expected, "observed": current}
                if rel not in REVIEWED or current is None:
                    unreviewed.append(f"{name}/{rel}")
    demand(not unreviewed, f"Unreviewed source changes {unreviewed}")
    rev = picture(root, report)
    for name, review in report["snapshots"].items():
        for rel, row in review["different"].items():
            old = stored(review["reference"], rel)
            demand(digest(old) == row["expected"] and digest(stored(rev, rel)) == row["observed"],
                   f"Unreviewed revision pair {name}/{rel}")
            row.update(changes(rel, old, local(root, rel)))
        demand(len(review["different"]) == {"Prologue": 3 if rev == STRIKE else 2, "P15": 3, "E11": 0}[name],
               f"Recheck every changed input for {name}")
    demand(strict.returncode == 1 and report["original_check_tracks"]["last_error"] ==
           "ValueError: Changed project source " + SCENE, "Inspect original check result")

def analyse_cli(args: argparse.Namespace, folder: Path) -> None:
    target = folder/"master/stems/mix.wav"
    result = subprocess.run([sys.executable, "-B", str(args.audio_cli), "analyze", str(target)],
                            text=True, capture_output=True)
    probe = json.loads(result.stdout)
    receipt, = json.loads(local(folder, "review/audio/local_print.json"))["assets"].values()
    demand(result.returncode == 0 and probe["ok"] and probe["sha256"] == receipt["sha256"]
           and probe["analysis"] == receipt["objective_check"]["audio_cli_mono_check"],
           f"Changed mono analysis {target.name}")


def rerender(args: argparse.Namespace, report: dict) -> None:
    # Resolve the signed checker modules at the project being compared. The old reader and
    # print implementations run unchanged. They cannot write without an explicit print request.
    root = args.project
    sys.path.insert(0, str(root/"tools/cg_sound"))
    import audit
    import check_tracks
    import event_zero
    import mix
    import prologue
    import score_map
    from turnover import Package
    demand(audit.ROOT == root and not args.write, "Checker root or mode")
    check_tracks.validate(check_tracks.EASTGATE, args.manual, 91200, 2)
    gate = subprocess.run([sys.executable, "-B", "tools/cg_sound/eastgate.py",
                           "--manual", str(args.manual), "--audio-cli", str(args.audio_cli)],
                          text=True, capture_output=True, cwd=root)
    demand(gate.returncode == 0 and "E11_SOUND" in gate.stdout and "failures=0" in gate.stdout,
           "E11 independent render failed " + gate.stderr[-350:])
    report["eastgate"] = gate.stdout.strip()
    mix.main(check_only=True)
    p15 = Package(args, "SC00", "P15", 147)
    analyse_cli(args, p15.root)
    report["p15_technical"] = {name: p15.check_manual(name) for name in
                               ("master/stems/mix.wav", "review/audio/mix_bypass.wav")}
    clip = check_tracks.clip
    demand(clip(check_tracks.EASTGATE, "mix", 0, 91200) == clip(p15.root, "knocks", 120000, 91200)
           == clip(check_tracks.PROLOGUE, "knocks", 2572800, 91200), "Different answer samples")
    report["matched_knock_samples_per_channel"] = 91200
    print("RECONFORM_P15_E11 tracks=10 matched_knock_samples_per_channel=91200 failures=0", flush=True)
    pkg = Package(args, "SC00", "Prologue", prologue.FRAMES)
    archive = event_zero.sources(pkg)
    pkg.inputs[score_map.FONT.relative_to(root).as_posix()] = audit.sha(score_map.FONT)
    lines = event_zero.dialogue(pkg)
    observed = report["snapshots"]["Prologue"]
    current = observed["identical"] | {path: row["observed"] for path, row in observed["different"].items()}
    demand(pkg.inputs == current, "Changed set of resolved prologue inputs")
    srt, reading = event_zero.captions(lines)
    pkg.put(pkg.sub, srt)
    pkg.document("source/audio/archive.json", archive)
    pkg.csv("review/audio/caption_timing.csv", reading)
    parts, events, timings, settings = prologue.build(lines)
    proof = prologue.signal_proof(parts, events, timings)
    pkg.csv("source/audio/events.csv", sorted(events, key=lambda r: r["sample_in"]))
    pkg.csv("review/audio/bed_activity.csv", prologue.bed_activity())
    pkg.csv("review/audio/line_timing.csv", timings)
    recipe = json.loads(local(pkg.root, "source/audio/mix.json"))
    demand(settings == recipe["dialogue"] and list(prologue.SUM) == recipe["sum_once"],
           "Recheck dialogue timing or stem selection")
    routes = {"as_supplied": "source/audio/dialogue_as_supplied_48k.wav",
              "mix_bypass": "review/audio/mix_bypass.wav"}
    for name, block in parts.items():
        pkg.wav(routes.get(name, f"master/stems/{name}.wav"), block)
        print(f"RECONFORM_PCM {name} frames={len(block)} max_error_lsb=0", flush=True)
    reference = json.loads(local(pkg.root, "review/audio/signals.json"))
    demand(len(pkg.measurements) == 17 and pkg.measurements == reference["tracks"]
           and all(reference[k] == v for k, v in proof.items()), "Different signal analysis")
    mixfile = "master/stems/mix.wav"
    bypass = "review/audio/mix_bypass.wav"
    level = pkg.measurements[mixfile]["meter"]
    demand(abs(level["lufs"] - pkg.measurements[bypass]["meter"]["lufs"]) <= .1, "A/B levels")
    pkg.put("review/audio/waveform.png", score_map.graphic(parts, timings, level))
    analyse_cli(args, pkg.root)
    report["prologue_technical"] = {name: pkg.check_manual(name) for name in (mixfile, bypass)}
    receipt, = json.loads(local(pkg.root, "review/audio/local_print.json"))["assets"].values()
    demand(receipt["objective_check"]["audio_srt"] == report["prologue_technical"]
           and receipt["objective_check"]["manual_qc_sha256"] == audit.sha(pkg.qc_file), "Changed QC result")
    report["rendered"] = {"verified_stereo_24bit_tracks": len(pkg.measurements),
                          "samples_per_channel_each": pkg.length, "maximum_integer_error": 0,
                          "dialogue_files": len(lines), "events": len(events),
                          "trigger_csv_sha256": pkg.hashes["source/audio/events.csv"],
                          "caption_sha256": pkg.hashes[pkg.sub], "mix_sha256": pkg.hashes[mixfile],
                          "trigger_players": {player: sum(e["player"] == player for e in events)
                                              for player in sorted({e["player"] for e in events})}}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=OWNER)
    parser.add_argument("--manual", type=Path, required=True)
    parser.add_argument("--audio-cli", type=Path, required=True)
    parser.add_argument("--record", help="Create one new named JSON in the owner's CG-FOLEY folder")
    args = parser.parse_args()
    args.write = False
    args.project, args.manual, args.audio_cli = (p.resolve() for p in
                                                (args.project, args.manual, args.audio_cli))
    destination = None
    if args.record:
        demand(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{1,48}", args.record), "Use a short record name")
        destination = EVIDENCE/f"{args.record}.json"
        demand(not destination.exists(), "Preserve prior comparison records")
    report = {"status": "incomplete", "scope": "Private offline sound only. No runtime or picture approval.",
              "head_at_start": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=args.project,
                                                       text=True).strip(),
              "checker_sha256": digest(Path(__file__).read_bytes())}
    try:
        baseline(args.project, args.manual, report)
        print("RECONFORM_ORIGINAL", report["original_check_tracks"], flush=True)
        rerender(args, report)
        # A concurrent integration may advance HEAD. Recheck every working byte relevant to this result.
        after = {}
        baseline(args.project, args.manual, after)
        demand(all(report[k] == value for k, value in after.items()), "Inputs changed during comparison")
        report["status"] = "audited soundtrack unchanged"
        print("CG_RECONFORM prologue=17 p15=8 e11=2 max_error_lsb=0 original_check_tracks=failed "
              "sound_differences=0", flush=True)
    except Exception as error:
        report["status"] = "requires review"
        report["error"] = str(error).replace(str(args.project), "<project>").replace(str(OWNER), "<tool>")
        raise
    finally:
        if destination:
            destination.parent.mkdir(parents=True, exist_ok=True)
            payload = json.dumps(report, indent=2, ensure_ascii=False, allow_nan=False) + "\n"
            demand(not any(x in payload for x in ("/Users/", "/private/tmp/", "tmp/wt/")),
                   "Do not save local absolute paths")
            with destination.open("x", encoding="utf-8") as stream:
                stream.write(payload)


if __name__ == "__main__":
    main()

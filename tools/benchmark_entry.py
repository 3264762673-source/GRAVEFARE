"""Alternate the same rendered, touch-driven chapter-one route in two imported projects.

Run the harness from the updated checkout. Keep the two projects immutable.
Each pair gets a fresh, private Godot profile and then a second process using
that profile. This never purges system shader caches or uses player accounts.
Resume requires the same sources, probe, engine, pair count, tier and endpoints.
Failed or incomplete samples are preserved. They have to be diagnosed before
starting a new experiment, never silently replaced with a better result.
"""
import argparse
import csv
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import statistics
import subprocess
import tempfile
import time

import check_client_dependencies as gate


PROBE = Path(__file__).resolve().parents[1] / "tests/seven/startup_comparison.gd"
RESULT = re.compile(r"^STARTUP_COMPARISON_RESULT checks=(\d+) failures=0\s*$", re.M)
WARMUP = "CAMPAIGN_WARMUP_RESULT "
SURFACES = re.compile(
    r"^FIELD_WARM chapter=(?P<chapter>\d+) materials=(?P<materials>\d+) draws=(?P<draws>\d+) "
    r"canvas=(?P<canvas>\d+) sky=(?P<sky>\d+) resident=(?P<resident>\d+) unsupported=(?P<unsupported>\d+)$", re.M)
HANDOFF = re.compile(
    r"^FIELD_LOAD chapter=(?P<chapter>\d+) mount_ms=(?P<mount>\d+) prepare_ms=(?P<prepare>\d+) "
    r"reveal_ms=(?P<reveal>\d+) total_ms=(?P<total>\d+)$", re.M)
ERROR = re.compile(r"^\s*(?:(?:SHADER |SCRIPT )?ERROR:|STARTUP_CHECK_FAILED)", re.M)
METRICS = (
    "first_content", "menu_draw", "tap_accepted", "chapter_to_control", "control", "moved",
    "first_enemy", "fire_to_draw", "blast_to_draw", "shot_frame", "blast_frame", "worst_frame",
)
GATES = {"fresh": ("tap_accepted", "chapter_to_control", "fire_to_draw", "blast_to_draw"),
         "repeat": ("tap_accepted", "chapter_to_control", "fire_to_draw", "blast_to_draw")}


def watch_list(project):
    paths = set(gate.AUTHORITY)
    paths.update(name for name in gate._files(project) if name.endswith(".gd") and gate._authority(name))
    paths.update(p.relative_to(project).as_posix() for p in
                 (project / "addons/gamewave_sdk/platform/server").rglob("*.gd"))
    return sorted("res://" + p for p in paths)


def timing(numbers):
    """Nearest-rank P95, using paired runs as the observations."""
    values = sorted(numbers)
    return {"count": len(values), "median": round(statistics.median(values), 3),
            "p95": values[math.ceil(len(values) * 0.95) - 1], "max": values[-1]}


def save_json(file, data):
    file.write_text(json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")


def pack_id(pack):
    if pack is None:
        return None
    require(pack.is_file() and pack.stat().st_size > 0, "expected a nonempty client PCK")
    digest = hashlib.sha256()
    with pack.open("rb") as stream:
        for block in iter(lambda: stream.read(2**20), b""):
            digest.update(block)
    return digest.hexdigest()


def source_id(project):
    digest = hashlib.sha256()
    files = [project / "project.godot", project / "gamewave.lock.json"]
    for folder in ("game", "client", "scenes", "localization", "effects", "audio", "tuning"):
        files.extend(sorted(p for p in (project / folder).rglob("*")
                            if p.suffix in (".gd", ".tscn", ".json", ".gdshader", ".tres")))
    for file in files:
        digest.update(file.relative_to(project).as_posix().encode())
        digest.update(file.read_bytes())
    return digest.hexdigest()


def require(valid, message):
    if not valid:
        raise ValueError(message)


def mobile_warmup(log, summaries):
    """The SDK owns the station. The chapter draws the real surfaces, including the HUD and sky."""
    require([s["stage"] for s in summaries] == ["station"], "missing or duplicate station or chapter pass")
    draws, handoffs = list(SURFACES.finditer(log)), list(HANDOFF.finditer(log))
    require(len(draws) == len(handoffs) == 1, "missing or duplicate covered draw or reveal")
    require(log.index(WARMUP) < draws[0].start() < handoffs[0].start(), "wrong warmup order")
    surface, cover = [{k: int(v) for k, v in entry.groupdict().items()}
                      for entry in (draws[0], handoffs[0])]
    require(surface["chapter"] == cover["chapter"] == 1 and not surface["unsupported"],
            "wrong chapter or unsupported shader mode")
    require(all(surface[k] > 0 for k in ("materials", "draws", "canvas", "sky", "resident")),
            "missing visible draw class")
    require(cover["prepare"] > 0 and cover["total"] == cover["mount"] + cover["prepare"] + cover["reveal"],
            "invalid chapter handoff times")
    return {"chapter_surfaces": surface, "cover_ms": cover}


def read_result(out, code, wall, context, watched):
    log = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", (out / "process.log").read_text(errors="replace"))
    markers = RESULT.findall(log)
    require(code == 0 and len(markers) == 1 and not ERROR.search(log), "engine or result marker")
    result = json.loads((out / "result.json").read_text())
    d = result["data"]
    require(result["ok"] is True and not d["failures"] and int(markers[0]) == d["passes"], "checks")
    require(watched > 0 and d["watched_scripts"] == watched, "watch list mismatch")
    require(d["route"] == "skip" and d["weapon"] == "bolter" and d["first_enemy_kind"] == "xeno",
            "route, weapon or opponent changed")
    require(d["android_route"] and d["viewport"] == "(1280, 720)" and d["max_fps"] == 30
            and d["audio_driver"] == "Dummy" and d["tier"] == context["tier"], "route or settings mismatch")
    require(d["first_content"] == "loading_curtain" and d["enemy_in_frustum"] is True, "render markers")
    require(d["muzzle"]["visible_on_shot_draw"] and d["muzzle"]["serial_delta"] == 1
            and d["explosion"]["damage"] > 0, "presentation or combat feedback")
    summaries = [json.loads(s[len(WARMUP):]) for s in log.splitlines() if s.startswith(WARMUP)]
    save_json(out / "warmup.json", summaries)
    if context["version"] == "after":
        require(not d["cache_first_hit"], "server dependency reached during play")
        save_json(out / "chapter.json", mobile_warmup(log, summaries))
        for s in summaries:
            require(s["rendering_method"] == d["rendering_method"] and not s["skipped_headless"],
                    "unexpected warmup backend")
            require(not s["timed_out"] and not s["cancelled"] and not s["session_started"]
                    and s["must_warm_completed"] == s["must_warm_total"] > 0, "warmup incomplete")
    engine = d["engine_ms"]
    durations = d["durations_ms"]
    row = {**context, "checks": d["passes"], "process_wall_ms": wall, "backend": d["rendering_method"],
           "server_cached": len(d["cache_first_hit"]), "plan_hits": sum(s["plan_cache_hit"] for s in summaries),
           "plan_count": len(summaries), "adaptive_stages": sum(s["warm_cache_hit"] for s in summaries),
           "batches": sum(s["must_warm_batches"] for s in summaries),
           "focus_losses": sum(t.startswith("out@") for t in d["focus_changes"]),
           "movement_m": d["moved_m"], "enemy": d["first_enemy_kind"], "weapon": d["weapon"],
           "blast_damage": d["explosion"]["damage"], "worst_frame": max(d["frame_gaps_ms"])}
    for key in ("shot", "blast"):
        row[key + "_frame"] = d["frame_windows"][key + "_draw"]["trigger_frame_ms"]
    row.update({key: engine[key] if key in engine else durations[key] for key in METRICS if key not in row})
    require(all(math.isfinite(row[k]) and row[k] > 0 for k in METRICS), "invalid duration")
    require(row["first_content"] <= row["menu_draw"] <= row["tap_accepted"] <= row["control"] <= row["moved"],
            "non-monotonic milestones")
    return row


def sample(args, version, pair, cache, watched):
    key = f"{pair:03}-{version}"
    profile = args.out / "profiles" / key
    out = args.out / "runs" / (key + "-" + cache)
    context = {"pair": pair, "version": version, "cache": cache, "tier": args.tier}
    saved = out / "sample.json"
    if args.resume and out.exists():
        require(saved.is_file() and profile.is_dir(), "incomplete sample, retain it and investigate " + str(out))
        row = json.loads(saved.read_text())
        require(row == read_result(out, 0, row["process_wall_ms"], context, len(watched)),
                "receipt changed " + str(out))
        print("ENTRY_SAMPLE_VERIFIED", out.name, flush=True)
        return row
    if cache == "fresh":
        profile.mkdir(parents=True)
    else:
        require(profile.is_dir(), "missing repeat profile")
    out.mkdir(parents=True)
    environment = os.environ.copy()
    for var in ("HOME", "G2_GODOT_HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        environment[var] = str(profile)
    environment.update(CHECK_OUT=str(out), GRAVEFARE_AUDIT_PATHS=str(args.out / "watched.txt"))
    project = getattr(args, version)
    pack = getattr(args, version + "_pack")
    command = ["--resolution", "1280x720", "--disable-vsync",
               "--max-fps", "30", "--audio-driver", "Dummy", "--script", str(PROBE), "--",
               "android_audio_test", "android_loading_test", "tier=" + args.tier]
    if version == "after":
        command.append("strict_entry")
    with tempfile.TemporaryDirectory(prefix="entry-runtime-", dir=out) as folder:
        runtime = project
        if pack is not None:
            # The sample cannot accidentally load a script or importer cache
            # from the authoring project. Only the host WebRTC library is local.
            runtime = Path(folder)
            extension = project / "addons/webrtc_native"
            if extension.is_dir():
                shutil.copytree(extension, runtime / "addons/webrtc_native")
            command = ["--main-pack", str(pack)] + command
        command = [str(args.godot), "--path", str(runtime)] + command
        stamp = time.monotonic()
        with (out / "process.log").open("wb") as stream:
            completion = subprocess.run(command, env=environment, cwd=runtime, stdout=stream,
                                        stderr=subprocess.STDOUT, timeout=170)
        wall = round((time.monotonic() - stamp) * 1000, 3)
    row = read_result(out, completion.returncode, wall, context, len(watched))
    save_json(out / "sample.json", row)
    print("ENTRY_SAMPLE", out.name, *(round(row[k]) for k in
          ("first_content", "tap_accepted", "chapter_to_control", "moved", "worst_frame")), flush=True)
    return row


def compare(rows):
    result = {}
    for state in ("fresh", "repeat"):
        result[state] = {}
        for name in METRICS:
            group = {version: timing([r[name] for r in rows if r["cache"] == state and r["version"] == version])
                     for version in ("before", "after")}
            for stat in ("median", "p95"):
                group[stat + "_delta_percent"] = round(100 * (
                    group["after"][stat] / group["before"][stat] - 1.0), 3)
            if name in GATES[state]:
                group["within_target"] = (group["median_delta_percent"] <= -10.0
                    if state == "fresh" and name == "tap_accepted" else group["p95_delta_percent"] <= 5.0)
            result[state][name] = group
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("before", "after", "godot", "out"):
        parser.add_argument("--" + option, type=Path, required=True)
    for version in ("before", "after"):
        parser.add_argument("--" + version + "-pack", type=Path,
                            help="Compare two exported clients using isolated pack-only runtimes")
    parser.add_argument("--pairs", type=int, default=20)
    parser.add_argument("--resume", action="store_true",
                        help="Continue only at complete sample boundaries, after verifying old receipts")
    parser.add_argument("--tier", choices=("low", "medium", "high"), default="medium")
    args = parser.parse_args()
    for option in ("before", "after", "out"):
        setattr(args, option, getattr(args, option).resolve())
    args.godot = args.godot.absolute()
    require(args.pairs > 0 and args.before != args.after, "provide distinct projects and positive pair count")
    projects = [args.before, args.after]
    require(bool(args.before_pack) == bool(args.after_pack), "use two packs or two source projects")
    if args.before_pack:
        args.before_pack, args.after_pack = args.before_pack.resolve(), args.after_pack.resolve()
        require(args.before_pack != args.after_pack, "use distinct PCKs")
    packs = [args.before_pack, args.after_pack]
    for project in projects:
        if args.before_pack is None:
            require((project / ".godot/global_script_class_cache.cfg").is_file(), "import both projects first")
        require(not args.out.is_relative_to(project) or args.out.is_relative_to(project / "tmp"),
                "put results outside the project or under tmp/")
    watched = sorted(set().union(*(watch_list(p) for p in projects)))
    watch_text = "\n".join(watched) + "\n"
    manifest = {"engine": subprocess.check_output([str(args.godot), "--version"], text=True).strip(),
                "source_ids": [source_id(p) for p in projects],
                "probe": hashlib.sha256(PROBE.read_bytes()).hexdigest(),
                "pairs": args.pairs, "tier": args.tier, "watch_count": len(watched)}
    manifest["mode"] = "pack" if args.before_pack else "source"
    manifest["pack_sha256"] = [pack_id(p) for p in packs]
    manifest["harness"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    if args.resume:
        require(json.loads((args.out / "manifest.json").read_text()) == manifest, "different experiment")
        require((args.out / "watched.txt").read_text() == watch_text, "different authority list")
    else:
        args.out.mkdir(parents=True)
        save_json(args.out / "manifest.json", manifest)
        (args.out / "watched.txt").write_text(watch_text)
    rows = []
    target = args.out / "samples.csv"
    partial = target.with_suffix(".partial.csv")
    with partial.open("w", newline="", encoding="utf-8") as stream:
        for pair in range(1, args.pairs + 1):
            for version in (("before", "after") if pair % 2 else ("after", "before")):
                for cache in ("fresh", "repeat"):
                    row = sample(args, version, pair, cache, watched)
                    if not rows:
                        writer = csv.DictWriter(stream, fieldnames=list(row))
                        writer.writeheader()
                    writer.writerow(row)
                    stream.flush()
                    rows.append(row)
            save_json(args.out / "summary.json", compare(rows))
    require(len({r["backend"] for r in rows}) == 1, "mixed rendering backends")
    require(manifest["source_ids"] == [source_id(p) for p in projects] and
            manifest["probe"] == hashlib.sha256(PROBE.read_bytes()).hexdigest(), "source changed during comparison")
    require(manifest["pack_sha256"] == [pack_id(p) for p in packs], "pack changed during comparison")
    partial.replace(target)
    print("ENTRY_COMPARISON_COMPLETE", len(rows), flush=True)


if __name__ == "__main__":
    main()

"""Measure a rendered field rehearsal with no capture, image readback or fixed clock.

Environmental readings describe the host, including other workloads. A GPU timer
that only returns zero is reported as unavailable. It is never inferred from CPU
time or intervals between presents.
"""
from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import platform
import re
import subprocess
import time

if __package__:
    from . import seven_ride
else:
    import seven_ride

ROOT = Path(__file__).resolve().parents[2]
PROFILES = ("full", "lighting", "sheet", "finish", "surface")
PRESSURE = ("nominal", "fair", "serious", "critical")


def revision():
    return subprocess.check_output(
        ["git", "rev-parse", "HEAD"], text=True, cwd=ROOT
    ).strip()


def stamp():
    return datetime.now(timezone.utc).isoformat()


def sample(pid, start):
    state = None
    rss = None
    if platform.system() == "Darwin":
        # ProcessInfo exposes a pressure category, never an absolute temperature.
        try:
            result = subprocess.check_output(
                ["/usr/bin/osascript", "-l", "JavaScript", "-e",
                 'ObjC.import("Foundation"); Number($.NSProcessInfo.processInfo.thermalState)'],
                timeout=3, text=True, stderr=subprocess.DEVNULL
            )
            index = int(result.strip())
            state = PRESSURE[index] if 0 <= index < len(PRESSURE) else None
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    if platform.system() in ("Darwin", "Linux"):
        try:
            raw = subprocess.check_output(
                ["ps", "-p", str(pid), "-o", "rss="], text=True, timeout=3
            )
            rss = round(int(raw.strip()) / 1024, 2)
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    return dict(s=round(time.monotonic() - start, 2), pressure=state, rss_mib=rss)


def save(path, values):
    path.write_text(json.dumps(values, ensure_ascii=False, indent=2) + "\n")


def read_records(path):
    return [json.loads(s) for s in path.read_text().splitlines() if s.strip()]


def cue_detail(gaps, cpu, start, fps):
    """Inspect 300 ms worth of target frames, even when a single stall exceeds it.

    Viewport times arrive asynchronously. Keep their offsets independent
    of the gaps. The index of a counter read is not a frame assignment.
    """
    if len(gaps) != len(cpu) or not 0 <= start < len(gaps) or fps <= 0:
        raise ValueError("Invalid frame window")
    width = (fps * 3 + 9) // 10
    end = min(len(gaps), start + width)
    indices = range(start, end)

    def top(values):
        return [
            {"offset": i - start, "ms": values[i]}
            for i in sorted(indices, key=values.__getitem__, reverse=True)[:2]
            if values[i] > 0
        ]

    return {
        "samples": len(indices),
        "target_samples": width,
        "elapsed_ms": round(sum(gaps[start:end]), 3),
        "draw_peaks": top(gaps),
        "viewport_cpu_readings": top(cpu),
    }


def draw_coverage(rounds, counters):
    """Reject partial draws, including a tail without another frame_post_draw."""
    if len(counters) != len(rounds) or not rounds:
        raise ValueError("Viewport samples and rehearsal log have different lengths")
    records = []
    for i, (take, display) in enumerate(zip(rounds, counters), 1):
        marks = display["markers"]
        count = len(take["gaps"])
        required = ["burst", "sweep", "preview", "dial", "fracture", "pulse", "heavy"]
        if "surface_samples" in display or "retap" in marks:
            required.append("retap")
            surfaces = display.get("surface_samples")
            if not isinstance(surfaces, list):
                raise ValueError(f"Take {i} lacks a surface record")
            if bool(surfaces) != ("surface" in marks) or (
                surfaces and surfaces[0]["sample"] != marks["surface"]
            ):
                raise ValueError(f"Take {i} has a mismatched first surface marker")
            previous = 0
            for event in surfaces:
                start = event["sample"]
                distance = event["distance_m"]
                if not (previous <= start < count and math.isfinite(distance) and distance >= 0):
                    raise ValueError(f"Take {i} has an invalid surface sample")
                previous = start
        for name in required:
            if name not in marks or not 0 <= marks[name] <= count - 3:
                raise ValueError(f"Take {i} has fewer than three frames after {name}")
        if "coverage" not in display:
            continue  # Older traces lack independent process tick counts.
        entry = display["coverage"]
        draws, steps = entry["draws"], entry["updates"]
        if entry["round"] != i or draws != count + 1 or steps < 1:
            raise ValueError(f"Take {i} has mismatched draw counters")
        if draws < 0.9 * steps:
            raise ValueError(f"Take {i} drew {draws}/{steps} updates")
        records.append(entry)
    if not records:
        return None
    if len(records) != len(rounds):
        raise ValueError("Partial draw coverage records")
    return {
        "draws": sum(r["draws"] for r in records),
        "updates": sum(r["updates"] for r in records),
        "min_fraction": min(r["draws"] / r["updates"] for r in records),
        "longest_gap_updates": max(r["max_gap"] for r in records),
    }


def rehearsal_windows(rounds, counters, fps):
    """Count sampled play separately from wall time spent resetting actors.

    Use complete rounds after the first one to compare resource counts at
    the same point in the script. A preceding marker only identifies context.
    """
    if fps <= 0 or not rounds or len(rounds) != len(counters):
        raise ValueError("Incomplete rehearsal")
    duration = 0.0
    peaks = []
    for take, display in zip(rounds, counters):
        gaps = take["gaps"]
        if not gaps or any(not math.isfinite(t) or t <= 0 for t in gaps):
            raise ValueError("Invalid draw interval")
        duration += math.fsum(gaps)
        peak = max(range(len(gaps)), key=gaps.__getitem__)
        markers = display["markers"]
        at = max((i for i in markers.values() if 0 <= i <= peak), default=None)
        peaks.append({
            "round": take["index"], "gap_ms": gaps[peak], "sample": peak,
            "prior_markers": sorted(k for k, i in markers.items() if i == at),
            "offset": peak - at if at is not None else None,
        })

    def group(rows):
        gaps = [ms for row in rows for ms in row["gaps"]]
        return {
            "rounds": [rows[0]["index"], rows[-1]["index"]],
            "wall_ms": seven_ride.stats(gaps),
            "over_two_periods": sum(ms * fps > 2000 for ms in gaps),
            "static_mib": seven_ride.stats(row["memory"] / 1048576 for row in rows),
            "nodes": seven_ride.stats(row["nodes"] for row in rows),
            "orphans": seven_ride.stats(row["orphans"] for row in rows),
        }

    width = min(10, (len(rounds) - 1) // 2)
    return {
        "active_seconds": round(duration / 1000, 6),
        "at_least_15_active_minutes": duration >= 900000,
        "over_two_periods": sum(x * fps > 2000 for r in rounds for x in r["gaps"]),
        "early": group(rounds[1:1 + width]) if width else None,
        "late": group(rounds[-width:]) if width else None,
        "worst_rounds": sorted(peaks, key=lambda r: -r["gap_ms"])[:8],
    }


def analyze(folder):
    header, rounds = seven_ride.inspect(folder)
    info = json.loads((folder / "host.json").read_text())
    config = header["profile"]
    counters = read_records(folder / "displays.jsonl")
    host = read_records(folder / "thermal.jsonl")
    coverage = draw_coverage(rounds, counters)
    frames = []
    cues = {}
    details = {}
    for i, (take, display) in enumerate(zip(rounds, counters), 1):
        fields = [display[name] for name in ("elapsed_s", "cpu", "gpu", "calls", "primitives")]
        if display["round"] != i or take["index"] != i or not all(
                len(series) == len(take["gaps"]) for series in fields):
            raise ValueError(f"Counter mismatch in take {i}")
        frames.extend(zip(*fields, take["gaps"]))
        for marker, start in display["markers"].items():
            local = take["gaps"][start:start + 3]
            if local:
                cues.setdefault(marker, []).append(round(max(local), 2))
                if i <= 2 and config.get("limit", 0) > 0:
                    detail = cue_detail(
                        take["gaps"], display["cpu"], start, int(config["limit"])
                    )
                    detail["round"] = i
                    if marker == "surface" and display.get("surface_samples"):
                        detail["distance_m"] = display["surface_samples"][0]["distance_m"]
                    details.setdefault(marker, []).append(detail)
    if not frames or any(a[0] >= b[0] for a, b in zip(frames, frames[1:])):
        raise ValueError("Need strictly increasing frame timestamps")
    if info["profile"] == "full" and sum(x["receivers"] for x in counters) == 0:
        raise ValueError("No contact receiver was exercised")
    begin = frames[0][0]
    last = frames[-1][0]

    def interval(a, b):
        group = [row for row in frames if a <= row[0] <= b]
        logs = [point for point in host if a <= point["s"] <= b]
        data = {}
        for index, field in enumerate(
                ("cpu_ms", "gpu_ms", "draw_calls", "primitives", "draw_interval_ms"), 1):
            values = [r[index] for r in group]
            data[field] = seven_ride.stats(values) if any(v > 0 for v in values) else None
        data["pressure"] = dict(Counter(point["pressure"] or "unavailable" for point in logs))
        data["rss_mib"] = seven_ride.stats(p["rss_mib"] for p in logs if p["rss_mib"] is not None)
        return data

    report = {
        "host": info, "config": config, "seconds": round(last - begin, 2),
        "samples": len(frames), "loops": len(rounds),
        "contact_events": sum(x["receivers"] for x in counters),
        "all": interval(begin, last),
        "coverage": coverage,
        "first_120s": interval(begin, min(last, begin + 120)),
        "last_120s": interval(max(begin, last - 120), last),
        "first_second_peaks_ms": {k: values[:2] for k, values in cues.items()},
        "first_two_cue_windows": details,
        "warm_cue_ms": {k: seven_ride.stats(values[1:]) for k, values in cues.items()},
    }
    if config.get("limit", 0) > 0:
        report["rehearsal"] = rehearsal_windows(rounds, counters, config["limit"])
    save(folder / "measured.json", report)
    seven_ride.report(folder)
    print("SPANWATCH_STEADY_RESULT", folder.name, report["loops"], report["seconds"],
          report["all"]["draw_interval_ms"], report["all"]["pressure"], flush=True)


def launch(args, folder):
    home = folder / "home"
    home.mkdir(parents=True, exist_ok=False)
    width, height = args.size.split("x")
    cwd = ROOT
    source = ["--path", str(ROOT)]
    script = "res://tests/seven/steady.gd"
    details = {}
    if args.pack:
        if __package__:
            from . import greyline_pack_check as packages
        else:
            import greyline_pack_check as packages
        pack = args.pack.resolve(strict=True)
        cwd = folder / "empty"
        cwd.mkdir()
        source = ["--main-pack", str(pack)]
        details = {
            "pack": pack.name, "pack_sha256": packages.digest(pack),
            "runtime_sha256": packages.digest(args.engine),
            "drivers": packages.stage_fixtures(folder, ["steady"]),
        }
        script = str(folder / "drivers" / packages.fixture_path("steady"))
    cmd = [
        str(args.engine.resolve(strict=True)), *source,
        "--resolution", args.size, "--disable-vsync", "--audio-driver", "Dummy",
        "--max-fps", str(args.fps), "--script", script, "--",
        "--language=en", "--v2-seed=54", "width=" + width, "height=" + height,
        f"rounds={args.rounds}", f"seconds={args.seconds}", "tier=" + args.tier,
        "place=" + args.place, "isolate=" + args.profile, "camera=" + args.camera,
        f"flash={args.flash}",
        f"fracture_offset={args.fracture_offset}", f"turn_offset={args.turn_offset}",
    ]
    meta = {
        "start": stamp(), "revision": revision(), "host": platform.platform(),
        "system": platform.mac_ver()[0] or platform.release(), "command": cmd[3:],
        "profile": args.profile, "requested_seconds": args.seconds, **details,
    }
    save(folder / "host.json", meta)
    start = time.monotonic()
    with (folder / "run.log").open("xb") as log, (folder / "thermal.jsonl").open("x") as out:
        process = subprocess.Popen(cmd, cwd=cwd, env={
            **os.environ, "HOME": str(home), "CHECK_OUT": str(folder)
        }, stdout=log, stderr=subprocess.STDOUT)
        try:
            while process.poll() is None:
                print(json.dumps(sample(process.pid, start)), file=out, flush=True)
                try:
                    process.wait(timeout=12)
                except subprocess.TimeoutExpired:
                    if time.monotonic() - start > max(args.seconds, args.rounds * 15) * 1.5 + 160:
                        raise
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=20)
    meta.update(end=stamp(), exit=process.returncode, end_revision=revision())
    save(folder / "host.json", meta)
    if process.returncode:
        raise SystemExit(f"Engine ended with status {process.returncode}. See {folder / 'run.log'}")
    if args.pack:
        if packages.ERROR.search((folder / "run.log").read_text(errors="replace")):
            raise ValueError(f"Pack run has engine diagnostics in {folder / 'run.log'}")
        if packages.digest(pack) != details["pack_sha256"]:
            raise ValueError("Pack changed during rehearsal")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("engine", type=Path)
    parser.add_argument("tag")
    parser.add_argument("--pack", type=Path, help="Measure an exported client from an empty directory")
    parser.add_argument("--seconds", type=int, default=0)
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--size", default="844x390")
    parser.add_argument("--tier", default="low", choices=("low", "medium", "high"))
    parser.add_argument("--place", default="carpet", choices=("carpet", "glass", "relay"))
    parser.add_argument("--fps", type=int, default=30)
    parser.add_argument("--camera", default="on", choices=("on", "off"))
    parser.add_argument("--flash", type=float, default=1)
    parser.add_argument("--profile", default="full", choices=PROFILES)
    parser.add_argument("--fracture-offset", type=int, default=0,
                        help="Move the scripted side hit by −20 to +20 physics ticks")
    parser.add_argument("--turn-offset", type=int, default=0,
                        help="Move the 52 thumb drag packets by −8 to +7 physics ticks")
    parser.add_argument("--read", action="store_true")
    args = parser.parse_args()
    if not re.fullmatch("[A-Za-z0-9_-]+", args.tag):
        parser.error("Use a unique directory name")
    if not re.fullmatch("[1-9][0-9]+x[1-9][0-9]+", args.size):
        parser.error("Width and height required")
    if not (20 <= args.fps <= 144 and 0 <= args.seconds <= 2400 and 1 <= args.rounds <= 240
            and 0 <= args.flash <= 1):
        parser.error("Invalid frame cap, duration, flash level or trial count")
    if not (-20 <= args.fracture_offset <= 20 and -8 <= args.turn_offset <= 7):
        parser.error("Cue would fall outside the test gesture")
    folder = ROOT / "tmp" / "seven" / "steady" / args.tag
    if not args.read:
        launch(args, folder)
    analyze(folder)


if __name__ == "__main__":
    main()

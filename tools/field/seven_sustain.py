"""Audit a full 15-minute Spanwatch rehearsal from its original frame records.

Assign each draw interval to exactly one time window. Its opening marker
provides context. Determining the cause of a delay needs a separate test.
"""

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path

if __package__:
    from . import seven_ride, seven_steady
else:
    import seven_ride
    import seven_steady


def segment_stats(rounds, displays, fps):
    """Partition each round exactly once, including the return from a turn."""
    names = ("in", "burst", "retap", "approach", "sweep", "preview", "release",
             "dial", "follow", "pan", "fracture", "return", "heavy", "last", "out")
    phases = defaultdict(list)
    peaks = defaultdict(list)
    for take, display in zip(rounds, displays, strict=True):
        gaps = take["gaps"]
        marks = display["markers"]
        if any(type(marks.get(key)) is not int or not 0 <= marks[key] <= len(gaps)
               for key in (*names, "pulse")):
            raise ValueError(f"Missing or invalid marker in take {take['index']}")
        if marks["in"] != 0 or marks["out"] != len(gaps):
            raise ValueError(f"Missing endpoints in take {take['index']}")
        if not marks["fracture"] <= marks["pulse"] < marks["return"]:
            raise ValueError(f"Pulse outside the armour break in take {take['index']}")
        for first, last in zip(names, names[1:]):
            run = gaps[marks[first]:marks[last]]
            if not run:
                raise ValueError(f"Invalid {first} interval in take {take['index']}")
            phases[first].extend(run)
            peaks[first].append(max(run))

    result = {}
    for name, samples in phases.items():
        late = sum(ms * fps > 2000 for ms in samples)
        result[name] = {
            "wall_ms": seven_ride.stats(samples),
            "peak_ms_by_take": seven_ride.stats(peaks[name]),
            "over_two_periods": late,
            "per_thousand": round(1000 * late / len(samples), 2),
            "affected_rounds": sum(ms * fps > 2000 for ms in peaks[name]),
        }
    return result


def audit(folder):
    data, rounds = seven_ride.inspect(folder)
    log = (folder / "run.log").read_text()
    marker = f'SPANWATCH_RIDE_RESULT checks={data["passes"]} failures=0'
    if marker not in log.splitlines() or data["failures"] or "WARNING:" in log:
        raise ValueError("No clean completion marker")
    meta = json.loads((folder / "host.json").read_text())
    report = json.loads((folder / "measured.json").read_text())
    if (meta != report["host"] or meta["exit"] != 0 or not meta["revision"]
            or meta["revision"] != meta["end_revision"]):
        raise ValueError("Host record missing or revision changed")
    cfg = data["profile"]
    if (meta["profile"] != "full" or cfg["off"] or cfg != report["config"]
            or cfg["limit"] != data["limit"] or cfg["tier"] != data["tier"]
            or data["before"] or not data["camera"] or not data["limit"]):
        raise ValueError("Expected a full capped run with camera feedback")
    displays = seven_steady.read_records(folder / "displays.jsonl")
    coverage = seven_steady.draw_coverage(rounds, displays)
    if not coverage or coverage != report["coverage"]:
        raise ValueError("Viewport coverage mismatch")
    unfocused = []
    gaps = []
    for i, (row, screen) in enumerate(zip(rounds, displays, strict=True), 1):
        if row["index"] != i or screen["round"] != i:
            raise ValueError("Rounds out of sequence")
        flags = screen["coverage"]
        if not flags["can_draw_at_end"]:
            raise ValueError(f"Viewport unavailable at end of round {i}")
        if not flags["focused_at_end"]:
            unfocused.append(i)
        if flags["updates"] != flags["draws"] or flags["max_gap"] != 1:
            gaps.append(flags)
    fps = data["limit"]
    check = seven_steady.rehearsal_windows(rounds, displays, fps)
    if check != report["rehearsal"] or not check["at_least_15_active_minutes"]:
        raise ValueError("Need at least 900 active seconds excluding resets")
    stats = seven_ride.window(rounds)
    if any(not row["timing"] for row in rounds) or stats["observed"] != stats["inputs"]:
        raise ValueError("Incomplete input to draw traces")
    segments = segment_stats(rounds, displays, fps)
    if (len(rounds) != report["loops"]
            or sum(s["wall_ms"]["n"] for s in segments.values()) != report["samples"]
            or sum(s["over_two_periods"] for s in segments.values()) != check["over_two_periods"]):
        raise ValueError("Segment coverage mismatch")
    if not math.isclose(stats["seconds"], check["active_seconds"], abs_tol=0.006):
        raise ValueError("Active time mismatch")
    return {
        "revision": meta["revision"], "tier": cfg["tier"], "fps": fps,
        "checks": data["passes"], "rounds": len(rounds), "coverage": coverage,
        "unfocused_at_end": unfocused, "coverage_exceptions": gaps,
        "active_s": check["active_seconds"], "over_two_periods": check["over_two_periods"],
        "interval_ms": stats["frame_ms"], "input_ms": stats["times_ms"]["input_to_post_draw"],
        "drift_deg": stats["yaw_drift_deg"], "counts": stats["counts"],
        "segments": segments,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    print(json.dumps(audit(args.folder), indent=2))


if __name__ == "__main__":
    main()

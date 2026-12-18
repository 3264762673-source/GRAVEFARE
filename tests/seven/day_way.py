"""Separate the route ticket, incoming arcs and unchanged rest of a field frame."""
import argparse
import json
import math
from pathlib import Path

import numpy as np

from day_flank import load_frame, measure, read


def point(value):
    return tuple(float(x) for x in value.strip("()").split(","))


def delta(a, b):
    return np.abs(a - b).sum(axis=2) >= 3 * 16


def group(prefix, reference=None):
    paths = {}
    traces = {}
    for key in ("view", "noarc", "bare", "plain"):
        base = reference if reference and key in ("bare", "plain") else prefix
        paths[key] = Path(f"{base}_{key}")
        data = read(paths[key])
        if data["bare"] != (key in ("bare", "plain")) or data["blank"] != (key in ("noarc", "plain")):
            raise ValueError(f"Wrong exposure in {paths[key]}")
        traces[key] = data
    live = traces["view"]
    for key, data in traces.items():
        for field in ("tier", "viewport", "pad", "grip", "buttons", "gap", "limits",
                      "weight", "chapter", "notch", "series", "strikes"):
            if data[field] != live[field]:
                raise ValueError(f"Mismatched {field} in {paths[key]}")
        for row, other in zip(live["routes"], data["routes"], strict=True):
            for name, value in row.items():
                if name == "pos" and reference and key in ("bare", "plain"):
                    continue
                if other[name] != value:
                    raise ValueError(f"Mismatched route {name} in {paths[key]}")
    return live, paths


def sample(prefix, reference=None):
    data, paths = group(prefix, reference)
    cues = measure(paths["noarc"], paths["view"])
    tagged = {(r["name"], r["side"]): r for r in cues}
    w, h = (int(x) for x in point(data["viewport"]))
    width, height = point(data["pad"])
    y, x = np.ogrid[:h, :w]
    x = (x + .5) * width / w
    y = (y + .5) * height / h
    centre = np.hypot(x - width / 2, y - height / 2) <= min(width, height) * .09
    frames = {f["name"]: f for turn in data["series"].values() for f in turn["frames"]}
    if list(frames) != [r["name"] for r in data["routes"]]:
        raise ValueError("Missing ticket draws")
    last_position = {}
    rows = []
    for route in data["routes"]:
        name = route["name"]
        turn = name.rsplit("_", 1)[0]
        at = point(route["pos"])
        if not all(math.isfinite(v) for v in at):
            raise ValueError(f"Missing anchor at {name}")
        frame = frames[name]
        view, ticket, arcs, empty = [
            load_frame(paths[k], name, (w, h)) for k in ("view", "noarc", "bare", "plain")
        ]
        ink = delta(ticket, empty)
        stroke = delta(arcs, empty)
        painted = delta(view, ticket)
        if not ink.any() or ink[centre].any():
            raise ValueError(f"Missing ticket or sight collision at {name}")
        side = next((r for r in (tagged.get((name, s)) for s in ("break", "other"))
                     if r is not None and not r["right"]), None)
        rows.append({
            "name": name,
            "ms": round(frame["age"] * 1000, 1),
            "step": round(math.dist(at, last_position.get(turn, at)), 2),
            "ticket": int(ink.sum()),
            "arc": int(stroke.sum()),
            "overlap": int((ink & stroke).sum()),
            "lost": int((stroke & ~painted).sum()),
            "left_visible": side["visible"] if side else None,
            "left_error": side["error"] if side else None,
        })
        last_position[turn] = at
    result = {
        "draws": len(rows),
        "overlapping_draws": sum(r["overlap"] > 0 for r in rows),
        "overlap_pixels": sum(r["overlap"] for r in rows),
        "obscured_pixels": sum(r["lost"] for r in rows),
        "peak_travel": max(r["step"] for r in rows),
        "minimum_ticket_pixels": min(r["ticket"] for r in rows),
        "peak_left_error": max(r["left_error"] for r in rows
                               if r["left_error"] is not None and r["ms"] <= 170),
    }
    for key in ("rest", "held"):
        if key in data:
            path = data[key]
            if len(path) != 360 or not np.isfinite(path).all():
                raise ValueError("Incomplete angular sweep")
            steps = [math.dist(path[i], path[(i + 1) % 360]) for i in range(360)]
            result[f"{key}_left_step"] = round(max(steps[110:220]), 2)
            result[f"{key}_rear_step"] = round(max(steps[35:110]), 2)
            result[f"{key}_max_step"] = round(max(steps), 2)
            result[f"{key}_max_angle"] = steps.index(max(steps))
    return {"summary": result, "draws": rows}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("--candidate", type=Path)
    parser.add_argument("--check", action="store_true", help="Reject any overlap in the final turn set")
    parser.add_argument("--step-limit", type=float, help="Maximum step between captured ticket centres in canvas units")
    args = parser.parse_args()
    report = {"original": sample(args.original)}
    if args.candidate:
        report["candidate"] = sample(args.candidate, args.original)
    print(json.dumps(report))
    final = report["candidate" if args.candidate else "original"]["summary"]
    if args.check and (final["overlapping_draws"] or final["obscured_pixels"]):
        raise SystemExit("Route ticket covers an incoming arc")
    if args.step_limit is not None and final["peak_travel"] > args.step_limit:
        raise SystemExit(f"Ticket step {final['peak_travel']} exceeds {args.step_limit}")

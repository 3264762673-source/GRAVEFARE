"""Locate late gameplay draws in a validated, current two-chapter route matrix."""

import argparse
import itertools
import math
from pathlib import Path

from day_routes import CAPS, CUTS, INPUTS, ORDERS, STEMS, audit, require


# The original route audit can also read runs made before the rail relight.
# A comparison of the installed cab needs the current input inventory.
COMMON = {
    *INPUTS,
    "game/induction/last_train_story.gd",
    *("game/induction/last_train/" + name for name in (
        "LastTrain.tscn", "Coach.res", "Signal.res", "station.gdshader",
        "last_train.gd", "flood.tres", "escape.tres",
    )),
    "game/seven/director/RailDrama.tscn", "game/seven/director/rail_drama.gd",
    "effects/seven_grade/Grade.tscn", "effects/seven_grade/grade.gd",
    "effects/seven_contact/Shadow.tscn", "effects/seven_contact/shadow.gd",
    "effects/seven_contact/enamel.gdshader",
    "tests/induction/field_foundry_run.gd", "tests/induction/field_run.gd",
    "tests/induction/film_audio.gd", "tools/field/seven_english.json",
}
SPAWN = {"station": (0, 28.5, 43.5), "works": (20, 20.0, 48.0)}


def inspect(d):
    """Return late intervals, using the camera location at the end of each draw."""
    timeline = {r["event"]: r["ms"] for r in d["timeline"]}
    limits = {
        "station": (timeline["entered field_belfry"], timeline["report1"]),
        "works": (timeline["entered field_foundry"], timeline["report2"]),
    }
    late = {key: [] for key in SPAWN}
    previous = -1
    for row in d["over_50_ms"]:
        name = row["chapter"]
        require(name in SPAWN, "unknown chapter")
        step = row["step"]
        group = d["groups"][name + "_play"]
        first, end = limits[name]
        clock = row["elapsed"]
        require(first <= clock <= end and clock > previous, "late draw timestamp")
        previous = clock
        require(step in (d["station"]["orders"] if name == "station" else d["orders"]),
                "late draw outside route")
        require(0 <= row["lamps"] <= group["lights"] and 0 <= row["calls"] <= group["calls"][-1],
                "render counts")
        require(0 <= row["cpu_ms"] <= group["cpu_ms"][-1] and 0 <= row["events"] <= group["events"],
                "sample outside summary")
        wall = row["wall_ms"]
        require(50 < wall <= group["wall_ms"][-1], "late draw outside group")
        raw = row["position"]
        require(raw.startswith("(") and raw.endswith(")"), "missing eye position")
        x, y, z = map(float, raw[1:-1].split(","))
        require(all(math.isfinite(v) for v in (x, y, z)), "invalid eye position")
        opening, sx, sz = SPAWN[name]
        at_spawn = step == opening and math.hypot(x - sx, z - sz) <= 0.5
        late[name].append((wall, at_spawn, step, x, z, row["events"]))

    for name, rows in late.items():
        group = d["groups"][name + "_play"]
        maximum = group["wall_ms"][-1]
        if rows:
            require(max(row[0] for row in rows) == maximum, "missing peak")
        else:
            require(maximum <= 50, "empty late sample")
        # The pilot sorts ascending and indexes floor(n * p) for each quantile.
        n = group["frames"]
        require(n >= len(rows), "more late draws than samples")
        for q, observed in zip((0.5, 0.95, 0.99), group["wall_ms"]):
            require((observed > 50) == (int(n * q) >= n - len(rows)), "late count vs percentile")
    return late


def review(paths):
    inventory = set()
    devices = set()
    checks = frames = 0
    all_rows = []
    for path in paths:
        key, d, pilot = audit(path)
        require(key not in inventory, "duplicate route")
        inventory.add(key)
        devices.add(d["device"])
        names = [s.split("  ", 1)[1] for s in (path / "inputs").read_text().splitlines()]
        require(len(set(names)) == len(names) and COMMON <= set(names), "incomplete input list")
        checks += d["passes"]
        print(path.name, "record" if pilot == STEMS else "clean")
        for name, rows in inspect(d).items():
            group = d["groups"][name + "_play"]
            frames += group["frames"]
            all_rows.extend(rows)
            away = [r for r in rows if not r[1]]
            print(name, group["frames"], "P95", group["wall_ms"][1], "peak", group["wall_ms"][-1],
                  "over50", len(rows), "near_spawn", len(rows) - len(away))
            for wall, _, step, x, z, events in away:
                print(f"  step {step} at ({x:.2f}, {z:.2f}) events {events} wall {wall:.2f}")
    require(len(devices) == 1, "mixed devices")
    require(inventory == set(itertools.product(CAPS, ORDERS, CUTS)), "missing route")
    print("gameplay frames", frames, "over50", len(all_rows), "near_spawn",
          sum(r[1] for r in all_rows), "over100", sum(r[0] > 100 for r in all_rows))
    print(f"DAY_STALL_RESULT routes={len(paths)} checks={checks} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", type=Path, nargs="+")
    review(parser.parse_args().folders)

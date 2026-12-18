"""Audit a rendered field campaign or the eight launch combinations together."""

import argparse
import hashlib
import itertools
import json
import math
import shlex
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CAPS = {"medium": 60, "low": 30}
ORDERS = {"high_low": 21, "low_high": 22}
CUTS = ("watch", "skip")
LEGEND = {
    0: "call flood promise route",
    5: "asking rising winch",
    7: "arrival passenger window",
    9: "listen escape rear",
    12: "count correction terminus",
    20: "dark heat two asks",
    21: "vent down",
    22: "steel above",
    23: "cool stairs welcome",
    24: "returning late here ticket home",
}
PILOT = "res://tests/induction/field_budget_ride.gd"
STEMS = "res://tests/seven/day_dialogue.gd"
GROUPS = (
    "station_title", "station_film", "station_play", "bridge_guard",
    "works_title", "works_film", "works_play", "hatch",
)
INPUTS = (
    "game/induction/FieldBelfry.tscn", "game/induction/orders.gd",
    "game/greyline/hall/Latch.res", "game/greyline/hall/PressureHall.tscn",
    "game/greyline/hall/cast.gdshader", "game/greyline/foundry/FieldFoundry.tscn",
    "game/induction/gallery/PressedEnamel.tres", "game/induction/gallery/PressedIron.tres",
    "tests/induction/field_through.gd", PILOT[6:],
    "game/induction/relics/Votive.tscn", "game/induction/relics/enamel.gdshader",
    *("assets/models/BelfryHoist/" + name + ".obj"
      for name in ("EnamelGuide", "Grip", "Housing", "Plinth", "Shaft")),
    "assets/models/FieldRelics/Meridian.obj", "assets/models/FieldRelics/Votive.obj",
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def trace(order, cuts):
    """Return each observed touch, cut, onset and handoff in order."""
    events = ["tap InductionButton", "entered field_belfry"]
    for index in [*range(13), 20, ORDERS[order], 23, 24]:
        events.append(f"cut {index}")
        lines = LEGEND.get(index, "").split()
        if cuts == "skip":
            # The bell toll delays its first voice until after a quick skip.
            lines = [] if index == 9 else lines[:1]
        events.extend("voice " + line for line in lines)
        if cuts == "skip":
            events.append("tap Skip")
        if index < 12:
            events.append(f"play {index}")
        if index == 5:
            events.append("checkpoint bridge")
        if index == 8:
            events.append("checkpoint relay")
        if index == 12:
            events.extend(["report1", "tap Next", "entered field_foundry"])
    return events + ["report2", "tap Menu", "returned"]


def launch(folder):
    argv = shlex.split((folder / "options").read_text())
    opts = dict(token.split("=", 1) for token in argv if "=" in token)
    tier, order, cuts = (opts[key] for key in ("tier", "order", "cuts"))
    script = argv[argv.index("--script") + 1]
    require(script in (PILOT, STEMS), "unrecognized pilot")
    require(script == PILOT or cuts == "watch", "voice capture needs full scenes")
    require(order in ORDERS and cuts in CUTS and tier in CAPS, "unknown combination")
    expected = (
        f"--path . --windowed --position 50,60 --resolution 844x390 --disable-vsync "
        f"--max-fps {CAPS[tier]} --audio-driver Dummy --script {script} -- "
        f"--language=en --v2-seed=54 width=844 height=390 tier={tier} seed=5402 "
        f"cuts={cuts} order={order} shots=off film_audio=on"
    )
    require(argv == shlex.split(expected), "launch arguments changed")
    inputs = set()
    for row in (folder / "inputs").read_text().splitlines():
        digest, name = row.split("  ", 1)
        src = (ROOT / name).resolve()
        require(ROOT in src.parents, "input outside checkout")
        require(hashlib.sha256(src.read_bytes()).hexdigest() == digest, name)
        inputs.add(name)
    require(set(INPUTS) <= inputs and script[6:] in inputs, "missing input hash")
    if script == STEMS:
        require({"audio/rail_english/" + key + ".wav" for key in
                 json.loads((ROOT / "tools/field/seven_english.json").read_text())} <= inputs,
                "missing voice hashes")
    return tier, order, cuts, script


def audit(folder):
    tier, order, cuts, script = launch(folder)
    result = json.loads((folder / "result.json").read_text())
    d = result["data"]
    log = (folder / "log").read_text()
    require(result["ok"] and not d["failures"] and d["passes"] > 0, "fixture failed")
    marker = f"FIELD_BUDGET_RIDE_RESULT checks={d['passes']} failures=0"
    require(log.splitlines().count(marker) == 1, "missing or repeated result")
    require(not any(t in log for t in ("ERROR:", "WARNING:", "leak", "CHECK FAILED")),
            "engine diagnostics")
    require("FIELD_MOVIE_AUDIO nodes=5 driver=Dummy" in log, "inactive game mix")
    require(d["tier"] == tier and d["viewport"] == [844, 390] and d["displays_enabled"]
            and not d["screens"], "display or capture mismatch")
    require(d["levels"] == ["field_belfry", "field_foundry"], "entry order")
    recorded = [json.loads(s[8:]) for s in log.splitlines() if s.startswith("THROUGH ")]
    require(recorded == d["timeline"], "log and recorded timeline differ")
    for clock in ("ms", "physics", "render"):
        values = [row[clock] for row in recorded]
        require(values == sorted(values) and values[-1] > values[0], clock)
    events = trace(order, cuts)
    observed = [row["event"] for row in recorded]
    for i, (wanted, got) in enumerate(itertools.zip_longest(events, observed)):
        require(wanted == got, f"event {i} expected {wanted}, got {got}")
    lines = [s[6:] for s in events if s.startswith("voice ")]
    require(d["voices"] == lines, "dialogue log mismatch")
    profiles = d["profiles"]
    require(set(profiles) == {"launch", "report1", "transfer", "report2", "menu"}
            and profiles["launch"] and all(p == profiles["launch"] for p in profiles.values()),
            "profile changed during play")
    station, works = d["station"], d["stats"]
    require(station["orders"] == list(range(13)) and station["alive"] and not d["deaths"],
            "Belfry route or survival")
    require(station["checkpoints"] == ["bridge", "relay"], "Belfry saves")
    require(d["orders"] == [20, ORDERS[order], 23, 24], "wrong branch")
    valves = order.split("_")
    require(works["valve_order"] == ",".join(valves) and works["valves_shut"] == 2
            and [v["valve"] for v in d["valves"] if v["shut"]] == valves
            and d["checkpoints"] == ["m2_valve_" + v for v in valves], "valve operation")
    for level, stats in zip(d["levels"], [station["stats"], works]):
        require(stats["mission_id"] == level and stats["seed"] == 54
                and stats["kills"] >= stats["melee_kills"] > 0, level)
    summaries = [line.split(" ", 2) for line in log.splitlines() if line.startswith("BUDGET_RIDE ")]
    require(len(summaries) == len(GROUPS) and
            {k: json.loads(row) for _, k, row in summaries} == d["groups"], "group summaries")
    for name in GROUPS:
        sample = d["groups"][name]
        require(0 < sample["lights"] <= d["peak"] <= 32 and sample["frames"] > 0, name)
        times = sample["wall_ms"]
        require(len(times) == 4 and times == sorted(times)
                and all(math.isfinite(t) and t > 0 for t in times), name + " timing")
    return (tier, order, cuts), d, script


def run(folders, matrix=False):
    routes = set()
    seen = set()
    for path in folders:
        key, d, script = audit(path)
        require(key not in routes, f"duplicate scenario {key}")
        routes.add(key)
        seen.update(d["voices"])
        first, second = d["station"]["stats"], d["stats"]
        print(path.name, *key, "captured" if script == STEMS else "clean",
              d["passes"], len(d["voices"]), first["kills"], second["kills"])
        for label in ("station_play", "works_play", "hatch"):
            g = d["groups"][label]
            print(label, g["frames"], g["lights"], *g["wall_ms"])
    if matrix:
        require(routes == set(itertools.product(CAPS, ORDERS, CUTS)), "missing scenarios")
        catalog = set(json.loads((ROOT / "tools/field/seven_english.json").read_text()))
        require(seen == catalog and len(seen) == 32, "spoken inventory incomplete")
    print(f"DAY_ROUTES_RESULT routes={len(routes)} distinct={len(seen)} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", type=Path, nargs="+")
    parser.add_argument("--matrix", action="store_true", help="require all eight combinations")
    args = parser.parse_args()
    run(args.folders, args.matrix)

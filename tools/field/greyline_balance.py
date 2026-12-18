"""Measure the two pilot matrices and optional supply ledgers without pooling builds.

Each argument is a completed field_endurance, greyline_routes or
field_economy_{station,route} output directory. Read result files and require
their matching clean log, including for engines that exit zero on script errors.
The two clocks are distinct: game_s is mission time, pilot_* uses input ticks.
"""

from __future__ import annotations

import argparse
import json
import re
from collections import defaultdict
from math import isfinite
from pathlib import Path
from statistics import median

ROOT = Path(__file__).resolve().parents[2]
METRICS = ("kills", "melee_kills", "damage_taken", "armor_gained", "peak_alive")


def read_result(folder: Path, marker: str) -> dict:
    result = json.loads((folder / "result.json").read_text(encoding="utf-8"))
    data = result["data"]
    if not result["ok"] or data["failures"]:
        raise ValueError(f"failed result in {folder}")
    logs = [
        folder / "game.log",
        folder / "check.log",
        folder.parent / f"{folder.name}.log",
    ]
    if marker == "FIELD_ENDURANCE_RESULT":
        logs.insert(0, folder / "run.log")
        if folder.resolve().parent == ROOT / "tmp/oath/endurance":
            logs.insert(1, ROOT / "tmp/answer" / folder.name / "run.log")
    path = next((p for p in logs if p.is_file()), None)
    if path is None:
        raise ValueError(f"missing log for {folder}")
    text = path.read_text(encoding="utf-8", errors="replace")
    expected = f"{marker} checks={data['passes']} failures=0"
    if not re.search(rf"^{re.escape(expected)}\s*$", text, re.M) or "ERROR:" in text:
        raise ValueError(f"error or missing {marker} in {path}")
    return data


def spread(values: list[float]) -> list[float]:
    if not all(isfinite(n) for n in values):
        raise ValueError("nonfinite sample")
    return [round(n, 2) for n in (min(values), median(values), max(values))]


def summarize(rows: list[dict]) -> dict:
    return {
        "count": len(rows),
        "deaths": sum(row["deaths"] for row in rows),
        **{key: spread([r[key] for r in rows]) for key in rows[0] if key != "deaths"},
    }


def sample(stats: dict, deaths: int = 0) -> dict:
    cap = 7 if stats["mission_id"] == "field_belfry" else 8
    if not 0 < stats["peak_alive"] <= cap:
        raise ValueError(f"enemy count outside budget: {stats}")
    return {
        "game_s": stats["time"],
        "deaths": deaths,
        **{key: stats[key] for key in METRICS},
    }


def station(folder: Path, rows: list[dict]) -> dict:
    summary = read_result(folder, "FIELD_ENDURANCE_RESULT")
    if summary["attempts"] != len(rows):
        raise ValueError("incomplete station run")
    attempts = []
    for i, row in enumerate(rows):
        stats = row["stats"]
        if (
            row["index"] != i
            or row["errors"]
            or not row["won"]
            or not row["alive"]
            or row["orders"] != list(range(13))
            or stats["mission_id"] != "field_belfry"
            or stats["kills"] != 44
        ):
            raise ValueError(f"unverified station attempt {i}")
        # This pilot terminates on its first death.
        attempt = sample(stats)
        phases = row["phase_s"]
        attempt["pilot_first_save_s"] = phases["relay@0"]
        attempt["pilot_between_saves_s"] = phases["bell@0"] - phases["relay@0"]
        attempts.append(attempt)
    return {"belfry": summarize(attempts)}


def foundry(folder: Path, rows: list[dict]) -> dict:
    groups = defaultdict(list)
    pairs = defaultdict(dict)
    for row in rows:
        name, route = row["run"], row["route"]
        if not row["ok"] or row["errors"] or row["code"] or Path(name).name != name:
            raise ValueError(f"unverified foundry attempt {name}")
        data = read_result(folder / name, "FOUNDRY_MATRIX_RESULT")
        stats = data["stats"]
        signs = [mark for mark in data["valves"] if mark["shut"]]
        if (
            stats["mission_id"] != "field_foundry"
            or route not in ("high_low", "low_high")
            or stats["valve_order"] != route.replace("_", ",")
            or [s["valve"] for s in signs] != route.split("_")
            or data["orders"] != [20, 21 if route == "high_low" else 22, 23, 24]
        ):
            raise ValueError(f"mismatched route {name}")
        attempt = sample(stats, len(data["deaths"]))
        attempt["pilot_first_save_s"] = signs[0]["end_t"]
        attempt["pilot_between_saves_s"] = signs[1]["end_t"] - signs[0]["end_t"]
        groups[route].append(attempt)
        groups[f"{route}_{row['cuts']}"].append(attempt)
        identity = ("seed", "encounters", "cuts", "tier", "size", "fps")
        pair = pairs[tuple(row[k] for k in identity)]
        if route in pair:
            raise ValueError(f"duplicate route {name}")
        pair[route] = attempt
    result = {key: summarize(value) for key, value in groups.items()}
    if all(len(pair) == 2 for pair in pairs.values()):
        result["paired_high_minus_low_s"] = spread(
            [
                pair["high_low"]["game_s"] - pair["low_high"]["game_s"]
                for pair in pairs.values()
            ]
        )
    return result


def inspect(folder: Path) -> dict:
    attempts = folder / "attempts.jsonl"
    if attempts.is_file():
        rows = [json.loads(line) for line in attempts.read_text(encoding="utf-8").splitlines()]
        if not rows:
            raise ValueError(f"empty matrix in {folder}")
        return foundry(folder, rows) if "route" in rows[0] else station(folder, rows)
    evidence = json.loads((folder / "result.json").read_text(encoding="utf-8"))["data"]
    forge = evidence["stats"]["mission_id"] == "field_foundry"
    data = read_result(folder, "FIELD_FOUNDRY_RUN_RESULT" if forge else "FIELD_RUN_RESULT")
    return {"stats": data["stats"], "economy": data["economy"]}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", nargs="+", type=Path)
    try:
        result = {str(folder): inspect(folder) for folder in parser.parse_args().folders}
    except (ValueError, KeyError, OSError) as error:
        parser.error(str(error))
    print(json.dumps({"ranges": ["min", "median", "max"], "runs": result}, indent=2))


if __name__ == "__main__":
    main()

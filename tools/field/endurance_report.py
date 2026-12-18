"""Summarise the actual-draw endurance fixture. Validate every completed row.

A process must also end with FIELD_ENDURANCE_RESULT, exit zero and have a
clean engine log. This reader cannot certify those three conditions by itself.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from statistics import median


def require(ok: bool, message: str) -> None:
    if not ok:
        raise ValueError(message)


def intervals(rows: list[dict]) -> dict:
    """Keep cold and repeat runs separate. Older journals lack cut detail."""
    if not any("film_ms" in row for row in rows):
        return {}
    totals = dict.fromkeys(("title", "film", "play"), 0)
    for row in rows:
        for field in ("film_ms", "stage_ms", "play_ms"):
            values = row[field]
            require(
                len(values) == 4 and values == sorted(values) and values[0] > 0,
                f"Invalid timings for {field}",
            )
        counts = row["slow_counts"]
        require(counts.keys() == totals.keys(), "Incomplete slow-frame counts")
        film = row.get("film_samples")
        cuts = row["presented"] - row["samples"]
        if film is not None:
            require(0 < film <= cuts, "Invalid cut sample count")
            require(
                counts["film"] <= film and counts["title"] <= cuts - film,
                "Invalid slow cut count",
            )
        require(counts["play"] <= row["samples"], "Invalid slow gameplay count")
        for part in totals:
            value = counts[part]
            require(type(value) is int and value >= 0, f"Invalid count for {part}")
            totals[part] += value
        longest = row["longest_frames"]
        require(len(longest) == min(32, sum(counts.values())), "Missing frame traces")
        require(
            all(f["part"] in totals and f["ms"] >= 50 for f in longest),
            "Invalid frame trace",
        )
    result = {
        "worst_visible_film_ms": max(row["film_ms"][-1] for row in rows),
        "first_play_max_ms": rows[0]["play_ms"][-1],
        "repeat_play_max_ms": max((r["play_ms"][-1] for r in rows[1:]), default=None),
        "at_least_50_ms": totals,
        "play_at_least_50_ms_percent": round(
            100 * totals["play"] / sum(row["samples"] for row in rows), 4
        ),
    }
    if all("film_samples" in row for row in rows):
        result["visible_film_samples"] = sum(row["film_samples"] for row in rows)
    return result


def read_rows(folder: Path) -> list[dict]:
    return [
        json.loads(line)
        for line in (folder / "attempts.jsonl").read_text().splitlines()
    ]


def paired(before: list[dict], after: list[dict]) -> dict:
    """Compare two validated journals in order, keeping cold entries paired.

    Old journals lack a frame cap and host ID. Check both in the run commands
    before using this comparison. Matching seeds do not guarantee identical AI.
    """
    require(len(before) == len(after) > 0, "Different sample sizes or empty input")
    for i, (a, b) in enumerate(zip(before, after)):
        for field in ("index", "aim_seed", "viewport", "tier", "policy", "skips"):
            require(a[field] == b[field], f"Run {i} changed {field}")
        for field in ("seed", "mission_id"):
            require(a["stats"][field] == b["stats"][field], f"Run {i} changed {field}")

    result = {}
    for series, key, index in (
        ("play_p95_ms", "play_ms", 1),
        ("play_p99_ms", "play_ms", 2),
        ("play_peak_ms", "play_ms", 3),
        ("stage_peak_ms", "stage_ms", 3),
        ("draws_p50", "draws", 0),
    ):
        deltas = [
            round(b[key][index] - a[key][index], 2) for a, b in zip(before, after)
        ]
        result[series] = {
            "median_delta": round(median(deltas), 3),
            "lower": sum(d < 0 for d in deltas),
            "equal": deltas.count(0),
            "higher": sum(d > 0 for d in deltas),
            "first_delta": deltas[0],
        }
    return result


def inspect(folder: Path, running: bool = False) -> dict:
    rows = read_rows(folder)
    require(len(rows) > 0, "No complete rounds")
    by_pair = {
        (tier, policy): 0 for tier in ["low", "medium", "high"] for policy in range(3)
    }
    for index, row in enumerate(rows):
        require(index == row["index"], "Sequence gap")
        require(
            row["won"] and row["alive"] and not row["errors"], f"Run {index} failed"
        )
        require(row["orders"] == list(range(13)), f"Run {index} missed orders")
        require(row["phase"] == "done", "Early stop")
        require(
            row["stats"]["kills"] == 44 and 0 < row["stats"]["peak_alive"] <= 7,
            "Encounter changed",
        )
        require(
            "presented" in row and "updates" in row and row["updates"] > 0,
            f"Run {index} has no presentation counters",
        )
        require(row["presented"] >= 0.9 * row["updates"], "Renderer stalled")
        require(row["draw_changes"] >= 60, "Stale draw counter")
        require(row["samples"] > 0 and row["play_ms"][0] > 0, "Missing times")
        require(
            row["skips"] in [[0], [13], [6, 7]][row["policy"]], "Unexpected cut policy"
        )
        by_pair[(row["tier"], row["policy"])] += 1
    if not running:
        data = json.loads((folder / "result.json").read_text())
        require(
            data["ok"] and data["data"]["rendered"] and not data["data"]["failures"],
            "No rendered pass marker",
        )
        require(data["data"]["attempts"] == len(rows), "Attempt count mismatch")
        require(all(by_pair.values()), "Some tier/skip combinations not exercised")
    result = {
        "complete": not running,
        "attempts": len(rows),
        "matrix": {f"{key[0]}_{key[1]}": count for key, count in by_pair.items()},
        "total_drawn": sum(row["presented"] for row in rows),
        "draw_ratio_min": round(
            min(row["presented"] / row["updates"] for row in rows), 5
        ),
        "draw_changes_min": min(row["draw_changes"] for row in rows),
        "worst_cut_ms": max(row["stage_ms"][-1] for row in rows),
        "worst_play_ms": max(row["play_ms"][-1] for row in rows),
        "gameplay_samples": sum(row["samples"] for row in rows),
        "orphans": sorted(set(row["orphans"] for row in rows)),
        "elapsed_s": round(sum(row["wall_s"] for row in rows), 1),
        "per_tier": {},
        **intervals(rows),
    }
    for field in ("memory_mb", "aim_seed"):
        result[field] = [f(row[field] for row in rows) for f in (min, max)]
    for field in ("peak_alive", "damage_taken", "armor_gained", "time"):
        result[field] = [
            round(f(row["stats"][field] for row in rows), 2) for f in (min, median, max)
        ]
    for name in ["low", "medium", "high"]:
        tier = [row for row in rows if row["tier"] == name]
        if not tier:
            continue
        result["per_tier"][name] = {
            "count": len(tier),
            "median_of_round_medians_draws": median(row["draws"][0] for row in tier),
            "median_of_round_p95_draws": median(row["draws"][1] for row in tier),
            "median_of_round_p99_ms": round(
                median(row["play_ms"][2] for row in tier), 2
            ),
            "median_of_round_p95_ms": round(
                median(row["play_ms"][1] for row in tier), 2
            ),
            "range_of_round_p95_ms": [
                f(row["play_ms"][1] for row in tier) for f in (min, max)
            ],
        }
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--running", action="store_true")
    mode.add_argument(
        "--baseline",
        type=Path,
        help="Completed journal on the same host and frame cap. Deltas are current minus baseline.",
    )
    args = parser.parse_args()
    summary = inspect(args.folder, args.running)
    if args.baseline:
        inspect(args.baseline)
        summary["baseline"] = args.baseline.resolve().name
        summary["paired_delta"] = paired(
            read_rows(args.baseline), read_rows(args.folder)
        )
    if not args.running:
        (args.folder / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print("FIELD_EVIDENCE", json.dumps(summary))

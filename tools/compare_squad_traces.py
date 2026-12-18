#!/usr/bin/env python3
"""Compare the event sequence of two hero-squad encounter traces (D-36 replay check).

Two runs started with the same --squad-seed and the same input should produce the same ordered
gameplay events. Wall-clock fields (t_ms, t_origin_unix_ms, run ids) and float noise are ignored;
event kind, enemy, killer, pickup kind/source, pace phase, coin deltas and rounded damage must match.

Usage: python3 tools/compare_squad_traces.py A.jsonl B.jsonl [--allow-prefix]
Exit 0 when the sequences match, 1 on the first difference (printed with both line numbers),
2 on usage / parse errors.
"""

from __future__ import annotations

import argparse
import json
import sys


def signature(row: dict) -> tuple:
    event = row.get("event")
    if event == "kill":
        return (event, row.get("enemy"), row.get("by"), bool(row.get("melee")))
    if event == "pace":
        return (event, row.get("phase"))
    if event == "coins":
        return (event, row.get("delta"))
    if event == "pickup_spawn":
        return (event, row.get("kind"), row.get("source"))
    if event == "pickup_take":
        return (event, row.get("kind"), row.get("hero"), row.get("mode"))
    if event == "pickup_expire":
        return (event, row.get("kind"))
    if event == "player_damaged":
        return (event, round(float(row.get("amount", 0.0)), 1), row.get("source"))
    if event in ("map_start", "map_finish"):
        return (event, row.get("map_index"))
    if event in ("downed", "revived", "died"):
        return (event, row.get("hero"))
    if event == "node":
        return (event, row.get("node"))
    if event == "run_end":
        return (event, row.get("result"), row.get("map_index"))
    return (event,)


def load(path: str) -> list:
    rows = []
    with open(path, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            line = line.strip()
            if not line:
                continue
            row = json.loads(line)
            if row.get("event") == "attempt":
                continue
            rows.append((number, signature(row)))
    return rows


def compare(a: list, b: list, allow_prefix: bool) -> tuple:
    """Return (ok, message)."""
    for (line_a, sig_a), (line_b, sig_b) in zip(a, b):
        if sig_a != sig_b:
            return False, "第 %d 行 / 第 %d 行：%s ≠ %s" % (line_a, line_b, sig_a, sig_b)
    if len(a) != len(b) and not allow_prefix:
        return False, "长度不同：%d ≠ %d 个事件（前 %d 个一致）" % (len(a), len(b), min(len(a), len(b)))
    return True, "一致：%d 个事件" % min(len(a), len(b))


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("a")
    parser.add_argument("b")
    parser.add_argument("--allow-prefix", action="store_true", help="accept different lengths if the shorter is a prefix")
    args = parser.parse_args(argv)
    try:
        a, b = load(args.a), load(args.b)
    except (OSError, ValueError) as error:
        print("无法读取：%s" % error, file=sys.stderr)
        return 2
    ok, message = compare(a, b, args.allow_prefix)
    print(message)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

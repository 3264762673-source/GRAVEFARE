#!/usr/bin/env python3
"""Unit tests for tools/compare_squad_traces.py (run: python3 -B tools/test_compare_squad_traces.py)."""

import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compare_squad_traces as cst  # noqa: E402


def write(rows: list) -> str:
    handle = tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False, encoding="utf-8")
    for row in rows:
        handle.write(json.dumps(row) + "\n")
    handle.close()
    return handle.name


BASE = [
    {"event": "attempt", "run": "r1", "t_ms": 0, "seed": 7},
    {"event": "map_start", "run": "r1", "t_ms": 300, "map_index": 1},
    {"event": "kill", "run": "r1", "t_ms": 3500, "enemy": "imp", "by": "patch", "melee": False},
    {"event": "coins", "run": "r1", "t_ms": 3600, "delta": 4, "balance": 4},
    {"event": "player_damaged", "run": "r1", "t_ms": 4000, "amount": 6.6667, "source": "imp"},
]


class CompareTest(unittest.TestCase):
    def test_same_events_different_times_match(self):
        other = [dict(r, t_ms=r["t_ms"] + 25, run="r9") for r in BASE]
        other[4]["amount"] = 6.6701
        self.assertEqual(cst.main([write(BASE), write(other)]), 0)

    def test_different_killer_fails_with_lines(self):
        other = [dict(r) for r in BASE]
        other[2]["by"] = "daemon"
        ok, message = cst.compare(cst.load(write(BASE)), cst.load(write(other)), False)
        self.assertFalse(ok)
        self.assertIn("第 3 行 / 第 3 行", message)

    def test_length_difference(self):
        shorter = BASE[:4]
        self.assertEqual(cst.main([write(BASE), write(shorter)]), 1)
        self.assertEqual(cst.main([write(BASE), write(shorter), "--allow-prefix"]), 0)

    def test_bad_file(self):
        self.assertEqual(cst.main(["/nonexistent/a.jsonl", write(BASE)]), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)

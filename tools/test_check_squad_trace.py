"""Positive and negative tests for check_squad_trace.py and trace_to_kit_ledger.py.

Run from the project root or tools/:  python3 -B tools/test_check_squad_trace.py -v
Every negative case asserts the reported line number. The kit export is verified with the
production kit's own checker (docs/doom_kit/doom-production-kit/tools/check_run.py), both on the
handwritten sample and on a real game trace (tools/testdata/squad_trace_m1.jsonl, recorded by
tests/squad/sq_trace_check.gd) when that file is present.
"""

import copy
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
KIT_CHECKER = os.path.join(ROOT, "docs", "doom_kit", "doom-production-kit", "tools", "check_run.py")
REAL_TRACE = os.path.join(HERE, "testdata", "squad_trace_m1.jsonl")

sys.path.insert(0, HERE)
import check_squad_trace as cst  # noqa: E402
import trace_to_kit_ledger as ledger  # noqa: E402


def load_kit_checker():
    spec = importlib.util.spec_from_file_location("kit_check_run", KIT_CHECKER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def attempt(run, seed=7):
    return {"event": "attempt", "run": run, "t_ms": 0, "build": "test", "seed": seed,
            "mode": {"push_enabled": True, "auto_credit": False, "pace_on": True},
            "hero": "daemon", "squad": ["daemon", "root", "patch"], "difficulty": "standard",
            "device": {"os": "macOS", "model": "test", "renderer": "gl_compatibility", "window": [1280, 720]},
            "t_origin_unix_ms": 1764380000000}


def ev(event, run, t_ms, **fields):
    record = {"event": event, "run": run, "t_ms": t_ms}
    record.update(fields)
    return record


def sample():
    """Handwritten positive trace: attempt 1 clears map 1 and dies on map 2, the player retries,
    attempt 2 clears map 1 again and leaves it."""
    a, b = "r1_1", "r1_2"
    return [
        attempt(a),                                                                    # 1
        ev("map_start", a, 10, map_index=1, map_id="neon_city"),                       # 2
        ev("pace", a, 20, phase="build", intensity=0.1, alive=0),                      # 3
        ev("kill", a, 900, enemy="spam_bot", size="small", pos=[1, 0, 2], melee=False, by="daemon"),  # 4
        ev("coins", a, 1500, delta=12, balance=12),                                    # 5
        ev("pickup_spawn", a, 1600, pickup_id="r1_1:p1", kind="health", value=8.0, pos=[1, 0, 2], source="kill"),  # 6
        ev("pickup_take", a, 2100, pickup_id="r1_1:p1", kind="health", hero="daemon", bot=False,
           mode="contact", credited=14.5, player_pos=[1, 0, 2]),                       # 7
        ev("pickup_spawn", a, 2200, pickup_id="r1_1:p2", kind="burst", value=12.0, pos=[3, 0, 2], source="kill"),  # 8
        ev("player_damaged", a, 2300, amount=9.5, hp=120.5, max_hp=180.0, source="spam_bot"),  # 9
        ev("pace", a, 2400, phase="peak", intensity=0.8, alive=9),                     # 10
        ev("coins", a, 3000, delta=-10, balance=2),                                    # 11
        ev("pickup_expire", a, 8200, pickup_id="r1_1:p2", kind="burst", pos=[3, 0, 2]),  # 12
        ev("activate", a, 9000, node="teleporter"),                                    # 13
        ev("node", a, 30000, node="guardian"),                                         # 14
        ev("node", a, 60000, node="charge"),                                           # 15
        ev("gate_open", a, 60000),                                                     # 16
        ev("map_finish", a, 61000, map_index=1, seconds=61.0),                         # 17
        ev("map_start", a, 64000, map_index=2, map_id="forum_garden"),                 # 18
        ev("downed", a, 70000, hero="daemon", bot=False),                              # 19
        ev("run_end", a, 70100, result="failed", map_index=2, elapsed=70.1),           # 20
        ev("restart", a, 75000),                                                       # 21
        attempt(b),                                                                    # 22
        ev("map_start", b, 12, map_index=1, map_id="neon_city"),                       # 23
        ev("coins", b, 800, delta=5, balance=5),                                       # 24
        ev("pickup_spawn", b, 900, pickup_id="r1_2:p1", kind="health", value=8.0, pos=[0, 0, 0], source="kill"),  # 25
        ev("pickup_take", b, 900, pickup_id="r1_2:p1", kind="health", hero="daemon", bot=False,
           mode="auto", credited=0.0, player_pos=[0, 0, 0]),                           # 26
        ev("activate", b, 5000, node="teleporter"),                                    # 27
        ev("node", b, 35000, node="charge"),                                           # 28
        ev("node", b, 41000, node="guardian"),                                         # 29
        ev("gate_open", b, 41000),                                                     # 30
        ev("map_finish", b, 42000, map_index=1, seconds=42.0),                         # 31
        ev("map_start", b, 45000, map_index=2, map_id="forum_garden"),                 # 32
    ]


def lines_of(records):
    return [json.dumps(r, ensure_ascii=False) for r in records]


class PositiveTests(unittest.TestCase):
    def test_sample_passes(self):
        summaries = cst.check(lines_of(sample()))
        self.assertEqual([s["run"] for s in summaries], ["r1_1", "r1_2"])
        self.assertEqual(summaries[0]["result"], "failed")
        self.assertEqual(summaries[1]["result"], "incomplete")

    def test_summary_contents(self):
        first, second = cst.check(lines_of(sample()))
        self.assertEqual(first["pickups"]["spawned"], {"health": 1, "burst": 1})
        self.assertEqual(first["pickups"]["taken"], {"health": 1, "burst": 0})
        self.assertEqual(first["pickups"]["expired"], {"health": 0, "burst": 1})
        self.assertEqual(first["pickups"]["modes"], {"contact": 1, "auto": 0})
        self.assertEqual(second["pickups"]["modes"], {"contact": 0, "auto": 1})
        self.assertEqual(first["maps"][0]["seconds"], 61.0)
        self.assertIsNone(first["maps"][1]["seconds"])
        self.assertEqual(first["damage_total"], 9.5)
        self.assertEqual(first["kills"], 1)
        self.assertEqual(first["coins_final"], 2)
        self.assertEqual(first["duration_ms"], 75000)
        self.assertAlmostEqual(sum(first["pace_share"].values()), 1.0, places=3)
        self.assertEqual(set(first["pace_share"]), {"build", "peak"})

    def test_cli_pass_and_summary(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "trace.jsonl")
            with open(path, "w", encoding="utf-8") as stream:
                stream.write("\n".join(lines_of(sample())) + "\n")
            done = subprocess.run([sys.executable, os.path.join(HERE, "check_squad_trace.py"), path],
                                  capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            done = subprocess.run([sys.executable, os.path.join(HERE, "check_squad_trace.py"), path, "--summary"],
                                  capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertEqual(len(json.loads(done.stdout)["attempts"]), 2)

    def test_cli_missing_file_returns_2(self):
        done = subprocess.run([sys.executable, os.path.join(HERE, "check_squad_trace.py"), "/nonexistent/x.jsonl"],
                              capture_output=True, text=True)
        self.assertEqual(done.returncode, 2)

    def test_cli_bad_trace_returns_1(self):
        records = sample()
        records[4]["balance"] = 13
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "trace.jsonl")
            with open(path, "w", encoding="utf-8") as stream:
                stream.write("\n".join(lines_of(records)) + "\n")
            done = subprocess.run([sys.executable, os.path.join(HERE, "check_squad_trace.py"), path],
                                  capture_output=True, text=True)
        self.assertEqual(done.returncode, 1)
        self.assertIn("第 5 行", done.stderr)


class NegativeTests(unittest.TestCase):
    def assertLine(self, records, line, fragment=""):
        with self.assertRaises(cst.TraceError) as caught:
            cst.check(lines_of(records))
        message = str(caught.exception)
        self.assertTrue(message.startswith(f"第 {line} 行："), message)
        if fragment:
            self.assertIn(fragment, message)

    def test_early_gate_open(self):
        records = sample()
        del records[14]  # drop node{charge} of attempt 1; gate_open moves to line 15
        self.assertLine(records, 15, "提前开门")

    def test_balance_mismatch(self):
        records = sample()
        records[10]["balance"] = 3
        self.assertLine(records, 11, "账目不符")

    def test_negative_balance(self):
        records = sample()
        records[10]["delta"] = -20
        records[10]["balance"] = -8
        self.assertLine(records, 11, "余额为负数")

    def test_take_unspawned_id(self):
        records = sample()
        records[6]["pickup_id"] = "r1_1:p9"
        self.assertLine(records, 7, "未在本尝试中生成")

    def test_duplicate_take(self):
        records = sample()
        records.insert(7, copy.deepcopy(records[6]))
        self.assertLine(records, 8, "已经拾取过")

    def test_take_after_expire(self):
        records = sample()
        records.insert(12, ev("pickup_take", "r1_1", 8300, pickup_id="r1_1:p2", kind="burst", hero="daemon",
                              bot=False, mode="contact", credited=12.0, player_pos=[3, 0, 2]))
        self.assertLine(records, 13, "已经过期过")

    def test_cross_attempt_reused_id(self):
        records = sample()
        records[24]["pickup_id"] = "r1_1:p1"
        self.assertLine(records, 25, "不能复用")

    def test_take_id_from_other_attempt(self):
        records = sample()
        records[25]["pickup_id"] = "r1_1:p2"
        self.assertLine(records, 26, "未在本尝试中生成")

    def test_restart_without_attempt(self):
        records = sample()
        del records[21]  # the new attempt line; line 22 is now map_start of r1_2
        self.assertLine(records, 22, "restart 后下一行必须是新尝试的 attempt")

    def test_file_ends_after_restart(self):
        records = sample()[:21]
        self.assertLine(records, 22, "缺少新尝试的 attempt")

    def test_event_after_run_end(self):
        records = sample()
        records.insert(20, ev("kill", "r1_1", 70200, enemy="spam_bot", size="small", pos=[0, 0, 0], melee=False, by="root"))
        self.assertLine(records, 21, "run_end 后本尝试不能再有 kill")

    def test_map_finish_before_gate(self):
        records = sample()
        del records[15]  # gate_open of attempt 1; map_finish moves to line 16
        self.assertLine(records, 16, "出口开启前不能离开本图")

    def test_duplicate_node(self):
        records = sample()
        records.insert(14, ev("node", "r1_1", 30001, node="guardian"))
        self.assertLine(records, 15, "本图已完成")

    def test_node_before_activate(self):
        records = sample()
        records[12], records[13] = records[13], records[12]
        records[12]["t_ms"], records[13]["t_ms"] = 9000, 30000
        self.assertLine(records, 13, "须先启动传送节点")

    def test_time_goes_backwards(self):
        records = sample()
        records[4]["t_ms"] = 100
        self.assertLine(records, 5, "t_ms 倒退")

    def test_reused_run_id(self):
        records = sample()
        records[21]["run"] = "r1_1"
        self.assertLine(records, 22, "已经用过")

    def test_first_line_must_be_attempt(self):
        records = sample()[1:]
        self.assertLine(records, 1, "第一行须为 attempt")

    def test_wrong_run_in_attempt(self):
        records = sample()
        records[3]["run"] = "r9"
        self.assertLine(records, 4, "当前尝试为")

    def test_negative_credited(self):
        records = sample()
        records[6]["credited"] = -1
        self.assertLine(records, 7, "credited 须为非负有限数")

    def test_bad_json(self):
        lines = lines_of(sample())
        lines[2] = "{not json"
        with self.assertRaises(cst.TraceError) as caught:
            cst.check(lines)
        self.assertTrue(str(caught.exception).startswith("第 3 行："))

    def test_unknown_event(self):
        records = sample()
        records[3]["event"] = "teleport"
        self.assertLine(records, 4, "未知事件")


class KitLedgerTests(unittest.TestCase):
    def setUp(self):
        self.kit = load_kit_checker()

    def run_kit_cli(self, rows):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "kit.jsonl")
            with open(path, "w", encoding="utf-8") as stream:
                stream.write("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))
            return subprocess.run([sys.executable, KIT_CHECKER, path], capture_output=True, text=True)

    def test_sample_export_passes_kit_checker(self):
        rows = ledger.convert(sample(), 1)
        self.assertEqual(rows[0], {"run": "r1_1", "event": "start", "nodes": ["charge", "guardian"], "ammo": 0})
        self.assertEqual(rows[-1], {"run": "r1_2", "event": "finish"})
        self.assertIn({"run": "r1_1", "event": "restart"}, rows)
        self.assertEqual(self.kit.check(json.dumps(r) for r in rows), 2)
        done = self.run_kit_cli(rows)
        self.assertEqual(done.returncode, 0, done.stderr)

    def test_map2_without_finish_is_rejected(self):
        rows = ledger.convert(sample(), 2)
        done = self.run_kit_cli(rows)
        self.assertEqual(done.returncode, 1)
        self.assertIn("缺少通过出口后的 finish", done.stderr)

    def test_new_attempt_after_run_end_gets_restart(self):
        records = sample()
        del records[20]  # back to the menu instead of the retry button: no restart line
        rows = ledger.convert(records, 1)
        self.assertEqual(self.kit.check(json.dumps(r) for r in rows), 2)

    def test_cli_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            trace = os.path.join(tmp, "trace.jsonl")
            out = os.path.join(tmp, "kit.jsonl")
            with open(trace, "w", encoding="utf-8") as stream:
                stream.write("\n".join(lines_of(sample())) + "\n")
            done = subprocess.run([sys.executable, os.path.join(HERE, "trace_to_kit_ledger.py"), trace, "-o", out],
                                  capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            done = subprocess.run([sys.executable, KIT_CHECKER, out], capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)

    @unittest.skipUnless(os.path.exists(REAL_TRACE), "real game trace not recorded yet")
    def test_real_trace_checks_and_exports(self):
        with open(REAL_TRACE, "rb") as stream:
            summaries = cst.check(stream)
        self.assertGreaterEqual(len(summaries), 1)
        with open(REAL_TRACE, "rb") as stream:
            rows = ledger.convert(ledger.load(stream), 1)
        done = self.run_kit_cli(rows)
        self.assertEqual(done.returncode, 0, done.stderr)


if __name__ == "__main__":
    unittest.main()

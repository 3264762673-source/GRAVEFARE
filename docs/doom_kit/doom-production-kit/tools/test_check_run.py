import json
import sys
import unittest
from pathlib import Path
from subprocess import run

from check_run import LogError, check


HERE = Path(__file__).resolve().parent
EXAMPLE = HERE / "example_run.jsonl"


class SessionTests(unittest.TestCase):
    def setUp(self):
        self.rows = [json.loads(s) for s in EXAMPLE.read_text(encoding="utf-8").splitlines()]

    def verify(self):
        return check(json.dumps(row) for row in self.rows)

    def reject(self, line, reason):
        with self.assertRaises(LogError) as failure:
            self.verify()
        self.assertIn(f"第 {line} 行：", str(failure.exception))
        self.assertIn(reason, str(failure.exception))

    def test_export_with_restart(self):
        self.assertEqual(self.verify(), 2)

    def test_one_attempt_with_ammo_pickup(self):
        self.rows = self.rows[4:]
        self.rows[1].update(delta=3, balance=7)
        self.assertEqual(self.verify(), 1)

    def test_old_node_cannot_open_gate_in_new_attempt(self):
        del self.rows[7]
        self.reject(8, "尚缺节点 east")

    def test_delayed_event_from_previous_attempt(self):
        self.rows[5]["run"] = "bell-01"
        self.reject(6, "当前尝试为 'bell-02'")

    def test_previous_balance_cannot_carry_over(self):
        self.rows[4]["ammo"] = 1
        self.reject(5, "初始弹药与首轮不一致")

    def test_previous_id_cannot_carry_over(self):
        self.rows[4]["run"] = "bell-01"
        self.reject(5, "新的 run 标识")

    def test_negative_balance(self):
        self.rows[2].update(delta=-5, balance=-1)
        self.reject(3, "余额为负数")

    def test_wrong_delta(self):
        self.rows[2].update(delta=1)
        self.reject(3, "弹药账目不符")

    def test_boolean_balance_is_invalid(self):
        self.rows[2]["balance"] = True
        self.reject(3, "须为整数")

    def test_finish_before_gate_opens(self):
        del self.rows[8]
        self.reject(9, "出口开启前")

    def test_missing_start(self):
        del self.rows[0]
        self.reject(1, "先记录 start")

    def test_abandoned_restart_is_incomplete(self):
        self.rows = self.rows[:4]
        self.reject(5, "文件结束")

    def test_trailing_events(self):
        self.rows.append(self.rows[-1])
        self.reject(11, "finish 后")

    def test_bad_json_reports_physical_line(self):
        with self.assertRaisesRegex(LogError, "第 2 行：无法读取 UTF-8 JSON"):
            check([json.dumps(self.rows[0]), "{"])

    def test_cli_reports_early_gate(self):
        result = run([sys.executable, "-X", "utf8", str(HERE / "check_run.py"),
                      str(HERE / "example_early_gate.jsonl")], capture_output=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("第 3 行：提前开门，尚缺节点 west", result.stderr.decode("utf-8"))
        self.assertEqual(result.stdout, b"")


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Unit tests for tools/probe_report.py with two hand-written sample summaries.

  python3 -B tools/test_probe_report.py -v
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import probe_report  # noqa: E402


def _summary(damage, kills, spawned, taken, expired):
    return {
        "damage_total": damage,
        "kills": kills,
        "pickups": {
            "spawned": {"health": spawned, "burst": 0},
            "taken": {"health": taken, "burst": 0},
            "expired": {"health": expired, "burst": 0},
        },
    }


# chase, landed: two core heals and one other heal; the player dips to 0.4; one risky pickup.
CHASE = {
    "id": "chase_a0_s1", "strategy": "chase", "auto_credit": 0, "seed": 1, "ran_s": 150.0,
    "hp": [1.0, 1.0, 0.8, 0.4, 0.55, 0.7, 1.0, 1.0],
    "heals": [
        {"t": 20.0, "amount": 14.4, "source": "push_core"},
        {"t": 40.0, "amount": 14.4, "source": "push_core"},
        {"t": 60.0, "amount": 5.0, "source": "other"},
    ],
    "damage": [[19.0, 30.0], [50.0, 50.0]],
    "pickups": [
        {"t": 20.0, "kind": "health", "taker": "player", "mode": "contact", "player_hp": 0.45},
        {"t": 40.0, "kind": "health", "taker": "player", "mode": "contact", "player_hp": 0.5},
        {"t": 45.0, "kind": "health", "taker": "bot", "mode": "contact", "player_hp": 0.55},
    ],
    "downs": [],
    "supply_uses": [],
    "run_failed": False,
}

# retreat, landed: one supply heal; full health half the time; a bot core while the player is full.
RETREAT = {
    "id": "retreat_a0_s1", "strategy": "retreat", "auto_credit": 0, "seed": 1, "ran_s": 150.0,
    "hp": [1.0, 1.0, 1.0, 1.0, 0.5, 0.6, 0.9, 0.95],
    "heals": [{"t": 80.0, "amount": 72.0, "source": "supply"}],
    "damage": [[70.0, 90.0]],
    "pickups": [
        {"t": 10.0, "kind": "health", "taker": "bot", "mode": "contact", "player_hp": 1.0},
    ],
    "downs": [{"t": 100.0, "player": True}],
    "supply_uses": [{"t": 80.0}],
    "run_failed": False,
}


class ProbeReportTest(unittest.TestCase):
    def setUp(self):
        self.chase = probe_report.sample_metrics(CHASE, _summary(80.0, 30, 6, 3, 3))
        self.retreat = probe_report.sample_metrics(RETREAT, _summary(90.0, 25, 4, 1, 3))

    def test_heal_sources_and_net(self):
        c = self.chase
        self.assertAlmostEqual(c["heal_push_core"], 28.8)
        self.assertAlmostEqual(c["heal_other"], 5.0)
        self.assertAlmostEqual(c["heal_supply"], 0.0)
        self.assertAlmostEqual(c["net_heal"], 33.8 - 80.0)
        r = self.retreat
        self.assertAlmostEqual(r["heal_supply"], 72.0)
        self.assertAlmostEqual(r["net_heal"], 72.0 - 90.0)

    def test_health_shares_and_counts(self):
        self.assertAlmostEqual(self.chase["min_hp"], 0.4)
        self.assertAlmostEqual(self.chase["full_share"], 0.5)
        self.assertAlmostEqual(self.retreat["full_share"], 0.5)
        self.assertEqual(self.retreat["downs"], 1)
        self.assertEqual((self.chase["spawned"], self.chase["taken"], self.chase["expired"]), (6, 3, 3))
        self.assertEqual((self.chase["taken_player"], self.chase["taken_bot"]), (2, 1))

    def test_risk_and_bot_while_low(self):
        # Damage at 19 s is within 2 s of the 20 s pickup; the 40 s pickup has none nearby.
        self.assertEqual(self.chase["risky_takes"], 1)
        self.assertEqual(self.chase["health_low"], 3)
        self.assertEqual(self.chase["bot_low"], 1)
        self.assertEqual(self.retreat["health_low"], 0)

    def test_cells_and_verdicts(self):
        cells, v = probe_report.build_report([self.chase, self.retreat])
        self.assertEqual(set(cells), {"chase|0", "retreat|0"})
        self.assertAlmostEqual(cells["chase|0"]["expire_rate"], 0.5)
        self.assertAlmostEqual(cells["retreat|0"]["bot_take_share"], 1.0)
        f = v["falsifiable"]
        self.assertEqual(f["seeds"], [1])
        self.assertAlmostEqual(f["net_heal_diff"][1], round((33.8 - 80.0) - (72.0 - 90.0), 2))
        self.assertFalse(f["holds"])
        self.assertFalse(f["complete"])
        self.assertEqual((f["chase_downs"], f["retreat_downs"]), (0, 1))
        self.assertEqual(v["H3"]["retreat"]["player_downs"], 1)
        self.assertTrue(v["H3"]["holds"])
        self.assertAlmostEqual(v["X2"]["share"], 0.5)
        self.assertAlmostEqual(v["X3"]["share_low"], round(1 / 3, 3))
        self.assertFalse(v["X1"]["hit"])
        self.assertIsNone(v["H1"]["damage"]["shrink"])

    def test_groups_keep_contexts_apart(self):
        charge = dict(self.chase, context="charge", id="charge_chase_a0_s1")
        groups = probe_report.build_groups([self.chase, self.retreat, charge])
        self.assertEqual(set(groups), {"landing", "charge"})
        self.assertEqual(groups["charge"]["cells"]["chase|0"]["n"], 1)
        self.assertEqual(groups["landing"]["verdicts"]["falsifiable"]["seeds"], [1])
        self.assertEqual(groups["charge"]["verdicts"]["falsifiable"]["seeds"], [])
        self.assertEqual(groups["landing"]["verdicts"]["low_health"]["ever_below_60"], 2)

    def test_h1_shrink(self):
        rows = []
        for auto, chase_dmg in ((0, 100.0), (1, 70.0)):
            for strat, dmg in (("chase", chase_dmg), ("stand", 60.0)):
                rows.append({"strategy": strat, "auto_credit": auto, "seed": 7, "damage": dmg, "kills": 10, "ran_s": 30.0,
                             "net_heal": 0.0, "downs": 0, "wiped": False, "full_share": 0.2, "ever_low": True,
                             "player_takes": 0, "risky_takes": 0, "health_low": 0, "bot_low": 0,
                             "taken_bot": 0, "taken_player": 0})
        v = probe_report.verdicts(rows)
        # Gap 40 landed, 10 with auto credit: shrinks by 75 %.
        self.assertAlmostEqual(v["H1"]["damage"]["shrink"], 0.75)
        self.assertTrue(v["H1"]["damage"]["holds"])
        self.assertIsNone(v["H1"]["kills"]["holds"])


if __name__ == "__main__":
    unittest.main()

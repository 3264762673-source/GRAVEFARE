"""Run from the repository root with PYTHONPATH=. python3 tests/seven/day_coverage.py."""
from copy import deepcopy
import unittest

from tools.field.seven_steady import cue_detail, draw_coverage, rehearsal_windows
from tools.field.seven_sustain import segment_stats


class CueTest(unittest.TestCase):
    def test_delayed_counter_and_spill(self):
        gaps = [16.6] * 21
        cpu = [4.3] * len(gaps)
        gaps[2], gaps[10], gaps[20] = 380, 40, 500
        cpu[8], cpu[20] = 376, 600
        result = cue_detail(gaps, cpu, 2, 60)
        self.assertEqual(result["samples"], 18)
        self.assertEqual(result["draw_peaks"], [
            {"offset": 0, "ms": 380}, {"offset": 8, "ms": 40},
        ])
        self.assertEqual(result["viewport_cpu_readings"][0], {"offset": 6, "ms": 376})
        self.assertGreater(result["elapsed_ms"], 380)

    def test_late_peaks(self):
        gaps = [16.6] * 18
        gaps[8], gaps[13] = 35, 37
        result = cue_detail(gaps, [0] * 18, 0, 60)
        self.assertEqual([r["offset"] for r in result["draw_peaks"]], [13, 8])
        self.assertEqual(result["viewport_cpu_readings"], [])

    def test_short_tail(self):
        result = cue_detail([33] * 10, [5] * 10, 7, 30)
        self.assertEqual((result["samples"], result["target_samples"]), (3, 9))

    def test_bad_pair(self):
        with self.assertRaises(ValueError):
            cue_detail([16], [], 0, 60)


class CoverageTest(unittest.TestCase):
    def setUp(self):
        self.rounds = [{"gaps": [33.33] * 89}]
        self.displays = [{
            "markers": {name: i * 14 for i, name in enumerate(
                ("burst", "sweep", "preview", "dial", "fracture", "pulse", "heavy"))},
            "coverage": {"round": 1, "draws": 90, "updates": 100, "max_gap": 5}
        }]

    def test_inclusive_threshold(self):
        self.assertEqual(draw_coverage(self.rounds, self.displays), {
            "draws": 90, "updates": 100, "min_fraction": 0.9, "longest_gap_updates": 5,
        })

    def test_partly_hidden(self):
        self.displays[0]["coverage"]["updates"] += 1
        with self.assertRaisesRegex(ValueError, "90/101"):
            draw_coverage(self.rounds, self.displays)

    def test_missing_tail(self):
        self.displays[0]["markers"]["heavy"] = 87
        with self.assertRaisesRegex(ValueError, "after heavy"):
            draw_coverage(self.rounds, self.displays)

    def test_no_pulse(self):
        del self.displays[0]["markers"]["pulse"]
        with self.assertRaisesRegex(ValueError, "after pulse"):
            draw_coverage(self.rounds, self.displays)

    def test_mismatched_counters(self):
        self.displays[0]["coverage"]["draws"] = 100
        with self.assertRaisesRegex(ValueError, "mismatched"):
            draw_coverage(self.rounds, self.displays)

    def test_old_trace(self):
        del self.displays[0]["coverage"]
        self.assertIsNone(draw_coverage(self.rounds, self.displays))

    def test_tap_does_not_imply_a_wall(self):
        row = self.displays[0]
        row["markers"]["retap"] = 8
        row["surface_samples"] = []
        self.assertEqual(draw_coverage(self.rounds, self.displays)["draws"], 90)
        row["markers"]["surface"] = 9
        with self.assertRaisesRegex(ValueError, "first surface"):
            draw_coverage(self.rounds, self.displays)

    def test_distinct_surface_and_retap(self):
        row = self.displays[0]
        row["markers"].update(retap=8, surface=12)
        row["surface_samples"] = [{"sample": 12, "distance_m": 11.24}]
        self.assertEqual(draw_coverage(self.rounds, self.displays)["draws"], 90)
        row["markers"]["surface"] = 8
        with self.assertRaisesRegex(ValueError, "first surface"):
            draw_coverage(self.rounds, self.displays)

    def test_surface_bounds(self):
        row = self.displays[0]
        row["markers"].update(retap=8, surface=8)
        for sample, distance in [(7, 1), (89, 3), (10, float("inf")), (10, -1)]:
            row["surface_samples"] = [
                {"sample": 8, "distance_m": 32.46}, {"sample": sample, "distance_m": distance}
            ]
            with self.assertRaisesRegex(ValueError, "invalid surface"):
                draw_coverage(self.rounds, self.displays)

    def test_missing_repeat(self):
        self.displays[0]["surface_samples"] = []
        with self.assertRaisesRegex(ValueError, "retap"):
            draw_coverage(self.rounds, self.displays)

    def test_mixed_records(self):
        old = deepcopy(self.displays[0])
        del old["coverage"]
        with self.assertRaisesRegex(ValueError, "Partial"):
            draw_coverage(self.rounds * 2, self.displays + [old])


class RehearsalTest(unittest.TestCase):
    def setUp(self):
        self.rows = [
            {"index": n, "memory": 2 ** 20, "nodes": 10, "orphans": 1,
             "gaps": [10, 20, 60, 20], "elapsed": n * 1000}
            for n in range(1, 6)
        ]
        self.counters = [
            {"markers": {"in": 0, "pulse": 1, "fracture": 1, "return": 3}}
            for _ in self.rows
        ]

    def test_reset_time_does_not_count(self):
        result = rehearsal_windows(self.rows, self.counters, 60)
        self.assertEqual(result["active_seconds"], 0.55)
        self.assertFalse(result["at_least_15_active_minutes"])
        self.assertEqual(result["over_two_periods"], 5)
        self.assertEqual(result["early"]["rounds"], [2, 3])
        self.assertEqual(result["late"]["rounds"], [4, 5])
        self.assertEqual(result["late"]["static_mib"]["p50"], 1)

    def test_overlapping_markers(self):
        self.rows[2]["gaps"][2] = 81
        first = rehearsal_windows(self.rows, self.counters, 30)["worst_rounds"][0]
        self.assertEqual(first["round"], 3)
        self.assertEqual(first["prior_markers"], ["fracture", "pulse"])
        self.assertEqual(first["offset"], 1)

    def test_short_run_and_boundary(self):
        self.rows[0]["gaps"] = [20] * 45000
        result = rehearsal_windows(self.rows[:1], self.counters[:1], 50)
        self.assertTrue(result["at_least_15_active_minutes"])
        self.assertIsNone(result["early"])
        self.assertIsNone(result["late"])

    def test_invalid_clock(self):
        self.rows[2]["gaps"][0] = float("nan")
        with self.assertRaisesRegex(ValueError, "draw interval"):
            rehearsal_windows(self.rows, self.counters, 30)


class SegmentTest(unittest.TestCase):
    def setUp(self):
        keys = ("in", "burst", "retap", "approach", "sweep", "preview", "release",
                "dial", "follow", "pan", "fracture", "return", "heavy", "last", "out")
        self.marks = {key: i * 3 for i, key in enumerate(keys)}
        self.marks.update(flank=30, pulse=31, contact=13)
        self.rounds = [{"index": 1, "gaps": [20] * 42}]
        self.displays = [{"markers": self.marks}]

    def test_pulse_does_not_duplicate_the_interval(self):
        self.rounds[0]["gaps"][30:33] = [40, 80, 70]
        data = segment_stats(self.rounds, self.displays, 50)
        self.assertEqual(sum(row["wall_ms"]["n"] for row in data.values()), 42)
        self.assertEqual(data["fracture"]["over_two_periods"], 2)
        self.assertEqual(data["fracture"]["affected_rounds"], 1)
        self.assertEqual(data["fracture"]["peak_ms_by_take"]["max"], 80)

    def test_invalid_phase_order(self):
        for key, value in [("approach", -1), ("pan", 30), ("sweep", 6),
                           ("pulse", 33), ("out", 41), ("heavy", None)]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                segment_stats(self.rounds, [{"markers": {**self.marks, key: value}}], 50)


if __name__ == "__main__":
    unittest.main()

"""Self-checks for the before and after comparison, using deterministic values."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import benchmark_entry as bench


def rows_with(slow, fast):
    return [
        {"cache": cache, "version": version, **dict.fromkeys(bench.METRICS, duration)}
        for cache in ("fresh", "repeat")
        for version, duration in (("before", slow), ("after", fast))
    ]


class TimingTests(unittest.TestCase):
    def test_nearest_rank(self):
        self.assertEqual(bench.timing(list(range(20, 0, -1))),
                         {"count": 20, "median": 10.5, "p95": 19, "max": 20})

    def test_cold_target_is_distinct(self):
        result = bench.compare(rows_with(100, 91))
        self.assertFalse(result["fresh"]["tap_accepted"]["within_target"])
        self.assertTrue(result["repeat"]["tap_accepted"]["within_target"])
        self.assertTrue(bench.compare(rows_with(100, 90))["fresh"]["tap_accepted"]["within_target"])

    def test_bad_tail_survives_good_median(self):
        rows = 18 * rows_with(100, 70) + 2 * rows_with(100, 106)
        result = bench.compare(rows)
        self.assertTrue(result["fresh"]["tap_accepted"]["within_target"])
        for phase in ("repeat", "fresh"):
            self.assertFalse(result[phase]["chapter_to_control"]["within_target"])
            self.assertFalse(result[phase]["fire_to_draw"]["within_target"])
            self.assertFalse(result[phase]["blast_to_draw"]["within_target"])

    def test_optional_pack_fingerprints(self):
        self.assertIsNone(bench.pack_id(None))
        with TemporaryDirectory() as temp:
            pack = Path(temp) / "game.pck"
            pack.touch()
            with self.assertRaisesRegex(ValueError, "nonempty"):
                bench.pack_id(pack)
            pack.write_bytes(b"first")
            before = bench.pack_id(pack)
            pack.write_bytes(b"second")
            self.assertNotEqual(bench.pack_id(pack), before)

    def test_covered_chapter_requires_real_draws_in_order(self):
        station = "CAMPAIGN_WARMUP_RESULT {}"
        field = "FIELD_WARM chapter=1 materials=46 draws=31 canvas=14 sky=1 resident=133 unsupported=0"
        reveal = "FIELD_LOAD chapter=1 mount_ms=10 prepare_ms=20 reveal_ms=2 total_ms=32"
        records = [{"stage": "station"}]
        valid = "\n".join((station, field, reveal))
        self.assertEqual(bench.mobile_warmup(valid, records)["cover_ms"]["total"], 32)
        for log in (station, valid.replace(field, ""), valid.replace(reveal, ""),
                    valid.replace("draws=31", "draws=0"), valid.replace("sky=1", "sky=0"),
                    valid.replace("canvas=14", "canvas=0"), valid.replace("unsupported=0", "unsupported=1"),
                    valid.replace("total_ms=32", "total_ms=35"), valid.replace("chapter=1", "chapter=2"),
                    valid + "\n" + field, "\n".join((station, reveal, field))):
            with self.subTest(log=log), self.assertRaises(ValueError):
                bench.mobile_warmup(log, records)
        for wrong in ([], records * 2, records + [{"stage": "chapter-1"}]):
            with self.assertRaises(ValueError):
                bench.mobile_warmup(valid, wrong)

    def test_no_success_without_marker(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            log = root / "process.log"
            marker = "STARTUP_COMPARISON_RESULT checks=27 failures=0\n"
            for text, code in [("", 0), (marker, 2), (marker * 2, 0), (marker + "SCRIPT ERROR: parse", 0)]:
                log.write_text(text)
                with self.assertRaisesRegex(ValueError, "result marker"):
                    bench.read_result(root, code, 1000.0, {}, 29)


if __name__ == "__main__":
    unittest.main()

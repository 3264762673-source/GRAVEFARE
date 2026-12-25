"""Clearly synthetic test data. These fixtures never create a game save or connect to a service."""

import csv
import io
import json
import re
import unittest
from pathlib import Path

import campaign_report as review


class Synthetic:
    """In-memory JSONL with an intentionally repeatable ordinal on each launch."""

    def __init__(self, label, channel="test"):
        self.rows = []
        self.run = label * 24
        self.channel = channel
        self.add("launch")

    def add(self, event, attempt=1, chapter=1, source="select", **extra):
        row = {"version": 1, "channel": self.channel, "run": self.run,
               "seq": len(self.rows) + 1, "tick": len(self.rows) * 2, "event": event}
        if event not in {"launch", "stop", "limit"}:
            row.update(attempt=attempt, chapter=chapter, source=source)
        row.update(extra)
        self.rows.append(row)
        return self

    def ready(self, attempt=1, chapter=1, source="select", load=15, **extra):
        for event in ("request", "load", "mount", "visible", "ready"):
            self.add(event, attempt, chapter, source, **extra)
        self.rows[-1].update(wait=load + 5, load=load, control="desktop", quality="high", assist=False)
        return self

    def end(self, reason="win", **extra):
        fields = dict(step="d54_m1_gallery", active=117, life=1, deaths=0)
        fields.update(extra)
        return self.add("end", reason=reason, **fields)

    def open(self, mode):
        assert mode == "rb"
        lines = [json.dumps(r) if isinstance(r, dict) else r for r in self.rows]
        return io.BytesIO("\n".join(lines).encode("utf-8"))


class FieldReportTests(unittest.TestCase):
    def test_two_runs_retry_open_and_duplicate_files(self):
        a = Synthetic("a").ready()
        a.add("step", step="d54_m1_gallery", active=0)
        a.add("death", step="d54_m1_gallery", area="objective", cause="xeno", life=1, active=20)
        a.add("continue", active=20, life=2)
        a.end("restart", life=2, deaths=1).ready(2, source="restart", load=40)
        a.end(attempt=2, source="restart").add("stop")
        b = Synthetic("b").ready(load=5).add("step", step="d54_m1_gallery", active=0)
        b.rows.append('{"interrupted":')
        data = review.report([b, a, a], "test")
        ch = data["chapters"][0]
        self.assertEqual((ch["ready"], ch["wins"], ch["resolved"], ch["open"]), (3, 1, 2, 1))
        self.assertEqual((ch["pass_observed"], ch["pass_resolved"], ch["open_rate"]), (.3333, .5, .3333))
        self.assertEqual((ch["deaths"], ch["continues"], ch["restart"], ch["exits"]), (1, 1, 1, 0))
        self.assertEqual(ch["natural"]["ready"], 2)
        self.assertEqual(ch["by_source"]["restart"]["wins"], 1)
        self.assertEqual(ch["load_to_ready"], {"n": 3, "p50_s": 1.5, "p95_s": 4.0})
        self.assertEqual(data["quality"]["duplicate_rows"], len(a.rows))
        self.assertEqual(data["quality"]["bad_lines"], 1)
        self.assertEqual(data["quality"]["unclosed"], 1)
        self.assertEqual(ch["objectives"]["d54_m1_gallery"]["open"], 1)
        self.assertEqual(ch["objectives"]["d54_m1_gallery"]["dwell"]["n"], 1)
        self.assertIsNone(data["chapters"][4]["pass_observed"])
        self.assertNotIn("next_ready", data["chapters"][4])
        self.assertNotIn(a.run, json.dumps(data))

    def test_rejected_checks_repeated_next_and_first_life(self):
        a = Synthetic("c").ready(chapter=2)
        a.add("step", chapter=2, step="d54_m2_valves", active=3)
        a.add("death", chapter=2, step="d54_m2_valves", area="deck", cause="d54_steam", life=1, active=4)
        a.add("continue", chapter=2, life=2, active=5)
        a.end(chapter=2, life=2, deaths=1, step="d54_m2_valves")
        a.add("request", 2, 3, "next", prior=1)
        for result, origin in (("present", "first"), ("unresolved", "first"), ("unresolved", "retry"),
                               ("back", "retry")):
            a.add("gate", 2, 3, "next", site="entry", result=result, origin=origin)
        a.add("cancel", 2, 3, "next", prior=1, reason="blocked")
        a.ready(3, 3, "next", prior=1).end("menu", attempt=3, chapter=3, source="next", step="m3_door")
        a.ready(4, 3, "select").add("limit")
        data = review.report([a], "test")
        two, three = data["chapters"][1:3]
        self.assertEqual((two["wins"], two["first_life_wins"]), (1, 0))
        self.assertEqual((two["next_requested"], two["next_ready"], two["next_rate"]), (1, 1, 1))
        self.assertEqual(two["death_causes"], {"d54_steam": 1})
        self.assertEqual(two["death_areas"], {"deck": 1})
        self.assertEqual(three["requests"], 3)
        self.assertEqual((three["cancelled"], three["ready"], three["open"]), (1, 2, 1))
        self.assertEqual(three["gate"]["unresolved"], 2)
        self.assertEqual(three["gate"]["back_per_panel"], 1)
        self.assertEqual(data["quality"]["capped"], 1)

    def test_invalid_conflicting_and_repeated_records(self):
        a = Synthetic("d").ready().end().add("stop")
        b = Synthetic("d").ready().end("menu")
        a.rows.append({"version": 99})
        a.rows.append(dict(a.rows[0], event="unexpected"))
        a.rows.append(dict(a.rows[0], private_name="sensitive_fixture"))
        data = review.report([a, b], "test")
        self.assertEqual((data["quality"]["conflicts"], data["quality"]["bad_lines"]), (1, 3))
        self.assertEqual(data["quality"]["missing_sequence"], 1)
        self.assertEqual(data["chapters"][0]["open"], 1)
        self.assertNotIn("sensitive_fixture", json.dumps(data))
        b = Synthetic("e").ready()
        b.rows.append(dict(b.rows[-1], seq=len(b.rows) + 1))
        b.end().end().add("stop")
        data = review.report([b], "test")
        self.assertEqual((data["chapters"][0]["ready"], data["chapters"][0]["wins"]), (1, 1))
        self.assertEqual(data["quality"]["repeated_ready"], 1)
        self.assertEqual(data["quality"]["repeated_end"], 1)

    def test_channel_safety_and_all_output_formats(self):
        files = [Synthetic("0", "release").ready().end().add("stop"),
                 Synthetic("1", "test").ready(), Synthetic("2", "preview").ready()]
        data = review.report(files)
        self.assertEqual(data["quality"]["launches"], 1)
        self.assertEqual(data["quality"]["excluded_rows"], 12)
        self.assertEqual(data["chapters"][0]["first_life_rate"], 1)
        for style in ("table", "csv", "json"):
            buffer = io.StringIO()
            review.display(data, style, buffer)
            self.assertNotIn(files[0].run, buffer.getvalue())
            if style == "csv":
                self.assertEqual(len(list(csv.DictReader(io.StringIO(buffer.getvalue())))), 5)
            if style == "json":
                self.assertEqual(json.loads(buffer.getvalue())["channel"], "release")

    def test_revisit_film_open_and_combat_snapshot(self):
        a = Synthetic("f").ready()
        for phase in ("start", "first", "skip", "start", "fail", "start"):
            a.add("film", phase=phase, film="opening", elapsed=2)
        for active, step in enumerate(("d54_m1_gallery", "d54_m1_gallery", "d54_m1_lever", "d54_m1_gallery")):
            a.add("step", step=step, active=active * 20)
        a.end("menu", combat={"shots": 4, "hits": 6}, fire={"bolter": 4}).add("stop")
        data = review.report([a], "test")
        film = data["films"]["opening"]
        self.assertEqual((film["visible"], film["skip_rate"], film["before_draw_fail"], film["open"]),
                         (1, 1, 1, 1))
        stage = data["chapters"][0]["objectives"]["d54_m1_gallery"]
        self.assertEqual((stage["reached"], stage["visits"], stage["revisit"], stage["exit"]), (1, 2, 1, 1))
        self.assertEqual(stage["dwell"]["p50_s"], 4.0)
        self.assertEqual(data["chapters"][0]["combat"]["totals"]["hits"], 6)

    def test_incomplete_pairing_never_exceeds_denominator(self):
        a = Synthetic("3").ready().add("step", step="d54_m1_gallery", active=0).end("menu")
        a.ready(attempt=2).end("menu", attempt=2)
        for ordinal in (3, 4):
            a.add("request", ordinal, 3)
            if ordinal == 3:
                a.add("gate", ordinal, 3, site="entry", result="present", origin="first")
            a.add("gate", ordinal, 3, site="entry", result="back", origin="first")
            a.add("cancel", ordinal, 3, reason="blocked")
        data = review.report([a], "test")
        self.assertEqual(data["chapters"][0]["objectives"]["d54_m1_gallery"]["exit_rate"], 1)
        self.assertEqual(data["chapters"][2]["gate"]["back_per_panel"], 1)
        self.assertEqual(data["quality"]["terminal_without_step"], 1)
        self.assertEqual(data["quality"]["gate_without_panel"], 1)

    def test_reversed_next_and_cancelled_win(self):
        a = Synthetic("4").ready()
        a.ready(attempt=2, chapter=2, source="next", prior=1)
        a.end().add("cancel", 2, 2, "next", reason="blocked")
        a.end(attempt=2, chapter=2, source="next", step="d54_m2_valves").add("stop")
        data = review.report([a], "test")
        self.assertEqual(data["chapters"][0]["next_rate"], 0)
        self.assertEqual(data["chapters"][1]["wins"], 0)
        self.assertEqual(data["chapters"][1]["ready"], 0)
        self.assertEqual(data["quality"]["cancelled_ready"], 1)
        self.assertEqual(data["quality"]["unmatched_next"], 1)

    def test_wrong_chapter_is_not_a_valid_stage(self):
        a = Synthetic("5").ready().add("step", step="d54_m4_lift", active=1)
        a.end(step="d54_m4_lift").add("checkpoint", checkpoint="m3_s1", active=2)
        a.add("film", film="ending", phase="start", elapsed=0).add("stop")
        data = review.report([a], "test")
        self.assertEqual(data["quality"]["bad_lines"], 4)
        self.assertEqual(data["chapters"][0]["open"], 1)
        self.assertFalse(data["chapters"][0]["wins"])

    def test_game_enumerations_are_readable(self):
        folder = Path(__file__).parents[2] / "game/greyline/analytics"
        tokens = dict(review.TOKENS, weapon=review.GUNS)
        for filename, names in (
            ("campaign_metrics.gd", {"STEPS": "step", "STOPS": "checkpoint", "FILMS": "film"}),
            ("field_counters.gd", {"GUNS": "weapon", "CAUSES": "cause", "ZONES": "area"}),
        ):
            source = (folder / filename).read_text(encoding="utf-8")
            for gd_name, key in names.items():
                declaration = re.search(r"const " + gd_name + r"\s*:=\s*\[(.*?)\]", source, re.S)
                self.assertTrue(declaration)
                emitted = set(re.findall(r'"([^"]+)"', declaration.group(1)))
                self.assertTrue(emitted)
                self.assertFalse(emitted - tokens[key], (key, emitted - tokens[key]))


if __name__ == "__main__":
    unittest.main()

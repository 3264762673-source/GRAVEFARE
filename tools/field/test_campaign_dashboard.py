"""Local debrief tests. All journals here are in-memory synthetic fixtures."""

import base64
import hashlib
import io
import json
import re
import unittest
from pathlib import Path

import campaign_dashboard as dashboard
import campaign_report as review
from test_campaign_report import Synthetic


TOOLS = Path(__file__).resolve().parent
QA = TOOLS.parents[1] / "docs/execution/CG-TRANSIT"


def crossing(label, chapter=2, phase="finish", load=220, wait=230, first=8, terminal=194):
    trail = Synthetic(label)

    def add(event, **fields):
        trail.add(event, 2, chapter, "next", **fields)

    add("request", prior=1)
    add("load", wait=wait-load)
    for part, offset in (("start", 0), ("first", first), (phase, terminal)):
        if offset is not None:
            add("film", film=f"transit{chapter}", phase=part, elapsed=offset, load=offset, wait=offset+wait-load)
    add("mount")
    add("visible", load=load, wait=wait)
    add("ready", load=load, wait=wait, control="desktop", quality="auto", assist=True)
    trail.add("stop")
    return trail


def transit(*trails):
    return review.report(trails, "test")["transitions"]["transit2"]


class TransitTests(unittest.TestCase):
    def test_pair_and_bands_from_one_clock(self):
        data = transit(crossing("a", wait=200, load=199), crossing("b", phase="skip", load=200, wait=300),
                       crossing("c", phase="close", load=300, wait=301),
                       crossing("d", phase="fail", load=301, wait=302))
        self.assertEqual(data["counts"], dict(attempts=4, paired=4, triggered=4, finish=1, skip=1, close=1, fail=1))
        self.assertEqual(data["load_to_ready"], dict(n=4, p50_s=20, p95_s=30.1, s20_to_30=2, over_30s=1))
        self.assertEqual(data["request_to_ready"], dict(n=4, p50_s=30, p95_s=30.2, s20_to_30=2, over_30s=2))
        self.assertEqual(data["before_picture"]["p50_s"], .8)
        self.assertEqual(data["picture_interval"]["p95_s"], 18.6)
        self.assertEqual(data["after_picture"]["p50_s"], .6)
        self.assertEqual(data["before_load"]["p95_s"], 10)

    def test_reveal_can_bound_interval_without_using_mount(self):
        trail = crossing("a")
        terminal, mount, visible = trail.rows[5:8]
        visible.update(load=179, wait=189)
        trail.rows[5:8] = mount, visible, terminal
        for at, row in enumerate(trail.rows, 1):
            row.update(seq=at, tick=at)
        data = transit(trail)
        self.assertEqual(data["picture_interval"]["p50_s"], 17.1)
        self.assertEqual(data["after_picture"]["p50_s"], 4.1)

    def test_explicit_load_offset_and_reversed_clocks(self):
        a, b, c = crossing("0"), crossing("1"), crossing("2")
        a.rows[2]["wait"] = 9
        b.rows[3]["wait"] = 201
        c.rows[4]["elapsed"] = 201
        data = transit(a, b, c)
        self.assertEqual(data["before_load"], {"n": 1, "p50_s": .9, "p95_s": .9})
        self.assertEqual(data["counts"]["out_of_order"], 2)
        del a.rows[2]["wait"]
        self.assertIsNone(transit(a)["before_load"]["p50_s"])

    def test_missing_ambiguous_reversed_warm_and_no_movie(self):
        direct = Synthetic("0").ready(chapter=2)
        warm = Synthetic("1").ready(chapter=2)
        warm.rows[2]["event"] = "reuse"
        repeated = crossing("2")
        repeated.rows[6]["event"] = "load"
        reverse, missing = crossing("3"), crossing("4")
        reverse.rows[3]["tick"] = 10**3
        del missing.rows[4]["load"]
        data = transit(direct, warm, repeated, reverse, missing,
                       crossing("5", terminal=None), crossing("6", first=None, phase="fail"),
                       crossing("7", first=None, phase="close"), crossing("8", terminal=221))
        self.assertEqual(data["counts"], dict(attempts=9, triggered=7, no_movie=1, warm_reuse=1,
                         ambiguous=1, out_of_order=2, incomplete=2, before_draw_fail=1, before_draw_stop=1))
        self.assertEqual(data["after_picture"], {"n": 0, "p50_s": None, "p95_s": None})

    def test_attempt_and_run_boundaries(self):
        a, b = crossing("a"), crossing("b")
        b.rows[4]["attempt"] = 3
        del a.rows[4]
        data = transit(a, b)
        self.assertNotIn("paired", data["counts"])
        self.assertEqual(data["counts"]["incomplete"], 3)
        self.assertIsNone(data["request_to_ready"]["p95_s"])
        data = review.report([crossing(str(i), chapter=i) for i in range(2, 6)], "test")
        for i in range(2, 6):
            self.assertEqual(data["transitions"][f"transit{i}"]["counts"]["paired"], 1)

    def test_gate_returns_and_zero_tenths(self):
        a = Synthetic("a").add("request", chapter=3)
        for result in ("present", "unresolved", "back"):
            a.add("gate", chapter=3, result=result, site="entry", origin="first")
        a.add("cancel", chapter=3, reason="blocked")
        a.ready(2, chapter=2)
        for result in ("present", "back"):
            a.add("gate", 2, chapter=2, result=result, site="wheels", origin="first")
        a.end("menu", attempt=2, chapter=2, step="d54_m2_core")
        data = review.report([a, crossing("0", phase="skip", first=0, terminal=0)], "test")
        two, three = data["chapters"][1:3]
        self.assertEqual(three["gate"]["returned_before_ready"], 1)
        self.assertEqual(three["exits"], 0)
        self.assertEqual(two["gate"]["returned_before_ready"], 0)
        self.assertEqual(two["exits_after_gate_back"], 1)
        self.assertEqual(data["transitions"]["transit2"]["picture_interval"]["p50_s"], 0)


class DebriefTests(unittest.TestCase):
    def test_display_empty_quality_and_input_safety(self):
        empty = review.report([])
        out = io.StringIO()
        review.display(empty, "html", out)
        html = out.getvalue()
        self.assertIn("没有可玩样本", html)
        for value in dashboard.QUALITY.values():
            self.assertIn(value, html)
        self.assertNotIn("0/0", html)
        self.assertNotIn("<script", html)
        self.assertFalse(re.search(r"https?:|@import|url\(|<iframe|<form|<input", html, re.I))
        self.assertEqual(dashboard.fraction(2, 1, rate=True), "—")
        self.assertEqual(dashboard.fraction(0, 0), "—")

    def test_duplicate_malformed_and_injected_values(self):
        trail = crossing("e")
        hostile = '<img src=x onerror="leak()">'
        trail.rows.extend(["[]", "{", dict(trail.rows[2], name=hostile), dict(trail.rows[3], phase=hostile)])
        data = review.report([trail, trail], "test")
        self.assertEqual(data["quality"]["bad_lines"], 8)
        self.assertEqual(data["quality"]["duplicate_rows"], 10)
        self.assertEqual(data["chapters"][1]["ready"], 1)
        data["quality"][hostile] = 1
        data["films"][hostile] = {}
        data["chapters"][1]["death_areas"][hostile] = 1
        data["chapters"][1]["request_to_ready"]["p50_s"] = hostile
        html = dashboard.render(data)
        self.assertNotIn(trail.run, html)
        self.assertNotIn("leak", html)
        self.assertNotRegex(html, r"(?<![.\d])(?:10[1-9]|1[1-9]\d|[2-9]\d\d)(?:\.\d+)?%")
        data["channel"] = hostile
        with self.assertRaises(ValueError):
            dashboard.render(data)

    def test_anonymous_qa_aggregates_stay_separate(self):
        pressure = json.loads((QA / "analytics/controlled.json").read_text())
        self.assertEqual(sum(c["ready"] for c in pressure["chapters"]), 15)
        for filename in ("aggregate.json", "aggregate-alternate.json"):
            route = json.loads((QA / "verification/journey" / filename).read_text())
            ch = route["chapters"]
            self.assertEqual(sum(c["wins"] for c in ch), 5)
            self.assertEqual(sum(c.get("next_ready", 0) for c in ch), 4)
            self.assertEqual([ch[0]["pass_observed"], ch[0]["natural"]["pass_observed"]], [.5, 1])
            self.assertEqual(ch[0]["by_source"]["replay"]["exits"], 1)
            self.assertIn("旧汇总", dashboard.render(route))
        with self.assertRaises(ValueError):
            dashboard.examples(review.report([]), pressure)

    def test_web_page_csp_and_allowlist_match(self):
        page = (TOOLS / "local_review.html").read_text()
        script = re.search(r"<script>(.*?)</script>", page, re.S).group(1)
        digest = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
        self.assertIn("script-src 'sha256-" + digest + "'", page)
        self.assertNotRegex(script, r"fetch\(|postMessage|XMLHttpRequest|sendBeacon|localStorage|document.cookie|\.getAll\(|\.openCursor\(")
        schema = json.loads(re.search(r"const schema = (.+);", script).group(1))
        expected = dict(channels=review.CHANNELS, events=review.EVENTS, tokens=review.TOKENS,
                        numbers=review.NUMBERS, required=review.REQUIRED,
                        groups=dict(combat=review.COUNTERS, fire=review.GUNS, route=review.ROUTE),
                        terminals=review.TERMINALS, other=review.OTHER)
        self.assertEqual(schema, json.loads(json.dumps(expected, default=sorted)))

    def test_paired_sample_matches_both_anonymous_inputs(self):
        base = QA / "analytics"
        route = json.loads((base / "paired-journey.json").read_text())
        pressure = json.loads((base / "controlled.json").read_text())
        self.assertEqual((base / "field-review.html").read_text(),
                         dashboard.examples(route, pressure) + "\n")
        for i, phase in enumerate(("skip", "finish", "finish", "finish"), 2):
            sample = route["transitions"][f"transit{i}"]
            self.assertEqual(sample["counts"][phase], 1)
            self.assertEqual(sample["counts"]["paired"], 1)
            stages = ("before_picture", "picture_interval", "after_picture")
            self.assertAlmostEqual(sum(sample[key]["p50_s"] for key in stages),
                                   sample["load_to_ready"]["p50_s"])
        self.assertEqual(sum(c["next_ready"] for c in route["chapters"][:-1]), 4)


if __name__ == "__main__":
    unittest.main()

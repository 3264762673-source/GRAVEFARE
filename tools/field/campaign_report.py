#!/usr/bin/env python3
"""Offline field review. Read only explicitly supplied local campaign journals."""

import argparse
import csv
import json
import math
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path


CHAPTERS = range(1, 6)
CHANNELS = ("release", "test", "preview")
SOURCES = {"select", "next", "restart", "replay", "restored"}
EVENTS = set("launch stop limit request cancel load mount reuse visible ready action step "
             "checkpoint roll_call death revive continue gate film end".split())
TERMINALS = {"win", "menu", "restart", "failed", "quit", "replace"}
OTHER = {"none", "unknown", "other"}
STEPS = {
    prefix + value
    for prefix, words in (
        ("d54_m1_", "gallery gallery_fight lever bridge cross relay hold return bell clear exit"),
        ("d54_m2_", "valves valve second core exit"),
        ("m3_", "escort switch1 switch2 door lift repair"),
        ("d54_m4_", "descend clear core extract power brute lift ride lever evac"),
        ("m5_", "core lever bridge board ride"),
    )
    for value in words.split()
}
TOKENS = {
    "source": SOURCES,
    "step": STEPS | OTHER,
    "checkpoint": set("bridge relay m2_valve_low m2_valve_high m3_s1 m3_s2 grate core top".split()) | OTHER,
    "area": set("core deck gallery entry low_pass pump tunnel ground_north ground_south "
                "hall lift bottom rim ring_high grate_walk ring_mid ring_low objective".split()) | OTHER,
    "cause": set("xeno xeno_spitter xeno_winged xeno_brute xeno_brute_boss xeno_bloater "
                 "xeno_witch scroller fall steam d54_steam molten lava fire train crush hazard void explosion".split()) | OTHER,
    "control": {"desktop", "touch"},
    "quality": {"high", "medium", "low", "auto", "other"},
    "result": {"present", "approved", "unresolved", "preview", "back"},
    "origin": {"first", "retry", "recheck"},
    "site": {"wheels", "entry"},
    "reason": TERMINALS | {"back", "blocked", "load_error"},
    "film": {"opening", "ending", "replay", "transit2", "transit3", "transit4", "transit5"},
    "phase": {"start", "first", "skip", "finish", "close", "fail"},
    "action": {"move", "attack", "guide"},
    "sdk": {"off", "admitted", "limited", "declined"},
    "valve_first": {"high", "low"},
    "switch_first": {"s1", "s2"},
    "path": {"wing", "yard"},
}
COUNTERS = set("shots hits melee kicks kills damage healing pickups ammo_taken reload_starts "
               "empty_reload reloads switches dry executions".split())
GUNS = set("bolter rail heavy_minigun glock17 ak74n mp133 other".split())
ROUTE = set("peak_enemies armor_gained valves valve_first switch_first switches cart_down "
            "repairs brake recoveries path weight catches departure_alive".split())
NUMBERS = set("tick seq chapter attempt prior wait active load life deaths frames hitches gaps "
              "elapsed hints admitted limited declined".split())
REQUIRED = {
    "ready": {"wait", "load", "assist", "control", "quality"},
    "end": {"reason", "life", "deaths", "active", "step"},
    "step": {"step", "active"}, "checkpoint": {"checkpoint", "active"},
    "gate": {"site", "result", "origin"}, "film": {"film", "phase", "elapsed"},
    "death": {"step", "area", "cause", "life", "active"},
    "action": {"action", "active"}, "continue": {"life", "active"},
    "cancel": {"reason"},
}


def number(value):
    return type(value) is int and 0 <= value <= 2**53 - 1


def safe_fields(row, allowed, numeric):
    for key, value in row.items():
        if key not in allowed:
            return False
        if key in TOKENS:
            if not isinstance(value, str) or value not in TOKENS[key]:
                return False
        elif key in {"assist", "weight", "brake"}:
            if type(value) is not bool:
                return False
        elif key in numeric and not number(value):
            return False
    return True


def valid(row):
    if not isinstance(row, dict) or type(row.get("version")) is not int or row["version"] != 1:
        return False
    if row.get("channel") not in CHANNELS or not re.fullmatch("[a-f0-9]{24}", str(row.get("run", ""))):
        return False
    event = row.get("event")
    if not isinstance(event, str) or event not in EVENTS or not isinstance(row["run"], str):
        return False
    if not REQUIRED.get(event, set()) <= row.keys() or not {"seq", "tick"} <= row.keys():
        return False
    allowed = NUMBERS | TOKENS.keys() | {"run", "version", "channel", "event", "assist", "combat", "fire", "route"}
    if not safe_fields(row, allowed, NUMBERS) or row["seq"] < 1:
        return False
    for name, keys in (("combat", COUNTERS), ("fire", GUNS), ("route", ROUTE)):
        fields = row.get(name, {})
        if not isinstance(fields, dict) or not safe_fields(fields, keys, keys):
            return False
    if event in {"launch", "limit", "stop"}:
        return "attempt" not in row
    if row.get("chapter") not in CHAPTERS or row.get("attempt", 0) < 1 or "source" not in row:
        return False
    chapter = row["chapter"]
    step = row.get("step", "none")
    prefix = ("d54_m1_", "d54_m2_", "m3_", "d54_m4_", "m5_")[chapter - 1]
    if step not in OTHER and not step.startswith(prefix):
        return False
    stops = ({"bridge", "relay"}, {"m2_valve_high", "m2_valve_low"}, {"m3_s1", "m3_s2"},
             {"grate", "core", "top"}, {"core", "bridge"})
    if row.get("checkpoint", "none") not in stops[chapter - 1] | OTHER:
        return False
    if event == "film":
        return row["film"] in ({"opening"}, {"transit2"}, {"transit3"}, {"transit4"},
                               {"transit5", "ending", "replay"})[chapter - 1]
    if event == "end":
        return row["reason"] in TERMINALS and row["life"] > 0
    if event == "cancel":
        return row["reason"] not in TERMINALS
    if event == "gate":
        return row["chapter"] >= 2 and (row["site"] == "wheels") == (row["chapter"] == 2)
    return True


def read_runs(paths, channel, quality):
    grouped = defaultdict(dict)
    for path in paths:
        with path.open("rb") as stream:
            for line in stream:
                try:
                    if len(line) > 8192:
                        raise ValueError
                    row = json.loads(line)
                    if not valid(row):
                        raise ValueError
                except (ValueError, RecursionError, TypeError, UnicodeError):
                    quality["bad_lines"] += 1
                    continue
                if row["channel"] != channel:
                    quality["excluded_rows"] += 1
                    continue
                run, seq = grouped[row["run"]], row["seq"]
                if seq not in run:
                    run[seq] = row
                elif run[seq] == row:
                    quality["duplicate_rows"] += 1
                else:
                    # No file ordering can decide which of two different
                    # observations with the same sequence is trustworthy.
                    run[seq] = None
                    quality["conflicts"] += 1
    for run, slots in grouped.items():
        rows = [slots[i] for i in sorted(slots) if slots[i] is not None]
        if not rows:
            continue
        quality["launches"] += 1
        quality["missing_sequence"] += rows[-1]["seq"] - len(rows)
        if rows[0]["event"] != "launch":
            quality["missing_launch"] += 1
        if rows[-1]["event"] == "limit":
            quality["capped"] += 1
        elif rows[-1]["event"] != "stop":
            quality["unclosed"] += 1
        last_tick = 0
        for row in rows:
            if row["tick"] < last_tick:
                quality["clock_reversed"] += 1
            last_tick = max(last_tick, row["tick"])
        yield run, rows


def ratio(n, d):
    return round(n / d, 4) if d else None


def timing(tenths):
    ordered = sorted(tenths)

    def percentile(p):
        return ordered[math.ceil(len(ordered) * p) - 1] / 10 if ordered else None

    return {"n": len(ordered), "p50_s": percentile(.5), "p95_s": percentile(.95)}


def one(rows, event, quality):
    matches = [row for row in rows if row["event"] == event]
    if len(matches) > 1:
        quality["repeated_" + event] += len(matches) - 1
    return matches[0] if matches else {}


def analyze_attempt(key, rows, quality):
    """One ordinal per launch. Preserve uncertainty including contradictory endings."""
    request = one(rows, "request", quality)
    ready = one(rows, "ready", quality)
    end = one(rows, "end", quality)
    if not request:
        quality["missing_request"] += 1
    if ready and any(r["event"] == "cancel" for r in rows):
        quality["cancelled_ready"] += 1
        ready, end = {}, {}
    if ready and request and ready["seq"] <= request["seq"]:
        quality["reversed_request"] += 1
        ready, end = {}, {}
    if not ready and end and end["reason"] == "win":
        quality["win_without_ready"] += 1
    if len({r["chapter"] for r in rows}) > 1:
        quality["mixed_chapters"] += 1
        return None
    if end and (end["seq"] < ready.get("seq", 0) or
                len({r["reason"] for r in rows if r["event"] == "end"}) > 1):
        quality["ambiguous_outcome"] += 1
        end = {}
    live = [r for r in rows if ready and ready["seq"] < r["seq"] <= end.get("seq", rows[-1]["seq"])]
    events = Counter(r["event"] for r in rows)
    if ready and not (events["reuse"] or events["mount"]):
        quality["ready_without_mount"] += 1
    if ready and not events["visible"]:
        quality["missing_visible"] += 1
    if ready and not end:
        quality["open_attempts"] += 1
    dead_lives = set()
    continued = set()
    panel, returned = False, False
    steps = []
    previous = "none"
    for row in live:
        event = row["event"]
        if event == "gate":
            if row["result"] == "present":
                panel = True
            elif row["result"] in {"approved", "back"}:
                returned |= panel and row["result"] == "back"
                panel = False
        elif event in {"death", "continue"}:
            seen = dead_lives if event == "death" else continued
            if row["life"] in seen:
                quality["repeated_" + event] += 1
            seen.add(row["life"])
        elif event == "step" and row["step"] != previous:
            previous = row["step"]
            steps.append(row)
    if end and len(dead_lives) != end["deaths"]:
        quality["death_count_mismatch"] += 1
    if any(life - 1 not in dead_lives for life in continued):
        quality["unmatched_continue"] += 1
    deaths = max(len(dead_lives), end.get("deaths", 0))
    return dict(key=key, rows=rows, events=events, chapter=rows[0]["chapter"],
                request=request, ready=ready, end=end, live=live, deaths=deaths, returned=returned,
                continued=len(continued), steps=steps, reason=end.get("reason", "open"),
                source=(ready or rows[-1])["source"], action=one(live, "action", quality))


def summarize(items):
    reasons = Counter(item["reason"] for item in items)
    n, wins, unknown = len(items), reasons["win"], reasons["open"]
    first = sum(a["reason"] == "win" and not a["deaths"] and a["end"]["life"] == 1
                and not a["continued"] for a in items)
    exits = reasons["menu"] + reasons["quit"] + reasons["replace"]
    return {
        "ready": n, "wins": wins, "first_life_wins": first, "resolved": n - unknown,
        "open": unknown, "exits": exits, "failed": reasons["failed"],
        "exits_after_gate_back": sum(item["reason"] == "menu" and item["returned"] for item in items),
        "restart": reasons["restart"], "continues": sum(a["continued"] for a in items),
        "deaths": sum(a["deaths"] for a in items), "pass_observed": ratio(wins, n),
        "pass_resolved": ratio(wins, n - unknown), "first_life_rate": ratio(first, n),
        "open_rate": ratio(unknown, n), "ends": dict(reasons),
    }


def objectives(items, quality):
    stage, dwell, cause, areas, stops = defaultdict(Counter), defaultdict(list), Counter(), Counter(), defaultdict(Counter)
    for item in items:
        seen = set()
        steps, end = item["steps"], item["end"]
        for index, row in enumerate(steps):
            step = row["step"]
            stage[step]["visits"] += 1
            stage[step]["revisit" if step in seen else "reached"] += 1
            seen.add(step)
            after = steps[index + 1] if index + 1 < len(steps) else end
            if after:
                delta = after["active"] - row["active"]
                if delta < 0:
                    quality["negative_dwell"] += 1
                else:
                    dwell[step].append(delta)
        last = end.get("step", steps[-1]["step"] if steps else "none")
        if item["reason"] != "win":
            terminal = {"open": "open", "restart": "restart", "failed": "failed"}.get(item["reason"], "exit")
            if last in seen:
                stage[last][terminal] += 1
            else:
                quality["terminal_without_step"] += 1
                stage["unknown"][terminal] += 1
        deaths, lives = set(), set()
        for row in item["live"]:
            event = row["event"]
            cp = row.get("checkpoint", "none")
            if event == "death" and row["life"] not in deaths:
                deaths.add(row["life"])
                cause[row["cause"]] += 1
                area = row["step"] if row["area"] == "objective" else row["area"]
                areas[area] += 1
                stage[row["step"]]["deaths"] += 1
                stops[cp]["deaths"] += 1
            elif event == "continue" and row["life"] not in lives:
                lives.add(row["life"])
                stops[cp]["continued"] += 1
            elif event == "checkpoint":
                stops[cp]["reached"] += 1
            elif event == "roll_call":
                stage["roll_call"]["reached"] += 1
    for name, counts in stage.items():
        counts["dwell"] = timing(dwell[name])
        counts["exit_rate"] = ratio(counts["exit"], counts["reached"])
    return {"objectives": dict(stage), "checkpoints": dict(stops),
            "death_causes": dict(cause), "death_areas": dict(areas)}


def screenings(items, quality):
    by_kind, first, watch = defaultdict(Counter), defaultdict(list), defaultdict(list)
    for item in items:
        current = {}
        for row in item["rows"]:
            if row["event"] != "film":
                continue
            kind, phase = row["film"], row["phase"]
            counts = by_kind[kind]
            if phase == "start":
                if kind in current:
                    counts["open"] += 1
                current[kind] = None
                counts["starts"] += 1
            elif kind not in current:
                quality["unpaired_film"] += 1
            elif phase == "first":
                if current[kind] is None:
                    current[kind] = row["elapsed"]
                    counts["visible"] += 1
                    first[kind].append(row["elapsed"])
                else:
                    quality["repeated_first"] += 1
            else:
                drawn = current.pop(kind)
                if drawn is None:
                    counts["before_draw_" + phase] += 1
                else:
                    counts[phase] += 1
                    if row["elapsed"] >= drawn:
                        watch[kind].append(row["elapsed"] - drawn)
        for kind in current:
            by_kind[kind]["open"] += 1
    for kind, counts in by_kind.items():
        counts["skip_rate"] = ratio(counts["skip"], counts["visible"])
        counts["first_frame"] = timing(first[kind])
        counts["visible_duration"] = timing(watch[kind])
    return dict(by_kind)


def transit_pair(item, movie):
    """One destination attempt, one load and one projection. Never join medians.

    All picture offsets below share the load origin. The request origin also
    includes any time spent waiting for access or choosing a saved game.
    """
    events, rows = item["events"], item["rows"]
    if events["reuse"]:
        return "warm_reuse", {}
    if not movie:
        return "no_movie", {}
    starts = [r for r in movie if r["phase"] == "start"]
    pictures = [r for r in movie if r["phase"] == "first"]
    ends = [r for r in movie if r["phase"] in {"finish", "skip", "close", "fail"}]
    if any(len(group) > 1 for group in (starts, pictures, ends)) or any(
            events[key] > 1 for key in ("request", "load", "ready", "visible")):
        return "ambiguous", {}
    if not starts or not ends or not item["request"] or not events["load"]:
        return "incomplete", {}
    request = item["request"]
    load = next(r for r in rows if r["event"] == "load")
    start, end, ready = starts[0], ends[0], item["ready"]
    chain = [request, load, start, *pictures, end]
    if ready:
        chain.append(ready)
    if any(a["seq"] >= b["seq"] for a, b in zip(chain, chain[1:])):
        return "out_of_order", {}
    reveal = next((r for r in rows if r["event"] == "visible"), ready)
    if reveal and reveal is not ready:
        chain.append(reveal)
        chain.sort(key=lambda r: r["seq"])
    for field in ("tick", "load", "wait", "elapsed"):
        offsets = [r[field] for r in chain if field in r]
        if any(a > b for a, b in zip(offsets, offsets[1:])):
            return "out_of_order", {}
    if not pictures:
        if end["phase"] == "finish":
            return "incomplete", {}
        return ("before_draw_fail" if end["phase"] == "fail" else "before_draw_stop"), {}
    if not ready:
        return "incomplete", {}
    first = pictures[0]
    if not first["seq"] < reveal["seq"] <= ready["seq"]:
        return "out_of_order", {}
    # A recorded gameplay picture bounds the interval even if the terminal
    # callback ran later. A mount alone says nothing about visibility.
    last = reveal if reveal["seq"] < end["seq"] else end
    if any("load" not in r for r in (first, last, end, ready)):
        return "incomplete", {}
    if any(r["wait"] < r["load"] for r in chain if "wait" in r and "load" in r):
        return "out_of_order", {}
    measures = {
        "request_to_ready": ready["wait"],
        "load_to_ready": ready["load"],
        "before_picture": first["load"],
        "picture_interval": last["load"] - first["load"],
        "after_picture": ready["load"] - last["load"],
    }
    # Subtracting rounded offsets with different origins can add one tick.
    if "wait" in load:
        measures["before_load"] = load["wait"]
    return end["phase"], measures


def transitions(items):
    result = {}
    for chapter in range(2, 6):
        name = f"transit{chapter}"
        counts, samples = Counter(), defaultdict(list)
        for item in items:
            if item["chapter"] != chapter:
                continue
            movie = [r for r in item["rows"] if r["event"] == "film" and r["film"] == name]
            counts["attempts"] += 1
            counts["triggered"] += bool(movie)
            category, measures = transit_pair(item, movie)
            counts[category] += 1
            if measures:
                counts["paired"] += 1
                for key, value in measures.items():
                    samples[key].append(value)
        stats = {}
        for key in ("request_to_ready", "load_to_ready", "before_load",
                    "before_picture", "picture_interval", "after_picture"):
            values = samples[key]
            stats[key] = timing(values)
            if key.endswith("_to_ready"):
                stats[key]["s20_to_30"] = sum(200 <= n <= 300 for n in values)
                stats[key]["over_30s"] = sum(n > 300 for n in values)
        result[name] = {"counts": dict(counts), **stats}
    return result


def gates(items, quality):
    results = Counter(returned_before_ready=0)
    decisions = []
    for item in items:
        pending = False
        returned = False
        for row in item["rows"]:
            if row["event"] != "gate":
                continue
            result = row["result"]
            results[result] += 1
            if result == "present":
                if pending:
                    quality["repeated_gate_panel"] += 1
                pending = True
            if result in {"back", "approved"}:
                if not pending:
                    quality["gate_without_panel"] += 1
                elif result == "back":
                    results["paired_backs"] += 1
                    returned = True
                pending = False
            if result in {"approved", "unresolved"}:
                results[row["origin"] + "_checks"] += 1
                results["checks"] += 1
                if row["origin"] == "first" and "wait" in row:
                    decisions.append(row["wait"])
        if pending:
            results["open_panels"] += 1
        if returned and not item["ready"]:
            results["returned_before_ready"] += 1
    results["first_check_wait"] = timing(decisions)
    results["approval_per_check"] = ratio(results["approved"], results["checks"])
    results["back_per_panel"] = ratio(results["paired_backs"], results["present"])
    return dict(results)


def friction(items):
    totals, shots, paths, features = Counter(), Counter(), Counter(), Counter()
    active, peak = [], []
    for item in items:
        # Snapshots are cumulative. Only include closed attempts here.
        end = item["end"]
        if not end:
            continue
        active.append(end["active"])
        totals.update(end.get("combat", {}))
        shots.update(end.get("fire", {}))
        for key in ("frames", "hitches", "gaps", "hints"):
            totals[key] += end.get(key, 0)
        route = end.get("route", {})
        if "peak_enemies" in route:
            peak.append(route["peak_enemies"])
        for key in ("cart_down", "repairs", "catches", "recoveries", "armor_gained"):
            if key in route:
                features[key] += route[key]
        for key in ("weight", "brake", "path"):
            if key in route:
                paths[f"{key}_{str(route[key]).lower()}"] += 1
        if "departure_alive" in route:
            features["boarded"] += 1
            features["enemies_at_boarding"] += route["departure_alive"]
        if item["source"] != "restored":
            for key in ("valve_first", "switch_first"):
                if key in route:
                    paths[key + "_" + route[key]] += 1
    return {"closed_samples": len(active), "totals": dict(totals), "shots_by_weapon": dict(shots),
            "active": timing(active), "route_counts": dict(features), "routes": dict(paths),
            "peak_enemies_max": max(peak, default=None),
            "hitches_per_1000_frames": ratio(1000 * totals["hitches"], totals["frames"])}


def chapter_report(chapter, all_items, quality):
    attempts = [a for a in all_items if a["chapter"] == chapter]
    eligible = [a for a in attempts if a["ready"]]
    summary = summarize(eligible)
    first_picture, loading_picture = [], []
    for item in attempts:
        for row in item["rows"]:
            if row["event"] == "visible" or (row["event"] == "film" and row["phase"] == "first"
                    and row["film"] not in {"ending", "replay"}):
                if "wait" in row:
                    first_picture.append(row["wait"])
                if "load" in row and item["events"]["load"]:
                    loading_picture.append(row["load"])
                break
    summary.update(
        chapter=chapter, requests=sum(bool(a["request"]) for a in attempts),
        cancelled=sum(bool(a["events"]["cancel"]) for a in attempts),
        mounted=sum(bool(a["events"]["mount"]) for a in attempts),
        reused=sum(bool(a["events"]["reuse"]) for a in attempts),
        visible=sum(bool(a["events"]["visible"]) for a in attempts),
        before_ready_end=sum(bool(a["end"]) and not a["ready"] for a in attempts),
        pending_request=sum(not a["ready"] and not a["events"]["cancel"] and not a["end"] for a in attempts),
        ready_from_request=ratio(sum(bool(a["request"]) for a in eligible), sum(bool(a["request"]) for a in attempts)),
        actions=sum(bool(a["action"]) for a in eligible),
        natural=summarize([a for a in eligible if a["source"] in {"select", "next"}]),
        request_to_first_picture=timing(first_picture),
        load_to_first_picture=timing(loading_picture),
        first_action=timing(a["action"]["active"] for a in eligible if a["action"]),
        request_to_ready=timing(a["ready"]["wait"] for a in eligible),
        load_to_ready=timing(a["ready"]["load"] for a in eligible if a["events"]["load"]),
        request_to_visible=timing(r["wait"] for a in attempts for r in a["rows"]
                                  if r["event"] == "visible" and "wait" in r),
        by_source={s: summarize([a for a in eligible if a["source"] == s]) for s in sorted(SOURCES)},
        by_control={s: summarize([a for a in eligible if a["ready"]["control"] == s])
                    for s in ("touch", "desktop")},
        by_assist={str(v): summarize([a for a in eligible if a["ready"]["assist"] is v])
                   for v in (True, False)},
        quality_setting=Counter(a["ready"]["quality"] for a in eligible),
        combat=friction(eligible), gate=gates(attempts, quality),
    )
    summary.update(objectives(eligible, quality))
    if chapter < 5:
        won = {a["key"]: a["end"]["seq"] for a in eligible if a["reason"] == "win"}
        requested, playable = set(), set()
        for item in all_items:
            if item["chapter"] != chapter + 1 or item["request"].get("source") != "next":
                continue
            prior = (item["key"][0], item["request"].get("prior"))
            if prior in won and prior[1] < item["key"][1] and won[prior] < item["request"]["seq"]:
                requested.add(prior)
                if item["ready"]:
                    playable.add(prior)
            else:
                quality["unmatched_next"] += 1
        summary.update(next_requested=len(requested), next_ready=len(playable),
                       next_rate=ratio(len(playable), len(won)))
    return summary


def report(paths, channel="release"):
    quality = Counter({"bad_lines": 0, "duplicate_rows": 0, "conflicts": 0,
                       "unclosed": 0, "capped": 0, "open_attempts": 0})
    grouped = defaultdict(list)
    sdk = Counter()
    for run, rows in read_runs(paths, channel, quality):
        for row in rows:
            if "sdk" in row:
                sdk[row["sdk"]] += 1
            if "attempt" in row:
                grouped[(run, row["attempt"])].append(row)
    items = [analyze_attempt(k, rows, quality) for k, rows in grouped.items()]
    items = [item for item in items if item]
    chapters = [chapter_report(chapter, items, quality) for chapter in CHAPTERS]
    films = screenings(items, quality)
    return {"schema": 1, "channel": channel, "quality": dict(quality), "sdk_local": dict(sdk),
            "chapters": chapters, "films": films, "transitions": transitions(items)}


def display(data, style, target):
    if style == "html":
        if __package__:
            from .campaign_dashboard import render
        else:
            from campaign_dashboard import render
        print(render(data), file=target)
        return
    if style == "json":
        json.dump(data, target, indent=2, sort_keys=True, ensure_ascii=False)
        print(file=target)
        return
    columns = ("chapter requests cancelled pending_request mounted reused visible ready actions "
               "wins first_life_wins first_life_rate pass_observed resolved pass_resolved "
               "open open_rate exits failed restart deaths continues next_requested next_ready next_rate").split()
    if style == "csv":
        writer = csv.writer(target)
        writer.writerow(["channel", *columns, "load_n", "load_p50_s", "load_p95_s"])
        for row in data["chapters"]:
            wait = row["load_to_ready"]
            writer.writerow([data["channel"], *[row.get(key) for key in columns],
                             wait["n"], wait["p50_s"], wait["p95_s"]])
        return

    def percent(value):
        return "—" if value is None else f"{value:.1%}"

    def seconds(dist):
        return "—" if not dist["n"] else f"{dist['p50_s']}/{dist['p95_s']}"

    print("样本", data["channel"], "｜按可玩尝试计数，非独立玩家", file=target)
    print("章  请求  可玩  胜  首命胜   观察通过  已决通过  未决  主动离场  重开  死亡  继续  续章/胜  载入起至可玩P50/P95秒（含剧情和途中核验）", file=target)
    for r in data["chapters"]:
        onward = f"{r['next_ready']}/{r['wins']}" if r["chapter"] < 5 else "—"
        print(f"{r['chapter']:>2} {r['requests']:>5} {r['ready']:>5} {r['wins']:>3} "
              f"{r['first_life_wins']:>6} {percent(r['pass_observed']):>9} "
              f"{percent(r['pass_resolved']):>9} {r['open']:>5} {r['exits']:>7} "
              f"{r['restart']:>5} {r['deaths']:>5} {r['continues']:>5} {onward:>7} "
              f"{seconds(r['load_to_ready']):>13}", file=target)
    for row in data["chapters"]:
        if not row["requests"] and not row["ready"]:
            continue
        print(f"\n第 {row['chapter']} 章", file=target)
        print("按入口的胜/可玩", "  ".join(f"{k} {v['wins']}/{v['ready']}"
              for k, v in row["by_source"].items() if v["ready"]), file=target)
        print("载入至首幅内容 P50/P95 秒", seconds(row["load_to_first_picture"]),
              "｜请求至可玩", seconds(row["request_to_ready"]),
              "｜验票返回后离场", row["exits_after_gate_back"], file=target)
        print("首次动作", row["actions"], "次，P50/P95 秒", seconds(row["first_action"]),
              "｜死亡地点", row["death_areas"], file=target)
        for name, detail in row["objectives"].items():
            print(f"  {name}   到达 {detail.get('reached', 0)}   回到目标 {detail.get('revisit', 0)}"
                  f"   离场 {detail.get('exit', 0)}   重开 {detail.get('restart', 0)}"
                  f"   未决 {detail.get('open', 0)}   死亡 {detail.get('deaths', 0)}"
                  f"   停留 P50/P95 秒 {seconds(detail['dwell'])}", file=target)
        if row["chapter"] >= 2:
            gate = row["gate"]
            print("阀后核验" if row["chapter"] == 2 else "入章核验",
                  " ".join(f"{key} {gate.get(key, 0)}" for key in (
                      "present", "approved", "unresolved", "back", "retry_checks", "recheck_checks", "preview"
                  )), file=target)
        combat = row["combat"]
        print("已决战斗", combat["totals"], "｜路线", combat["routes"], combat["route_counts"], file=target)
    for name, counts in data["films"].items():
        print(f"\n{name}  可见后跳过 {counts.get('skip', 0)}/{counts.get('visible', 0)}"
              f"  {percent(counts['skip_rate'])}  未闭合 {counts.get('open', 0)}", file=target)
    print("\n样本质量", data["quality"], "｜SDK 本地结果", data["sdk_local"], file=target)
    if not data["quality"].get("launches"):
        print("此通道没有合格数据。请核对 --channel 和日志文件。", file=target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", nargs="+", type=Path, help="JSONL file or a field_review directory")
    parser.add_argument("--channel", choices=CHANNELS, default="release")
    parser.add_argument("--format", choices=("table", "json", "csv", "html"), default="table")
    parser.add_argument("--output", type=Path, help="Create a new local report file without overwriting")
    args = parser.parse_args()
    files = []
    for path in args.inputs:
        if path.is_dir():
            files.extend(sorted(p for p in path.glob("*.jsonl") if p.is_file() and not p.is_symlink()))
        elif path.is_file() and path.suffix == ".jsonl":
            files.append(path)
        else:
            parser.error("expected a local JSONL file or directory")
    if not files:
        parser.error("no local JSONL files found")
    try:
        data = report(files, args.channel)
        if args.output:
            with args.output.open("x", encoding="utf-8", newline="") as stream:
                display(data, args.format, stream)
        else:
            display(data, args.format, sys.stdout)
    except OSError as exc:
        parser.error(f"cannot read input or create output ({exc.strerror})")


if __name__ == "__main__":
    main()

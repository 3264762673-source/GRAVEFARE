#!/usr/bin/env python3
"""D36-PROBE report: merge encounter-trace summaries with sample.json side evidence.

Usage:
  python3 tools/probe_report.py [samples_dir] [--out-dir DIR] [--checker tools/check_squad_trace.py]

Every sample folder holds `trace.jsonl` (EncounterTrace, one attempt) and `sample.json` (written by
tests/squad/sq_probe_check.gd: player heals by source, damage events, 0.5 s health samples,
pickups with the player's health ratio, downs, supply uses). A sample counts only when
`check_squad_trace.py <trace>` returns 0; its `--summary` gives kills, damage and pickup counts.
Writes probe_report.md and probe_report.json (per sample, per cell, verdicts). Standard library
only. Hypothesis outcomes are findings, not errors: the exit code is 0 when the report was
written, 2 when no sample could be read.
"""

import argparse
import json
import os
import statistics
import subprocess
import sys

STRATEGIES = ("stand", "circle", "chase", "retreat")
LOW = 0.6
FULL = 0.999
RISK_WINDOW = 2.0


def sample_metrics(sample, summary):
    """Per-sample numbers from sample.json (`sample`) and the trace summary (`summary`)."""
    heals = sample.get("heals", [])
    by_source = {"push_core": 0.0, "supply": 0.0, "other": 0.0}
    for h in heals:
        src = h.get("source", "other")
        by_source[src if src in by_source else "other"] += float(h.get("amount", 0.0))
    damage_rows = sample.get("damage", [])
    # Window values come from sample.json (the sample window; in the charge context the trace also
    # holds the walk to the node). The trace summary totals are kept beside them as trace_*.
    windowed = "spawns" in sample
    damage = sum(float(r[1]) for r in damage_rows) if windowed else float(summary.get("damage_total", 0.0))
    heal_total = sum(by_source.values())
    hp = [float(x) for x in sample.get("hp", [])]
    pickups = sample.get("pickups", [])
    contact = [p for p in pickups if p.get("mode") == "contact"]
    health_contact = [p for p in contact if p.get("kind") == "health"]
    taken_player = sum(1 for p in contact if p.get("taker") == "player")
    taken_bot = sum(1 for p in contact if p.get("taker") == "bot")
    bot_low = sum(1 for p in health_contact if p.get("taker") == "bot" and float(p.get("player_hp", 1.0)) < LOW)
    health_low = sum(1 for p in health_contact if float(p.get("player_hp", 1.0)) < LOW)
    # X2: player pickups with player damage within RISK_WINDOW seconds before or after.
    risky = 0
    player_takes = [p for p in contact if p.get("taker") == "player"]
    for p in player_takes:
        t = float(p.get("t", 0.0))
        if any(abs(float(r[0]) - t) <= RISK_WINDOW and float(r[1]) > 0 for r in damage_rows):
            risky += 1
    picks = summary.get("pickups", {})
    if windowed:
        spawned, taken, expired = len(sample["spawns"]), len(pickups), len(sample.get("expires", []))
    else:
        spawned = sum(picks.get("spawned", {}).values())
        taken = sum(picks.get("taken", {}).values())
        expired = sum(picks.get("expired", {}).values())
    downs = sum(1 for d in sample.get("downs", []) if d.get("player"))
    return {
        "id": sample.get("id"),
        "context": sample.get("context", "landing"),
        "difficulty": sample.get("difficulty", "standard"),
        "strategy": sample.get("strategy"),
        "auto_credit": int(sample.get("auto_credit", 0)),
        "seed": int(sample.get("seed", 0)),
        "ran_s": float(sample.get("ran_s", 0.0)),
        "damage": round(damage, 2),
        "heal_total": round(heal_total, 2),
        "heal_push_core": round(by_source["push_core"], 2),
        "heal_supply": round(by_source["supply"], 2),
        "heal_other": round(by_source["other"], 2),
        "net_heal": round(heal_total - damage, 2),
        "min_hp": round(min(hp), 3) if hp else None,
        "full_share": round(sum(1 for x in hp if x >= FULL) / len(hp), 3) if hp else None,
        "low_share": round(sum(1 for x in hp if x < LOW) / len(hp), 3) if hp else None,
        "ever_low": bool(hp) and min(hp) < LOW,
        "downs": downs,
        "wiped": bool(sample.get("run_failed", False)),
        "kills": int(sample["kills"]) if "kills" in sample else int(summary.get("kills", 0)),
        "trace_damage": round(float(summary.get("damage_total", 0.0)), 2),
        "trace_kills": int(summary.get("kills", 0)),
        "hp_start": sample.get("hp_start"),
        "chase_trips": int(sample.get("chase_trips", 0)),
        "retreat_trips": int(sample.get("retreat_trips", 0)),
        "guardian_defeated": sample.get("guardian_defeated"),
        "spawned": spawned,
        "taken": taken,
        "expired": expired,
        "taken_player": taken_player,
        "taken_bot": taken_bot,
        "player_takes": len(player_takes),
        "risky_takes": risky,
        "health_contact": len(health_contact),
        "health_low": health_low,
        "bot_low": bot_low,
        "supply_uses": len(sample.get("supply_uses", [])),
    }


def _mean(values):
    values = [v for v in values if v is not None]
    return round(statistics.mean(values), 3) if values else None


def cell_metrics(rows):
    """Aggregate per-sample metrics of one (strategy, auto_credit) cell."""
    out = {"n": len(rows), "seeds": sorted(r["seed"] for r in rows)}
    for key in ("damage", "heal_total", "heal_push_core", "heal_supply", "heal_other", "net_heal",
                "min_hp", "full_share", "kills", "downs", "spawned", "taken", "expired"):
        out[key] = _mean([r[key] for r in rows])
    taken_p = sum(r["taken_player"] for r in rows)
    taken_b = sum(r["taken_bot"] for r in rows)
    spawned = sum(r["spawned"] for r in rows)
    out["player_take_share"] = round(taken_p / (taken_p + taken_b), 3) if taken_p + taken_b else None
    out["bot_take_share"] = round(taken_b / (taken_p + taken_b), 3) if taken_p + taken_b else None
    out["expire_rate"] = round(sum(r["expired"] for r in rows) / spawned, 3) if spawned else None
    out["wipes"] = sum(1 for r in rows if r["wiped"])
    out["downs_total"] = sum(r["downs"] for r in rows)
    return out


def verdicts(samples):
    """Hypothesis verdicts from per-sample metrics (list of dicts). Findings, never errors."""
    by = {}
    for r in samples:
        by.setdefault((r["strategy"], r["auto_credit"]), {})[r["seed"]] = r
    v = {}
    # Falsifiable hypothesis: chase vs retreat net heal, landed (auto 0), positive in >= 4 of 5 seeds.
    chase, retreat = by.get(("chase", 0), {}), by.get(("retreat", 0), {})
    seeds = sorted(set(chase) & set(retreat))
    diffs = {s: round(chase[s]["net_heal"] - retreat[s]["net_heal"], 2) for s in seeds}
    positive = sum(1 for d in diffs.values() if d > 0)
    need = 4 if len(seeds) >= 5 else max(1, (len(seeds) * 4 + 4) // 5)
    v["falsifiable"] = {
        "seeds": seeds, "net_heal_diff": diffs, "positive": positive, "needed": need,
        "holds": bool(seeds) and positive >= need,
        "complete": len(seeds) >= 5,
        "chase_downs": sum(chase[s]["downs"] for s in seeds),
        "retreat_downs": sum(retreat[s]["downs"] for s in seeds),
    }
    # H1: chase vs stand gap (damage taken, kills, window length = clear time in the charge context,
    # where the window ends when the guardian falls) shrinks by >= 50 % with auto credit.
    h1 = {}
    for metric in ("damage", "kills", "ran_s"):
        gaps = {}
        for auto in (0, 1):
            c, s = by.get(("chase", auto), {}), by.get(("stand", auto), {})
            common = sorted(set(c) & set(s))
            if common:
                gaps[auto] = round(statistics.mean(c[k][metric] - s[k][metric] for k in common), 3)
        entry = {"gap_landed": gaps.get(0), "gap_auto": gaps.get(1)}
        if 0 in gaps and 1 in gaps and abs(gaps[0]) > 1e-9:
            entry["shrink"] = round(1.0 - abs(gaps[1]) / abs(gaps[0]), 3)
            entry["holds"] = entry["shrink"] >= 0.5
        else:
            entry["shrink"] = None
            entry["holds"] = None
        h1[metric] = entry
    v["H1"] = h1
    # H3: stand / retreat never wipe within the sample (landed and auto).
    h3 = {}
    for strat in ("stand", "retreat"):
        rows = [r for (s, _a), cell in by.items() if s == strat for r in cell.values()]
        h3[strat] = {"samples": len(rows), "wipes": sum(1 for r in rows if r["wiped"]),
                     "player_downs": sum(r["downs"] for r in rows)}
    h3["holds"] = all(h3[s]["wipes"] == 0 for s in ("stand", "retreat")) and any(h3[s]["samples"] for s in ("stand", "retreat"))
    v["H3"] = h3
    # X1: full-health share > 70 % or the player never fell below 60 %.
    all_rows = list(samples)
    full = [r["full_share"] for r in all_rows if r["full_share"] is not None]
    v["X1"] = {
        "full_share_mean": _mean(full),
        "samples_full_over_70": sum(1 for x in full if x > 0.7),
        "samples_never_low": sum(1 for r in all_rows if not r["ever_low"]),
        "samples": len(all_rows),
        "hit": (_mean(full) or 0) > 0.7,
    }
    # How often the context made health tight and how often the errands really triggered.
    v["low_health"] = {
        "samples": len(all_rows),
        "ever_below_60": sum(1 for r in all_rows if r["ever_low"]),
        "chase_samples_triggered": sum(1 for r in all_rows if r["strategy"] == "chase" and r.get("chase_trips", 0) > 0),
        "chase_trips": sum(r.get("chase_trips", 0) for r in all_rows if r["strategy"] == "chase"),
        "retreat_samples_triggered": sum(1 for r in all_rows if r["strategy"] == "retreat" and r.get("retreat_trips", 0) > 0),
        "retreat_trips": sum(r.get("retreat_trips", 0) for r in all_rows if r["strategy"] == "retreat"),
    }
    # X2: share of player pickups with player damage within 2 s (contact mode only).
    takes = sum(r["player_takes"] for r in all_rows)
    risky = sum(r["risky_takes"] for r in all_rows)
    v["X2"] = {"player_takes": takes, "risky": risky,
               "share": round(risky / takes, 3) if takes else None,
               "hit": bool(takes) and risky / takes > 0.5}
    # X3: bot share of health-core pickups taken while the player was below 60 %.
    low = sum(r["health_low"] for r in all_rows)
    bot_low = sum(r["bot_low"] for r in all_rows)
    taken_b = sum(r["taken_bot"] for r in all_rows)
    taken_all = taken_b + sum(r["taken_player"] for r in all_rows)
    v["X3"] = {"health_takes_player_low": low, "by_bot": bot_low,
               "share_low": round(bot_low / low, 3) if low else None,
               "bot_share_all": round(taken_b / taken_all, 3) if taken_all else None,
               "hit": bool(low) and bot_low / low > 0.4}
    return v


def load_samples(samples_dir, checker):
    """Read every sample folder; returns (metrics list, rejected list)."""
    out, rejected = [], []
    for name in sorted(os.listdir(samples_dir)):
        folder = os.path.join(samples_dir, name)
        sample_path = os.path.join(folder, "sample.json")
        trace_path = os.path.join(folder, "trace.jsonl")
        if not os.path.isfile(sample_path):
            continue
        with open(sample_path, encoding="utf-8") as f:
            sample = json.load(f)
        if not os.path.isfile(trace_path):
            rejected.append({"id": name, "reason": "no trace.jsonl"})
            continue
        res = subprocess.run([sys.executable, checker, trace_path], capture_output=True, text=True)
        if res.returncode != 0:
            rejected.append({"id": name, "reason": (res.stderr or res.stdout).strip()})
            continue
        res = subprocess.run([sys.executable, checker, trace_path, "--summary"], capture_output=True, text=True)
        attempts = json.loads(res.stdout).get("attempts", [])
        if len(attempts) != 1:
            rejected.append({"id": name, "reason": f"{len(attempts)} attempts in trace"})
            continue
        out.append(sample_metrics(sample, attempts[0]))
    return out, rejected


def _fmt(x):
    if x is None:
        return "—"
    if isinstance(x, bool):
        return "是" if x else "否"
    if isinstance(x, float):
        return f"{x:.3g}" if abs(x) < 10 else f"{x:.1f}"
    return str(x)


def group_key(r):
    diff = r.get("difficulty", "standard")
    return r.get("context", "landing") + ("" if diff == "standard" else "/" + diff)


def markdown(samples, groups, rejected):
    lines = ["# D36-PROBE 汇总", ""]
    for g in sorted(groups):
        lines += group_markdown(g, [r for r in samples if group_key(r) == g], groups[g]["cells"], groups[g]["verdicts"])
    if rejected:
        lines += ["", "## 未计入的样本", ""] + [f"- {r['id']}：{r['reason']}" for r in rejected]
    return "\n".join(lines) + "\n"


def group_markdown(group, samples, cells, v):
    lines = [f"## 情境 {group}：每格均值（策略 × 掉落方式）", ""]
    cols = ["n", "damage", "heal_total", "heal_push_core", "heal_supply", "heal_other", "net_heal",
            "min_hp", "full_share", "downs_total", "wipes", "kills", "spawned", "taken", "expired",
            "player_take_share", "bot_take_share", "expire_rate"]
    head = ["格"] + cols
    lines.append("| " + " | ".join(head) + " |")
    lines.append("|" + "---|" * len(head))
    for key in sorted(cells):
        strat, auto = key.split("|")
        label = f"{strat}／{'自动到账' if auto == '1' else '落地'}"
        lines.append("| " + " | ".join([label] + [_fmt(cells[key].get(c)) for c in cols]) + " |")
    lines += ["", f"### 情境 {group}：每个样本", ""]
    scols = ["id", "ran_s", "hp_start", "chase_trips", "retreat_trips", "damage", "heal_push_core", "heal_supply", "heal_other", "net_heal", "min_hp",
             "full_share", "downs", "wiped", "kills", "spawned", "taken", "expired", "taken_player",
             "taken_bot", "risky_takes", "supply_uses"]
    lines.append("| " + " | ".join(scols) + " |")
    lines.append("|" + "---|" * len(scols))
    for r in samples:
        lines.append("| " + " | ".join(_fmt(r[c]) for c in scols) + " |")
    lines += ["", f"### 情境 {group}：判定（发现，不是检查失败）", "", "```json",
              json.dumps(v, ensure_ascii=False, indent=2), "```", ""]
    return lines


def build_report(samples):
    """Cells and verdicts of one context (all samples must share it)."""
    cells = {}
    for strat in STRATEGIES:
        for auto in (0, 1):
            rows = [r for r in samples if r["strategy"] == strat and r["auto_credit"] == auto]
            if rows:
                cells[f"{strat}|{auto}"] = cell_metrics(rows)
    return cells, verdicts(samples)


def build_groups(samples):
    """{context[/difficulty]: {"cells", "verdicts"}}; contexts are never mixed in one verdict."""
    groups = {}
    for g in sorted({group_key(r) for r in samples}):
        cells, v = build_report([r for r in samples if group_key(r) == g])
        groups[g] = {"cells": cells, "verdicts": v}
    return groups


def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.dirname(here)
    parser = argparse.ArgumentParser(description="D36-PROBE 样本汇总")
    parser.add_argument("samples_dir", nargs="?", default=os.path.join(root, "docs/execution/D36-PROBE/samples"))
    parser.add_argument("--out-dir", default=os.path.join(root, "docs/execution/D36-PROBE"))
    parser.add_argument("--checker", default=os.path.join(here, "check_squad_trace.py"))
    args = parser.parse_args(argv)
    if not os.path.isdir(args.samples_dir):
        print(f"没有样本目录：{args.samples_dir}", file=sys.stderr)
        return 2
    samples, rejected = load_samples(args.samples_dir, args.checker)
    if not samples:
        print("没有可计入的样本", file=sys.stderr)
        return 2
    groups = build_groups(samples)
    os.makedirs(args.out_dir, exist_ok=True)
    with open(os.path.join(args.out_dir, "probe_report.json"), "w", encoding="utf-8") as f:
        json.dump({"samples": samples, "groups": groups, "rejected": rejected}, f, ensure_ascii=False, indent=2)
    with open(os.path.join(args.out_dir, "probe_report.md"), "w", encoding="utf-8") as f:
        f.write(markdown(samples, groups, rejected))
    cells = sum(len(g["cells"]) for g in groups.values())
    print(f"PROBE_REPORT samples={len(samples)} rejected={len(rejected)} groups={len(groups)} cells={cells}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

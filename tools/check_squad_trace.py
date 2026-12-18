"""Check one squad-mode encounter trace (D-36). Usage: python3 check_squad_trace.py trace.jsonl

The trace is written by game/squad/run/encounter_trace.gd. Format: docs/plan.md
"D-36 接口与工作索引" (遭遇轨迹格式). Errors go to stderr as "第 N 行：原因".
Exit codes: 0 valid, 1 trace violates the contract, 2 bad arguments or unreadable file.
--summary prints one JSON object per attempt (D36-PROBE input) after a successful check.
Standard library only, Python 3.9+.
"""

import argparse
import json
import math
import sys

PLAY_EVENTS = {
    "map_start", "coins", "pickup_spawn", "pickup_take", "pickup_expire", "kill",
    "player_damaged", "downed", "revived", "died", "pace", "activate", "node",
    "gate_open", "map_finish",
}
KNOWN_EVENTS = PLAY_EVENTS | {"attempt", "run_end", "restart"}
PICKUP_KINDS = ("health", "burst")
TAKE_MODES = ("contact", "auto")
PACE_PHASES = ("build", "peak", "relax", "charge", "arena", "idle")
NODES = ("charge", "guardian")


class TraceError(ValueError):
    """The event at the reported physical line violates the trace contract."""


def require(condition, line, reason):
    if not condition:
        raise TraceError(f"第 {line} 行：{reason}")


def nonempty_name(value):
    return isinstance(value, str) and bool(value.strip())


def is_int(value):
    return type(value) is int


def is_number(value):
    return type(value) in (int, float) and math.isfinite(value)


class Attempt:
    """Per-attempt state while scanning, plus the summary for --summary."""

    def __init__(self, run, record):
        self.run = run
        self.last_t = 0
        self.balance = 0
        self.ended = False
        self.map_index = None
        self.map_state = None
        self.pickups = {}
        self.summary = {
            "run": run,
            "seed": record.get("seed"),
            "hero": record.get("hero"),
            "squad": record.get("squad"),
            "difficulty": record.get("difficulty"),
            "mode": record.get("mode"),
            "result": "incomplete",
            "duration_ms": 0,
            "elapsed": None,
            "maps": [],
            "kills": 0,
            "damage_total": 0.0,
            "coins_final": 0,
            "pickups": {
                "spawned": {kind: 0 for kind in PICKUP_KINDS},
                "taken": {kind: 0 for kind in PICKUP_KINDS},
                "expired": {kind: 0 for kind in PICKUP_KINDS},
                "credited": {kind: 0.0 for kind in PICKUP_KINDS},
                "modes": {mode: 0 for mode in TAKE_MODES},
            },
            "pace": [],
        }

    def new_map(self, index, map_id, t_ms):
        self.map_index = index
        self.map_state = {"activated": False, "nodes": set(), "gate": False, "finished": False}
        self.summary["maps"].append({"map_index": index, "map_id": map_id, "t_start_ms": t_ms,
                                     "t_finish_ms": None, "seconds": None})


def check_line_fields(event, record, line):
    """Field-level checks that do not depend on the scan state."""
    if event == "attempt":
        require(is_int(record.get("seed")), line, "attempt 的 seed 须为整数")
        require(isinstance(record.get("mode"), dict), line, "attempt 缺少 mode 对象")
        require(nonempty_name(record.get("hero")), line, "attempt 缺少 hero")
        require(isinstance(record.get("squad"), list), line, "attempt 的 squad 须为数组")
        require(nonempty_name(record.get("difficulty")), line, "attempt 缺少 difficulty")
        require(isinstance(record.get("device"), dict), line, "attempt 缺少 device 对象")
        require(is_int(record.get("t_origin_unix_ms")), line, "attempt 的 t_origin_unix_ms 须为整数")
        require(nonempty_name(record.get("build")), line, "attempt 缺少 build")
    elif event == "map_start":
        require(is_int(record.get("map_index")) and record["map_index"] >= 1, line, "map_start 的 map_index 须为正整数")
    elif event == "coins":
        require(is_int(record.get("delta")) and is_int(record.get("balance")), line, "coins 的 delta 和 balance 须为整数")
    elif event == "pickup_spawn":
        require(nonempty_name(record.get("pickup_id")), line, "pickup_spawn 缺少 pickup_id")
        require(record.get("kind") in PICKUP_KINDS, line, f"未知拾取种类 {record.get('kind')!r}")
        require(is_number(record.get("value")) and record["value"] >= 0, line, "pickup_spawn 的 value 须为非负有限数")
    elif event == "pickup_take":
        require(nonempty_name(record.get("pickup_id")), line, "pickup_take 缺少 pickup_id")
        require(record.get("mode") in TAKE_MODES, line, f"未知拾取方式 {record.get('mode')!r}")
        credited = record.get("credited")
        require(is_number(credited) and credited >= 0, line, "credited 须为非负有限数")
    elif event == "pickup_expire":
        require(nonempty_name(record.get("pickup_id")), line, "pickup_expire 缺少 pickup_id")
    elif event == "player_damaged":
        require(is_number(record.get("amount")) and record["amount"] >= 0, line, "player_damaged 的 amount 须为非负有限数")
    elif event == "pace":
        require(record.get("phase") in PACE_PHASES, line, f"未知节奏阶段 {record.get('phase')!r}")
        intensity = record.get("intensity")
        require(is_number(intensity) and 0 <= intensity <= 1, line, "pace 的 intensity 须在 0..1")
    elif event == "activate":
        require(record.get("node") == "teleporter", line, "activate 的 node 须为 teleporter")
    elif event == "node":
        require(record.get("node") in NODES, line, f"未知节点 {record.get('node')!r}")
    elif event == "map_finish":
        require(is_int(record.get("map_index")), line, "map_finish 的 map_index 须为整数")
        require(is_number(record.get("seconds")) and record["seconds"] >= 0, line, "map_finish 的 seconds 须为非负有限数")
    elif event == "run_end":
        require(nonempty_name(record.get("result")), line, "run_end 缺少 result")


def check(lines):
    """Accept a stream of UTF-8 bytes or text lines. Return the list of attempt summaries."""
    seen_runs = set()
    seen_pickups = {}
    attempts = []
    active = None
    expect_attempt = False
    line = 0
    for line, raw in enumerate(lines, 1):
        try:
            if isinstance(raw, bytes):
                raw = raw.decode("utf-8-sig" if line == 1 else "utf-8")
            record = json.loads(raw)
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            raise TraceError(f"第 {line} 行：无法读取 UTF-8 JSON（{exc}）") from exc
        require(isinstance(record, dict), line, "每行须为一个 JSON 对象")
        event = record.get("event")
        run = record.get("run")
        t_ms = record.get("t_ms")
        require(nonempty_name(event), line, "缺少有效的 event 字符串")
        require(nonempty_name(run), line, "缺少有效的 run 字符串")
        require(is_int(t_ms) and t_ms >= 0, line, "t_ms 须为非负整数")
        require(event in KNOWN_EVENTS, line, f"未知事件 {event!r}")
        check_line_fields(event, record, line)
        if expect_attempt:
            require(event == "attempt", line, "restart 后下一行必须是新尝试的 attempt")
        if event == "attempt":
            require(run not in seen_runs, line, f"run {run!r} 已经用过，每次尝试须使用新的 run 标识")
            require(t_ms == 0, line, "attempt 行的 t_ms 须为 0")
            seen_runs.add(run)
            active = Attempt(run, record)
            attempts.append(active)
            expect_attempt = False
            continue
        require(active is not None, line, "第一行须为 attempt")
        require(run == active.run, line, f"事件属于 {run!r}，当前尝试为 {active.run!r}")
        require(t_ms >= active.last_t, line, f"t_ms 倒退（{t_ms} < {active.last_t}）")
        active.last_t = t_ms
        active.summary["duration_ms"] = t_ms
        if event == "restart":
            expect_attempt = True
            if not active.ended:
                active.summary["result"] = "restart"
            continue
        require(not active.ended, line, f"run_end 后本尝试不能再有 {event}")
        if event == "run_end":
            active.ended = True
            active.summary["result"] = record["result"]
            active.summary["elapsed"] = record.get("elapsed")
            continue
        apply_play_event(active, event, record, line, seen_pickups)
    require(attempts, line + 1, "文件里没有任何尝试")
    require(not expect_attempt, line + 1, "文件以 restart 结束，缺少新尝试的 attempt")
    for attempt in attempts:
        finish_summary(attempt)
    return [attempt.summary for attempt in attempts]


def apply_play_event(attempt, event, record, line, seen_pickups):
    summary = attempt.summary
    t_ms = record["t_ms"]
    if event == "map_start":
        attempt.new_map(record["map_index"], record.get("map_id"), t_ms)
    elif event == "coins":
        delta, balance = record["delta"], record["balance"]
        require(balance >= 0, line, f"余额为负数（{balance}）")
        require(attempt.balance + delta == balance, line,
                f"账目不符：{attempt.balance} + ({delta}) ≠ {balance}")
        attempt.balance = balance
        summary["coins_final"] = balance
    elif event in ("activate", "node", "gate_open", "map_finish"):
        require(attempt.map_state is not None, line, f"{event} 出现在任何 map_start 之前")
        state = attempt.map_state
        require(not state["finished"], line, f"本图已离开，不能再有 {event}")
        if event == "activate":
            require(not state["activated"], line, "本图传送节点已启动过")
            state["activated"] = True
        elif event == "node":
            node = record["node"]
            require(state["activated"], line, f"节点 {node!r} 完成前须先启动传送节点")
            require(node not in state["nodes"], line, f"节点 {node!r} 本图已完成")
            state["nodes"].add(node)
        elif event == "gate_open":
            require(not state["gate"], line, "本图出口已开启")
            missing = [node for node in NODES if node not in state["nodes"]]
            require(not missing, line, "提前开门，尚缺节点 " + ", ".join(missing))
            state["gate"] = True
        else:
            require(record["map_index"] == attempt.map_index, line,
                    f"map_finish 的 map_index {record['map_index']} 与当前图 {attempt.map_index} 不符")
            require(state["gate"], line, "出口开启前不能离开本图")
            state["finished"] = True
            summary["maps"][-1]["t_finish_ms"] = t_ms
            summary["maps"][-1]["seconds"] = record["seconds"]
    elif event == "pickup_spawn":
        pickup_id = record["pickup_id"]
        owner = seen_pickups.get(pickup_id)
        if owner is not None:
            where = "本尝试" if owner == attempt.run else f"尝试 {owner!r}"
            raise TraceError(f"第 {line} 行：拾取 ID {pickup_id!r} 已在{where}中生成过，不能复用")
        seen_pickups[pickup_id] = attempt.run
        attempt.pickups[pickup_id] = {"kind": record["kind"], "value": record["value"], "resolved": None}
        summary["pickups"]["spawned"][record["kind"]] += 1
    elif event in ("pickup_take", "pickup_expire"):
        pickup_id = record["pickup_id"]
        entry = attempt.pickups.get(pickup_id)
        require(entry is not None, line, f"拾取 ID {pickup_id!r} 未在本尝试中生成")
        require(entry["resolved"] is None, line, f"拾取 ID {pickup_id!r} 已经{entry['resolved']}过")
        kind = record.get("kind", entry["kind"])
        require(kind == entry["kind"], line, f"拾取种类 {kind!r} 与生成时 {entry['kind']!r} 不符")
        if event == "pickup_take":
            entry["resolved"] = "拾取"
            summary["pickups"]["taken"][kind] += 1
            summary["pickups"]["credited"][kind] += float(record["credited"])
            summary["pickups"]["modes"][record["mode"]] += 1
        else:
            entry["resolved"] = "过期"
            summary["pickups"]["expired"][kind] += 1
    elif event == "kill":
        summary["kills"] += 1
    elif event == "player_damaged":
        summary["damage_total"] += float(record["amount"])
    elif event == "pace":
        summary["pace"].append((t_ms, record["phase"]))


def finish_summary(attempt):
    summary = attempt.summary
    marks = summary.pop("pace")
    shares = {}
    end = summary["duration_ms"]
    for i, (start, phase) in enumerate(marks):
        stop = marks[i + 1][0] if i + 1 < len(marks) else end
        shares[phase] = shares.get(phase, 0) + max(stop - start, 0)
    total = sum(shares.values())
    summary["pace_share"] = {phase: round(ms / total, 4) for phase, ms in shares.items()} if total > 0 else {}
    summary["damage_total"] = round(summary["damage_total"], 2)
    for kind in PICKUP_KINDS:
        summary["pickups"]["credited"][kind] = round(summary["pickups"]["credited"][kind], 2)


def main(argv=None):
    parser = argparse.ArgumentParser(description="核对英雄小队遭遇轨迹（encounter trace）的 JSONL 记录。")
    parser.add_argument("trace", help="UTF-8 JSONL 文件")
    parser.add_argument("--summary", action="store_true", help="通过后输出每次尝试的汇总 JSON")
    args = parser.parse_args(argv)
    try:
        with open(args.trace, "rb") as stream:
            summaries = check(stream)
    except TraceError as exc:
        print(exc, file=sys.stderr)
        return 1
    except OSError as exc:
        print(f"读取失败：{exc}", file=sys.stderr)
        return 2
    if args.summary:
        print(json.dumps({"attempts": summaries}, ensure_ascii=False, indent=2))
    else:
        print(f"通过，共 {len(summaries)} 次尝试。")
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Export one squad encounter trace as a production-kit session log (check_run.py format).

Usage: python3 trace_to_kit_ledger.py trace.jsonl [--map N] [-o out.jsonl]

Every squad map is one "two-node exit": the teleporter needs the charge node and the guardian
node before it opens (gate_open), and leaving through it is the map's finish. The kit checker
(docs/doom_kit/doom-production-kit/tools/check_run.py) knows one arena per session, so the export
takes map 1 (or --map N) of each attempt:

  trace attempt                -> start {nodes: ["charge", "guardian"], ammo: 0}
  trace node{charge|guardian}  -> activate {node}            (map N only)
  trace gate_open              -> gate_open                  (map N only)
  trace coins{delta,balance}   -> resource {delta, balance}  (all coins up to the finish; the
                                  wallet starts at 0 every attempt, like the kit's ammo)
  trace restart                -> restart
  trace map_finish (map N)     -> finish, only in the last attempt that left map N; that line
                                  ends the export (the kit requires finish to be the last line)

Attempts after that last finishing attempt are dropped. A new attempt that follows run_end
without a restart line (player went back to the menu and started again) gets a synthetic
restart. When no attempt left map N the export has no finish and the kit checker rejects it.
The input is not validated here; run check_squad_trace.py first.
Exit codes: 0 written, 1 trace unreadable as JSONL, 2 bad arguments or I/O error.
"""

import argparse
import json
import sys

NODES = ["charge", "guardian"]


def load(lines):
    records = []
    for line, raw in enumerate(lines, 1):
        if isinstance(raw, bytes):
            raw = raw.decode("utf-8-sig" if line == 1 else "utf-8")
        if not raw.strip():
            continue
        records.append(json.loads(raw))
    return records


def convert(records, map_index=1):
    """Return the list of kit records for map `map_index`."""
    # The last attempt that left map N carries the finish.
    final_run = None
    for record in records:
        if record.get("event") == "map_finish" and record.get("map_index") == map_index:
            final_run = record.get("run")
    out = []
    active = None
    current_map = None
    for record in records:
        event = record.get("event")
        run = record.get("run")
        if event == "attempt":
            if active is not None:
                out.append({"run": active, "event": "restart"})
            out.append({"run": run, "event": "start", "nodes": list(NODES), "ammo": 0})
            active = run
            current_map = None
            continue
        if active is None or run != active:
            continue
        if event == "map_start":
            current_map = record.get("map_index")
        elif event == "coins":
            out.append({"run": run, "event": "resource", "delta": record.get("delta"),
                        "balance": record.get("balance")})
        elif event == "node" and current_map == map_index:
            out.append({"run": run, "event": "activate", "node": record.get("node")})
        elif event == "gate_open" and current_map == map_index:
            out.append({"run": run, "event": "gate_open"})
        elif event == "restart":
            out.append({"run": run, "event": "restart"})
            active = None
        elif event == "map_finish" and record.get("map_index") == map_index and run == final_run:
            out.append({"run": run, "event": "finish"})
            break
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description="把英雄小队遭遇轨迹导出为制作包 check_run.py 的会话格式。")
    parser.add_argument("trace", help="encounter trace JSONL")
    parser.add_argument("--map", type=int, default=1, help="导出第几张图（默认 1）")
    parser.add_argument("-o", "--output", help="输出文件（默认标准输出）")
    args = parser.parse_args(argv)
    if args.map < 1:
        parser.error("--map 须为正整数")
    try:
        with open(args.trace, "rb") as stream:
            records = load(stream)
    except OSError as exc:
        print(f"读取失败：{exc}", file=sys.stderr)
        return 2
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        print(f"无法读取轨迹：{exc}", file=sys.stderr)
        return 1
    text = "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in convert(records, args.map))
    if args.output:
        try:
            with open(args.output, "w", encoding="utf-8") as stream:
                stream.write(text)
        except OSError as exc:
            print(f"写入失败：{exc}", file=sys.stderr)
            return 2
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())

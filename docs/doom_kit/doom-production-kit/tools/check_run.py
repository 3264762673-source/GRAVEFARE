"""Check one exported arena session. Usage: python check_run.py session.jsonl"""

import argparse
import json
import sys


class LogError(ValueError):
    """The event at the reported physical line violates the session contract."""


def require(condition, line, reason):
    if not condition:
        raise LogError(f"第 {line} 行：{reason}")


def nonempty_name(value):
    return isinstance(value, str) and bool(value.strip())


def check(lines):
    """Accept a stream of UTF-8 bytes or text lines. Return the attempt count."""
    seen = set()
    active = None
    initial = None
    finished = False
    line = 0
    for line, raw in enumerate(lines, 1):
        try:
            if isinstance(raw, bytes):
                raw = raw.decode("utf-8-sig" if line == 1 else "utf-8")
            record = json.loads(raw)
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            raise LogError(f"第 {line} 行：无法读取 UTF-8 JSON（{exc}）") from exc
        require(isinstance(record, dict), line, "每行须为一个 JSON 对象")
        event = record.get("event")
        run = record.get("run")
        require(nonempty_name(run), line, "缺少有效的 run 字符串")
        require(nonempty_name(event), line, "缺少有效的 event 字符串")
        require(not finished, line, "finish 后出现多余事件")
        if event == "start":
            require(active is None, line, "当前尝试仍在进行，不能再次 start")
            require(run not in seen, line, "重新开始须使用新的 run 标识")
            nodes = record.get("nodes")
            require(isinstance(nodes, list) and len(nodes) == 2
                    and all(nonempty_name(node) for node in nodes)
                    and len(set(nodes)) == 2, line, "nodes 须列出两个不同的节点名")
            ammo = record.get("ammo")
            require(type(ammo) is int and ammo >= 0, line, "初始 ammo 须为非负整数")
            required_nodes = frozenset(nodes)
            profile = (required_nodes, ammo)
            require(initial is None or profile == initial, line, "重开后的节点配置或初始弹药与首轮不一致")
            initial = profile
            seen.add(run)
            active = run
            activated = set()
            gate_open = False
            continue
        require(active is not None, line, "本次尝试须先记录 start")
        require(run == active, line, f"事件属于 {run!r}，当前尝试为 {active!r}")
        if event == "activate":
            node = record.get("node")
            require(nonempty_name(node) and node in required_nodes, line, "activate 引用了未知节点")
            require(node not in activated, line, f"节点 {node!r} 已点亮")
            activated.add(node)
        elif event == "resource":
            delta, balance = record.get("delta"), record.get("balance")
            require(type(delta) is int and type(balance) is int, line, "delta 和 balance 须为整数")
            require(balance >= 0, line, f"弹药余额为负数（{balance}）")
            require(ammo + delta == balance, line, f"弹药账目不符：{ammo} + ({delta}) ≠ {balance}")
            ammo = balance
        elif event == "gate_open":
            require(not gate_open, line, "出口已开启")
            missing = sorted(required_nodes - activated)
            require(not missing, line, "提前开门，尚缺节点 " + ", ".join(missing))
            gate_open = True
        elif event == "restart":
            active = None
        elif event == "finish":
            require(gate_open, line, "出口开启前不能完成本次尝试")
            finished = True
        else:
            raise LogError(f"第 {line} 行：未知事件 {event!r}")
    require(finished, line + 1, "文件结束，缺少通过出口后的 finish")
    return len(seen)


def main():
    parser = argparse.ArgumentParser(description="核对双节点竞技场单次试玩会话的 JSONL 记录。")
    parser.add_argument("log", help="UTF-8 JSONL 文件")
    args = parser.parse_args()
    try:
        with open(args.log, "rb") as stream:
            attempts = check(stream)
    except LogError as exc:
        print(exc, file=sys.stderr)
        return 1
    except OSError as exc:
        print(f"读取失败：{exc}", file=sys.stderr)
        return 2
    print(f"通过，共 {attempts} 次尝试，最后一次完成出口目标。")
    return 0


if __name__ == "__main__":
    sys.exit(main())

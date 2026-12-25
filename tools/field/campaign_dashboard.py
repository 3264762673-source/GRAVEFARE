"""Render validated local aggregates as a standalone, script-free debrief."""

from html import escape
from math import isfinite


CHAPTERS = ("钟楼断讯", "炉心截流", "南货场", "地下调度中心", "东门桥")
CHANNELS = {"release": "发行构建 · 仅本地样本", "preview": "本机预览 · 非发行数据", "test": "隔离测试 · 非玩家数据"}
OBJECTIVES = {
    "d54_m1_gallery": "进入维修廊", "d54_m1_gallery_fight": "清理维修廊",
    "d54_m1_lever": "拉下桥闸", "d54_m1_bridge": "等桥落下", "d54_m1_cross": "清理桥头",
    "d54_m1_relay": "启动中继", "d54_m1_hold": "守住中继", "d54_m1_return": "返回中继台",
    "d54_m1_bell": "钟响", "d54_m1_clear": "清理对岸", "d54_m1_exit": "进入后门",
    "d54_m2_valves": "选择冷却阀", "d54_m2_valve": "转动阀门", "d54_m2_second": "关闭第二阀",
    "d54_m2_core": "冷却炉心", "d54_m2_exit": "进入检修门",
    "m3_escort": "护送运输车", "m3_switch1": "第一道岔", "m3_switch2": "第二道岔",
    "m3_repair": "修复运输车", "m3_door": "撞开大门", "m3_lift": "进入升降机",
    "d54_m4_descend": "深入井底", "d54_m4_clear": "肃清来敌", "d54_m4_core": "提取通行记录",
    "d54_m4_extract": "守住基座", "d54_m4_power": "等候通电", "d54_m4_brute": "击倒重甲",
    "d54_m4_lift": "登上货梯", "d54_m4_ride": "货梯上行", "d54_m4_lever": "拉开格栅",
    "d54_m4_evac": "返回入口", "m5_core": "装入通行记录筒", "m5_lever": "拉下桥闸",
    "m5_bridge": "保护运输车", "m5_board": "登车撤离", "m5_ride": "随车离开",
    "roll_call": "点名事件", "none": "未记录目标", "unknown": "未配到目标", "other": "其他目标",
}
CHECKPOINTS = {
    "bridge": "桥头", "relay": "中继", "m2_valve_high": "高阀", "m2_valve_low": "低阀",
    "m3_s1": "第一道岔", "m3_s2": "第二道岔", "grate": "格栅", "core": "记录筒",
    "top": "顶部", "none": "无断点", "unknown": "未知断点", "other": "其他断点",
}
AREAS = {
    **OBJECTIVES, "core": "炉心", "deck": "栈桥", "gallery": "维修廊", "entry": "入口",
    "low_pass": "低层", "pump": "泵房", "tunnel": "隧道", "ground_north": "北侧",
    "ground_south": "南侧", "hall": "大厅", "lift": "升降机", "bottom": "井底",
    "rim": "井沿", "ring_high": "上层环道", "grate_walk": "格栅道", "ring_mid": "中层环道",
    "ring_low": "下层环道", "other": "其他区域", "none": "无区域", "unknown": "未知区域",
}
CAUSES = {
    "xeno": "异种", "xeno_spitter": "喷吐异种", "xeno_winged": "飞行异种", "xeno_brute": "重甲异种",
    "xeno_brute_boss": "重甲首领", "xeno_bloater": "膨胀异种", "xeno_witch": "女巫异种",
    "scroller": "滚行敌人", "fall": "坠落", "steam": "蒸汽", "d54_steam": "炉厂蒸汽",
    "molten": "熔液", "lava": "熔岩", "fire": "火焰", "train": "列车", "crush": "挤压",
    "hazard": "环境", "void": "深渊", "explosion": "爆炸", "other": "其他",
    "none": "无记录", "unknown": "未知",
}
QUALITY = {
    "launches": "启动记录", "excluded_rows": "排除其他通道行", "duplicate_rows": "重复行",
    "bad_lines": "坏行", "conflicts": "序号冲突", "missing_sequence": "缺失序号",
    "missing_launch": "缺启动标记", "unclosed": "缺收尾标记", "capped": "达到文件上限",
    "clock_reversed": "时钟逆序", "open_attempts": "可玩未决", "missing_request": "缺请求",
    "cancelled_ready": "取消又可玩", "reversed_request": "先可玩后请求", "win_without_ready": "无可玩即胜",
    "mixed_chapters": "尝试混章", "ambiguous_outcome": "结局冲突", "ready_without_mount": "缺装入",
    "missing_visible": "缺游戏画面", "death_count_mismatch": "死亡数不符",
    "unmatched_continue": "继续未配死亡", "negative_dwell": "停留倒序", "terminal_without_step": "结局未配目标",
    "unpaired_film": "影片未配起点", "repeated_first": "重复影片首帧", "repeated_gate_panel": "重复票窗",
    "gate_without_panel": "核验未配票窗", "unmatched_next": "续章未配胜局",
    "repeated_request": "重复请求", "repeated_ready": "重复可玩", "repeated_end": "重复结局",
    "repeated_action": "重复首动", "repeated_death": "重复死亡", "repeated_continue": "重复继续",
}
FILMS = {
    "opening": "开场", "transit2": "01 → 02", "transit3": "02 → 03", "transit4": "03 → 04",
    "transit5": "04 → 05", "ending": "结尾", "replay": "胜利页回看",
}
DASH = "—"


# No untrusted labels or arbitrary keys are copied into markup. Format only
# whitelisted fields of known types, including for older anonymous QA captures.
def count(row, key):
    value = row.get(key, 0)
    return value if type(value) is int and 0 <= value <= 2**53 - 1 else 0


def scalar(value):
    if type(value) not in (int, float) or not 0 <= value <= 2**53 - 1 or not isfinite(value):
        return DASH
    return f"{value:.1f}"


def fraction(n, d, *, rate=False):
    if not d or n > d:
        return DASH
    ratio = f"{n}/{d}"
    return f'<b>{n/d:.1%}</b> <small>{ratio}</small>' if rate else ratio


def pct(row, value, base):
    return fraction(count(row, value), count(row, base), rate=True)


def duration(dist):
    n = count(dist, "n")
    values = [scalar(dist.get(key)) for key in ("p50_s", "p95_s")]
    if not n or DASH in values:
        return DASH
    return f'{values[0]} / {values[1]} <small>n={n}</small>'


def table(head, rows):
    if not rows:
        return '<p class="none">—　无可用样本</p>'
    titles = head.split()
    html = ['<table><thead><tr>']
    html.extend(f'<th scope="col">{escape(t)}</th>' for t in titles)
    html.append('</tr></thead><tbody>')
    for label, *values in rows:
        if len(values) != len(titles) - 1:
            raise ValueError("Table width mismatch")
        html.append(f'<tr><th scope="row">{escape(label)}</th>')
        html.extend(f'<td data-label="{escape(title)}">{value}</td>' for title, value in zip(titles[1:], values))
        html.append('</tr>')
    html.append('</tbody></table>')
    return ''.join(html)


def tags(row, fields, show_all=False):
    return ''.join(f'<span>{escape(label)} <b>{count(row, key)}</b></span>'
                   for key, label in fields.items() if show_all or key in row) or DASH


def strip(row, fields, show_all=False):
    return '<div class="chips">' + tags(row, fields, show_all) + '</div>'


def panel(label, note, body):
    return (f'<details><summary><strong>{escape(label)}</strong><span>{escape(note)}</span></summary>'
            f'<div class="body">{body}</div></details>')


def group_rates(ch):
    groups = [("全部尝试", ch), ("正常推进", ch["natural"])]
    groups.extend((name, ch["by_source"][key]) for key, name in (
        ("select", "选关"), ("next", "胜利页续章"), ("replay", "从头重玩"),
        ("restart", "重开后进入"), ("restored", "读书签")))
    groups.extend((name, ch["by_control"][key]) for key, name in (("desktop", "桌面"), ("touch", "触控")))
    groups.extend((name, ch["by_assist"][key]) for key, name in (("True", "辅助射击开"), ("False", "辅助射击关")))
    rows = [[name, count(r, "ready"), pct(r, "wins", "ready"), pct(r, "wins", "resolved"),
             pct(r, "first_life_wins", "ready"), count(r, "deaths"), count(r, "continues")]
            for name, r in groups]
    return (table("入口或操作 可玩 胜/可玩 胜/已决 首命胜/可玩 死亡 继续", rows)
            + '<p>正常推进合计选关与胜利页续章。重开会另起尝试，死亡后断点继续仍属本次。首命胜要求本次首条生命获胜、无死亡和继续。读书签只从恢复后算。</p>'
            + '<p>桌面和触控按首次可操作时的输入方式分组，局中切换不追踪，无法推断设备类型。操作与辅助各自统计，不跨组合计。</p>')


def last_stops(ch):
    rows = []
    for key, name in OBJECTIVES.items():
        if key not in ch["objectives"]:
            continue
        obj = ch["objectives"][key]
        rows.append([name, count(obj, "reached"), count(obj, "revisit"),
                     pct(obj, "exit", "reached"), pct(obj, "open", "reached"),
                     count(obj, "restart"), count(obj, "failed"), count(obj, "deaths"),
                     duration(obj["dwell"])])
    output = table("目标 到达 再访 离场/到达 未决/到达 重开 败局 死亡 停留秒", rows)
    if "unknown" in ch["objectives"]:
        output += '<h4>缺少目标配对</h4>' + strip(ch["objectives"]["unknown"],
                                             {"exit": "离场", "open": "未决", "restart": "重开", "failed": "败局"})
    output += '<p>离场和未决记在最后确认的目标。到达按尝试去重，再访按回到该目标的次数计。停留只看有下一目标或结局的活动区间。点名按事件计。</p>'
    stops = [[name, count(r, "reached"), count(r, "deaths"), count(r, "continued")]
             for key, name in CHECKPOINTS.items() if (r := ch["checkpoints"].get(key))]
    return (output + '<div class="pair"><div><h4>断点与继续</h4>'
            + table("断点 到达 死亡 继续", stops) + '</div><div><h4>死亡原因</h4>'
            + strip(ch["death_causes"], CAUSES) + '<h4>死亡区域或目标</h4>'
            + strip(ch["death_areas"], AREAS) + '</div></div>')


def battle(ch):
    data = ch["combat"]
    if not count(data, "closed_samples"):
        return '<p>—　没有已决战斗快照</p>'
    output = (f'<p>共 {count(data, "closed_samples")} 次已决尝试 · 活动秒 {duration(data["active"])}'
              f' · 每千帧长帧 {scalar(data.get("hitches_per_1000_frames"))}</p>')
    output += strip(data["totals"], {
        "shots": "开火", "hits": "命中事件", "melee": "近战", "kicks": "踢击", "kills": "击杀",
        "damage": "受伤", "healing": "治疗", "pickups": "拾取", "ammo_taken": "取得弹药",
        "reload_starts": "开始换弹", "empty_reload": "空仓换弹", "reloads": "完成换弹",
        "switches": "切枪", "dry": "空击", "executions": "处决", "hints": "引路",
        "frames": "活动帧", "hitches": "长帧", "gaps": "长间隔",
    })
    if data["shots_by_weapon"]:
        output += '<h4>各武器开火数</h4>' + strip(data["shots_by_weapon"], {
            "bolter": "Bolter", "rail": "Rail", "heavy_minigun": "Minigun", "glock17": "Glock 17",
            "ak74n": "AK-74N", "mp133": "MP-133", "other": "其他",
        })
    if data["routes"] or data["route_counts"] or data["peak_enemies_max"] is not None:
        output += '<h4>路线与战况</h4>'
        output += strip({**data["routes"], **data["route_counts"], "peak": data["peak_enemies_max"]}, {
            "peak": "敌人峰值", "valve_first_high": "高阀先", "valve_first_low": "低阀先",
            "switch_first_s1": "第一道岔先", "switch_first_s2": "第二道岔先", "cart_down": "运输车受损",
            "repairs": "维修", "catches": "接应", "recoveries": "恢复", "armor_gained": "新增护甲",
            "boarded": "登车", "enemies_at_boarding": "登车时余敌合计", "brake_true": "制动",
            "brake_false": "未制动", "weight_true": "配重", "weight_false": "无配重",
            "path_wing": "侧翼", "path_yard": "货场",
        })
    return output + '<p>命中可能包含多弹丸、穿透和近战，无法推算准确率。活动绘制间隔达到 100 毫秒记长帧，超过 5 秒另记长间隔。</p>'


def chapter_detail(i, ch):
    stops = ch["ends"]
    breakdown = strip(stops, {"win": "胜利", "menu": "回菜单", "quit": "退出游戏", "replace": "替换场景",
                              "restart": "重开本章", "failed": "明确败局", "open": "未决"}, True)
    gate = ch["gate"]
    if i > 1:
        before = count(gate, "returned_before_ready") if "returned_before_ready" in gate else DASH
        breakdown += (f'<p>票窗返回后回菜单 {count(ch, "exits_after_gate_back")} 次，已计入回菜单。'
                      f'可玩前在票窗返回 {before} 次，不计入离场。</p>')
    breakdown += strip(ch, {"requests": "请求", "cancelled": "请求取消", "pending_request": "可玩前未决",
                            "before_ready_end": "可玩前结局", "mounted": "新装入", "reused": "热复用",
                            "visible": "角色画面", "ready": "可操作", "actions": "已有动作"}, True)
    if ch.get("quality_setting"):
        breakdown += '<p>首次可操作时的画质档</p>' + strip(ch["quality_setting"], {
            "auto": "自动", "high": "高", "medium": "中", "low": "低", "other": "其他"})
    times = table("计时起点 至首幅内容秒 至可玩秒", [
        ["进章请求", duration(ch["request_to_first_picture"]), duration(ch["request_to_ready"])],
        ["载入开始", duration(ch["load_to_first_picture"]), duration(ch["load_to_ready"])],
    ])
    body = (breakdown + '<h4>最后停在哪里</h4>' + last_stops(ch)
            + '<h4>哪些入口和操作需要复查</h4>' + group_rates(ch)
            + '<h4>战斗压力</h4>' + battle(ch)
            + '<h4>入场等待</h4>' + times
            + f'<p>可玩至首次动作的活动秒 {duration(ch["first_action"])}。剧情、核验和等待操作都可能延长入场。载入计时不含热复用。</p>')
    note = (f'离场 {count(ch, "exits")}  ·  未决 {count(ch, "open")}  ·  '
            f'重开 {count(ch, "restart")}  ·  死亡 {count(ch, "deaths")}')
    return panel(f'{i:02}　{CHAPTERS[i-1]}', note, body)


def progression(chapters):
    rows = []
    for i, ch in enumerate(chapters, 1):
        onward = pct(ch, "next_ready", "wins") if i < 5 else DASH
        rows.append([f"{i:02}　{CHAPTERS[i-1]}", count(ch, "requests"),
                     count(ch["request_to_first_picture"], "n"), count(ch, "ready"),
                     count(ch, "actions"), count(ch, "wins"),
                     count(ch, "next_requested") if i < 5 else DASH, onward])
    return panel("进章与续章", "从接受请求到下一章可操作",
                 table("章节 请求 首幅内容 可玩 首次动作 胜利 点续章 续章可玩/胜", rows)
                 + '<p>首幅内容取有计时的影片首帧或角色画面。各列按实际观测计数，首动只作诊断，胜利无需先记首动。续章按同次启动的前章胜局配对，多次核验只算一次。回菜单选关另计。</p>')


def tickets(chapters):
    rows, attempts = [], []
    for i, ch in enumerate(chapters[1:], 2):
        gate = ch["gate"]
        name = "02　两阀后" if i == 2 else f"{i:02}　进章前"
        rows.append([name, *(count(gate, k) for k in ("present", "checks", "approved", "unresolved")),
                     pct(gate, "paired_backs", "present"), count(gate, "open_panels"),
                     count(gate, "preview")])
        attempts.append([name, *(count(gate, k) for k in ("first_checks", "retry_checks", "recheck_checks")),
                         duration(gate["first_check_wait"]), count(ch, "exits_after_gate_back"),
                         count(gate, "returned_before_ready") if "returned_before_ready" in gate else DASH])
    return panel("车票核验", "第二章两阀后 · 第三至五章入场前",
                 table("位置 票窗 核验 允许 未确认 返回/票窗 未闭窗 预览", rows)
                 + '<h4>重试与返回</h4>'
                 + table("位置 首次 重试 再核验 首次等待秒 返回后回菜单 可玩前返回", attempts)
                 + '<p>核验数含重试和再核验，预览另列。返回率只看同一票窗的配对结果。可玩前返回不算游戏离场。未确认时先核对宿主、等待与返回提示，不能推断支付失败或销售额。</p>')


def screenings(films):
    rows, early = [], []
    for key, name in FILMS.items():
        c = films.get(key, {})
        if c:
            rows.append([name, count(c, "starts"), count(c, "visible"), pct(c, "skip", "visible"),
                         *(count(c, k) for k in ("finish", "close", "fail", "open"))])
            early.append([name, duration(c["first_frame"]), duration(c["visible_duration"]),
                          *(count(c, "before_draw_" + k) for k in ("fail", "skip", "close", "finish"))])
    return panel("影片与跳过", "首帧是否显示，何时离开画面",
                 table("片段 触发 可见 跳过/可见 完成 关闭 失败 未闭合", rows)
                 + '<p>完成、关闭、失败与跳过只计已显示首帧的片段。结束回调表示放映结束，不保证看完整片。未闭合包括缺失结束记录的影片。</p>'
                 + '<h4>首帧时间与出画前的例外</h4>'
                 + table("片段 首帧秒 可见至结束秒 帧前失败 帧前跳过 帧前关闭 帧前结束", early))


def transitions(data):
    rows, cut, counts, limits = [], [], [], []
    for i in range(2, 6):
        name = f"{i-1:02} → {i:02}"
        dist = data.get("transitions", {}).get(f"transit{i}", {})
        c = dist.get("counts", {})
        stages = [dist.get(k, {}) for k in ("before_picture", "picture_interval", "after_picture")]
        median = [v.get("p50_s") for v in stages]
        peak = max(median) if all(duration(v) != DASH for v in stages) else None
        stages_html = [f'<mark>{duration(v)}</mark>' if peak and v["p50_s"] == peak else duration(v)
                       for v in stages]
        rows.append([name, *(duration(dist.get(k, {})) for k in (
            "request_to_ready", "before_load", "load_to_ready")), *stages_html])
        for key, label in (("request_to_ready", "请求"), ("load_to_ready", "载入")):
            t = dist.get(key, {})
            limits.append([name + "　" + label, count(t, "n") or DASH,
                           fraction(count(t, "s20_to_30"), count(t, "n")),
                           fraction(count(t, "over_30s"), count(t, "n"))])
        if dist:
            counts.append([name, *(count(c, k) for k in ("attempts", "triggered", "paired", "warm_reuse",
                          "no_movie", "incomplete", "out_of_order", "ambiguous"))])
            cut.append([name, *(count(c, k) for k in ("finish", "skip", "close", "fail",
                        "before_draw_fail", "before_draw_stop"))])
    note = ('<p>这份旧汇总不含同次尝试的配对时间。请用原始战役日志重新生成，不能用其他表的分位数相减。</p>'
            if not counts else '')
    return panel("转场等待拆解", "先看进章总时长，再分画面前、中、后",
                 note + '<p>同一目标章、同次尝试、单次载入和放映，首帧、结束与可玩齐全才计时。每项为 P50 / P95 秒及样本数，分位数不能相加。绿色标出画面前、中、后中位数最长的一段。</p>'
                 + table("转场 请求至可玩 请求至载入 载入至可玩 载入至首帧 画面区间 画面后至可玩", rows)
                 + '<p>请求至载入可能包含验票和读档选择。画面区间从影片首帧到结束或更早的角色画面。画面前久可查准备、解码，画面后久可查跳过后仍在进行的加载与恢复操作。无法据此推断连续播放时长或着色器编译耗时。</p>'
                 + '<h4>到可玩的长等待</h4>' + table("转场与计时起点 配对数 20至30秒（含） 超过30秒", limits)
                 + '<h4>配对完整度</h4>'
                 + table("目标章 尝试 影片记录 已配对 热复用 无影片记录 缺项 倒序 重复", counts)
                 + '<p>按目标章列出全部尝试。直接选关或可玩前返回可能没有转场。热复用没有新载入。未配对不参与拆时。</p>'
                 + table("转场 完成 主动跳过 中途关闭 播放失败 帧前失败 帧前停止", cut)
                 + '<p>前四项为已配对样本的结束方式。出画前未能播放的记录另列。所有影片触发与未闭合情况见「影片与跳过」。</p>')


def integrity(data):
    q = data["quality"]
    body = (strip(q, QUALITY, True)
            + '<p>坏行和冲突行不参与统计。同一次启动按序号去重。写满、缺收尾、缺序号和结局未决分开计，不能判断崩溃、断线或流失。</p>'
              '<h4>SDK 低频摘要</h4>'
            + strip(data["sdk_local"], {"admitted": "本地接纳", "limited": "节流", "declined": "未接纳", "off": "关闭"}, True)
            + '<p>本地接纳只代表客户端接收。是否上行或在平台看板可见尚未确认。节流不改变本地可玩次数与通过率分母。</p>')
    return panel("记录质量与本地接纳", "含零值与异常计数", body)


def guidance(chapters, quality):
    if not any(count(ch, "ready") for ch in chapters):
        return "没有可玩样本。请核对通道，再看进章请求、票窗与可玩前未决记录。"
    if count(quality, "open_attempts"):
        return "有可玩尝试缺少结局。先核对收尾与缺序，再比较观察和已决通过率。"
    stops = [(count(obj, "exit"), count(obj, "reached"), i, OBJECTIVES[key])
             for i, ch in enumerate(chapters, 1) for key, obj in ch["objectives"].items()
             if key in OBJECTIVES and count(obj, "reached") >= count(obj, "exit") > 0]
    if stops:
        exits, reached, i, place = max(stops)
        ch = chapters[i-1]
        if count(ch["by_source"]["replay"], "exits") == count(ch, "exits"):
            return (f"第 {i} 章的明确离场均来自重玩。先看正常推进的胜局，再决定是否调整前段难度。")
        return (f"第 {i} 章「{place}」有 {exits}/{reached} 次到达后明确离场。"
                "请结合当地死亡、再访与票窗返回检查阻碍。")
    if any(count(c["gate"], "paired_backs") for c in chapters):
        return "票窗有明确返回。请分开复查两阀后的中断与进章前的请求，保留未确认结果。"
    if any(count(c, "deaths") for c in chapters):
        return "查看死亡集中在哪个目标，再结合断点、补给和空击数判断战斗压力。"
    return "逐章核对胜局后的续章请求与实际可玩数。小样本优先看次数。"


def board(chapters):
    fields = (("wins", "胜利", "win"), ("exits", "离场", "exit"), ("restart", "重开", "retry"),
              ("failed", "败局", "failed"), ("open", "未决", "open"))
    legend = ''.join(f'<span><i class="{cls}"></i>{label}</span>' for _, label, cls in fields)
    output = (f'<div class="legend">{legend}</div><div class="board">'
              '<div class="lane labels"><span>章节</span><span>可玩尝试 · 共同比例尺</span>'
              '<span>观察通过</span><span>已决通过</span><span>正常推进</span></div>')
    scale = max(1, *(count(ch, "ready") for ch in chapters))
    for i, ch in enumerate(chapters, 1):
        bars = ''.join(f'<i class="{cls}" style="width:{min(100,count(ch,key)*100/scale):.4f}%"></i>'
                       for key, _, cls in fields)
        note = [f'可玩 {count(ch,"ready")}'] + [
            f'{label} {count(ch, key)}' for key, label, _ in fields
            if key in ("wins", "exits", "open") or count(ch, key)]
        output += (f'<div class="lane"><strong><em>{i:02}</em>{CHAPTERS[i-1]}</strong>'
                   f'<div class="track"><div aria-hidden="true">{bars}</div><span>{"　".join(note)}</span></div>')
        for name, series, key in (("观察通过", ch, "ready"), ("已决通过", ch, "resolved"),
                                  ("正常推进", ch["natural"], "ready")):
            output += f'<div class="rate"><span>{name}</span>{pct(series, "wins", key)}</div>'
        output += '</div>'
    return (output + '</div><p>观察通过为胜利 / 可玩，已决通过剔除未决。正常推进只算选关与胜利页续章的胜利 / 可玩。'
            '重玩、重开和读书签仍计入全章观察。</p>')


def report_body(data, scenario):
    if data.get("schema") != 1 or data.get("channel") not in CHANNELS:
        raise ValueError("Unsupported field report")
    chapters, q = data["chapters"], data["quality"]
    if [ch["chapter"] for ch in chapters] != [1, 2, 3, 4, 5]:
        raise ValueError("Expected five ordered chapters")

    def total(key):
        return sum(count(ch, key) for ch in chapters)

    entries = ((total("ready"), "真正可玩", f'已决 {total("resolved")} 次'),
               (total("wins"), "章节胜利", f'续章可玩 {total("next_ready")} 次'),
               (total("exits"), "明确离场", f'重开另计 {total("restart")} 次'),
               (total("open"), "结局未决", f'可玩前另有 {total("pending_request")} 次未决'))
    header = (f'<div class="status"><span>{CHANNELS[data["channel"]]}　/　{data["channel"]}</span>'
              f'<span>启动 {count(q,"launches")}　坏行 {count(q,"bad_lines")}　缺序 {count(q,"missing_sequence")}　'
              f'截断 {count(q,"capped")}　缺收尾 {count(q,"unclosed")}</span></div>')
    if scenario:
        header += f'<p class="scenario">{escape(scenario)}</p>'
    stats = ''.join(f'<div><span>{name}</span><strong>{n}</strong><small>{note}</small></div>'
                    for n, name, note in entries)
    return (header + f'<div class="stats">{stats}</div>'
            + '<section><div class="line"><h2>五章通行记录</h2><small>01 — 05</small></div>'
            + board(chapters)
            + f'<aside><strong>复查建议</strong><span>{escape(guidance(chapters, q))}</span></aside></section>'
            + '<section><div class="line"><h2>逐章复盘</h2><small>展开查看最后目标与离场原因</small></div>'
            + '<p>时间为 P50 / P95 秒，n 为有效区间数。日志精度 0.1 秒，0.0 表示不足一个计时刻度，— 表示无样本或不适用。</p>'
            + ''.join(chapter_detail(i, ch) for i, ch in enumerate(chapters, 1))
            + '</section><section><div class="line"><h2>入场与核验</h2><small>按同次尝试配对</small></div>'
            + progression(chapters) + tickets(chapters) + transitions(data)
            + screenings(data["films"]) + integrity(data) + '</section>')


STYLE = """
:root{color-scheme:dark;--bg:#08131a;--panel:#10232c;--ink:#e8eee9;--muted:#a3b9bf;--edge:#28434c;
--brass:#e2ba79;--lamp:#6bd8bd;--red:#ef9777;--mono:ui-monospace,'SFMono-Regular',Consolas,monospace}
*{box-sizing:border-box}body{margin:0;background:linear-gradient(155deg,#132a33,transparent 32rem),var(--bg);
color:var(--ink);font:15px/1.6 system-ui,'PingFang SC','Microsoft YaHei',sans-serif;
font-variant-numeric:tabular-nums;overflow-wrap:anywhere}
main{max-width:1216px;margin:auto;padding:40px 42px 30px}
header,.line,.status,summary,aside,.legend,header div{display:flex;align-items:center;gap:16px}
header,.line,.status{justify-content:space-between}header{padding:0 0 22px;border-bottom:3px double #816b4d}
svg{width:56px;height:64px;color:var(--brass);flex-shrink:0}header div{gap:18px}
h1,h2,h4,p{margin:0}h1{font-size:26px;letter-spacing:.07em}h1 span{color:var(--brass);font:600 18px var(--mono);letter-spacing:.24em}
header small{display:block;letter-spacing:.08em;margin-top:5px;font-weight:400}
header>span,.line small{color:var(--brass);font:12px/1.5 var(--mono);letter-spacing:.1em}
header>span::before{content:"";display:inline-block;width:28px;height:5px;margin:0 12px 1px 0;
background:var(--lamp);box-shadow:0 0 12px #65f6c575}h2{font-size:20px;letter-spacing:.06em}
h4{font-size:16px;color:var(--brass);margin:24px 0 10px}small,p,.status,.legend,footer,.none{color:var(--muted);font-size:13px}
p{line-height:1.8;margin:10px 0}b{font-weight:600;color:var(--ink)}section{margin-top:32px}
.status,.legend,.line,.chips{flex-wrap:wrap}.status{padding:15px 0;gap:4px}.status span:first-child{color:var(--lamp)}
.scenario{margin:-5px 0 15px}.line{gap:6px 10px;margin-bottom:12px}.line::after{content:"";flex:1;height:1px;background:var(--edge)}
.line small{order:1}.legend{gap:16px;margin:0 0 12px}
.legend i{display:inline-block;width:9px;height:9px;margin-right:7px}
.win{background:var(--lamp)}.exit{background:var(--red)}.open{background:repeating-linear-gradient(135deg,#b6c1c2 0 3px,#536c74 3px 6px)}
.retry{background:var(--brass)}.failed{background:#b48fc9}
.stats{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));border:1px solid var(--edge);background:var(--panel)}
.stats>div{padding:16px 24px;background:linear-gradient(#18323c,transparent);border-top:2px solid #43616b}
.stats>div+div{border-left:1px solid var(--edge)}.stats>div:nth-child(2){border-top-color:var(--lamp)}
.stats>div:nth-child(3){border-top-color:var(--red)}.stats strong{display:block;font:500 42px/1.25 var(--mono);color:var(--brass);margin:3px 0}
.stats>div:nth-child(2) strong{color:var(--lamp)}.stats>div:nth-child(3) strong{color:var(--red)}
.stats span{letter-spacing:.06em;font-size:14px}.board{border-top:1px solid var(--edge)}
.lane{display:grid;grid-template-columns:1.15fr 3fr repeat(3,1fr);align-items:center;gap:16px;
text-align:right;border-bottom:1px solid var(--edge);padding:14px 12px}
.lane:nth-child(even),tbody tr:nth-child(odd){background:#10232c82}
.lane>strong,.lane>span:nth-child(-n+2),.track{text-align:left}.labels{padding-block:9px}
.labels,.rate>span,.track span{font-size:13px;color:var(--muted)}.lane em{font:16px var(--mono);color:var(--brass);margin-right:14px}
.lane>strong{font-size:16px}.track>div{display:flex;background:#243841;height:8px;margin:0 0 6px}.track i+i{box-shadow:inset 1px 0 var(--bg)}
.rate>span{display:none}.rate b{font:600 16px var(--mono)}.rate small,td small{display:block;font:13px/1.5 var(--mono)}
mark{display:inline-block;background:#17403e;color:var(--lamp);padding:2px 7px;border-left:2px solid var(--lamp)}
aside{border-left:3px solid var(--brass);background:#2a2a25;padding:14px 18px;margin:20px 0;font-size:14px}
aside strong{color:var(--brass);flex-shrink:0}details{border-top:1px solid var(--edge)}details:last-child{border-bottom:1px solid var(--edge)}
summary{cursor:pointer;list-style:none;min-height:60px;padding:10px 14px}summary::-webkit-details-marker{display:none}
summary strong{font-size:16px}summary span{margin-left:auto;color:var(--muted);font-size:13px}
summary::after{content:"＋";color:var(--brass);font:20px var(--mono)}
summary:hover,details[open]>summary{background:#16303a}details[open]>summary::after{content:"−"}
summary:focus-visible,input:focus-visible+label{outline:2px solid var(--lamp);outline-offset:2px}
.body{padding:16px 20px 20px;background:#0c1c24}.pair{display:grid;grid-template-columns:1fr 1fr;gap:22px}
.chips{display:flex;gap:7px;color:var(--muted)}.chips span{background:#172e37;padding:5px 10px;font-size:14px}
.chips b{font-family:var(--mono);color:var(--brass);margin-left:4px}
table{border-collapse:collapse;width:100%;font-size:14px;text-align:right}
th,td{padding:10px 9px;border-bottom:1px solid var(--edge);font-weight:400}
thead th{color:var(--muted);font-size:13px}th:first-child{text-align:left}tbody th{color:var(--brass)}
footer{padding:24px 0;border-top:3px double #816b4d;margin-top:32px}
fieldset{padding:0;min-width:0;border:none;margin:20px 0 0}
legend{padding:0;color:var(--muted);font-size:13px;margin-bottom:8px}
input{position:absolute;width:1px;height:1px;clip-path:inset(50%)}
label{cursor:pointer;display:inline-block;border:1px solid #425f69;padding:10px 17px;font-size:14px;color:var(--muted);margin:0 6px 4px 0}
input:checked+label{background:#183c3e;border-color:#58ad9d;color:var(--lamp)}fieldset>article{display:none}
#route:checked~.route,#stress:checked~.stress{display:block}
@media(min-width:801px) and (max-height:980px){
main{padding-top:22px}header{padding-bottom:12px}fieldset{margin-top:12px}legend{margin:0 0 6px}
label{padding:7px 14px}.status{padding:10px 0}.scenario{margin:0 0 10px}
.stats>div{padding-block:11px}.stats strong{font-size:36px}
section{margin-top:20px}.lane{padding-block:9px}.line,.legend{margin-bottom:9px}}
@media(max-width:1020px){
main{padding:28px 24px}.lane{grid-template-columns:1.3fr 2.5fr repeat(3,1fr);gap:12px}
.lane em{margin-right:7px}.stats>div{padding:14px 16px}.pair{grid-template-columns:1fr;gap:0}
.body{padding:12px}td,th{padding:8px 5px}}
@media(max-width:800px){
header>span,.labels{display:none}.lane:not(.labels){grid-template-columns:repeat(3,minmax(0,1fr));text-align:left;gap:10px;padding:14px}
.lane>strong,.track{grid-column:1/-1}.rate>span{display:block;margin-bottom:3px}
.rate+.rate{border-left:1px solid var(--edge);padding-left:12px}.track>div{height:6px}
thead{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
table,tbody,th,td{display:block}tbody{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}
tr{display:block;border:1px solid var(--edge);padding:4px 10px}
td{display:flex;align-items:baseline;justify-content:flex-end;gap:5px;flex-wrap:wrap}
td::before{content:attr(data-label);margin-right:auto;color:var(--muted);font-size:13px}
td:last-child{border:0}.stats{grid-template-columns:repeat(2,minmax(0,1fr))}
.stats>div:nth-child(3){border-left:0;border-top:1px solid #9e695a}
summary{flex-wrap:wrap;position:relative;padding-right:44px;gap:3px}
summary span{width:100%}summary::after{position:absolute;right:14px}}
@media(max-width:570px){
main{padding:22px 15px}svg{width:36px}header div{gap:10px}header{padding-bottom:14px}
h1{font-size:22px}h1 span{font-size:13px;letter-spacing:.16em}header small{letter-spacing:0;font-size:12px}
section{margin-top:24px}.line small{letter-spacing:0}.stats strong{font-size:32px}
.stats>div{padding:12px}.legend{gap:10px}.rate b{font-size:14px}.rate+.rate{padding-left:8px}
aside{display:block}aside strong{display:block;margin-bottom:4px}
tbody{grid-template-columns:1fr}label{padding:9px 11px}summary{padding-left:6px}
.lane:not(.labels){padding:12px 7px}.body{padding:10px 7px}.status{line-height:1.8}}
"""

BADGE = """<svg aria-hidden="true" viewBox="0 0 56 64" fill="none" stroke="currentColor" stroke-width="1.7">
<path d="M4 12 28 2l24 10v40L28 62 4 52zM8 15 28 7l20 8v34L28 57 8 49z"/>
<path d="M16 36V23a12 7 0 0 1 24 0v13l-4 6H20zm0-6h24m-12-9v9M16 48l7-6m17 6-7-6m-12 4h14"/>
<path d="M21 35h4m6 0h4" stroke="#70dbbd" stroke-width="3"/></svg>"""


def page(body):
    return f"""<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>冥票 / GRAVEFARE · 五章战役复盘</title><style>{STYLE}</style></head>
<body><main><header><div>{BADGE}<h1>冥票 <span>/ GRAVEFARE</span>
<small>五章战役复盘　·　以尝试计次，不统计人数</small></h1></div><span>FIELD REPORT　/　LOCAL</span></header>
{body}
<footer>本地离线复盘　/　只包含所选通道的汇总。记录可能不全，无法推断真实玩家留存、支付或平台覆盖率。</footer>
</main></body></html>"""


def render(data):
    return page(report_body(data, ""))


def examples(route, pressure):
    """Keep two different QA paths independent, including their denominators."""
    if any(d["channel"] != "test" for d in (route, pressure)):
        raise ValueError("Only isolated tests may be labeled as examples")
    complete = report_body(route, "按实时钟跑完五章，随后重玩第一章并主动回菜单。脚本驱动战斗与移动，停留和胜率不代表玩家表现。")
    interrupted = report_body(pressure, "刻意中断、重开和验票返回，核对压力场景下的计数。没有合并贯通样本。")
    return page(f"""<fieldset><legend>切换独立测试场景</legend>
<input id="route" type="radio" name="sample" checked><label for="route">全程贯通 · 实时</label>
<input id="stress" type="radio" name="sample"><label for="stress">中断压力</label>
<article class="route">{complete}</article>
<article class="stress">{interrupted}</article></fieldset>""")

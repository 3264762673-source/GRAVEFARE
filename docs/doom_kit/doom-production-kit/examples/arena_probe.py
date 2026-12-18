"""熔钟站 | 碎片回收的离散纸面实验。直接运行 python arena_probe.py。

节点 0–5 首尾相连，起点 0。每拍先原地攻击，再移动至相邻一格或等待。
所有位置均可命中当前机体。前两台机体碎裂时各掉一枚含 2 能量的碎片。
near 的两枚落在 5 格，far 的两枚落在 3 格。floor 需接触，auto 当拍入账。
每三拍（第 2、5、8……拍）钟面闪烁，站在 1、3、5 格的玩家损失 1 盾。
击散最后一台立即清场。未模拟瞄准、反应延迟、遮挡、声画提示或主观压力。
纸模独立取值。无能量时仍能从任意格打 1 点伤害，给守点留下完整清场路径。
切片中需靠近机体才能使用的无耗共鸣，以及实际回芯量，均留待灰盒试玩。
"""

RING_SIZE = 6
EXPOSED = {1, 3, 5}
ENEMY_HP = (3, 7, 7)
START_SHIELD = 6
LIMIT = 32
LAYOUTS = {"near": (5, 5), "far": (3, 3)}
POLICIES = ("hold", "clockwise", "countercw", "retrieve")


def distance(position, target):
    return min((target - position) % RING_SIZE, (position - target) % RING_SIZE)


def next_position(policy, position, energy, ground):
    if policy == "hold":
        return position
    if policy in ("clockwise", "countercw"):
        step = 1 if policy == "clockwise" else -1
    else:
        # 能量用尽时去最近的落点，其他时候返回 0。等距时选择顺时针。
        target = 0
        if ground and energy == 0:
            target = min(ground, key=lambda tile: distance(position, tile))
        if target == position:
            return position
        clockwise = (target - position) % RING_SIZE
        step = 1 if clockwise <= RING_SIZE // 2 else -1
    return (position + step) % RING_SIZE


def simulate(drops, policy, automatic):
    position, energy, shield = 0, 1, START_SHIELD
    enemy, hp = 0, ENEMY_HP[0]
    ground = {}  # 格号 -> 碎片数，碎片保留至拾取
    taken = steps = 0
    outcome = "timeout"

    for tick in range(1, LIMIT + 1):
        # 同一瞄准与开火规则：有能量时消耗 1 点造成 3 伤害，否则造成 1。
        if energy:
            hp -= 3
            energy -= 1
        else:
            hp -= 1
        if hp <= 0:
            if enemy == len(ENEMY_HP) - 1:
                outcome = "clear"
                break
            tile = drops[enemy]
            if automatic or tile == position:
                energy += 2
                taken += 1
            else:
                ground[tile] = ground.get(tile, 0) + 1
            enemy += 1
            hp = ENEMY_HP[enemy]

        destination = next_position(policy, position, energy, ground)
        steps += int(destination != position)
        position = destination
        collected = ground.pop(position, 0)
        energy += 2 * collected
        taken += collected

        if tick % 3 == 2 and position in EXPOSED:
            shield -= 1
            if shield == 0:
                outcome = "depleted"
                break
    return outcome, tick, START_SHIELD - shield, taken, steps


if __name__ == "__main__":
    print("layout mode   policy     result  ticks shield_lost shards steps")
    for layout, drops in LAYOUTS.items():
        for automatic in (False, True):
            mode = "auto" if automatic else "floor"
            for policy in POLICIES:
                outcome, tick, lost, shards, steps = simulate(drops, policy, automatic)
                print(f"{layout:6} {mode:6} {policy:10} {outcome:7} "
                      f"{tick:5} {lost:11} {shards:6} {steps:5}")

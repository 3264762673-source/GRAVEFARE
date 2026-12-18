#!/usr/bin/env python3
"""Squad-mode run projection (docs/design.md §6 "数值与节奏").

Compares three strategies (normal: open 6-10 chests then start the teleporter; rush: head for
the teleporter on landing; greedy: open every chest and shrine first) at both ends of the
efficiency range, using the live numbers in game/squad/data/run/*.tres plus the enemy table in
design §5. It projects map times, threat tiers, chest counts, level and a coarse survival
margin. It proves the numeric skeleton only; it is not play evidence.

Usage:
  python3 tools/sim_run.py                      # Markdown summary, 400 runs per cell
  python3 tools/sim_run.py --runs 1000 --json out.json
  python3 tools/sim_run.py --set coeff_slope_per_minute=0.05 --set chest_base_price=30
  python3 tools/sim_run.py --difficulty hardcore
"""

from __future__ import annotations

import argparse
import json
import math
import random
import re
import statistics
import sys
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TUNING_TRES = ROOT / "game/squad/data/run/run_tuning.tres"
UPGRADE_TRES = ROOT / "game/squad/data/run/upgrade_table.tres"

# Enemy table (design §5): level-1 health, spawn cost, sustained damage per second while engaged,
# spawn weight, pack size range, small flag. SQ-ENEMY's EnemyDef files supersede hp/cost when
# present (see load_enemy_defs).
ENEMIES = {
    "imp": dict(hp=40, cost=6, dps=5.0, weight=30, pack=(4, 6), small=True),
    "fly": dict(hp=30, cost=8, dps=4.0, weight=20, pack=(2, 3), small=True),
    "keyboard": dict(hp=160, cost=22, dps=10.0, weight=16, pack=(1, 2), small=False),
    "netadmin": dict(hp=220 * 1.3, cost=30, dps=4.0, weight=10, pack=(1, 1), small=False),
    "colossus": dict(hp=1400, cost=110, dps=10.0, weight=6, pack=(1, 1), small=False),
}
COLOSSUS_CAP = 2
COLOSSUS_CAP_CHARGING = 4
# Guardian health multiplier per map (SQ-ENEMY trending.tres map_health_scale; bosses do not
# use the enemy-level health scaling).
GUARDIAN_MAP_SCALE = [1.0, 1.2, 1.44, 1.728]

# Assumptions that are not in the design tables. Each is a guess to recheck against timed play.
ASSUME = dict(
    hero_base_damage=12.0,          # design §4: "基础 12"
    hero_damage_per_level=0.10,     # design §4: +10% damage per level
    hero_health_per_level=0.12,     # design §4: +12% health per level
    squad_base_health=480.0,        # ROOT 180 + PATCH 140 + DAEMON 160 (default bot picks)
    # Sustained multiples of base damage per second per hero, primary + skills averaged over
    # cooldowns (design §4: ROOT ~4.6, SUDO ~3.6 with crit, DAEMON ~4.2 + turret, PATCH ~3.5).
    hero_damage_multiple=5.0,
    bot_effectiveness=0.75,         # AI teammates land fewer hits than the player
    # Efficiency losses come mostly from walking, searching and interruptions; only this share
    # of the loss applies to damage output (aim, target switching).
    combat_efficiency_weight=0.5,
    arrival_seconds=6.0,            # spawns 25-45 m away need this long to engage
    engaged_fraction=0.5,           # share of alive enemies attacking at any moment
    avoid_base=0.35,                # share of incoming damage dodged at efficiency 0 ...
    avoid_per_eff=0.35,             # ... plus this × efficiency (telegraphs and red circles)
    patch_heal_per_second=0.01,     # PATCH passive: 1% max health per second nearby
    guardian_hp=6000.0,             # replaced by trending.tres max_health when present
    # 0 = bosses as SQ-ENEMY ships them (guardian × map_health_scale, final boss flat);
    # 1 = bosses also take the enemy-level health multiplier 1 + 0.3 × (level − 1).
    boss_level_scaling=1.0,
    guardian_dps=36.0,              # level-1 sustained guardian damage while dodging nothing
    algorithm_hp=15000.0,
    algorithm_dps=44.0,
    arena_map_index=4,              # coeff map factor used in the final arena (no extra 1.2 jump)
    teleporter_distance=(70.0, 140.0),  # metres from where exploration ends to the teleporter
    detour=1.35,                    # walking path / straight line
    chest_sight=25.0,               # chests show a world icon within this distance (design §2)
    max_busy=0.7,                   # walking still progresses at 30% while fighting
    chest_open_seconds=1.5,
    interact_seconds=2.0,
    hero_speed=6.5,
    stay_in_circle=0.9,             # share of charge time with someone inside the 18 m circle
    map_area=200.0 * 200.0,
    normal_chest_target=(6, 10),
    normal_max_wait=90.0,           # normal player gives up farming for the next chest after this
    greedy_max_map_seconds=900.0,
    arena_chests=0,
    run_timeout=3600.0,
    # D-36 encounter pulse (D36-PACE). pace_relax_seconds = 0 keeps the constant income the
    # projection used before D-36. Outside charge / arena the director cycles
    # build -> peak -> relax with these income multipliers; relax buys no colossus.
    pace_build_seconds=0.0,
    pace_peak_seconds=0.0,
    pace_relax_seconds=0.0,
    pace_build_mult=0.8,
    pace_peak_mult=1.6,
    pace_relax_mult=0.2,
)

WHITES = ["overclock_chip", "sharpen", "sprint_patch", "repair_script", "firewall_shard", "bounce_protocol"]
GREENS = ["chain_lightning", "leech", "cooldown_cache", "burst_pack"]
REDS = ["infinite_loop", "mirror_clone"]


def parse_tres(path: Path) -> dict:
    values: dict = {}
    if not path.exists():
        return values
    in_resource = False
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("[resource]"):
            in_resource = True
            continue
        if not in_resource or "=" not in line:
            continue
        key, raw = [part.strip() for part in line.split("=", 1)]
        try:
            values[key] = int(raw) if re.fullmatch(r"-?\d+", raw) else float(raw)
        except ValueError:
            pass
    return values


def load_enemy_defs() -> None:
    """Use SQ-ENEMY's EnemyDef numbers for health and spawn cost when the files exist."""
    folder = ROOT / "game/squad/data/enemies"
    if not folder.exists():
        return
    aliases = {"imp": "imp", "fly": "fly", "popup": "fly", "keyboard": "keyboard",
               "admin": "netadmin", "shield": "netadmin", "colossus": "colossus"}
    for tres in folder.glob("*.tres"):
        stem = tres.stem.lower()
        if stem == "trending":
            scales = re.search(r"map_health_scale = PackedFloat32Array\(([^)]*)\)", tres.read_text(encoding="utf-8"))
            if scales:
                GUARDIAN_MAP_SCALE[:] = [float(x) for x in scales.group(1).split(",") if x.strip()]
            hp = parse_tres(tres).get("max_health")
            if hp:
                ASSUME["guardian_hp"] = float(hp)
            continue
        if stem == "algorithm":
            hp = parse_tres(tres).get("max_health")
            if hp:
                ASSUME["algorithm_hp"] = float(hp)
            continue
        key = next((value for alias, value in aliases.items() if alias in stem), None)
        if key is None:
            continue
        data = parse_tres(tres)
        for hp_key in ("max_health", "health", "hp"):
            if hp_key in data:
                ENEMIES[key]["hp"] = float(data[hp_key]) * (1.3 if key == "netadmin" else 1.0)
                break
        if "spawn_cost" in data:
            ENEMIES[key]["cost"] = int(data["spawn_cost"])


@dataclass
class Tuning:
    values: dict

    def __getattr__(self, name: str):
        try:
            return self.values[name]
        except KeyError as exc:
            raise AttributeError(name) from exc

    def rate(self, difficulty: str) -> float:
        return {"casual": self.casual_rate, "hardcore": self.hardcore_rate}.get(difficulty, self.standard_rate)

    def coeff(self, seconds: float, map_index: int, difficulty: str) -> float:
        base = 1.0 + self.coeff_slope_per_minute * (seconds / 60.0) * self.rate(difficulty)
        return base * self.map_growth ** (max(map_index, 1) - 1)

    def tier(self, coeff: float) -> int:
        if coeff >= self.tier_chaos:
            return 3
        if coeff >= self.tier_nightmare:
            return 2
        if coeff >= self.tier_hard:
            return 1
        return 0

    def chest_price(self, coeff: float) -> int:
        return int(round(self.chest_base_price * coeff ** self.chest_price_exponent))

    def coins(self, cost: int, coeff: float) -> int:
        return int(math.ceil(cost * self.coin_factor * coeff))

    def xp_to_next(self, level: int) -> float:
        return round(self.xp_base * self.xp_growth ** (level - 1))


TIER_NAMES = ["普通", "困难", "噩梦", "失控"]


@dataclass
class MapRecord:
    index: int
    seconds: float = 0.0
    chests: int = 0
    large: int = 0
    end_coeff: float = 1.0
    end_tier: int = 0
    level: int = 1
    min_health: float = 1.0
    charge_min_health_no_boss: float = 1.0
    max_chest_wait: float = 0.0
    first_chest_at: float = -1.0
    guardian_seconds: float = 0.0
    _charge_shadow: float = 1.0


@dataclass
class Run:
    tuning: Tuning
    table: dict
    strategy: str
    efficiency: float
    difficulty: str
    rng: random.Random
    elapsed: float = 0.0
    map_index: int = 1
    coins: float = 0.0
    level: int = 1
    xp: float = 0.0
    upgrades: dict = field(default_factory=dict)
    health: float = 1.0             # squad health as a fraction of the pool
    bank: float = 0.0
    alive: list = field(default_factory=list)  # [kind, remaining_hp, cost, arrive_at]
    failed: bool = False
    records: list = field(default_factory=list)
    map_time: float = 0.0
    busy: float = 0.0               # share of last step's damage budget spent on adds
    pace_clock: float = 0.0         # seconds into the current build/peak/relax cycle

    # ---------------------------------------------------------------- derived stats
    def coeff(self) -> float:
        index = min(self.map_index, int(ASSUME["arena_map_index"])) if self.map_index == 5 else self.map_index
        return self.tuning.coeff(self.elapsed, index, self.difficulty)

    def enemy_level(self) -> int:
        return 1 + int(math.floor((self.coeff() - 1.0) / 0.33))

    def enemy_hp_mult(self) -> float:
        return 1.0 + 0.3 * (self.enemy_level() - 1)

    def enemy_dmg_mult(self) -> float:
        return 1.0 + 0.2 * (self.enemy_level() - 1)

    def stacks(self, upgrade: str) -> int:
        return self.upgrades.get(upgrade, 0)

    def bot_whites(self) -> int:
        return int(self.tuning.bot_whites_per_map) * (self.map_index - 1)

    def pool(self) -> float:
        a = ASSUME
        base = a["squad_base_health"] * (1.0 + a["hero_health_per_level"] * (self.level - 1))
        player_share = 1.0 / 3.0
        shield = self.table["shield_per_stack"] * (self.stacks("firewall_shard") * player_share
                                                   + self.bot_whites() / 6.0 * 2 * player_share)
        return base * (1.0 + shield)

    def player_mult(self, vs_boss: bool) -> float:
        t = self.table
        mult = 1.0 + t["attack_speed_per_stack"] * self.stacks("overclock_chip")
        mult *= 1.0 + t["crit_per_stack"] * self.stacks("sharpen") * (t["crit_multiplier"] - 1.0)
        mult *= 1.0 / (1.0 - t["cooldown_per_stack"]) ** (0.4 * self.stacks("cooldown_cache")) \
            if self.stacks("cooldown_cache") else 1.0
        chain = self.stacks("chain_lightning")
        if not vs_boss and chain > 0:
            mult += t["chain_chance"] * t["chain_damage"] * (t["chain_bounces"] + chain - 1)
        if not vs_boss:
            mult += 0.12 * self.stacks("burst_pack")
        mult += 0.06 * self.stacks("infinite_loop")
        mult += 0.6 * t["clone_duration"] / t["clone_interval"] * t["clone_damage"] * self.stacks("mirror_clone")
        return mult

    def squad_dps(self, vs_boss: bool = False) -> float:
        a = ASSUME
        base = a["hero_base_damage"] * (1.0 + a["hero_damage_per_level"] * (self.level - 1)) * a["hero_damage_multiple"]
        t = self.table
        bot_mult = 1.0 + self.bot_whites() / 6.0 * (t["attack_speed_per_stack"] + t["crit_per_stack"])
        combat_eff = 1.0 - a["combat_efficiency_weight"] * (1.0 - self.efficiency)
        return base * (self.player_mult(vs_boss) + 2.0 * a["bot_effectiveness"] * bot_mult) * combat_eff

    def avoid(self) -> float:
        return ASSUME["avoid_base"] + ASSUME["avoid_per_eff"] * self.efficiency

    def pace(self, dt: float) -> tuple:
        """D-36 pulse: (income multiplier, colossus allowed) for a non-charge, non-arena step."""
        a = ASSUME
        build, peak, relax = a["pace_build_seconds"], a["pace_peak_seconds"], a["pace_relax_seconds"]
        if relax <= 0.0:
            return 1.0, True
        cycle = build + peak + relax
        at = self.pace_clock
        self.pace_clock = (self.pace_clock + dt) % cycle
        if at < build:
            return a["pace_build_mult"], True
        if at < build + peak:
            return a["pace_peak_mult"], True
        return a["pace_relax_mult"], False

    # ---------------------------------------------------------------- per-second simulation
    def step(self, dt: float, charging: bool, arena: bool, boss: dict | None, record: MapRecord) -> None:
        t = self.tuning
        coeff = self.coeff()
        mult = t.charge_multiplier if charging else 1.0
        allow_colossus = True
        if arena:
            mult = t.arena_multiplier
        elif not charging:
            mult, allow_colossus = self.pace(dt)
        else:
            self.pace_clock = 0.0       # the pulse restarts at build after the charge
        self.bank = min(self.bank + t.points_per_second * coeff * mult * dt,
                        t.points_per_second * coeff * t.max_bank_seconds * max(mult, 1.0))
        self.spawn(charging, coeff, allow_colossus)
        # Damage: the squad clears engaged adds first, the rest goes to the boss.
        dps_adds = self.squad_dps(False) * dt
        dps_boss_scale = self.squad_dps(True) / max(self.squad_dps(False), 1e-6)
        engaged = [e for e in self.alive if e[3] <= self.elapsed]
        engaged.sort(key=lambda e: e[1])
        budget = dps_adds
        add_budget_start = budget
        if boss is not None:
            reserve = 0.55 if engaged else 1.0
            boss_budget = budget * reserve
            budget -= boss_budget
            boss["hp"] -= boss_budget * dps_boss_scale
        incoming = 0.0
        killed_xp = 0.0
        for enemy in engaged:
            if budget <= 0.0:
                break
            take = min(enemy[1], budget)
            enemy[1] -= take
            budget -= take
            if enemy[1] <= 0.0:
                self.on_kill(enemy[2], coeff)
                killed_xp += enemy[2]
        if budget > 0.0 and boss is not None:
            boss["hp"] -= budget * dps_boss_scale
        spent = add_budget_start - max(budget, 0.0)
        self.busy = min(ASSUME["max_busy"], spent / max(add_budget_start, 1e-6)) if boss is None else 1.0
        self.alive = [e for e in self.alive if e[1] > 0.0]
        for enemy in self.alive:
            if enemy[3] <= self.elapsed:
                incoming += ENEMIES[enemy[0]]["dps"] * ASSUME["engaged_fraction"]
        incoming *= self.enemy_dmg_mult() * (1.0 - self.avoid())
        boss_incoming = 0.0
        if boss is not None and boss["hp"] > 0.0:
            boss_incoming = boss["dps"] * self.enemy_dmg_mult() * (1.0 - self.avoid())
        heal = ASSUME["patch_heal_per_second"] * self.pool()
        heal += self.table["lifesteal_per_stack"] * self.stacks("leech") * self.squad_dps() / 3.0
        pool = self.pool()
        self.health += ((heal - incoming - boss_incoming) * dt) / pool
        self.health = min(self.health, 1.0)
        record.min_health = min(record.min_health, self.health)
        if charging:
            # Survival margin against adds alone (R5): same step without the guardian.
            record.charge_min_health_no_boss = min(record.charge_min_health_no_boss,
                                                   record._charge_shadow + ((heal - incoming) * dt) / pool)
            record._charge_shadow = min(1.0, record._charge_shadow + ((heal - incoming) * dt) / pool)
        if self.health <= 0.0:
            self.failed = True
        self.elapsed += dt
        self.map_time += dt

    def spawn(self, charging: bool, coeff: float, allow_colossus: bool = True) -> None:
        t = self.tuning
        cap = int(t.alive_cap)
        small_only = self.map_index == 1 and self.map_time < t.small_only_seconds
        hp_mult = self.enemy_hp_mult()
        guard = 0
        while len(self.alive) < cap and guard < 20:
            guard += 1
            colossi = sum(1 for e in self.alive if e[0] == "colossus")
            colossus_cap = COLOSSUS_CAP_CHARGING if charging else COLOSSUS_CAP
            options = [(k, v) for k, v in ENEMIES.items()
                       if v["cost"] <= self.bank and (v["small"] or not small_only)
                       and (k != "colossus" or (allow_colossus and colossi < colossus_cap))]
            if not options:
                return
            total = sum(v["weight"] for _, v in options)
            pick = self.rng.uniform(0.0, total)
            for kind, data in options:
                pick -= data["weight"]
                if pick <= 0.0:
                    break
            count = self.rng.randint(*data["pack"])
            arrive = self.elapsed + ASSUME["arrival_seconds"] * self.rng.uniform(0.7, 1.3)
            for _ in range(count):
                if self.bank < data["cost"] or len(self.alive) >= cap:
                    break
                self.bank -= data["cost"]
                self.alive.append([kind, data["hp"] * hp_mult, data["cost"], arrive])

    def on_kill(self, cost: int, coeff: float) -> None:
        self.coins += self.tuning.coins(cost, coeff)
        self.xp += cost
        while self.level < self.tuning.level_cap and self.xp >= self.tuning.xp_to_next(self.level):
            self.xp -= self.tuning.xp_to_next(self.level)
            self.level += 1
        heal = self.table["repair_per_stack"] * self.stacks("repair_script") / 3.0
        self.health = min(1.0, self.health + heal)

    def roll(self, source: str) -> str:
        t = self.tuning
        weights = {"chest": (t.chest_white, t.chest_green, t.chest_red),
                   "large": (t.large_white, t.large_green, t.large_red),
                   "chance": (t.chance_white, t.chance_green, 0.0)}[source]
        pick = self.rng.uniform(0.0, sum(weights))
        pool = WHITES if pick < weights[0] else GREENS if pick < weights[0] + weights[1] else REDS
        return self.rng.choice(pool)

    def gain(self, upgrade: str) -> None:
        self.upgrades[upgrade] = self.upgrades.get(upgrade, 0) + 1

    def walk(self, metres: float, record: MapRecord) -> None:
        """Walk while fighting: progress slows by the share of time spent killing engaged adds."""
        speed = ASSUME["hero_speed"] * (1.0 + self.table["move_speed_per_stack"] * self.stacks("sprint_patch"))
        remaining = metres * ASSUME["detour"]
        while remaining > 0.0 and not self.failed:
            self.step(1.0, False, False, None, record)
            remaining -= speed * self.efficiency * (1.0 - self.busy)

    def advance(self, seconds: float, record: MapRecord, charging: bool = False, arena: bool = False,
                boss: dict | None = None) -> None:
        remaining = seconds
        while remaining > 0.0 and not self.failed:
            dt = min(1.0, remaining)
            self.step(dt, charging, arena, boss, record)
            remaining -= dt

    # ---------------------------------------------------------------- map phases
    def play_map(self) -> MapRecord:
        t = self.tuning
        record = MapRecord(index=self.map_index)
        record._charge_shadow = self.health
        self.map_time = 0.0
        self.bank = 0.0
        self.alive = []
        self.pace_clock = 0.0
        start = self.elapsed
        arena = self.map_index == 5
        self.advance(t.landing_seconds, record)
        if self.map_index == 1:
            for _ in range(int(t.intro_pack_count)):
                self.alive.append(["imp", ENEMIES["imp"]["hp"], ENEMIES["imp"]["cost"], self.elapsed + 2.0])
        if not arena:
            self.explore(record)
            self.walk(self.rng.uniform(*ASSUME["teleporter_distance"]), record)
            self.advance(ASSUME["interact_seconds"], record)
            scale = GUARDIAN_MAP_SCALE[min(self.map_index, len(GUARDIAN_MAP_SCALE)) - 1]
            if ASSUME["boss_level_scaling"] > 0.0:
                scale *= self.enemy_hp_mult()
            boss = dict(hp=ASSUME["guardian_hp"] * scale, dps=ASSUME["guardian_dps"])
            charge = 0.0
            boss_start = self.elapsed
            record._charge_shadow = self.health
            while not self.failed and (charge < t.charge_seconds or boss["hp"] > 0.0):
                charging = charge < t.charge_seconds
                self.advance(1.0, record, charging=charging, boss=boss if boss["hp"] > 0.0 else None)
                if boss["hp"] <= 0.0 and record.guardian_seconds == 0.0:
                    record.guardian_seconds = self.elapsed - boss_start
                if charging:
                    charge += ASSUME["stay_in_circle"]
                if self.elapsed - start > ASSUME["run_timeout"]:
                    self.failed = True
            self.advance(ASSUME["interact_seconds"] + t.teleport_seconds, record)
        else:
            scale = self.enemy_hp_mult() if ASSUME["boss_level_scaling"] > 0.0 else 1.0
            boss = dict(hp=ASSUME["algorithm_hp"] * scale, dps=ASSUME["algorithm_dps"])
            boss_start = self.elapsed
            while not self.failed and boss["hp"] > 0.0:
                self.advance(1.0, record, arena=True, boss=boss)
                if self.elapsed - start > ASSUME["run_timeout"]:
                    self.failed = True
            record.guardian_seconds = self.elapsed - boss_start
        record.seconds = self.elapsed - start
        record.end_coeff = self.coeff()
        record.end_tier = t.tier(record.end_coeff)
        record.level = self.level
        return record

    def explore(self, record: MapRecord) -> None:
        t = self.tuning
        chests, large = 12, 3
        supply = 3
        if self.strategy == "normal":
            target = self.rng.randint(*ASSUME["normal_chest_target"])
        elif self.strategy == "greedy":
            target = 15
        else:
            target = 1 if self.rng.random() < 0.6 else 0  # one chest beside the path, if any
        opened = 0
        last_open = self.map_time
        map_start = self.elapsed
        while opened < target and (chests + large) > 0 and not self.failed:
            remaining = chests + large
            # Search sweep: a player sees chests within chest_sight, so finding the next one
            # takes about area / (2 × sight × remaining) metres of walking.
            spacing = ASSUME["map_area"] / (2.0 * ASSUME["chest_sight"] * remaining)
            if self.strategy == "rush":
                spacing = 8.0
            self.walk(spacing * self.rng.uniform(0.6, 1.4), record)
            want_large = large > 0 and (self.strategy == "greedy" and chests == 0
                                        or self.strategy == "normal" and opened >= 3)
            price = t.chest_price(self.coeff()) * (t.large_chest_multiplier if want_large else 1.0)
            waited = 0.0
            limit = ASSUME["normal_max_wait"] if self.strategy == "normal" else (
                ASSUME["greedy_max_map_seconds"] if self.strategy == "greedy" else 0.0)
            while self.coins < price and waited < limit and not self.failed:
                self.advance(1.0, record)
                waited += 1.0
                price = t.chest_price(self.coeff()) * (t.large_chest_multiplier if want_large else 1.0)
                if self.strategy == "greedy" and self.elapsed - map_start > ASSUME["greedy_max_map_seconds"]:
                    break
            if self.coins < price:
                break
            self.coins -= price
            self.advance(ASSUME["chest_open_seconds"], record)
            self.gain(self.roll("large" if want_large else "chest"))
            if want_large:
                large -= 1
                record.large += 1
            else:
                chests -= 1
            opened += 1
            record.chests += 1
            record.max_chest_wait = max(record.max_chest_wait, self.map_time - last_open)
            if record.first_chest_at < 0.0:
                record.first_chest_at = self.map_time
            last_open = self.map_time
            if supply > 0 and self.health < 0.6 and self.strategy != "rush":
                supply -= 1
                self.health = min(1.0, self.health + t.supply_heal)
        if supply > 0 and self.health < 0.8 and self.strategy != "rush":
            self.health = min(1.0, self.health + t.supply_heal)

    def play(self) -> None:
        for index in range(1, 6):
            self.map_index = index
            record = self.play_map()
            self.records.append(record)
            if self.failed:
                return
            # Teleport: downed heroes return at revive_health (pool floor), adds are cleared.
            self.health = max(self.health, self.tuning.revive_health)


def simulate(tuning: Tuning, table: dict, strategy: str, efficiency: float, difficulty: str,
             runs: int, seed: int) -> dict:
    results = []
    for i in range(runs):
        run = Run(tuning, table, strategy, efficiency, difficulty, random.Random(seed * 7919 + i))
        run.play()
        results.append(run)
    wins = [r for r in results if not r.failed]

    def map_stat(index: int, attr: str, pool: list) -> float:
        values = [getattr(r.records[index - 1], attr) for r in pool if len(r.records) >= index]
        return statistics.median(values) if values else float("nan")

    maps = []
    for index in range(1, 6):
        pool = [r for r in results if len(r.records) >= index]
        maps.append(dict(
            map=index,
            reached=len(pool) / runs,
            minutes=map_stat(index, "seconds", pool) / 60.0,
            chests=map_stat(index, "chests", pool),
            coeff=map_stat(index, "end_coeff", pool),
            tier=TIER_NAMES[tuning.tier(map_stat(index, "end_coeff", pool))] if pool else "-",
            level=map_stat(index, "level", pool),
            min_health=map_stat(index, "min_health", pool),
            charge_min_health_no_boss=map_stat(index, "charge_min_health_no_boss", pool),
            guardian_seconds=map_stat(index, "guardian_seconds", pool),
            max_chest_wait=map_stat(index, "max_chest_wait", pool),
        ))
    first_chest = [r.records[0].first_chest_at for r in results if r.records and r.records[0].first_chest_at >= 0]
    total = [r.elapsed / 60.0 for r in wins]
    upgrades = [sum(r.upgrades.values()) for r in wins]
    return dict(
        strategy=strategy, efficiency=efficiency, difficulty=difficulty, runs=runs,
        win_rate=len(wins) / runs,
        total_minutes=statistics.median(total) if total else float("nan"),
        total_minutes_p10=_pct(total, 0.1), total_minutes_p90=_pct(total, 0.9),
        upgrades=statistics.median(upgrades) if upgrades else float("nan"),
        first_chest_seconds=statistics.median(first_chest) if first_chest else float("nan"),
        maps=maps,
    )


def _pct(values: list, q: float) -> float:
    if not values:
        return float("nan")
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(q * len(ordered)))]


def check_relations(cells: list, tuning: Tuning) -> list:
    """R1-R5 from design §6, evaluated on the projection."""
    by = {(c["strategy"], c["efficiency"]): c for c in cells}
    effs = sorted({c["efficiency"] for c in cells})
    lines = []
    for eff in effs:
        normal, rush, greedy = by[("normal", eff)], by[("rush", eff)], by[("greedy", eff)]
        per_map = [m["minutes"] for m in normal["maps"][:4]]
        r1 = all(5.5 <= m <= 8.0 for m in per_map) and 25.0 <= normal["total_minutes"] <= 35.0
        lines.append(("R1", eff, r1, "每图 %s 分钟，总 %.1f 分钟" % (
            "/".join("%.1f" % m for m in per_map), normal["total_minutes"])))
        r2 = (normal["win_rate"] >= rush["win_rate"] + 0.15
              and normal["win_rate"] >= greedy["win_rate"]
              and (greedy["win_rate"] == 0 or normal["total_minutes"] < greedy["total_minutes"] - 5.0))
        lines.append(("R2", eff, r2, "胜率 正常 %.0f%% / 速推 %.0f%% / 贪婪 %.0f%%；总时长 %.1f / %.1f / %.1f" % (
            normal["win_rate"] * 100, rush["win_rate"] * 100, greedy["win_rate"] * 100,
            normal["total_minutes"], rush["total_minutes"], greedy["total_minutes"])))
        r3 = normal["first_chest_seconds"] <= 90.0
        lines.append(("R3", eff, r3, "首次开箱 %.0f s（首次攻击由落地 15 m 内固定小鬼群保证）" % normal["first_chest_seconds"]))
        tier4 = normal["maps"][3]["coeff"]
        r4 = tuning.tier_nightmare <= tier4 < tuning.tier_chaos
        lines.append(("R4", eff, r4, "第 4 图结束 coeff %.2f（%s）" % (tier4, normal["maps"][3]["tier"])))
        r5 = all(m["charge_min_health_no_boss"] > 0.5 for m in normal["maps"][:4] if m["reached"] > 0)
        lines.append(("R5", eff, r5, "充能期只算刷怪的最低全队生命 %s" % "/".join(
            "%.0f%%" % (m["charge_min_health_no_boss"] * 100) for m in normal["maps"][:4])))
    return lines


def markdown(cells: list, relations: list) -> str:
    out = ["| 打法 | 效率 | 胜率 | 总时长（中位，P10–P90） | 每图分钟 1/2/3/4/竞技场 | 每图箱子 | 第 4 图末 coeff／档 | 终局等级 | 强化数 |",
           "|---|---|---|---|---|---|---|---|---|"]
    names = {"normal": "正常", "rush": "落地就找节点", "greedy": "开光全部箱子"}
    for c in cells:
        maps = c["maps"]
        out.append("| %s | %.1f | %.0f%% | %.1f（%.1f–%.1f） | %s | %s | %.2f／%s | %s | %s |" % (
            names[c["strategy"]], c["efficiency"], c["win_rate"] * 100, c["total_minutes"],
            c["total_minutes_p10"], c["total_minutes_p90"],
            "/".join("%.1f" % m["minutes"] if m["reached"] else "-" for m in maps),
            "/".join("%.0f" % m["chests"] if m["reached"] else "-" for m in maps[:4]),
            maps[3]["coeff"], maps[3]["tier"], "%.0f" % maps[4]["level"] if maps[4]["reached"] else "-",
            "%.0f" % c["upgrades"] if c["upgrades"] == c["upgrades"] else "-"))
    out.append("")
    out.append("| 关系 | 效率 | 结果 | 依据 |")
    out.append("|---|---|---|---|")
    for rid, eff, ok, text in relations:
        out.append("| %s | %.1f | %s | %s |" % (rid, eff, "满足" if ok else "不满足", text))
    return "\n".join(out)


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--runs", type=int, default=400)
    parser.add_argument("--seed", type=int, default=34)
    parser.add_argument("--difficulty", default="standard", choices=["casual", "standard", "hardcore"])
    parser.add_argument("--efficiency", type=float, nargs="*", default=[0.6, 0.8])
    parser.add_argument("--set", action="append", default=[], help="override tuning/upgrade/assumption key=value")
    parser.add_argument("--json", type=Path)
    args = parser.parse_args(argv)

    load_enemy_defs()
    tuning_values = parse_tres(TUNING_TRES)
    table = parse_tres(UPGRADE_TRES)
    if not tuning_values or not table:
        print("SIM_RUN_ERROR missing %s or %s" % (TUNING_TRES, UPGRADE_TRES), file=sys.stderr)
        return 2
    for item in args.set:
        key, raw = item.split("=", 1)
        value = float(raw)
        if key in tuning_values:
            tuning_values[key] = value
        elif key in table:
            table[key] = value
        elif key in ASSUME:
            ASSUME[key] = value
        else:
            print("SIM_RUN_ERROR unknown key %s" % key, file=sys.stderr)
            return 2
    tuning = Tuning(tuning_values)
    cells = []
    for eff in args.efficiency:
        for strategy in ("normal", "rush", "greedy"):
            cells.append(simulate(tuning, table, strategy, eff, args.difficulty, args.runs, args.seed))
    relations = check_relations(cells, tuning)
    print(markdown(cells, relations))
    failures = sum(1 for r in relations if not r[2])
    print("\nSIM_RUN_RESULT cells=%d relations=%d unmet=%d" % (len(cells), len(relations), failures))
    if args.json:
        args.json.write_text(json.dumps(dict(cells=cells, relations=[list(r) for r in relations],
                                             assumptions=ASSUME), ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

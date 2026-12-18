class_name SquadUpgradeTable
extends Resource
## Per-stack numbers for the 12 squad upgrades (docs/design.md §6). Live values sit in
## game/squad/data/run/upgrade_table.tres; UpgradeCatalog and tools/sim_run.py read them.

@export_group("White")
## Overclock chip: attack speed per stack.
@export var attack_speed_per_stack: float = 0.12
## Sharpen algorithm: crit chance per stack (crits deal crit_multiplier).
@export var crit_per_stack: float = 0.10
@export var crit_multiplier: float = 2.0
## Sprint patch: move speed per stack.
@export var move_speed_per_stack: float = 0.12
## Repair script: heal this fraction of max health per kill, per stack.
@export var repair_per_stack: float = 0.03
## Firewall shard: shield of this fraction of max health per stack.
@export var shield_per_stack: float = 0.08
## Seconds without damage before the shield refills.
@export var shield_recharge_delay: float = 4.0
## Bounce protocol: extra jumps per stack.
@export var jumps_per_stack: int = 1

@export_group("Green")
## Chain lightning: proc chance, base bounces (+1 per extra stack), damage fraction, range.
@export var chain_chance: float = 0.15
@export var chain_bounces: int = 3
@export var chain_damage: float = 0.4
@export var chain_range: float = 12.0
## Leech process: heal this fraction of damage dealt, per stack.
@export var lifesteal_per_stack: float = 0.02
## Cooldown cache: cooldown × (1 − x)^stacks.
@export var cooldown_per_stack: float = 0.10
## Burst pack: on kill, explosion of this damage fraction; radius base + per extra stack.
@export var burst_damage: float = 1.5
@export var burst_radius: float = 2.5
@export var burst_radius_per_stack: float = 1.0

@export_group("Red")
## Infinite loop: burst (overclock) gain rate per stack.
@export var burst_rate_per_stack: float = 0.40
## Mirror clone: every interval seconds a clone copies the primary attack for duration seconds.
@export var clone_interval: float = 10.0
@export var clone_duration: float = 6.0
## Fraction of the hero's primary damage each clone hit deals, per stack.
@export var clone_damage: float = 1.0

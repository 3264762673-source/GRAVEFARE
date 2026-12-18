class_name Balance
extends Resource
## Player, healing, execution and overclock numbers (design.md 规则与状态 / 数值与节奏).
## Live values sit in game/data/balance.tres; tune there, not in code.

@export_group("Movement")
@export var walk_speed: float = 7.5
@export var sprint_speed: float = 10.5
@export var jump_height: float = 1.2
@export var gravity: float = 24.0
@export var ground_accel: float = 70.0
## Stopping is crisper than starting so quick taps line up with Doom-style strafing.
@export var ground_decel: float = 95.0
@export var air_accel: float = 18.0
## Horizontal drag while airborne with no move input; low values keep jump momentum.
@export var air_drag: float = 2.5
@export var aim_move_multiplier: float = 0.6

@export_group("Input")
## One-shot actions pressed during a short recovery window are kept this long.
@export var input_buffer_time: float = 0.22
## A jump pressed just before landing still jumps; leaving a ledge keeps this long of grace.
@export var jump_buffer_time: float = 0.12
@export var coyote_time: float = 0.09

@export_group("Health")
@export var max_health: float = 100.0
## Health packs may push health above max_health up to this, decaying back by overheal_decay/s.
@export var overheal_max: float = 150.0
@export var overheal_decay: float = 1.0
## Kills within this distance splash healing blood toward the player.
@export var close_kill_distance: float = 5.0
@export var execution_heal: float = 25.0
@export var health_pack_heal: float = 25.0

@export_group("Execution")
@export var execution_range: float = 2.5
@export var execution_cone_degrees: float = 35.0
@export var execution_duration: float = 0.6

@export_group("Overclock")
@export var overclock_max: float = 100.0
## Overclock gained per point of damage dealt (design: +1 per 10 damage).
@export var overclock_per_damage: float = 0.1
@export var overclock_per_kill: float = 6.0
@export var overclock_per_melee_kill: float = 10.0
@export var overclock_per_execution: float = 18.0
@export var overclock_duration: float = 10.0
@export var overclock_kill_extension: float = 1.0
@export var overclock_max_duration: float = 16.0

@export_group("Interaction")
@export var interact_range: float = 2.6

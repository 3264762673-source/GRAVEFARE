class_name EnemyDef
extends Resource
## Tuning values of one squad-mode enemy type (design.md §5). Scenes reference one EnemyDef;
## per-behaviour extras (keep-away distance, shield radius, boss move timings) are @export
## values on the enemy scripts so they stay editable per scene.

@export var id: StringName = &""
## Localization key and default (Chinese) text of the display name.
@export var name_key: String = ""
@export var name_default: String = ""
## small / medium / large / boss (design.md §5 体型).
@export_enum("small", "medium", "large", "boss") var size_class: String = "small"
## Visual height in metres (0.8 / 2 / 5 / 10).
@export var height: float = 0.8
## Body capsule radius in metres.
@export var radius: float = 0.35
## Level 1 health. Bosses multiply it by `map_health_scale` instead of the level curve.
@export var max_health: float = 40.0
## Main attack damage at level 1.
@export var damage: float = 8.0
## Second attack damage at level 1 (slam, charge, ...). 0 when the type has one attack.
@export var secondary_damage: float = 0.0
## Movement speed in m/s.
@export var move_speed: float = 5.0
## Spawn director cost in points; 0 for bosses.
@export var spawn_cost: int = 6
## Wind-up (telegraph) time of the main attack in seconds; design.md §5 预兆.
@export var telegraph_time: float = 0.5
## Distance at which the main attack starts.
@export var attack_range: float = 1.6
## Seconds after an attack before the enemy acts again.
@export var attack_recover: float = 0.6
## Seconds before the same attack may start again.
@export var attack_cooldown: float = 1.2
## Sight distance (needs line of sight) and hearing distance (no line of sight needed).
@export var sight_range: float = 40.0
@export var hearing_range: float = 12.0
## How strongly hero knockback moves this enemy (1 small ... 0 boss).
@export var knockback_scale: float = 1.0
## A single hit of at least this fraction of max health staggers the enemy (0 disables).
@export var stagger_fraction: float = 0.3
## Damage multiplier for hits on a `weakpoint` hitbox (护盾网管 router).
@export var weakpoint_multiplier: float = 2.0
## Spawn director limits: at most this many alive at once (0 = no type limit), and the
## higher limit while a teleporter charges (design.md §5 巨像 2 / 4).
@export var max_alive: int = 0
@export var max_alive_charging: int = 0
## Boss health multiplier per map number (index 0 = map 1). Empty for normal enemies.
@export var map_health_scale: PackedFloat32Array

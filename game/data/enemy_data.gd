class_name EnemyData
extends Resource
## One enemy type's tuning (design.md 敌人 v1). Live values in game/data/enemies/<id>.tres.

@export var id: StringName = &""
@export var display_name: String = ""
@export var max_health: float = 60.0
## Health fraction at or below which the enemy becomes wounded and executable.
@export var wounded_fraction: float = 0.25
## Seconds the wounded stagger lasts before the enemy fights on (still executable while wounded).
@export var wounded_time: float = 3.0
@export var move_speed: float = 3.2
@export var turn_speed: float = 8.0
## Distance at which an idle enemy notices the player with a clear line of sight.
@export var sight_range: float = 18.0
## Field of view for noticing the player while idle (degrees, full angle).
@export var sight_fov_degrees: float = 140.0
## Gunshots alert idle enemies within this distance even without line of sight.
@export var hearing_range: float = 12.0

@export_group("Melee attack")
@export var attack_id: StringName = &"slap"
@export var attack_damage: float = 12.0
@export var attack_range: float = 1.7
## Windup before the hit (design: 0.5 s, glitch head turns red + phone chime).
@export var attack_windup: float = 0.5
@export var attack_recover: float = 0.45
@export var attack_cooldown: float = 0.9
## Which attack token pool this enemy draws from: &"melee", &"ranged", &"heavy".
@export var token_kind: StringName = &"melee"

@export_group("Lunge")
@export var lunge_enabled: bool = true
@export var lunge_interval: float = 6.0
@export var lunge_min_range: float = 3.0
@export var lunge_max_range: float = 5.5
@export var lunge_speed: float = 9.0
@export var lunge_damage: float = 14.0

@export_group("Reactions")
## Hit stagger; any hit interrupts a windup if it lands within this window.
@export var stagger_time: float = 0.2
## Health given to the player for killing this enemy within close range (design: scroller +10).
@export var close_kill_heal: float = 10.0
## Chance to drop ammo on death (design: 25 %).
@export var ammo_drop_chance: float = 0.25
@export var killer_rule: String = ""
@export var killer_advice: String = ""

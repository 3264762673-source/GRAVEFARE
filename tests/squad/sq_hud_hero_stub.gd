extends Node
## Minimal SquadHero-shaped stub for the SQ-HUD portrait / bar checks (no gameplay).
## HeroPortrait and SquadHudBinder read these members through get()/call().

var health: float = 100.0
var shield: float = 0.0
var burst: float = 0.0
var downed_left: float = 0.0
var hero_id: StringName = &"root"
var is_bot: bool = false
var data: Resource = null

var alive: bool = true
var downed: bool = false
var aiming: bool = false
var overclocked: bool = false


func max_health() -> float:
	return 100.0


func stat(_name: StringName) -> float:
	return 0.0


func is_alive() -> bool:
	return alive


func is_downed() -> bool:
	return downed


func is_aiming() -> bool:
	return aiming


func is_overclocked() -> bool:
	return overclocked


func burst_value() -> float:
	return burst


func skill_cooldown(_slot: StringName) -> Vector2:
	return Vector2.ZERO

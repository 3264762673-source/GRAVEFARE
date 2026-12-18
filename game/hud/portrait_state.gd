class_name PortraitState
extends RefCounted
## Portrait expression rules (design.md 立绘状态). Pure logic: given timers and health, which
## expression and damage overlay to show. Priority (design.md D-15):
## dead > berserk > execute > victory > kill > surprise > smirk > pain > hit > reload > interact >
## empty > land > jump > low > focus > grit > sprint > idle_blink > idle. Damage overlays stay
## independent of the expression.

const KILL_TIME: float = 0.65
const EXECUTE_TIME: float = 0.9
const SURPRISE_TIME: float = 1.0
const LOW_HEALTH: float = 30.0

var hit_left: float = 0.0
var pain_left: float = 0.0
var smirk_left: float = 0.0
var kill_left: float = 0.0
var execute_left: float = 0.0
var surprise_left: float = 0.0
var victory_left: float = 0.0
var interact_left: float = 0.0
var empty_left: float = 0.0
var land_left: float = 0.0
var jump_left: float = 0.0
var sprinting: bool = false
var firing_time: float = 0.0
var blink_left: float = 0.0
var blink_timer: float = 3.0
var aiming: bool = false
var reloading: bool = false
var low_health: bool = false


func on_damaged(amount: float) -> void:
	if amount >= 25.0:
		pain_left = 0.9
	hit_left = 0.4


func on_smirk() -> void:
	smirk_left = 1.2


func on_kill() -> void:
	kill_left = KILL_TIME


func on_execute() -> void:
	execute_left = EXECUTE_TIME


func on_surprise() -> void:
	surprise_left = SURPRISE_TIME


func on_victory() -> void:
	victory_left = 1.8


func on_interact() -> void:
	interact_left = 0.45


func on_empty() -> void:
	empty_left = 0.55


func on_land() -> void:
	land_left = 0.32


func on_jump() -> void:
	jump_left = 0.48


func update(delta: float, firing: bool, aiming_now: bool = false, reloading_now: bool = false, health: float = 100.0) -> void:
	hit_left = maxf(0.0, hit_left - delta)
	pain_left = maxf(0.0, pain_left - delta)
	smirk_left = maxf(0.0, smirk_left - delta)
	kill_left = maxf(0.0, kill_left - delta)
	execute_left = maxf(0.0, execute_left - delta)
	surprise_left = maxf(0.0, surprise_left - delta)
	victory_left = maxf(0.0, victory_left - delta)
	interact_left = maxf(0.0, interact_left - delta)
	empty_left = maxf(0.0, empty_left - delta)
	land_left = maxf(0.0, land_left - delta)
	jump_left = maxf(0.0, jump_left - delta)
	firing_time = firing_time + delta if firing else 0.0
	aiming = aiming_now
	reloading = reloading_now
	low_health = health <= LOW_HEALTH
	blink_timer -= delta
	if blink_timer <= 0.0:
		blink_left = 0.12
		blink_timer = 3.2
	blink_left = maxf(0.0, blink_left - delta)


func expression(alive: bool, overclock: bool, aiming_now: bool = false, reloading_now: bool = false, health: float = 100.0) -> StringName:
	if not alive:
		return &"dead"
	if overclock:
		return &"berserk"
	if execute_left > 0.0:
		return &"execute"
	if victory_left > 0.0:
		return &"victory"
	if kill_left > 0.0:
		return &"kill"
	if surprise_left > 0.0:
		return &"surprise"
	if smirk_left > 0.0:
		return &"smirk"
	if pain_left > 0.0:
		return &"pain"
	if hit_left > 0.0:
		return &"hit"
	if reloading_now:
		return &"reload"
	if interact_left > 0.0:
		return &"interact"
	if empty_left > 0.0:
		return &"empty"
	if land_left > 0.0:
		return &"land"
	if jump_left > 0.0:
		return &"jump"
	if health <= LOW_HEALTH:
		return &"low"
	if aiming_now:
		return &"focus"
	if firing_time > 1.5:
		return &"grit"
	if sprinting:
		return &"sprint"
	if blink_left > 0.0:
		return &"idle_blink"
	return &"idle"


## Existing art used when a D-15 expression file has not been delivered yet.
static func fallback_expression(expr: StringName) -> StringName:
	match expr:
		&"focus":
			return &"idle"
		&"reload":
			return &"grit"
		&"kill", &"execute":
			return &"smirk"
		&"surprise":
			return &"hit"
		&"victory":
			return &"smirk"
		&"interact":
			return &"focus"
		&"empty":
			return &"grit"
		&"land":
			return &"hit"
		&"jump":
			return &"surprise"
		&"sprint":
			return &"grit"
		&"low":
			return &"pain"
	return expr


## Ordered candidates for an expression, ending with a guaranteed-common face.
static func fallback_chain(expr: StringName) -> Array[StringName]:
	var chain: Array[StringName] = [expr]
	var mapped := fallback_expression(expr)
	if mapped != expr:
		chain.append(mapped)
	for candidate in [&"smirk", &"pain", &"hit", &"grit", &"idle_blink", &"idle"]:
		if not chain.has(candidate):
			chain.append(candidate)
	return chain


## Damage overlay index for a health value: 0 (none, >= 80) .. 4 (< 20).
static func damage_level(health: float) -> int:
	if health >= 80.0:
		return 0
	if health >= 60.0:
		return 1
	if health >= 40.0:
		return 2
	if health >= 20.0:
		return 3
	return 4

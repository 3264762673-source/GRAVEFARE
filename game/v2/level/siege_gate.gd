class_name SiegeGate
extends Node3D
## V2 side-corridor iron gate (docs/design_v2.md §4): rattles (stage 1), deforms (stage 2), then
## bursts open (stage 3) and stops blocking. The mission drives the stages; this node presents them
## (bar shake, bend, dust light) and owns the blocking body. `spawn_point()` is where swarms appear.

signal stage_changed(stage: int)

@export var bend_degrees: float = 28.0

var stage: int = 0
var _t: float = 0.0
var _shake: float = 0.0

@onready var _bars: Node3D = $Bars
@onready var _body: StaticBody3D = $Blocker
@onready var _light: OmniLight3D = get_node_or_null("WarnLight") as OmniLight3D
@onready var _spawn: Marker3D = $SpawnPoint


func _ready() -> void:
	add_to_group(&"siege_gate")


func reset_gate() -> void:
	stage = 0
	_bars.rotation = Vector3.ZERO
	_bars.position = Vector3.ZERO
	_bars.visible = true
	_body.collision_layer = 1
	if _light != null:
		_light.light_energy = 0.0


func set_stage(value: int) -> void:
	if value <= stage:
		return
	stage = value
	_shake = 0.7
	if stage >= 3:
		_body.collision_layer = 0
	_play_cue(&"door_locked" if stage < 3 else &"explosion")
	if stage >= 3:
		CombatEvents.explosion.emit(global_position + Vector3(0, 1.4, 0), 2.0)
	stage_changed.emit(stage)


func spawn_point() -> Vector3:
	return _spawn.global_position


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.8, 0)


func _play_cue(cue: StringName) -> void:
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", cue, global_position + Vector3(0, 1.5, 0))


func _process(delta: float) -> void:
	_t += delta
	_shake = maxf(0.0, _shake - delta)
	var jitter := sin(_t * 70.0) * 0.04 * _shake
	match stage:
		0:
			_bars.position = Vector3.ZERO
		1:
			_bars.position = Vector3(jitter, 0, 0)
		2:
			# Bars bow inward (local -Z faces the hall).
			_bars.position = Vector3(jitter, 0, -0.12)
			_bars.rotation.x = -deg_to_rad(bend_degrees * 0.45)
		_:
			_bars.rotation.x = move_toward(_bars.rotation.x, -deg_to_rad(84.0), delta * 4.0)
			_bars.position = Vector3(0, 0, -0.3)
	if _light != null:
		var target := 0.0
		if stage == 1 or stage == 2:
			target = 1.5 + sin(_t * 12.0) * 1.2
		elif stage >= 3:
			target = 0.6
		_light.light_energy = target

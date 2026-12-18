class_name ReliquaryEvac
extends Node3D
## M2 evac shaft (docs/design_v2.md §15.3): an iron portcullis across the alcove mouth with a dim red
## lock lamp. When the mission unlocks it the gate rises, a pale light column fills the alcove, and
## walking into the column ends the mission (`reached`, once). The node origin is the column centre,
## so the objective marker sits on it.

signal reached()

@export var open_color: Color = Color(0.7, 0.9, 1.0)
@export var rise_height: float = 3.4
@export var rise_speed: float = 1.6

var unlocked: bool = false
var _done: bool = false
var _rise: float = 0.0

@onready var _gate: AnimatableBody3D = $Gate
@onready var _trigger: Area3D = $Trigger
@onready var _beam: Node3D = $Beam
@onready var _beam_light: OmniLight3D = $BeamLight
@onready var _lock_light: OmniLight3D = $LockLight
@onready var _gate_closed_y: float = _gate.position.y


func _ready() -> void:
	add_to_group(&"v2r_evac")
	_gate.sync_to_physics = false
	_beam.visible = false
	_beam_light.visible = false


func unlock() -> void:
	if unlocked:
		return
	unlocked = true
	_beam.visible = true
	_beam_light.visible = true
	_lock_light.light_color = open_color
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"door_open", global_position + Vector3(0, 1.5, 0))


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.8, 0)


func is_open() -> bool:
	return _rise >= 0.95


func _physics_process(delta: float) -> void:
	if unlocked and _rise < 1.0:
		_rise = minf(1.0, _rise + delta * rise_speed / rise_height * 2.0)
		_gate.position.y = _gate_closed_y + rise_height * _rise
	if unlocked and not _done and _rise > 0.6:
		for body in _trigger.get_overlapping_bodies():
			if body is FpsPlayer and (body as FpsPlayer).alive:
				_done = true
				reached.emit()
				return

class_name EvacDoor
extends Node3D
## V2 evacuation door (docs/design_v2.md §4): visible from the start, locked and lit red. When the
## mission unlocks it the frame light turns white, the door leaf rises, and walking into the trigger
## ends the mission (`reached`, once).

signal reached()

@export var locked_color: Color = Color(1.0, 0.12, 0.08)
@export var open_color: Color = Color(0.9, 0.97, 1.0)
@export var rise_height: float = 3.2
@export var rise_speed: float = 1.2

var unlocked: bool = false
var _done: bool = false
var _rise: float = 0.0

@onready var _leaf: AnimatableBody3D = $Leaf
@onready var _trigger: Area3D = $Trigger
@onready var _lights: Array[Node] = [get_node_or_null("FrameLightL"), get_node_or_null("FrameLightR"), get_node_or_null("TopLight")]
@onready var _strips: Array[Node] = [get_node_or_null("StripL"), get_node_or_null("StripR"), get_node_or_null("StripTop")]


func _ready() -> void:
	add_to_group(&"evac_door")
	_leaf.sync_to_physics = false
	_trigger.collision_layer = 0
	_trigger.collision_mask = 2
	_trigger.monitorable = false
	_apply_color(locked_color)


func unlock() -> void:
	if unlocked:
		return
	unlocked = true
	_apply_color(open_color)
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"door_open", global_position + Vector3(0, 1.5, 0))


func aim_point() -> Vector3:
	return global_position + Vector3(0, 2.0, 0)


func is_open() -> bool:
	return _rise >= 0.95


func _apply_color(color: Color) -> void:
	for node in _lights:
		var light := node as OmniLight3D
		if light != null:
			light.light_color = color
	for node in _strips:
		var strip := node as MeshInstance3D
		if strip != null:
			var mat := strip.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				mat.albedo_color = color
				mat.emission = color


func _physics_process(delta: float) -> void:
	if unlocked and _rise < 1.0:
		_rise = minf(1.0, _rise + delta * rise_speed / rise_height * 2.0)
		_leaf.position.y = rise_height * _rise
	if unlocked and not _done and _rise > 0.6:
		for body in _trigger.get_overlapping_bodies():
			if body is FpsPlayer and (body as FpsPlayer).alive:
				_done = true
				reached.emit()
				return

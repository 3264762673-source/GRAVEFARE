class_name D54BelfryDoor
extends Node3D
## D54-M1 bell-tower back door behind the relay. Locked: red lamp strip, iron leaf down. `open()`
## raises the leaf (child `Leaf`, an AnimatableBody3D with the shared D54Mover) and turns the strip
## white; once open, walking into `Trigger` emits `reached` once. `reset_door()` / `snap_open()`
## for fresh runs and checkpoint restore.

signal reached()

@export var locked_color: Color = Color(1.0, 0.15, 0.08)
@export var open_color: Color = Color(0.92, 0.97, 1.0)
@export var open_seconds: float = 1.8

var unlocked: bool = false
var _done: bool = false

@onready var _leaf: Node3D = $Leaf
@onready var _trigger: Area3D = $Trigger
@onready var _lamp: OmniLight3D = get_node_or_null("Lamp") as OmniLight3D
@onready var _strip: MeshInstance3D = get_node_or_null("Strip") as MeshInstance3D


func _ready() -> void:
	add_to_group(&"d54_back_door")
	_trigger.collision_layer = 0
	_trigger.collision_mask = 2
	_trigger.monitorable = false
	_apply_color(locked_color)


func open() -> void:
	if unlocked:
		return
	unlocked = true
	_apply_color(open_color)
	_leaf.call(&"move_to_open", open_seconds)
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"door_open", global_position + Vector3(0, 1.5, 0))


func snap_open() -> void:
	unlocked = true
	_apply_color(open_color)
	_leaf.call(&"snap_open")


func reset_door() -> void:
	unlocked = false
	_done = false
	_apply_color(locked_color)
	_leaf.call(&"snap_closed")


func is_open() -> bool:
	return bool(_leaf.call(&"is_open"))


func aim_point() -> Vector3:
	return global_position + Vector3(0, 1.8, 0)


func _physics_process(_delta: float) -> void:
	if not unlocked or _done or float(_leaf.call(&"progress")) < 0.6:
		return
	for body in _trigger.get_overlapping_bodies():
		if body is FpsPlayer and (body as FpsPlayer).alive:
			_done = true
			reached.emit()
			return


func _apply_color(color: Color) -> void:
	if _lamp != null:
		_lamp.light_color = color
	if _strip != null:
		var mat := _strip.material_override as StandardMaterial3D
		if mat != null:
			mat.albedo_color = color
			mat.emission = color

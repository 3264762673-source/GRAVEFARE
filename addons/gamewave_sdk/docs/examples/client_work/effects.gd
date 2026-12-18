extends Node2D
## Game-owned presentation example, not a synchronized entity or SDK pool.

const Effect := preload("effect.gd")
const EffectScene := preload("Effect.tscn")

# Set these in the Inspector before adding the scene. Values are captured once.
@export_range(1, 128) var max_effects := 24
@export_range(1, 16) var max_creates_per_frame := 4
var accepted_count := 0
var rejected_count := 0
var _active: Array[Effect] = []
var _capacity := 0
var _creation_limit := 0
var _creation_frame := -1
var _created_this_frame := 0
var _accepting := false
var _retired := false
@onready var _effects: Node2D = $Effects


func _ready() -> void:
	_capacity = clampi(max_effects, 1, 128)
	_creation_limit = clampi(max_creates_per_frame, 1, 16)
	_accepting = not _retired


func try_emit(at: Vector2) -> bool:
	if not _accepting or not is_inside_tree() or is_queued_for_deletion() \
		or not _effects.is_inside_tree() or _effects.is_queued_for_deletion():
		rejected_count += 1
		return false
	var frame := Engine.get_process_frames()
	if frame != _creation_frame:
		_creation_frame = frame
		_created_this_frame = 0
	# Children awaiting queue_free still consume capacity until actual removal.
	if _effects.get_child_count() >= _capacity or _created_this_frame >= _creation_limit:
		rejected_count += 1
		return false
	_created_this_frame += 1
	var instance := EffectScene.instantiate()
	var effect := instance as Effect
	if effect == null:
		if instance != null:
			instance.free()
		rejected_count += 1
		return false
	effect.position = at
	_active.append(effect)
	_effects.add_child(effect)
	accepted_count += 1
	return true


func _process(delta: float) -> void:
	for index in range(_active.size() - 1, -1, -1):
		var effect := _active[index]
		if not is_instance_valid(effect) or effect.is_queued_for_deletion():
			_active.remove_at(index)
		elif effect.advance(delta):
			_active.remove_at(index)
			effect.hide()
			effect.queue_free()


func clear() -> void:
	_active.clear()
	if is_instance_valid(_effects):
		for effect: Node2D in _effects.get_children():
			effect.hide()
			effect.queue_free()
	# Do not reset this frame's creation allowance or reclaim deferred slots.


func stop() -> void:
	_accepting = false
	_retired = true
	clear()


func _exit_tree() -> void:
	stop()

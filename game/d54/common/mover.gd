class_name D54Mover
extends Node3D
## Shared D-54 moving part (bridges, maintenance decks, cargo lifts, gates).
##
## Attach this script to any Node3D. The transform the node has when it enters the tree is the
## CLOSED pose; the OPEN pose is that pose moved by `open_offset` (parent space, metres) and turned
## by `open_rotation_degrees` (added to the closed local Euler rotation, degrees). Attach it to an
## `AnimatableBody3D` (keep `sync_to_physics` on, the default) to get a platform the player can
## stand on and ride: the pose advances in `_physics_process`, so the body carries riders.
##
## Interface (other cards rely on it; keep it stable):
##   move_to_open(seconds)   tween from the current pose to OPEN (0 s snaps), emits `finished`.
##   move_to_closed(seconds) tween from the current pose to CLOSED, emits `finished`.
##   snap_closed() / snap_open()  jump without a tween (checkpoint restore); no signal.
##   is_open() -> bool       true once the node rests at OPEN (false while moving).
##   is_moving() -> bool, progress() -> float (0 = closed, 1 = open).
##   signal finished         emitted once when a tween reaches its target.
## Tweens use smoothstep easing and only depend on physics delta, so tests are reproducible.

signal finished()

## Translation from the closed pose to the open pose, in the parent's space (metres).
@export var open_offset: Vector3 = Vector3.ZERO
## Rotation added to the closed local Euler rotation at the open pose (degrees).
@export var open_rotation_degrees: Vector3 = Vector3.ZERO
## Start in the open pose instead of the closed pose.
@export var start_open: bool = false
## Easing: 0 = linear, 1 = full smoothstep.
@export_range(0.0, 1.0, 0.05) var ease_amount: float = 1.0

var _closed_position: Vector3 = Vector3.ZERO
var _closed_rotation: Vector3 = Vector3.ZERO
var _scale: Vector3 = Vector3.ONE
var _progress: float = 0.0
var _from: float = 0.0
var _to: float = 0.0
var _elapsed: float = 0.0
var _duration: float = 0.0
var _moving: bool = false
var _captured: bool = false


func _enter_tree() -> void:
	if not _captured:
		_closed_position = position
		_closed_rotation = rotation
		_scale = scale
		_captured = true
		if start_open:
			_progress = 1.0
			_apply()


func _ready() -> void:
	set_physics_process(false)


## Tween to the open pose over `seconds` (<= 0 snaps and still emits `finished`).
func move_to_open(seconds: float) -> void:
	_start(1.0, seconds)


## Tween back to the closed pose over `seconds` (<= 0 snaps and still emits `finished`).
func move_to_closed(seconds: float) -> void:
	_start(0.0, seconds)


## Jump to the closed pose without a signal (checkpoint restore, reset).
func snap_closed() -> void:
	_snap(0.0)


## Jump to the open pose without a signal (checkpoint restore).
func snap_open() -> void:
	_snap(1.0)


func is_open() -> bool:
	return not _moving and _progress >= 1.0


func is_moving() -> bool:
	return _moving


## 0 = closed, 1 = open (linear time fraction of the travel, before easing).
func progress() -> float:
	return _progress


## World transform of the open pose (useful for markers and tests before the move).
func open_global_transform() -> Transform3D:
	var local := Transform3D(
			Basis.from_euler(_closed_rotation + _open_rot_rad()),
			_closed_position + open_offset
	)
	var p := get_parent() as Node3D
	return p.global_transform * local if p != null else local


func _start(target: float, seconds: float) -> void:
	if seconds <= 0.0:
		_snap(target)
		finished.emit()
		return
	if is_equal_approx(_progress, target) and not _moving:
		finished.emit()
		return
	_from = _progress
	_to = target
	_elapsed = 0.0
	_duration = seconds * absf(_to - _from)
	if _duration <= 0.0:
		_snap(target)
		finished.emit()
		return
	_moving = true
	set_physics_process(true)


func _snap(target: float) -> void:
	_moving = false
	set_physics_process(false)
	_progress = target
	# AnimatableBody3D with sync_to_physics reverts direct writes until the next physics step;
	# a snap is a teleport, so switch the sync off for the write.
	var body := self as Node as AnimatableBody3D
	if body != null and body.sync_to_physics and is_inside_tree():
		body.sync_to_physics = false
		_apply()
		body.sync_to_physics = true
	else:
		_apply()


func _physics_process(delta: float) -> void:
	if not _moving:
		set_physics_process(false)
		return
	_elapsed += delta
	var t: float = clampf(_elapsed / _duration, 0.0, 1.0)
	_progress = lerpf(_from, _to, t)
	_apply()
	if t >= 1.0:
		_moving = false
		set_physics_process(false)
		finished.emit()


func _apply() -> void:
	var e: float = lerpf(_progress, smoothstep(0.0, 1.0, _progress), ease_amount)
	# One transform write: AnimatableBody3D (sync_to_physics) forwards each write to the physics
	# server and restores the last synced pose, so separate position/rotation writes would drop one.
	transform = Transform3D(
			Basis.from_euler(_closed_rotation + _open_rot_rad() * e).scaled(_closed_scale()),
			_closed_position + open_offset * e
	)


func _closed_scale() -> Vector3:
	return _scale


func _open_rot_rad() -> Vector3:
	return Vector3(
			deg_to_rad(open_rotation_degrees.x),
			deg_to_rad(open_rotation_degrees.y),
			deg_to_rad(open_rotation_degrees.z)
	)

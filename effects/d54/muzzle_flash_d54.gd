class_name D54MuzzleFlash
extends Node3D
## D54-VFX pooled muzzle flash (MuzzleFlashD54.tscn), drop-in for effects/weapons/MuzzleFlash.tscn
## (same fire() / stop() contract used by FxWeaponFX). Two textured quads from PNG atlases:
##   Side  - a flame along the barrel, one of four side silhouettes (muzzle_side.png);
##   Front - a star seen down the barrel, one of four front silhouettes (muzzle_front.png);
## both additive, visible for the profile's flash_frames rendered frames (1-2), plus a short
## point light. Each shot picks a different cell than the last one, so consecutive flashes never
## repeat the outline. Follows the first-person Muzzle node when given.

## Depth compression used while attached to the first-person weapon (matches ViewModel).
@export_range(0.05, 1.0, 0.05) var view_z_clip_scale: float = 0.6
## Side flame length = (profile core_size + tongue_length) * this.
@export_range(0.5, 4.0, 0.05) var side_length_scale: float = 1.7
## Front star size = profile core_size * this.
@export_range(0.3, 3.0, 0.05) var front_size_scale: float = 1.25
## Cells per atlas (2 x 2).
@export_range(1, 16) var cell_count: int = 4

## Atlas cells shown by the last fire() (checks): [side, front].
var last_cells: Array[int] = [-1, -1]
## Every [side, front] pair fired since the scene entered the tree (checks; capped at 64).
var history: Array = []
## Cells of the last flash fired by ANY pooled instance: consecutive shots rotate through the
## pool, so the "never the same outline twice in a row" rule must look across instances.
static var _shared_last: Array[int] = [-1, -1]
static var _shared_width: int = 0
static var _side_remaining: Array[int] = []
static var _front_remaining: Array[int] = []

var _prof: Resource = null
var _follow: Node3D = null
var _xform: Transform3D = Transform3D.IDENTITY
var _frame: int = -1
var _start_frame: int = 0
var _light_t: float = -1.0
var _scale: float = 1.0
var _rng := RandomNumberGenerator.new()
var _side_mat: ShaderMaterial
var _front_mat: ShaderMaterial

@onready var _side: MeshInstance3D = $Side
@onready var _front: MeshInstance3D = $Front
@onready var _light: OmniLight3D = $Light


func _ready() -> void:
	top_level = true
	# Per-instance copies: pooled flashes pick their cells independently.
	_side_mat = (_side.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	_front_mat = (_front.material_override as ShaderMaterial).duplicate() as ShaderMaterial
	_side.material_override = _side_mat
	_front.material_override = _front_mat
	_rng.randomize()
	stop()


## prof: FxMuzzleProfile; muzzle: world transform (-Z = barrel); follow: first-person Muzzle node.
func fire(prof: Resource, muzzle: Transform3D, follow: Node3D, rnd: float) -> void:
	_prof = prof
	_follow = follow
	_xform = Transform3D(muzzle.basis.orthonormalized(), muzzle.origin)
	_rng.seed = int(rnd * 1000003.0) + history.size() * 7919
	var jitter: float = float(prof.get(&"size_jitter"))
	_scale = 1.0 + _rng.randf_range(-jitter, jitter)
	# Drawing independently with replacement can miss a whole silhouette
	# through a long burst. Share one shuffled cycle per sheet across the pool.
	if _shared_width != cell_count:
		_shared_width = cell_count
		_side_remaining.clear()
		_front_remaining.clear()
	var side_cell: int = _pick(_side_remaining, _shared_last[0])
	var front_cell: int = _pick(_front_remaining, _shared_last[1])
	_shared_last = [side_cell, front_cell]
	last_cells = [side_cell, front_cell]
	history.append([side_cell, front_cell])
	if history.size() > 64:
		history.pop_front()
	var z: float = view_z_clip_scale if follow != null else 1.0
	_side_mat.set_shader_parameter(&"cell", side_cell)
	_front_mat.set_shader_parameter(&"cell", front_cell)
	_front_mat.set_shader_parameter(&"spin", _rng.randf() * TAU)
	for m: ShaderMaterial in [_side_mat, _front_mat]:
		m.set_shader_parameter(&"z_clip_scale", z)
		m.set_shader_parameter(&"intensity", clampf(float(prof.get(&"flash_energy")) * 0.5, 0.8, 2.2))
	_light.light_color = prof.get(&"light_color")
	_light.omni_range = float(prof.get(&"light_range"))
	_start_frame = Engine.get_frames_drawn()
	_frame = 0
	_light_t = 0.0
	_apply_frame()
	visible = true
	set_process(true)


func stop() -> void:
	visible = false
	_frame = -1
	_light_t = -1.0
	if _light != null:
		_light.light_energy = 0.0
	set_process(false)


## True while the flash quads are on screen (checks).
func flash_visible() -> bool:
	return visible and _side.visible


func _pick(remaining: Array[int], previous: int) -> int:
	var n: int = maxi(cell_count, 1)
	if n == 1:
		return 0
	# At the boundary, all cells are eligible except the one just seen.
	var refill: bool = remaining.is_empty()
	if refill:
		remaining.assign(range(n))
	var skip: bool = refill and previous >= 0 and previous < n
	var i: int = _rng.randi_range(0, remaining.size() - 1 - int(skip))
	if skip and i >= previous:
		i += 1
	var cell: int = remaining[i]
	remaining.remove_at(i)
	return cell


func _process(delta: float) -> void:
	if _prof == null:
		stop()
		return
	var frame: int = Engine.get_frames_drawn() - _start_frame
	if frame != _frame:
		_frame = frame
		_apply_frame()
	var frames: int = int(_prof.get(&"flash_frames"))
	if _frame >= frames:
		_light_t += delta
		var k: float = 1.0 - _light_t / maxf(float(_prof.get(&"light_fade")), 0.001)
		_light.light_energy = float(_prof.get(&"light_energy")) * maxf(k, 0.0) * 0.6
		if k <= 0.0:
			stop()
			return
	_place()


func _apply_frame() -> void:
	var on: bool = _frame < int(_prof.get(&"flash_frames"))
	_side.visible = on
	_front.visible = on
	if not on:
		return
	var core: float = float(_prof.get(&"core_size"))
	var tongue: float = float(_prof.get(&"tongue_length"))
	# Frame 0 is the fullest; a second frame shrinks a little.
	var k: float = 1.0 if _frame == 0 else _rng.randf_range(0.72, 0.88)
	var side_len: float = (core + tongue) * side_length_scale * _scale * k
	var front_size: float = core * front_size_scale * _scale * k
	_side.scale = Vector3.ONE * maxf(side_len, 0.01)
	_front.scale = Vector3.ONE * maxf(front_size, 0.01)
	_light.light_energy = float(_prof.get(&"light_energy")) * (1.0 if _frame == 0 else 0.7)
	_place()


func _place() -> void:
	if _follow != null:
		if is_instance_valid(_follow):
			_xform = Transform3D(_follow.global_transform.basis.orthonormalized(), _follow.global_position)
		else:
			_follow = null
	global_transform = _xform
	# The star sits a little in front of the muzzle so it does not cut through the barrel.
	_front.position = Vector3(0, 0, -float(_prof.get(&"core_size")) * 0.3)

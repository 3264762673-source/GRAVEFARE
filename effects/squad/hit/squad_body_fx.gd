class_name SquadBodyFx
extends Node
## Per-enemy body feedback (SQ-VFX2, D-35 board §2.3–2.4): hit flash, stepped death dissolve with a
## glowing edge and attack wind-up glow. Toon meshes (effects/squad/toon/) take the instance
## parameters of toon_fx.gdshaderinc through SquadToonFx. Non-toon meshes degrade:
##   - hit flash  -> `fallback_flash` as material_overlay for the flash time;
##   - dissolve   -> each surface temporarily renders with `toon_body` built from its own albedo,
##                   so the same stepped dissolve plays (the body is dying, so the look switch is
##                   brief); if that fails the body is simply hidden at the end;
##   - wind-up    -> SquadHitFx keeps its old highlight overlay (this node does nothing).
## Presentation only: never touches health, state, collision or timing of the owner.
## Clock: real time (Time.get_ticks_usec), so gameplay hit-freeze / time scale never stall it.

signal dissolve_finished

const NODE_NAME := &"SquadBodyFx"
const SCENE_PATH := "res://effects/squad/hit/SquadBodyFx.tscn"
const TOON_SHADER_PATH := "res://effects/squad/toon/toon_body.gdshader"

## Overlay used for the non-toon hit flash.
@export var fallback_flash: Material
## Dissolve steps per second ("逐帧步进"): the value advances in hard steps, not smoothly.
@export var dissolve_steps_per_second: float = 24.0
## Flash curve: share of the flash spent rising to the peak (the rest decays to 0).
@export_range(0.0, 0.9) var flash_rise_share: float = 0.25
## Value on the first flash frame (so a one-frame flash still reads).
@export_range(0.0, 1.0) var flash_start: float = 0.65

var body: Node3D
## Live values (read by checks).
var flash_value: float = 0.0
var dissolve_value: float = 0.0
var windup_value: float = 0.0
var dissolving: bool = false
var finished: bool = false
## True when the body has toon meshes (instance-parameter path).
var toon: bool = false
## Max dissolve value seen and whether every step was >= the last one (checks).
var dissolve_monotonic: bool = true

var _flash_start_us: int = 0
var _flash_len: float = 0.0
var _overlay_saved: Array = [] ## [MeshInstance3D, Material]
var _dissolve_start_us: int = 0
var _dissolve_hold: float = 0.0
var _dissolve_len: float = 0.5
var _windup_owner: Node3D
var _windup_color: Color = Color(1.0, 0.16, 0.22)
var _meshes: Array[MeshInstance3D] = []

static var _scene: PackedScene
static var _toon_shader: Shader
static var _converted: Dictionary = {} ## source material -> toon ShaderMaterial


## The body feedback node of `owner_node` (created under it on first use). `model` is the visual
## root (the enemy's `Model`); defaults to the owner itself.
static func of(owner_node: Node3D, model: Node3D = null) -> SquadBodyFx:
	if owner_node == null or not is_instance_valid(owner_node):
		return null
	var existing: SquadBodyFx = owner_node.get_node_or_null(NodePath(String(NODE_NAME))) as SquadBodyFx
	if existing != null:
		return existing
	if _scene == null:
		_scene = load(SCENE_PATH) as PackedScene
	var fx: SquadBodyFx = _scene.instantiate() as SquadBodyFx
	fx.name = NODE_NAME
	if model == null:
		var m: Variant = owner_node.get(&"model_root")
		model = m as Node3D if m is Node3D else owner_node
	fx.body = model
	owner_node.add_child(fx)
	return fx


func _ready() -> void:
	if body == null:
		body = get_parent() as Node3D
	refresh_meshes()
	set_process(false)


## Re-read the meshes (call after a material swap, e.g. SQ-LOOK applying toon materials late).
func refresh_meshes() -> void:
	_meshes = SquadToonFx.toon_meshes(body)
	toon = not _meshes.is_empty()


# ------------------------------------------------------------------ hit flash

## White (by default) body flash: 0 -> 1 -> 0 over `seconds` of real time. Retrigger restarts it.
func flash(seconds: float, color: Color = Color.WHITE) -> void:
	if body == null or seconds <= 0.0 or finished:
		return
	refresh_meshes()
	_flash_len = seconds
	_flash_start_us = Time.get_ticks_usec()
	if toon:
		SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_FLASH_COLOR, color)
		_set_flash(flash_start)
	elif fallback_flash != null and _overlay_saved.is_empty():
		for node: Node in body.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = node as MeshInstance3D
			_overlay_saved.append([mi, mi.material_overlay])
			mi.material_overlay = fallback_flash
		if body is MeshInstance3D:
			_overlay_saved.append([body, (body as MeshInstance3D).material_overlay])
			(body as MeshInstance3D).material_overlay = fallback_flash
		flash_value = 1.0
	set_process(true)


## Flash value at `k` (0..1 of the flash time).
func flash_curve(k: float) -> float:
	if k >= 1.0 or k < 0.0:
		return 0.0
	if k < flash_rise_share:
		return lerpf(flash_start, 1.0, k / maxf(flash_rise_share, 0.001))
	return 1.0 - (k - flash_rise_share) / maxf(1.0 - flash_rise_share, 0.001)


func _set_flash(v: float) -> void:
	flash_value = v
	SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_FLASH, v)


func _restore_overlays() -> void:
	for entry: Array in _overlay_saved:
		var mi: MeshInstance3D = entry[0]
		if is_instance_valid(mi):
			mi.material_overlay = entry[1]
	_overlay_saved.clear()


# ------------------------------------------------------------------ dissolve

## Death dissolve: hold the body for `hold` s (flash / freeze read), then step `dissolve` 0 -> 1
## over `seconds`, edge glowing in `edge_color`; at the end the body is hidden and
## `dissolve_finished` is emitted.
func dissolve(seconds: float, hold: float, edge_color: Color) -> void:
	if body == null or dissolving or finished:
		return
	refresh_meshes()
	if not toon:
		_convert_to_toon()
		refresh_meshes()
	dissolving = true
	_dissolve_len = maxf(seconds, 0.05)
	_dissolve_hold = maxf(hold, 0.0)
	_dissolve_start_us = Time.get_ticks_usec()
	dissolve_value = 0.0
	dissolve_monotonic = true
	_windup_owner = null
	_set_windup(0.0)
	SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_DISSOLVE_EDGE, edge_color)
	SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_DISSOLVE, 0.0)
	set_process(true)


## Total seconds from dissolve() to hidden.
func dissolve_total() -> float:
	return _dissolve_hold + _dissolve_len


func _finish_dissolve() -> void:
	dissolving = false
	finished = true
	_restore_overlays()
	if body != null and is_instance_valid(body):
		body.visible = false
	dissolve_finished.emit()


## Non-toon fallback: give every surface a toon_body material built from its own albedo.
func _convert_to_toon() -> void:
	if _toon_shader == null:
		_toon_shader = load(TOON_SHADER_PATH) as Shader
	if _toon_shader == null:
		return
	var nodes: Array[Node] = body.find_children("*", "MeshInstance3D", true, false)
	if body is MeshInstance3D:
		nodes.append(body)
	for node: Node in nodes:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if mi.material_override != null:
			mi.material_override = _toon_for(mi.material_override)
			continue
		for s: int in mi.mesh.get_surface_count():
			var src: Material = mi.get_active_material(s)
			mi.set_surface_override_material(s, _toon_for(src))


func _toon_for(src: Material) -> ShaderMaterial:
	if src != null and _converted.has(src):
		return _converted[src] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = _toon_shader
	var std: BaseMaterial3D = src as BaseMaterial3D
	if std != null:
		if std.albedo_texture != null:
			mat.set_shader_parameter(&"albedo_texture", std.albedo_texture)
		mat.set_shader_parameter(&"albedo_tint", std.albedo_color)
		if std.emission_enabled:
			mat.set_shader_parameter(&"emission_color", std.emission)
			mat.set_shader_parameter(&"emission_energy", std.emission_energy_multiplier)
			if std.emission_texture != null:
				mat.set_shader_parameter(&"emission_texture", std.emission_texture)
	else:
		var sm: ShaderMaterial = src as ShaderMaterial
		if sm != null and sm.shader == _toon_shader:
			return sm
	if src != null:
		_converted[src] = mat
	return mat


# ------------------------------------------------------------------ wind-up glow

## Follow `enemy`'s wind-up progress (state windup / phase_shift) on the toon glow until the state
## ends. Returns false when the body has no toon meshes (caller keeps its overlay highlight).
func track_windup(enemy: Node3D, color: Color) -> bool:
	refresh_meshes()
	if not toon or dissolving or finished:
		return false
	_windup_owner = enemy
	_windup_color = color
	SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_WINDUP_COLOR, color)
	_update_windup()
	set_process(true)
	return true


## Wind-up progress 0..1 of an enemy (state time over the wind-up / phase-shift length).
static func windup_progress(enemy: Node3D) -> float:
	if enemy == null or not is_instance_valid(enemy):
		return 0.0
	var st: Variant = enemy.get(&"state")
	var t: Variant = enemy.get(&"_state_time")
	if not (t is float):
		return 0.0
	var length: float = 0.0
	if st == &"windup":
		var w: Variant = enemy.get(&"_attack_windup")
		length = float(w) if w is float else 0.0
	elif st == &"phase_shift":
		var p: Variant = enemy.get(&"phase_shift_time")
		length = float(p) if p is float else 1.0
	else:
		return 0.0
	if length <= 0.01:
		return 1.0
	return clampf(float(t) / length, 0.0, 1.0)


func _update_windup() -> void:
	if _windup_owner == null:
		return
	if not is_instance_valid(_windup_owner):
		_windup_owner = null
		_set_windup(0.0)
		return
	var st: Variant = _windup_owner.get(&"state")
	if st != &"windup" and st != &"phase_shift":
		_windup_owner = null
		_set_windup(0.0)
		return
	# Ease in so the last third of the wind-up is the brightest (reads as "about to hit").
	var p: float = windup_progress(_windup_owner)
	_set_windup(0.15 + 0.85 * p * p)


func _set_windup(v: float) -> void:
	windup_value = v
	if toon:
		SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_WINDUP, v)


# ------------------------------------------------------------------ tick

func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	var busy: bool = false
	if _flash_len > 0.0:
		var k: float = float(now - _flash_start_us) / 1.0e6 / _flash_len
		if k >= 1.0:
			_flash_len = 0.0
			if toon:
				_set_flash(0.0)
			flash_value = 0.0
			_restore_overlays()
		else:
			if toon:
				_set_flash(flash_curve(k))
			busy = true
	if dissolving:
		var t: float = float(now - _dissolve_start_us) / 1.0e6 - _dissolve_hold
		if t >= _dissolve_len:
			_set_dissolve(1.0)
			_finish_dissolve()
		else:
			if t > 0.0:
				var steps: float = maxf(1.0, dissolve_steps_per_second * _dissolve_len)
				_set_dissolve(clampf(ceil(t / _dissolve_len * steps) / steps, 0.0, 0.999))
			busy = true
	if _windup_owner != null:
		_update_windup()
		busy = busy or _windup_owner != null
	if not busy:
		set_process(false)


func _set_dissolve(v: float) -> void:
	if v < dissolve_value:
		dissolve_monotonic = false
	dissolve_value = v
	SquadToonFx.set_param_on(_meshes, SquadToonFx.PARAM_DISSOLVE, v)


func _exit_tree() -> void:
	_restore_overlays()

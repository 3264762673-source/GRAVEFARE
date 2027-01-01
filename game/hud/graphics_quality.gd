class_name GraphicsQuality
extends Node
## Graphics tiers (graphics-quality.md): high = the approved look, untouched; medium and low only
## cut decorative cost. Gameplay, collisions, AI, threat cues (telegraph glows), target markers,
## off-screen arrows, crosshair / hit markers and the HUD never change with the tier.
##
## Per tier (Compatibility renderer; each item checked on screenshots, tests/v2/v2_gfx_check.gd):
## - medium: MSAA 2x; 3D render scale <= 0.75; shadows only on `key_light` lights (plus every
##   directional light); directional shadow max distance x `medium_shadow_distance`; level
##   decorative particles x `medium_particles`.
## - low: MSAA off; 3D render scale <= 0.60; no shadows except directional lights; directional
##   shadow distance x `low_shadow_distance`; level decorative particles x `low_particles`.
## Decorative particles = CPUParticles3D / GPUParticles3D authored directly in the level scene
## (owner is the level root, e.g. the M4 steam vents). Not cut: particles inside instanced props
## (their own sub-scene owns them: the M4 valve steam shows the valve state), effects spawned at
## runtime (hit, finisher, telegraph and defence FX are added by code and have no level owner) and
## nodes in the `gfx_keep` group.
##
## "auto" (default) picks the start tier from coarse platform signals (mobile: medium, else high),
## then down-tiers at runtime from real frame times. Mobile uses continuous slow-frame durations
## after `warmup_seconds`: five seconds below 22 FPS drops one tier, while five seconds below
## 15 FPS enters the lowest tier. Desktop keeps the sampled `drop_fraction` window. Load and
## level switches, finisher stages, slow motion and pauses do not count. Never up: going back up is
## the player's manual choice. A manual concrete tier stops the automatic tiering. The auto tier
## holds across level switches because this node lives in GameRoot.

signal tier_changed(tier: StringName, automatic: bool)

@export_group("Automatic down-tiering")
@export var warmup_seconds: float = 5.0
@export var sample_seconds: float = 5.0
@export var budget_ms: float = 26.0
## Mobile auto-tiering treats a frame slower than this as over budget.
@export_range(1.0, 60.0, 1.0) var mobile_fps_threshold: float = 22.0
## Continuous mobile performance below this rate enters the lowest tier.
@export_range(1.0, 60.0, 1.0) var mobile_severe_fps_threshold: float = 15.0
@export_range(0.0, 1.0, 0.05) var drop_fraction: float = 0.6
@export_group("Medium and low")
## Render scale targets for the two mobile-friendly tiers. UI remains at native resolution.
@export_range(0.1, 1.0, 0.05) var medium_render_scale: float = 0.75
@export_range(0.1, 1.0, 0.05) var low_render_scale: float = 0.60
## Directional light shadow max distance multipliers (shadow atlas size is never touched).
@export_range(0.0, 1.0, 0.05) var medium_shadow_distance: float = 0.6
@export_range(0.0, 1.0, 0.05) var low_shadow_distance: float = 0.35
## Decorative particle amount multipliers (level-authored particles only).
@export_range(0.0, 1.0, 0.05) var medium_particles: float = 0.6
@export_range(0.0, 1.0, 0.05) var low_particles: float = 0.3

const MobileEntry = preload("res://game/greyline/quality/mobile_entry.gd")
const TIERS: Array[StringName] = [&"high", &"medium", &"low"]

var tier: StringName = &"high"
## The setting last applied (&"auto" or a concrete tier).
var setting: StringName = &"auto"
## Automatic down-tiering is running (setting "auto" and not at the lowest tier).
var auto_active: bool = false
## Automatic drops so far this session (checks).
var auto_drops: int = 0
## Frame-time source for checks: when >= 0 it replaces the measured frame time (ms).
var simulated_frame_ms: float = -1.0
var _defaults_taken: bool = false
var _default_msaa: int = 0
var _default_scale: float = 1.0
var _covered_scale: float = 0.0
var _default_lod: float = 1.0
var _phone_entry := MobileEntry.enabled()
var _warmup_left: float = 0.0
var _window_left: float = 0.0
var _window_frames: int = 0
var _window_over: int = 0
var _last_usec: int = 0
var _mobile_slow_seconds: float = 0.0
var _mobile_severe_seconds: float = 0.0
var _level: Node = null
## A finisher (execution) stage is playing (CombatEvents execution_started / _finished).
var _executing: bool = false


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	var bus := get_node_or_null(^"/root/CombatEvents")
	if bus != null:
		bus.connect(&"execution_started", _on_execution.bind(true).unbind(1))
		bus.connect(&"execution_finished", _on_execution.bind(false).unbind(1))
		bus.connect(&"level_started", _on_execution.bind(false).unbind(2))
	set_process(false)


func _on_execution(active: bool) -> void:
	_executing = active


## Resolve "auto" and apply. Returns the concrete tier now in effect.
func apply(new_setting: StringName) -> StringName:
	var previous := tier
	var was_auto := setting == &"auto" and _defaults_taken
	setting = new_setting
	if new_setting == &"auto":
		# Re-applying "auto" (settings refresh) keeps a tier already lowered this session.
		var start := initial_auto_tier()
		_set_tier(lower_tier(start, tier) if was_auto else start)
		_start_auto()
	else:
		auto_active = false
		set_process(false)
		_set_tier(new_setting if TIERS.has(new_setting) else &"high")
	if previous != tier:
		tier_changed.emit(tier, false)
	return tier


## Coarse start tier for "auto" (graphics-quality.md §3): phones start at medium, desktops high.
static func initial_auto_tier() -> StringName:
	var phone := MobileEntry.enabled() or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	return &"medium" if phone else &"high"


## The lower (cheaper) of two tiers.
static func lower_tier(a: StringName, b: StringName) -> StringName:
	return a if TIERS.find(a) >= TIERS.find(b) else b


## The opaque campaign curtain covers 3D only. Keep the UI, MSAA, lights,
## materials and animation poses intact, then restore the exact user's scale
## before the first visible draw, even on a cancelled handoff.
func set_covered_draws(covered: bool) -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	if covered and _covered_scale == 0.0:
		_covered_scale = viewport.scaling_3d_scale
		viewport.scaling_3d_scale = minf(_covered_scale, 0.5)
	elif not covered and _covered_scale > 0.0:
		viewport.scaling_3d_scale = _covered_scale
		_covered_scale = 0.0


func _exit_tree() -> void:
	set_covered_draws(false)


func _set_tier(next: StringName) -> void:
	set_covered_draws(false)
	var viewport := get_viewport()
	if not _defaults_taken:
		_defaults_taken = true
		_default_msaa = viewport.msaa_3d
		_default_scale = viewport.scaling_3d_scale
		_default_lod = viewport.mesh_lod_threshold
	tier = next
	if _phone_entry:
		# Only meshes with authored index levels change. Keep UI and camera range intact.
		viewport.mesh_lod_threshold = maxf(_default_lod, _tier_value(1.0, 3.5, 5.0))
	match tier:
		&"high":
			viewport.msaa_3d = _default_msaa
			viewport.scaling_3d_scale = _default_scale
		&"medium":
			viewport.msaa_3d = Viewport.MSAA_DISABLED if _default_msaa == Viewport.MSAA_DISABLED else Viewport.MSAA_2X
			viewport.scaling_3d_scale = minf(_default_scale, medium_render_scale)
		&"low":
			viewport.msaa_3d = Viewport.MSAA_DISABLED
			viewport.scaling_3d_scale = minf(_default_scale, low_render_scale)
	for light in get_tree().root.find_children("*", "Light3D", true, false):
		_apply_light(light as Light3D)
	for particles in _level_particles():
		_apply_particles(particles)
	var effects := get_tree().get_first_node_in_group(&"effects_director")
	if effects != null and effects.has_method(&"set_quality"):
		effects.call(&"set_quality", tier)


func _on_node_added(node: Node) -> void:
	if node is GameLevel:
		# Level switch: the warm-up starts over (loading frames never count).
		_level = node
		_restart_warmup()
	if tier == &"high":
		return
	if node is Light3D or node is CPUParticles3D or node is GPUParticles3D:
		# Wait for the scene owner. A rapid restart can free this node before
		# the queue drains, even before a typed object argument is validated.
		_configure_added.call_deferred(node.get_instance_id())


func _configure_added(id: int) -> void:
	if not is_instance_id_valid(id):
		return
	var node := instance_from_id(id) as Node
	if node == null or not node.is_inside_tree() or node.is_queued_for_deletion():
		return
	if node is Light3D:
		_apply_light(node)
	elif node is CPUParticles3D or node is GPUParticles3D:
		_apply_particles(node as GeometryInstance3D)


## Only lights the level marks as decorative lose shadows; key lights keep them. Directional
## lights keep their shadows on every tier and lose shadow distance instead.
func _apply_light(light: Light3D) -> void:
	if not is_instance_valid(light):
		return
	if not light.has_meta(&"shadow_default"):
		light.set_meta(&"shadow_default", light.shadow_enabled)
	var original: bool = light.get_meta(&"shadow_default")
	if light is DirectionalLight3D:
		var sun := light as DirectionalLight3D
		if not sun.has_meta(&"shadow_distance_default"):
			sun.set_meta(&"shadow_distance_default", sun.directional_shadow_max_distance)
		var distance: float = sun.get_meta(&"shadow_distance_default")
		sun.shadow_enabled = original
		sun.directional_shadow_max_distance = distance * _tier_value(1.0, medium_shadow_distance, low_shadow_distance)
		return
	light.shadow_enabled = original if tier == &"high" else (original and light.is_in_group(&"key_light") and tier == &"medium")


## Decorative particles of the current level (see the class comment for the rule).
func _level_particles() -> Array[GeometryInstance3D]:
	var out: Array[GeometryInstance3D] = []
	var level := _current_level()
	if level == null:
		return out
	for node in level.find_children("*", "CPUParticles3D", true, false):
		out.append(node as GeometryInstance3D)
	for node in level.find_children("*", "GPUParticles3D", true, false):
		out.append(node as GeometryInstance3D)
	return out


func _current_level() -> Node:
	if _level != null and is_instance_valid(_level) and _level.is_inside_tree():
		return _level
	return null


## True when `node` belongs to the level scene (authored in it or in one of its sub-scenes).
func is_decorative_particles(node: Node) -> bool:
	if not (node is CPUParticles3D or node is GPUParticles3D) or node.is_in_group(&"gfx_keep"):
		return false
	var level := _current_level()
	if level == null or not level.is_ancestor_of(node):
		return false
	var owner_node := node.owner
	return owner_node == level


func _apply_particles(node: GeometryInstance3D) -> void:
	if not is_instance_valid(node) or not is_decorative_particles(node):
		return
	if node is CPUParticles3D:
		var cpu := node as CPUParticles3D
		if not cpu.has_meta(&"amount_default"):
			cpu.set_meta(&"amount_default", cpu.amount)
		var base: int = cpu.get_meta(&"amount_default")
		var wanted := maxi(1, roundi(float(base) * _tier_value(1.0, medium_particles, low_particles)))
		if cpu.amount != wanted:
			cpu.amount = wanted
	else:
		var gpu := node as GPUParticles3D
		if not gpu.has_meta(&"amount_ratio_default"):
			gpu.set_meta(&"amount_ratio_default", gpu.amount_ratio)
		var ratio: float = gpu.get_meta(&"amount_ratio_default")
		gpu.amount_ratio = ratio * _tier_value(1.0, medium_particles, low_particles)


func _tier_value(high: float, medium: float, low: float) -> float:
	match tier:
		&"medium":
			return medium
		&"low":
			return low
	return high


# ---------- Automatic down-tiering ----------

func _start_auto() -> void:
	auto_active = setting == &"auto" and tier != TIERS[-1]
	set_process(auto_active)
	_restart_warmup()


func _restart_warmup() -> void:
	_warmup_left = warmup_seconds
	_reset_window()


func _reset_window() -> void:
	_window_left = sample_seconds
	_window_frames = 0
	_window_over = 0
	_last_usec = 0
	_mobile_slow_seconds = 0.0
	_mobile_severe_seconds = 0.0


## Gameplay frames only: no pause, no menu, no finisher stage, no slow motion, a level loaded.
func _sampling_allowed() -> bool:
	return (
			not get_tree().paused
			and is_equal_approx(Engine.time_scale, 1.0)
			and _current_level() != null
			and not _executing
	)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var frame_ms := float(now - _last_usec) / 1000.0 if _last_usec > 0 else -1.0
	_last_usec = now
	if simulated_frame_ms >= 0.0:
		frame_ms = simulated_frame_ms
	if not auto_active or frame_ms < 0.0:
		return
	if not _sampling_allowed():
		# Interrupted (pause, finisher, slow motion, load): start the warm-up again.
		_warmup_left = warmup_seconds
		_window_left = sample_seconds
		_window_frames = 0
		_window_over = 0
		return
	var seconds := frame_ms / 1000.0
	if _warmup_left > 0.0:
		_warmup_left -= seconds
		return
	if _phone_entry:
		var slow_budget_ms: float = 1000.0 / mobile_fps_threshold
		var severe_budget_ms: float = 1000.0 / mobile_severe_fps_threshold
		_mobile_slow_seconds = _mobile_slow_seconds + seconds if frame_ms > slow_budget_ms else 0.0
		_mobile_severe_seconds = _mobile_severe_seconds + seconds if frame_ms > severe_budget_ms else 0.0
		if _mobile_severe_seconds >= sample_seconds:
			_drop_to_low()
			return
		if _mobile_slow_seconds >= sample_seconds:
			_drop_one()
			_mobile_slow_seconds = 0.0
			_mobile_severe_seconds = 0.0
		return
	_window_frames += 1
	var frame_budget_ms: float = budget_ms
	if frame_ms > frame_budget_ms:
		_window_over += 1
	_window_left -= seconds
	if _window_left > 0.0:
		return
	var over := float(_window_over) / float(maxi(_window_frames, 1))
	_window_left = sample_seconds
	_window_frames = 0
	_window_over = 0
	if over >= drop_fraction:
		_drop_one()


func _drop_one() -> void:
	var index := TIERS.find(tier)
	if index < 0 or index >= TIERS.size() - 1:
		auto_active = false
		set_process(false)
		return
	auto_drops += 1
	_set_tier(TIERS[index + 1])
	tier_changed.emit(tier, true)
	auto_active = tier != TIERS[-1]
	set_process(auto_active)


func _drop_to_low() -> void:
	if tier == &"low":
		auto_active = false
		set_process(false)
		return
	auto_drops += 1
	_set_tier(&"low")
	tier_changed.emit(tier, true)
	auto_active = false
	set_process(false)

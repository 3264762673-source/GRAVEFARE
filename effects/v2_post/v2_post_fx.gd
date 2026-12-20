extends Node
## D-47-VFX: V2 post-processing stack. Presentation only (owner: D-47-VFX card).
##
## The effects it composes are the GameStudio-authored modules that already live under the
## persistent `EffectsDirector` (game/GameRoot.tscn): ExecutionScreen (execution grade),
## ShotPunch (heavy hit punch + white flash), OverclockScreen (overclock / zeal edge pulse) and
## DamageScreen (damage / low health, left untouched). Instancing those scenes again would put a
## second handler and a second full-screen pass on every event, so this stack BINDS the existing
## instances, applies a restrained V2 profile to their public @export / shader parameters, and
## adds only the two layers the stack was missing:
##   - `Flash`: a plain ColorRect (no shader) for the short execution white flash, heavy red/white
##     flash and the parry cold flash. One rect, max-composed, never additive.
##   - `ParryGlitch`: 0.08-0.12 s of the project's existing screen-glitch shader
##     (effects/overclock/shaders/overclock_screen.gdshader: tearing bands, scanlines, edge
##     chromatic split, cold palette). No new shader is written.
##
## `effects/glitch_head/ScreenGlitch.tscn` is a world-space enemy CRT face (Node3D); it cannot be
## composited over the viewport without authoring a new screen shader, so the parry glitch reuses
## that existing full-screen shader family instead (docs/execution/D47-VFX.md, "偏差").
##
## Read-only contract: it only connects to CombatEvents and to the player's
## `zeal_active_changed`; it never writes health, armour, damage, cooldowns or hit results.
## GameRoot mounts it only while a V2 level is loaded and frees it on the next start_level.

const GROUP := &"v2_post_fx"
## The field profiles were metered at grade_amount 0.5 and intensity 0.65.
const FIELD_REFERENCE_WEIGHT: float = 0.5 * 0.65

## Master intensity 0..1. Every flash / glitch / grade peak is multiplied by this.
@export_range(0.0, 1.0, 0.05) var intensity: float = 0.65
## Execution: its grade is the existing ExecutionScreen; the flash is this layer's.
@export_range(0.0, 0.5, 0.01) var execution_flash_peak: float = 0.18
@export_range(0.05, 0.6, 0.01) var execution_flash_time: float = 0.28
@export_range(0.05, 1.5, 0.05) var execution_grade_time: float = 0.55
@export_range(0.0, 1.0, 0.05) var execution_vignette: float = 0.75
## Negative = desaturate (the shader mixes towards luminance at 1 + value).
@export_range(-0.8, 0.8, 0.05) var execution_saturation: float = -0.3
@export_range(0.0, 1.0, 0.05) var execution_contrast: float = 0.25
## Heavy kill / elite: a red flash plus one restrained ShotPunch `_big_punch`.
@export_range(0.0, 0.5, 0.01) var heavy_flash_peak: float = 0.22
@export_range(0.05, 0.5, 0.01) var heavy_flash_time: float = 0.16
@export_range(0.0, 1.0, 0.05) var heavy_punch: float = 0.6
@export_range(0.0, 1.0, 0.05) var elite_punch: float = 0.8
@export var heavy_damage: float = 55.0
@export var heavy_refractory: float = 0.18
## Perfect parry: cold flash + 0.08-0.12 s of screen glitch.
@export_range(0.0, 0.5, 0.01) var parry_flash_peak: float = 0.2
@export_range(0.05, 0.5, 0.01) var parry_flash_time: float = 0.14
@export_range(0.08, 0.12, 0.005) var parry_glitch_time: float = 0.1
@export_range(0.0, 1.0, 0.05) var parry_glitch_level: float = 0.42
## Zeal ("狂怒") drives the existing OverclockScreen edge pulse with a low profile; overclock
## events themselves are still handled by that module.
@export var zeal_drives_overclock: bool = true
@export_range(0.05, 0.4, 0.01) var overclock_edge_width: float = 0.16
@export_range(0.0, 0.5, 0.01) var overclock_scanline: float = 0.05
@export_range(0.0, 20.0, 0.5) var overclock_aberration_px: float = 2.0

## D-48-VFX2 / D-49-PERF: persistent colour grade. The contrast + saturation half is applied by
## the current V2 level's WorldEnvironment adjustments (saved and restored on unmount); the warm
## tint / vignette / cool shadow side is ONE multiply-blend quad (`v2_grade_quad.gdshader`) that
## never samples the screen texture. The old screen-texture grade pass plus its separate cool
## quad are gone, so the persistent grade adds no full-screen copy. Film grain is a plain
## NoiseTexture2D TextureRect (no shader) and only shows during kill / execution pulses.
@export var grade_enabled: bool = true
@export_range(0.0, 0.8, 0.01) var grade_amount: float = 0.5
@export_range(0.0, 0.6, 0.01) var grade_contrast: float = 0.24
## Retain this fraction of the steady contrast boost in the field lesson.
## At 1.0 use all the original contrast boost before the local reduction.
@export_range(0.0, 1.0, 0.05) var field_contrast_scale: float = 0.35
## Steady field grade at the default master intensity. Light through the
## station roof has more headroom than the furnace. Keep steam off the brass.
@export var station_haze: Color = Color("254b5c")
@export_range(0.0, 0.04, 0.001) var station_density: float = 0.0085
@export_range(1.0, 3.0, 0.05) var station_white: float = 1.72
@export_range(0.0, 0.1, 0.001) var station_contrast_reduction: float = 0.018
@export_range(0.0, 1.2, 0.01) var station_saturation: float = 0.92
@export var foundry_haze: Color = Color("21384a")
@export_range(0.0, 0.04, 0.001) var foundry_density: float = 0.011
@export_range(1.0, 3.0, 0.01) var foundry_white: float = 1.35
@export_range(0.0, 0.1, 0.001) var foundry_contrast_reduction: float = 0.031
@export_range(0.0, 1.2, 0.01) var foundry_saturation: float = 0.95
## Keep the scene's own fog colour and density. Scale its incident light
## to separate the steel canopy, dark stairs and sunlit rooftops.
@export_range(1.0, 3.0, 0.05) var through_white: float = 1.55
@export_range(0.0, 8.0, 0.01) var yard_scatter: float = 3.45
@export_range(0.0, 0.1, 0.001) var yard_contrast_reduction: float = 0.025
@export_range(0.0, 1.2, 0.01) var yard_saturation: float = 0.95
@export_range(0.0, 8.0, 0.01) var registry_scatter: float = 4.35
@export_range(0.0, 0.1, 0.001) var registry_contrast_reduction: float = 0.082
@export_range(0.0, 1.2, 0.01) var registry_saturation: float = 0.95
@export_range(0.0, 8.0, 0.01) var dawn_scatter: float = 0.34
@export_range(0.0, 0.1, 0.001) var dawn_contrast_reduction: float = 0.006
@export_range(0.0, 1.2, 0.01) var dawn_saturation: float = 0.93
## Let the local armour break and hand rebound carry the impact at phone size.
@export_range(0.0, 1.0, 0.05) var field_punch_blur: float = 0.10
@export_range(0.0, 12.0, 0.5) var field_punch_split_px: float = 0.5
@export_range(0.04, 0.2, 0.005) var field_punch_time: float = 0.065
@export_range(2, 10) var field_punch_samples: int = 6
## Fraction of a simultaneous decorative pulse to keep on armor break.
@export_range(0.0, 1.0, 0.05) var field_break_light: float = 0.25
@export_range(-0.2, 0.2, 0.01) var grade_saturation: float = 0.08
@export_range(0.0, 0.5, 0.01) var grade_vignette: float = 0.14
@export var grade_warmth: Color = Color(1.0, 0.9, 0.78)
@export_range(0.0, 1.0, 0.05) var grade_shadow_cool: float = 0.35
## Applies the grade's contrast / saturation through the level WorldEnvironment adjustments
## (display-space, same formula as the old shader) instead of a screen-texture pass.
@export var grade_env_adjust: bool = true
## Low health / hit: one more notch of edge desaturation + vignette through the same shader.
@export_range(0.0, 1.0, 0.05) var low_health_threshold: float = 0.3
@export_range(0.0, 0.5, 0.01) var low_health_amount: float = 0.3
@export_range(0.0, 0.5, 0.01) var low_health_vignette: float = 0.22
@export_range(0.0, 0.4, 0.01) var low_health_desaturation: float = 0.18
@export_range(0.0, 0.5, 0.01) var hit_grade_boost: float = 0.18
@export_range(0.05, 0.6, 0.01) var hit_grade_time: float = 0.22
## DamageScreen edge one notch stronger in V2 (shader params restored on unmount).
@export_range(0.0, 1.0, 0.01) var damage_edge_width: float = 0.22
@export_range(0.0, 1.0, 0.01) var damage_max_alpha: float = 0.64
## Kill / execution: film grain + restrained aberration through the existing glitch shader.
@export_range(0.0, 0.3, 0.005) var kill_grain_peak: float = 0.1
@export_range(0.05, 0.6, 0.01) var kill_grain_time: float = 0.3
@export_range(0.0, 0.4, 0.01) var kill_aberration_level: float = 0.14
@export_range(0.06, 0.2, 0.005) var kill_aberration_time: float = 0.14
@export_range(0.0, 30.0, 0.5) var kill_aberration_px: float = 4.0
@export_range(0.0, 0.3, 0.005) var execution_grain_peak: float = 0.16
@export_range(0.05, 0.8, 0.01) var execution_grain_time: float = 0.4
@export_range(0.0, 0.4, 0.01) var execution_aberration_level: float = 0.2
@export_range(0.0, 0.3, 0.005) var execution_aberration_time: float = 0.16
@export_range(0.0, 30.0, 0.5) var execution_aberration_px: float = 5.5
## Kill streak 10 / 20: one short edge pulse + chromatic split on the same single glitch layer.
@export var streak_enabled: bool = true
@export var streak_thresholds: Array[int] = [10, 20]
## 0 = no time window (consecutive kills since level start / death, like the HUD streak).
@export_range(0.0, 10.0, 0.25) var streak_window: float = 0.0
@export_range(0.0, 0.5, 0.01) var streak_pulse_level: float = 0.36
@export_range(0.05, 0.4, 0.01) var streak_pulse_time: float = 0.18
@export_range(0.0, 30.0, 0.5) var streak_aberration_px: float = 10.0

@export var execution_path: NodePath = ^"../EffectsDirector/ExecutionScreen"
@export var punch_path: NodePath = ^"../EffectsDirector/ShotPunch"
@export var overclock_path: NodePath = ^"../EffectsDirector/OverclockScreen"
@export var damage_path: NodePath = ^"../EffectsDirector/DamageScreen"

## Bound existing modules (read-only profile targets; null when the director is absent).
var execution: CanvasLayer = null
var punch: CanvasLayer = null
var overclock: CanvasLayer = null
var damage: CanvasLayer = null
## True between _ready and unmount()/_exit_tree.
var mounted: bool = false
## Event counters (checks).
var triggers: Dictionary = {}
## Envelope values drawn this frame (checks).
var flash_peak_now: float = 0.0
var glitch_peak_now: float = 0.0
var grain_level_now: float = 0.0
var grade_amount_now: float = 0.0
var grade_vignette_now: float = 0.0
## Kill streak (presentation counter, read only; checks).
var streak_seen: int = 0
var last_streak: int = 0
## 0..1 low-health blend used by the grade this frame (checks).
var low_health_factor: float = 0.0

var _director: Node = null
var _bus: Node = null
var _player: Node = null
var _clock: float = 0.0
var _execution_until: float = -1.0
var _field_execution_id: int = 0
var _last_heavy_at: float = -100.0
var _zeal_started: bool = false

var _flash_t: float = 0.0
var _flash_time: float = 0.0
var _flash_peak: float = 0.0
var _flash_color: Color = Color.WHITE
var _flash_active: bool = false

var _glitch_t: float = 0.0
var _glitch_time: float = 0.0
var _glitch_peak: float = 0.0
var _glitch_active: bool = false

var _grain_t: float = 0.0
var _grain_time: float = 0.0
var _grain_peak: float = 0.0
var _grain_active: bool = false

var _hit_grade_t: float = 99.0
var _hit_grade_limit: float = 1.0
var _streak: int = 0
var _streak_fired: Dictionary = {}
var _last_kill_at: float = -100.0
var _grade_last_amount: float = -1.0
var _grade_last_contrast: float = -1.0
var _grade_last_saturation: float = -2.0
var _grade_last_vignette: float = -1.0
var _grade_last_cool: float = -1.0
var _grade_last_tint: Color = Color(-1, -1, -1)
var _env_last_contrast: float = -1.0
var _field_grade: bool = false
var _field_limits: Vector3 = Vector3.ONE # Last allowed flash, glitch and grain gains.
var _break_frame: int = -1
var _field_map: StringName = &""
var _field_weight: float = -1.0
var _field_tier: StringName = &"high"
var _field_lens: ShaderMaterial
var _env_last_saturation: float = -1.0
var _env_last_on: bool = false
var _env_forced: bool = false
var _env_saved: Dictionary = {}

## Saved module properties / shader params, restored on unmount so classic chapters are untouched.
var _saved_props: Array[Dictionary] = []
var _saved_params: Array[Dictionary] = []

@onready var _flash_rect: ColorRect = $ScreenLayer/Flash
@onready var _glitch_rect: ColorRect = $ScreenLayer/ParryGlitch
@onready var _glitch_mat: ShaderMaterial = _glitch_rect.material as ShaderMaterial
@onready var _grain_rect: TextureRect = $ScreenLayer/Grain
@onready var _grade_rect: ColorRect = $GradeLayer/Grade
@onready var _grade_mat: ShaderMaterial = _grade_rect.material as ShaderMaterial
var _env: Environment = null
var _env_node: WorldEnvironment = null


func _ready() -> void:
	var existing: Node = get_tree().get_first_node_in_group(GROUP)
	if existing != null and existing != self and not existing.is_queued_for_deletion():
		# Never stack two V2 stacks (restart / re-entry): the newest replaces the old one and the
		# old one leaves the group immediately in _teardown().
		if existing.has_method(&"unmount"):
			existing.call(&"unmount")
	add_to_group(GROUP)
	_director = get_tree().get_first_node_in_group(&"effects_director")
	_resolve_modules()
	_flash_rect.visible = false
	_glitch_rect.visible = false
	_grain_rect.visible = false
	_grain_rect.modulate = Color(1, 1, 1, 0)
	_apply_profile()
	if _grade_mat != null:
		_grade_mat.set_shader_parameter(&"field", _field_grade)
	if _field_grade:
		if _director != null:
			_director.quality_changed.connect(_field_quality)
			_field_quality(_director.quality_level, _director.budget_scale)
		get_parent().hud.field_interrupted.connect(_clear_field_effects)
		get_parent().settings.changed.connect(_field_setting)
	_apply_grade(true)
	_connect_bus()
	_bind_player.call_deferred()
	_bind_environment.call_deferred()
	# D-50-PERF: the two event-only full-screen layers are hidden until the first kill / parry.
	# Draw them once, at zero visual weight, on the first presented frames after the V2 level
	# mounts so the first real kill does not pay the screen-texture pipeline compile and the
	# grain noise texture upload. This is a hidden one-frame pass; no gameplay/visual change.
	_warm_event_layers.call_deferred()
	_clock = _now()
	mounted = true


func _exit_tree() -> void:
	_teardown()


# ---------------------------------------------------------------- public (checks)

## Current flash opacity 0..1.
func flash_level() -> float:
	return flash_peak_now


## Current parry glitch level 0..1.
func glitch_level() -> float:
	return glitch_peak_now


## Current film-grain opacity 0..1.
func grain_level() -> float:
	return grain_level_now


## Current persistent grade amount 0..1.
func grade_level() -> float:
	return grade_amount_now


## Current grade vignette strength 0..1.
func grade_vignette_level() -> float:
	return grade_vignette_now


## Presentation kill counter this frame (read only; checks).
func streak_count() -> int:
	return streak_seen


## Clear the presentation kill streak (level start / checks).
func reset_streak() -> void:
	_streak = 0
	streak_seen = 0
	last_streak = 0
	_streak_fired.clear()
	_last_kill_at = -100.0


func trigger_count(event: StringName) -> int:
	return int(triggers.get(event, 0))


func bound_modules() -> int:
	var n: int = 0
	for node: Node in [execution, punch, overclock]:
		if node != null and is_instance_valid(node):
			n += 1
	return n


## Idempotent teardown; GameRoot calls this (or frees the node, which calls it via _exit_tree).
func unmount() -> void:
	_teardown()
	queue_free()


# ---------------------------------------------------------------- setup

func _resolve_modules() -> void:
	execution = _module(execution_path, &"ExecutionScreen") as CanvasLayer
	punch = _module(punch_path, &"ShotPunch") as CanvasLayer
	overclock = _module(overclock_path, &"OverclockScreen") as CanvasLayer
	damage = _module(damage_path, &"DamageScreen") as CanvasLayer


func _module(path: NodePath, fallback_name: StringName) -> Node:
	var node: Node = get_node_or_null(path)
	if node == null and _director != null:
		node = _director.get_node_or_null(NodePath(String(fallback_name)))
	if node == null:
		node = get_tree().root.find_child(String(fallback_name), true, false)
	return node


func _apply_profile() -> void:
	var k: float = clampf(intensity, 0.0, 1.0)
	# GameRoot owns the new level before this stack enters the tree. Resolve
	# once so the persistent punch and the deferred colour grade agree.
	var level: Node = _host_level()
	_field_grade = level != null and get_parent().has_method(&"is_field_level") and get_parent().call(&"is_field_level")
	_field_map = level.level_id if _field_grade else &""
	if execution != null:
		_set_prop(execution, &"duration", execution_grade_time)
		_set_prop(execution, &"attack_time", 0.08)
		var mat: ShaderMaterial = _material(execution)
		if mat != null:
			_set_param(mat, &"vignette_strength", execution_vignette * k)
			_set_param(mat, &"saturation_boost", execution_saturation * k)
			_set_param(mat, &"contrast_boost", execution_contrast * k)
			_set_param(mat, &"tint", Color(1.0, 0.32, 0.36))
	if punch != null:
		_set_prop(punch, &"big_flash", 0.0 if _field_grade else 0.55)
		_set_prop(punch, &"big_time", field_punch_time if _field_grade else 0.12)
		if _field_grade:
			_set_prop(punch, &"big_blur", field_punch_blur)
			_set_prop(punch, &"big_aberration_px", field_punch_split_px)
			var lens: ShaderMaterial = _material(punch)
			if lens != null:
				_field_lens = lens
				_set_param(lens, &"samples", field_punch_samples)
				_set_param(lens, &"clear_radius", 0.31)
	if overclock != null:
		_set_prop(overclock, &"flash_peak", 0.0)
		_set_prop(overclock, &"fade_in_time", 0.18)
		_set_prop(overclock, &"fade_out_time", 0.4)
		var oc_mat: ShaderMaterial = _material(overclock)
		if oc_mat != null:
			_set_param(oc_mat, &"edge_width", overclock_edge_width)
			_set_param(oc_mat, &"scanline_strength", clampf(overclock_scanline * k, 0.0, 0.35))
			_set_param(oc_mat, &"aberration_px", overclock_aberration_px * k)
			_set_param(oc_mat, &"tear_chance", 0.012)
	if _glitch_mat != null:
		_glitch_mat.set_shader_parameter(&"color_a", Color(0.55, 0.82, 1.0))
		_glitch_mat.set_shader_parameter(&"color_b", Color(0.86, 0.96, 1.0))
		_glitch_mat.set_shader_parameter(&"edge_width", 0.34)
		_glitch_mat.set_shader_parameter(&"aberration_px", 7.0)
		_glitch_mat.set_shader_parameter(&"scanline_strength", 0.16)
		_glitch_mat.set_shader_parameter(&"tear_chance", 0.45)
		_glitch_mat.set_shader_parameter(&"level", 0.0)
		_glitch_mat.set_shader_parameter(&"flash", 0.0)
		_glitch_mat.set_shader_parameter(&"pulse", 0.0)
		_glitch_mat.set_shader_parameter(&"wave_radius", -1.0)
	if damage != null:
		# D-48: one notch stronger damage/low-health edge; restored by _saved_params on exit.
		var d_mat: ShaderMaterial = _material(damage)
		if d_mat != null:
			_set_param(d_mat, &"max_alpha", damage_max_alpha)
			_set_param(d_mat, &"edge_width", damage_edge_width)


func _connect_bus() -> void:
	_bus = get_node_or_null(^"/root/CombatEvents")
	if _bus == null:
		push_warning("V2PostFX: CombatEvents autoload not found; stack stays idle.")
		return
	for pair: Array in [
		[&"execution_started", _on_execution_started],
		[&"enemy_killed", _on_enemy_killed],
		[&"enemy_cue", _on_enemy_cue],
		[&"player_damaged", _on_player_damaged],
		[&"player_died", _on_player_died],
		[&"overclock_started", _on_overclock_started],
		[&"overclock_ended", _on_overclock_ended],
	]:
		if not _bus.is_connected(pair[0], pair[1]):
			_bus.connect(pair[0], pair[1])


func _bind_player() -> void:
	if not is_inside_tree():
		return
	if _player != null and is_instance_valid(_player):
		return
	_player = get_tree().get_first_node_in_group(&"player")
	if _player == null:
		return
	if _player.has_signal(&"zeal_active_changed"):
		if not _player.is_connected(&"zeal_active_changed", _on_zeal_changed):
			_player.connect(&"zeal_active_changed", _on_zeal_changed)
		if &"zeal_active" in _player:
			_on_zeal_changed(bool(_player.get(&"zeal_active")))


# ---------------------------------------------------------------- events (read only)

func _on_execution_started(enemy: Node3D) -> void:
	_count(&"execution")
	_execution_until = _clock + execution_grade_time
	if _field_grade:
		_field_execution_id = enemy.get_instance_id() if is_instance_valid(enemy) else 0
	else:
		_trigger_flash(Color(1.0, 0.94, 0.9), execution_flash_peak, execution_flash_time)
	_trigger_grain(execution_grain_peak, execution_grain_time)
	_trigger_glitch(execution_aberration_level, execution_aberration_time, &"execution")


func _on_enemy_killed(enemy: Node3D, info: Object) -> void:
	_update_streak()
	if info == null:
		return
	# Every kill adds the restrained film grain + aberration; the execution grade keeps its
	# stronger envelope via the max-compose guards (no stacking).
	_trigger_grain(kill_grain_peak, kill_grain_time)
	_trigger_glitch(kill_aberration_level, kill_aberration_time, &"kill")
	# The 0.8 s first-person finish and the longer staged finish both outlast
	# the grade. Their own contact pulse already runs on hit_landed.
	if _field_grade and is_instance_valid(enemy) and enemy.get_instance_id() == _field_execution_id:
		_field_execution_id = 0
		return
	if _clock < _execution_until:
		# The execution grade / punch owns this moment.
		return
	var elite: bool = false
	if enemy != null and is_instance_valid(enemy):
		var boss: Variant = enemy.get(&"boss")
		elite = enemy.is_in_group(&"elite") or (boss != null and bool(boss))
	var damage: float = float(info.get(&"damage"))
	var tier: int = int(info.get(&"tier"))
	if not elite and damage < heavy_damage and tier < 4:
		return
	if _clock - _last_heavy_at < heavy_refractory:
		return
	_last_heavy_at = _clock
	_count(&"heavy")
	if punch != null and is_instance_valid(punch) and punch.has_method(&"_big_punch"):
		var k: float = (elite_punch if elite else heavy_punch) * clampf(intensity, 0.0, 1.0)
		punch.call(&"_big_punch", k)
	_trigger_flash(Color(1.0, 0.22, 0.16), heavy_flash_peak, heavy_flash_time)


func _on_enemy_cue(_enemy: Node3D, cue: StringName) -> void:
	if cue != &"parried":
		return
	_count(&"parry")
	_trigger_glitch()
	_trigger_flash(Color(0.55, 0.82, 1.0), parry_flash_peak, parry_flash_time)


## Read-only damage input for the "one more notch" hit grade. DamageScreen itself owns the red
## edge; this only lifts the persistent desaturation/vignette briefly.
func _on_player_damaged(_amount: float, _from_direction: Vector3, _source_id: StringName) -> void:
	_count(&"player_damaged")
	_hit_grade_t = 0.0
	if _field_grade:
		_hit_grade_limit = get_parent().settings.flash_strength
	if not _field_grade or not is_instance_valid(_player) or not _player.shell_broken:
		return
	# A kill can arrive before the plate breaks or after it in the same frame.
	# Attenuate each decorative envelope once. Damage edges stay tied to health loss.
	if _break_frame == Engine.get_process_frames():
		return
	_break_frame = Engine.get_process_frames()
	if _flash_active:
		_flash_peak *= field_break_light
		_apply_flash()
	if _grain_active:
		_grain_peak *= field_break_light
		_apply_grain()
	if _glitch_active:
		_glitch_peak *= field_break_light
		_apply_glitch()


func _field_pulse_scale() -> float:
	if not _field_grade:
		return 1.0
	var scale: float = get_parent().settings.flash_strength
	return scale * field_break_light if _break_frame == Engine.get_process_frames() else scale


func _field_quality(tier: StringName, _budget: float) -> void:
	_field_tier = tier
	if _field_lens != null:
		var samples := mini(3, field_punch_samples) if tier == &"low" else field_punch_samples
		_field_lens.set_shader_parameter(&"samples", samples)
	# The environment may only be bound later in the first frame.
	_field_weight = -1.0
	if mounted and _env != null:
		_apply_grade(true)


func _field_setting(key: StringName) -> void:
	if not mounted or not _field_grade or key != &"flash_strength":
		return
	var value: float = get_parent().settings.flash_strength
	if value <= 0.0:
		_clear_field_effects()
		return
	if is_instance_valid(damage):
		damage.call(&"limit_field_contact", value)
	if _hit_grade_t < hit_grade_time and value < _hit_grade_limit:
		_hit_grade_limit = value
		_apply_grade()
	# Pulses may begin at different settings. Lower each by its own
	# remaining ratio. Never restore brightness until the next event.
	if _flash_active and value < _field_limits.x:
		_flash_peak *= value / _field_limits.x
		_field_limits.x = value
		_apply_flash()
	if _glitch_active and value < _field_limits.y:
		_glitch_peak *= value / _field_limits.y
		_field_limits.y = value
		if _glitch_mat != null:
			_glitch_mat.set_shader_parameter(&"edge_width", lerpf(0.08, 0.16, value))
		_apply_glitch()
	if _grain_active and value < _field_limits.z:
		_grain_peak *= value / _field_limits.z
		_field_limits.z = value
		_apply_grain()


func _clear_field_effects() -> void:
	if not mounted:
		return
	_break_frame = -1
	_stop_flash()
	_stop_grain()
	_stop_glitch()
	_hit_grade_t = hit_grade_time
	_hit_grade_limit = 1.0
	_update_grade(0.0)
	if is_instance_valid(damage):
		damage.call(&"clear_field_contact")
	if is_instance_valid(punch):
		punch.call(&"reset")
	# Pause freezes an ongoing finisher. Keep its grade on the same clock.
	var finishing: bool = (
			is_instance_valid(_player) and _player.alive and _player.locked
			and (_player.execution_kind != &"none" or is_instance_valid(_player.execution_target))
	)
	if not finishing and is_instance_valid(execution):
		execution.call(&"reset")


## A death ends the consecutive streak, matching the HUD callout owner.
func _on_player_died(_killer: StringName) -> void:
	reset_streak()


## Presentation-only kill streak: 10 / 20 consecutive kills inside `streak_window` fire one short
## edge pulse on the single glitch layer. It never writes a gameplay streak or score.
func _update_streak() -> void:
	if not streak_enabled:
		return
	if streak_window > 0.0 and _clock - _last_kill_at > streak_window:
		_streak = 0
		_streak_fired.clear()
	_last_kill_at = _clock
	_streak += 1
	streak_seen = _streak
	for threshold: int in streak_thresholds:
		if _streak < threshold or _streak_fired.has(threshold):
			continue
		_streak_fired[threshold] = true
		last_streak = threshold
		_count(&"streak")
		_trigger_glitch(streak_pulse_level, streak_pulse_time, &"streak")


func _on_overclock_started() -> void:
	_count(&"overclock")
	# OverclockScreen itself owns the start flash / edge pulse; nothing to add (no stacking).


func _on_overclock_ended() -> void:
	_count(&"overclock_end")


func _on_zeal_changed(active: bool) -> void:
	if not zeal_drives_overclock or overclock == null or not is_instance_valid(overclock):
		return
	if active == _zeal_started:
		return
	_zeal_started = active
	if active:
		_count(&"zeal")
		overclock.call(&"start")
	else:
		overclock.call(&"stop")


# ---------------------------------------------------------------- layers

func _trigger_flash(color: Color, peak: float, seconds: float) -> void:
	var k: float = clampf(peak * clampf(intensity, 0.0, 1.0), 0.0, 0.35)
	if _field_grade:
		k *= _field_pulse_scale() * 0.20
	if k <= 0.0001 or seconds <= 0.0:
		return
	# A stronger running flash keeps the peak (max-compose, never additive).
	if _flash_active and _flash_peak * _remaining(_flash_t, _flash_time) > k:
		return
	_flash_color = color
	_flash_peak = k
	if _field_grade:
		_field_limits.x = get_parent().settings.flash_strength
	_flash_time = seconds
	_flash_t = 0.0
	_flash_active = true
	_flash_rect.visible = true
	_apply_flash()


func _trigger_glitch(level_in: float = -1.0, seconds: float = -1.0, profile: StringName = &"parry") -> void:
	var k: float = clampf(intensity, 0.0, 1.0)
	var level: float = clampf((parry_glitch_level if level_in < 0.0 else level_in) * k, 0.0, 0.6)
	level *= _field_pulse_scale() * (0.65 if _field_grade else 1.0)
	if level <= 0.001:
		return
	# Max-compose with a stronger running glitch (execution/parry keep their moment).
	if _glitch_active and glitch_peak_now > level:
		return
	_glitch_peak = level
	if _field_grade:
		_field_limits.y = get_parent().settings.flash_strength
	if profile == &"parry":
		_glitch_time = clampf(parry_glitch_time, 0.08, 0.12)
	else:
		_glitch_time = clampf(seconds if seconds > 0.0 else parry_glitch_time, 0.05, 0.8)
	_glitch_t = 0.0
	_glitch_active = true
	_glitch_rect.visible = true
	if _glitch_mat != null:
		_glitch_mat.set_shader_parameter(&"time_seed", randf() * 100.0)
		_apply_glitch_profile(profile)
	_apply_glitch()


## The kill / execution / streak pulses reuse the parry layer's existing shader, only with a
## warmer palette, narrower edge band and fewer tearing bands (centre stays clean for the crosshair).
func _apply_glitch_profile(profile: StringName) -> void:
	if _glitch_mat == null:
		return
	match profile:
		&"kill":
			_glitch_mat.set_shader_parameter(&"color_a", Color(1.0, 0.6, 0.26))
			_glitch_mat.set_shader_parameter(&"color_b", Color(1.0, 0.92, 0.78))
			_glitch_mat.set_shader_parameter(&"edge_width", 0.26)
			_glitch_mat.set_shader_parameter(&"aberration_px", kill_aberration_px)
			_glitch_mat.set_shader_parameter(&"scanline_strength", 0.06)
			_glitch_mat.set_shader_parameter(&"tear_chance", 0.18)
		&"execution":
			_glitch_mat.set_shader_parameter(&"color_a", Color(1.0, 0.52, 0.2))
			_glitch_mat.set_shader_parameter(&"color_b", Color(1.0, 0.9, 0.72))
			_glitch_mat.set_shader_parameter(&"edge_width", 0.3)
			_glitch_mat.set_shader_parameter(&"aberration_px", execution_aberration_px)
			_glitch_mat.set_shader_parameter(&"scanline_strength", 0.1)
			_glitch_mat.set_shader_parameter(&"tear_chance", 0.3)
		&"streak":
			_glitch_mat.set_shader_parameter(&"color_a", Color(1.0, 0.62, 0.24))
			_glitch_mat.set_shader_parameter(&"color_b", Color(1.0, 0.86, 0.42))
			_glitch_mat.set_shader_parameter(&"edge_width", 0.2)
			_glitch_mat.set_shader_parameter(&"aberration_px", streak_aberration_px)
			_glitch_mat.set_shader_parameter(&"scanline_strength", 0.08)
			_glitch_mat.set_shader_parameter(&"tear_chance", 0.25)
		_:
			_glitch_mat.set_shader_parameter(&"color_a", Color(0.55, 0.82, 1.0))
			_glitch_mat.set_shader_parameter(&"color_b", Color(0.86, 0.96, 1.0))
			_glitch_mat.set_shader_parameter(&"edge_width", 0.34)
			_glitch_mat.set_shader_parameter(&"aberration_px", 7.0)
			_glitch_mat.set_shader_parameter(&"scanline_strength", 0.16)
			_glitch_mat.set_shader_parameter(&"tear_chance", 0.45)
	if _field_grade:
		# The legacy tear probability falls with intensity, but a triggered
		# band still displaces a full row. Keep only a narrow colored edge.
		var width: float = lerpf(0.06, 0.12, get_parent().settings.flash_strength)
		_glitch_mat.set_shader_parameter(&"edge_width", width)
		_glitch_mat.set_shader_parameter(&"tear_chance", 0.0)
		_glitch_mat.set_shader_parameter(&"aberration_px", 0.0)
		_glitch_mat.set_shader_parameter(&"scanline_strength", 0.0)


func _apply_flash() -> void:
	var a: float = _flash_peak * _remaining(_flash_t, _flash_time)
	flash_peak_now = a
	_flash_rect.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, a)
	_flash_rect.visible = a > 0.002
	if a <= (0.0001 if _field_grade else 0.002):
		_stop_flash()


func _apply_glitch() -> void:
	var k: float = _remaining(_glitch_t, _glitch_time)
	var level: float = _glitch_peak * k
	glitch_peak_now = level
	if _glitch_mat != null:
		_glitch_mat.set_shader_parameter(&"level", level)
		_glitch_mat.set_shader_parameter(&"pulse", 0.9 * k)
	_glitch_rect.visible = level > 0.001
	if level <= 0.001:
		_stop_glitch()


func _stop_flash() -> void:
	_flash_active = false
	flash_peak_now = 0.0
	_flash_rect.visible = false
	_flash_rect.color = Color(_flash_color.r, _flash_color.g, _flash_color.b, 0.0)


func _stop_glitch() -> void:
	_glitch_active = false
	glitch_peak_now = 0.0
	if _glitch_mat != null:
		_glitch_mat.set_shader_parameter(&"level", 0.0)
		_glitch_mat.set_shader_parameter(&"pulse", 0.0)
	_glitch_rect.visible = false


# ---------------------------------------------------------------- grain / grade (D-48)

func _trigger_grain(peak: float, seconds: float) -> void:
	var k: float = clampf(peak * clampf(intensity, 0.0, 1.0), 0.0, 0.3)
	k *= _field_pulse_scale() * (0.22 if _field_grade else 1.0)
	if k <= 0.0001 or seconds <= 0.0:
		return
	# One grain quad, max-composed like the flash: a weaker pulse never dims a stronger one.
	if _grain_active and _grain_peak * _remaining(_grain_t, _grain_time) > k:
		return
	_grain_peak = k
	if _field_grade:
		_field_limits.z = get_parent().settings.flash_strength
	_grain_time = seconds
	_grain_t = 0.0
	_grain_active = true
	_grain_rect.visible = true
	_apply_grain()


## D-50-PERF: hidden one-shot warm for the two event-only layers. Both are full-screen quads that
## normally appear on the first kill (`Grain`, `ParryGlitch`); a hidden CanvasItem never draws, so
## their shader pipeline (the glitch samples the screen texture, forcing one backbuffer copy) and
## the NoiseTexture2D upload used to land on the first real kill frame. Draw both with zero weight
## for two presented frames right after the V2 level mounts, then restore the idle state. Any
## envelope that started meanwhile is left alone.
var _event_layers_warmed: bool = false

func _warm_event_layers() -> void:
	if _event_layers_warmed or not mounted or not is_inside_tree():
		return
	_event_layers_warmed = true
	var grain_was_visible := _grain_rect.visible
	var glitch_was_visible := _glitch_rect.visible
	# Zero visual weight: alpha 0 draws the grain quad/texture; `level` stays 0 so the glitch
	# shader still runs its fragment stage but outputs alpha 0. The pipeline compiles on draw.
	_grain_rect.modulate = Color(1, 1, 1, 0)
	_grain_rect.visible = true
	_glitch_rect.visible = true
	if _glitch_mat != null:
		_glitch_mat.set_shader_parameter(&"level", 0.0)
		_glitch_mat.set_shader_parameter(&"flash", 0.0)
		_glitch_mat.set_shader_parameter(&"wave_radius", -1.0)
	for i in 2:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		await RenderingServer.frame_post_draw
	# A real kill may have started an envelope during the warm frames: only restore idle state.
	if not _grain_active:
		_grain_rect.visible = grain_was_visible
		_grain_rect.modulate = Color(1, 1, 1, 0)
	if not _glitch_active:
		_glitch_rect.visible = glitch_was_visible


func _apply_grain() -> void:
	var a: float = _grain_peak * _remaining(_grain_t, _grain_time)
	grain_level_now = a
	_grain_rect.modulate = Color(1, 1, 1, a)
	_grain_rect.visible = a > 0.002
	if a <= (0.0001 if _field_grade else 0.002):
		_stop_grain()


func _stop_grain() -> void:
	_grain_active = false
	grain_level_now = 0.0
	_grain_rect.visible = false
	_grain_rect.modulate = Color(1, 1, 1, 0)


func _update_grade(dt: float) -> void:
	_hit_grade_t += dt
	var hp: float = _health_fraction()
	low_health_factor = 0.0
	if hp > 0.0 and hp < low_health_threshold:
		low_health_factor = clampf(1.0 - hp / maxf(low_health_threshold, 0.01), 0.0, 1.0)
	_apply_grade()


func _apply_grade(force: bool = false) -> void:
	if not grade_enabled:
		grade_amount_now = 0.0
		grade_vignette_now = 0.0
		_grade_rect.visible = false
		_apply_env(1.0, 1.0, false, force)
		return
	var k: float = clampf(intensity, 0.0, 1.0)
	var low: float = low_health_factor
	var hit_k: float = 0.0
	if _hit_grade_t < hit_grade_time:
		hit_k = clampf(1.0 - _hit_grade_t / maxf(hit_grade_time, 0.01), 0.0, 1.0)
		if _field_grade:
			hit_k *= minf(_hit_grade_limit, get_parent().settings.flash_strength)
	var amount: float = clampf((grade_amount + low * low_health_amount + hit_k * hit_grade_boost) * k, 0.0, 0.8)
	var contrast: float = clampf(grade_contrast * k, 0.0, 0.6)
	var saturation: float = clampf((grade_saturation - low * low_health_desaturation) * k, -0.8, 0.8)
	var vignette: float = clampf((grade_vignette + low * low_health_vignette) * k, 0.0, 0.7)
	# Cool shadow side folded into the same quad (D-49: no second multiply quad).
	var cool: float = clampf(grade_shadow_cool * k, 0.0, 1.0)
	grade_amount_now = amount
	grade_vignette_now = vignette
	_grade_rect.visible = amount > 0.001
	if _grade_mat != null:
		if force or not is_equal_approx(amount, _grade_last_amount):
			_grade_mat.set_shader_parameter(&"amount", amount)
			_grade_last_amount = amount
		if force or not is_equal_approx(contrast, _grade_last_contrast):
			_grade_mat.set_shader_parameter(&"contrast_boost", contrast)
			_grade_last_contrast = contrast
		if force or not is_equal_approx(saturation, _grade_last_saturation):
			_grade_mat.set_shader_parameter(&"saturation_boost", saturation)
			_grade_last_saturation = saturation
		if force or not is_equal_approx(vignette, _grade_last_vignette):
			_grade_mat.set_shader_parameter(&"vignette_strength", vignette)
			_grade_last_vignette = vignette
		if force or not is_equal_approx(cool, _grade_last_cool):
			_grade_mat.set_shader_parameter(&"shadow_cool", cool)
			_grade_last_cool = cool
		if force or _grade_last_tint != grade_warmth:
			_grade_mat.set_shader_parameter(&"tint", grade_warmth)
			_grade_last_tint = grade_warmth
	# Contrast + saturation: WorldEnvironment adjustments (display space, identical formula),
	# applied by the 3D pass that is already running, so no extra full-screen copy.
	# Ease only the steady boost around mid-grey to retain detail at both ends.
	# The extra contrast on a hit or at low health keeps its original envelope.
	var contrast_amount: float = amount
	if _field_grade:
		contrast_amount -= minf(amount, grade_amount * k) * (1.0 - field_contrast_scale)
	_apply_env(1.0 + contrast * contrast_amount, 1.0 + saturation * amount, amount > 0.001, force)


func _host_level() -> Node:
	var host: Node = get_parent()
	return host.get(&"level") as Node if host != null and &"level" in host else null


## Bind the current V2 level's WorldEnvironment (the level is added after the stack, so this is
## called deferred and retried). Its adjustment values are saved now and restored on unmount.
func _bind_environment() -> void:
	if not is_inside_tree():
		return
	if _env != null and is_instance_valid(_env):
		return
	var level: Node = _host_level()
	if level != null:
		_env_node = level.get_node_or_null(^"WorldEnvironment") as WorldEnvironment
	if _env_node == null or _env_node.environment == null:
		for node: Node in get_tree().root.find_children("*", "WorldEnvironment", true, false):
			var candidate: WorldEnvironment = node as WorldEnvironment
			if candidate != null and candidate.environment != null and candidate.is_visible_in_tree():
				_env_node = candidate
				break
	if _env_node == null or _env_node.environment == null:
		return
	_env = _env_node.environment
	_env_saved = {
		"enabled": _env.adjustment_enabled,
		"contrast": _env.adjustment_contrast,
		"saturation": _env.adjustment_saturation,
	}
	if _field_grade:
		_env_saved["haze"] = _env.fog_light_color
		_env_saved["density"] = _env.fog_density
		_env_saved["scatter"] = _env.fog_light_energy
		_env_saved["white"] = _env.tonemap_white
		_env_saved["exposure"] = _env.tonemap_exposure
		_env_saved["glow"] = _env.glow_enabled
		_env_saved["threshold"] = _env.glow_hdr_threshold
		_env_saved["bloom"] = _env.glow_bloom
		_env_saved["intensity"] = _env.glow_intensity
		_field_weight = -1.0
	_apply_grade(true)


## Reuse the scene's distance fog and filmic curve. Only the steady grade
## moves them. A hit can still change contrast without making the air pulse.
func _field_air(weight: float, scatter: float = 1.0) -> void:
	if weight == _field_weight:
		return
	_field_weight = weight
	var white: float = through_white
	# Only the two original campaign maps need a field fog override.
	# The salt air, underground vault and dawn sky each own theirs.
	if _field_map == &"field_belfry" or _field_map == &"field_foundry":
		var forge: bool = _field_map == &"field_foundry"
		var haze: Color = _env_saved["haze"]
		_env.fog_light_color = haze.lerp(foundry_haze if forge else station_haze, weight)
		_env.fog_density = lerpf(_env_saved["density"], foundry_density if forge else station_density, weight)
		white = foundry_white if forge else station_white
	else:
		_env.fog_light_energy = float(_env_saved["scatter"]) * lerpf(1.0, scatter, weight)
	# Hold the sky and furnace highlights while opening the stairs. All
	# values are relative to the room's own exposure, including dawn.
	var exposure := 1.0
	match _field_map:
		&"field_belfry":
			exposure = 1.06
		&"field_foundry":
			exposure = 1.08
		&"field_railyard":
			exposure = 1.09
		&"field_reliquary":
			exposure = 1.25
		&"field_dawn":
			white = 1.72
	_env.tonemap_white = lerpf(_env_saved["white"], white, weight)
	_env.tonemap_exposure = float(_env_saved["exposure"]) * lerpf(1.0, exposure, weight)
	# Only emissive peaks should bloom. Preserve intentionally unlit maps
	# and let Low skip the glow chain entirely. No screen copy in the HUD.
	var allowed: bool = _env_saved["glow"]
	_env.glow_enabled = allowed and (_field_tier != &"low" or weight == 0.0)
	if allowed:
		var scale := 0.76 if _field_tier == &"high" else 0.55
		_env.glow_hdr_threshold = lerpf(_env_saved["threshold"], 1.08, weight)
		_env.glow_bloom = lerpf(_env_saved["bloom"], 0.01, weight)
		_env.glow_intensity = float(_env_saved["intensity"]) * lerpf(1.0, scale, weight)


## Push the grade's contrast / saturation into the environment. Only writes when the effective
## values change, so the steady-state grade costs one uniform-free blend quad per frame.
func _apply_env(contrast: float, saturation: float, on: bool, force: bool = false) -> void:
	if not grade_env_adjust and not _field_grade:
		return
	if _env == null or not is_instance_valid(_env):
		return
	if _field_grade:
		on = on and grade_env_adjust
		var master: float = clampf(intensity, 0.0, 1.0)
		var steady: float = clampf(grade_amount * master, 0.0, 0.8)
		var weight: float = minf(steady / FIELD_REFERENCE_WEIGHT, 1.0) if on else 0.0
		# Replace only the steady saturation. Preserve the low health and hit pulses.
		var reduction: float = 0.0
		var target: float = 1.0
		var scatter: float = 1.0
		match _field_map:
			&"field_belfry":
				reduction = station_contrast_reduction
				target = station_saturation
			&"field_foundry":
				reduction = foundry_contrast_reduction
				target = foundry_saturation
			&"field_railyard":
				scatter = yard_scatter
				reduction = yard_contrast_reduction
				target = yard_saturation
			&"field_reliquary":
				scatter = registry_scatter
				reduction = registry_contrast_reduction
				target = registry_saturation
			&"field_dawn":
				scatter = dawn_scatter
				reduction = dawn_contrast_reduction
				target = dawn_saturation
		_field_air(weight, scatter)
		contrast -= reduction * weight
		saturation += (target - 1.0) * weight - grade_saturation * master * steady
	var saved_on: bool = bool(_env_saved.get("enabled", false))
	if on and not saved_on and not _field_grade:
		# Own the touch of adjustment_enabled once: toggling it every grade on/off would rebuild
		# the 3D tonemap state for no visual gain (identity contrast/saturation is free).
		_env_forced = true
	var enabled: bool = on or saved_on or _env_forced
	if force or enabled != _env_last_on:
		_env.adjustment_enabled = enabled
		_env_last_on = enabled
	if not enabled and not _field_grade:
		return
	if on:
		var c: float = clampf(contrast, 0.5, 2.0)
		var s: float = clampf(saturation, 0.0, 2.0)
		if force or not is_equal_approx(c, _env_last_contrast):
			_env.adjustment_contrast = c
			_env_last_contrast = c
		if force or not is_equal_approx(s, _env_last_saturation):
			_env.adjustment_saturation = s
			_env_last_saturation = s
	else:
		var dc: float = float(_env_saved.get("contrast", 1.0))
		var ds: float = float(_env_saved.get("saturation", 1.0))
		if force or not is_equal_approx(dc, _env_last_contrast):
			_env.adjustment_contrast = dc
			_env_last_contrast = dc
		if force or not is_equal_approx(ds, _env_last_saturation):
			_env.adjustment_saturation = ds
			_env_last_saturation = ds


func _restore_environment() -> void:
	if _env == null or not is_instance_valid(_env):
		_env = null
		_env_node = null
		_env_saved = {}
		return
	if not _env_saved.is_empty():
		if _field_grade:
			_field_air(0.0)
		_env.adjustment_contrast = float(_env_saved.get("contrast", 1.0))
		_env.adjustment_saturation = float(_env_saved.get("saturation", 1.0))
		_env.adjustment_enabled = bool(_env_saved.get("enabled", false))
	_env = null
	_env_node = null
	_env_saved = {}
	_env_last_contrast = -1.0
	_env_last_saturation = -1.0
	_env_last_on = false
	_env_forced = false


func _health_fraction() -> float:
	if _player == null or not is_instance_valid(_player):
		return 1.0
	var h: Variant = _player.get(&"health")
	if h == null:
		return 1.0
	var max_h: float = 100.0
	var balance: Variant = _player.get(&"balance")
	if balance != null:
		max_h = float(balance.get(&"max_health"))
	return clampf(float(h) / maxf(max_h, 1.0), 0.0, 1.5)


func _process(_delta: float) -> void:
	if not mounted:
		return
	# Unscaled clock: hit-stop / slow motion do not stretch the flash.
	var dt: float = minf(_delta / maxf(Engine.time_scale, 0.01), 0.1)
	if get_tree().paused:
		return
	_clock += dt
	if _flash_active:
		_flash_t += dt
		_apply_flash()
	if _glitch_active:
		_glitch_t += dt
		_apply_glitch()
	if _grain_active:
		_grain_t += dt
		_apply_grain()
	_update_grade(dt)
	if Engine.get_process_frames() % 30 == 0:
		_bind_player()
		if _env == null:
			# The level (and its WorldEnvironment) is added after the stack; keep trying briefly.
			_bind_environment()


# ---------------------------------------------------------------- teardown

func _teardown() -> void:
	remove_from_group(GROUP)
	if is_instance_valid(_director) and _director.quality_changed.is_connected(_field_quality):
		_director.quality_changed.disconnect(_field_quality)
	_field_lens = null
	if _bus != null and is_instance_valid(_bus):
		for pair: Array in [
			[&"execution_started", _on_execution_started],
			[&"enemy_killed", _on_enemy_killed],
			[&"enemy_cue", _on_enemy_cue],
			[&"player_damaged", _on_player_damaged],
			[&"player_died", _on_player_died],
			[&"overclock_started", _on_overclock_started],
			[&"overclock_ended", _on_overclock_ended],
		]:
			if _bus.is_connected(pair[0], pair[1]):
				_bus.disconnect(pair[0], pair[1])
	if _player != null and is_instance_valid(_player):
		if _player.is_connected(&"zeal_active_changed", _on_zeal_changed):
			_player.disconnect(&"zeal_active_changed", _on_zeal_changed)
	for entry: Dictionary in _saved_params:
		var mat: ShaderMaterial = entry["mat"] as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter(entry["key"], entry["value"])
	_saved_params.clear()
	for entry: Dictionary in _saved_props:
		var node: Node = entry["node"] as Node
		if node != null and is_instance_valid(node) and bool(entry["had"]):
			node.set(entry["key"], entry["value"])
	_saved_props.clear()
	_stop_flash()
	_stop_glitch()
	_stop_grain()
	grade_amount_now = 0.0
	grade_vignette_now = 0.0
	if _grade_rect != null:
		_grade_rect.visible = false
	_restore_environment()
	reset_streak()
	low_health_factor = 0.0
	_hit_grade_t = 99.0
	_hit_grade_limit = 1.0
	if execution != null and is_instance_valid(execution):
		execution.call(&"reset")
	if punch != null and is_instance_valid(punch):
		punch.call(&"reset")
	if damage != null and is_instance_valid(damage):
		damage.call(&"reset")
	if overclock != null and is_instance_valid(overclock) and _zeal_started:
		overclock.call(&"stop")
		if _director == null or not bool(_director.get(&"overclock_active")):
			overclock.call(&"reset")
	_zeal_started = false
	if is_instance_valid(_bus):
		_bus = null
	_player = null
	mounted = false


# ---------------------------------------------------------------- helpers

func _count(event: StringName) -> void:
	triggers[event] = int(triggers.get(event, 0)) + 1


func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


func _remaining(t: float, total: float) -> float:
	if total <= 0.0:
		return 0.0
	return clampf(1.0 - t / total, 0.0, 1.0)


func _material(node: Node) -> ShaderMaterial:
	var rect: ColorRect = node.get_node_or_null(^"Effect") as ColorRect
	return rect.material as ShaderMaterial if rect != null else null


func _set_prop(node: Node, key: StringName, value: Variant) -> void:
	var had: bool = key in node
	_saved_props.append({"node": node, "key": key, "value": node.get(key) if had else null, "had": had})
	node.set(key, value)


func _set_param(mat: ShaderMaterial, key: StringName, value: Variant) -> void:
	_saved_params.append({"mat": mat, "key": key, "value": mat.get_shader_parameter(key)})
	mat.set_shader_parameter(key, value)

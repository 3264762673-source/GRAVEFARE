extends Node3D
class_name ShoulderCamera
## Right-shoulder third-person camera for hero-squad mode (design.md §3, §9).
##
## Structure (edit offsets in ShoulderCamera.tscn, not here):
##   ShoulderCamera (follows the target's feet)
##     Yaw (pivot height above the feet; rotates around Y)
##       Pitch (rotates around X; initial value is the default pitch)
##         SpringArm3D (x = shoulder offset, spring_length = camera distance; keeps the camera out of walls)
##           Camera3D
## Heroes read `camera_basis()` to move relative to the camera and `aim_point()` for the crosshair.
## Look input arrives through `apply_look()` (radians: x > 0 turns right, y > 0 looks down); this node
## never reads devices itself. When the arm is pulled in close, the target is asked to fade through
## `set_camera_fade(amount)` (0 = opaque, 1 = hidden) if it implements that method.
## Impact shake (SQ-FEEL) is a trauma model: requests add trauma (capped at 1), the view offset is
## max offset x trauma² x smooth noise, and trauma falls linearly to zero `trauma_decay_time` real
## seconds after the last request. Only the followed (player) hero's hits and hurts, explosions near
## the camera and SquadHitFx `shake_requested` shake it; AI teammates' hits never do. A directional
## nudge pushes the view along the player's shot (screen projection) or away from a damage source.

const FeelRules = preload("res://game/squad/feel/feel_rules.gd")

## Vertical field of view at the base 1280x720 view; narrower windows widen it to keep the base
## horizontal coverage (camera-and-controls.md "窗口比例变化时保住画面").
@export var base_fov: float = 60.0
## Upper limit of the widened vertical field of view.
@export var max_fov: float = 90.0
@export var min_pitch_deg: float = -65.0
@export var max_pitch_deg: float = 40.0
## Vertical follow smoothing (1/s); horizontal follow is exact so the hero never drifts on screen.
@export var vertical_sharpness: float = 14.0
## Arm length (m) where the target starts fading, and where it is fully hidden.
@export var fade_start: float = 1.5
@export var fade_end: float = 0.75
## Crosshair ray length and layers (world, enemy, enemy hitbox by default).
@export var aim_distance: float = 250.0
@export_flags_3d_physics var aim_mask: int = 1 | 4 | 8

@export_group("Shake (design §3 comfort, SQ-FEEL trauma)")
## Master switch for impact screen shake. Off removes every offset (the setting also gates it).
@export var shake_enabled: bool = true
## Amplitude multiplier applied to every request (0 disables it the same way as shake_enabled).
@export var shake_scale: float = 1.0
## Metres of camera h/v offset at trauma 1.0 (offset = this x trauma² x noise). Contributes no world
## transform, so aiming is never disturbed (comfort: camera-and-controls.md §5 - shake must be
## small and switchable). Hit trauma comes from `feel.shake_*` (GameTuning, read on every hit).
@export var shake_offset_per_unit: float = 0.4
## Degrees of camera roll at trauma 1.0. Roll is around the view axis, so the aim direction (-Z)
## is unchanged.
@export var shake_roll_per_unit: float = 2.5
## Real seconds the trauma takes to fall linearly to zero after the latest request (a longer
## `seconds` argument of add_camera_shake stretches it for that shake).
@export var trauma_decay_time: float = 0.3
## Noise sampling speed (noise units per real second): higher shakes faster.
@export var shake_noise_speed: float = 24.0
## Smooth noise the shake samples (a default simplex noise is used when empty).
@export var shake_noise: FastNoiseLite
## Directional nudge: metres of view offset per unit of shake amount, along the player's shot
## direction projected on the screen, and away from the damage source when the player is hurt.
@export var shot_kick: float = 0.4
@export var hurt_kick: float = 0.5
## Largest directional nudge (m) and its return rate (1/s, exponential, real time).
@export var max_kick: float = 0.12
@export var kick_return: float = 16.0
## Trauma when the player hero is hurt: from min to max as the damage grows to 25 % of max health.
@export var hurt_shake_min: float = 0.08
@export var hurt_shake_max: float = 0.3
## Trauma requested by CombatEvents.explosion at the blast edge; it fades linearly to 0 at
## `explosion_falloff` metres beyond the blast radius (measured from the followed hero).
@export var explosion_shake: float = 0.5
@export var explosion_falloff: float = 30.0
## Where a shake request may come from: a sibling effect module under ../Effects that exposes the
## `shake_requested(amount, seconds)` signal. Auto-resolved when left empty.
@export var shake_source_path: NodePath = ^"../Effects/SquadHitFx"

## Last shake request, for checks and debug overlays:
## {"source": "hit" | "hurt" | "explosion" | "request", "amount": float, "kick": Vector2}.
var last_shake: Dictionary = {}

var _target: Node3D
var _fade: float = 0.0
var _trauma: float = 0.0
var _decay_seconds: float = 0.3
var _decay_rate: float = 0.0
var _noise_time: float = 0.0
var _kick: Vector2 = Vector2.ZERO
var _feedback_strength: float = 1.0
var _settings: Node = null

@onready var yaw_node: Node3D = $Yaw
@onready var pitch_node: Node3D = $Yaw/Pitch
@onready var arm: SpringArm3D = $Yaw/Pitch/SpringArm3D
@onready var camera: Camera3D = $Yaw/Pitch/SpringArm3D/Camera3D


func _ready() -> void:
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	get_viewport().size_changed.connect(_fit)
	_fit()
	if shake_noise == null:
		shake_noise = FastNoiseLite.new()
		shake_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		shake_noise.frequency = 1.0
		shake_noise.seed = 7
	_decay_seconds = trauma_decay_time
	_read_settings()
	_connect_feedback()


## Impact shake the camera consumes (design §3). Adds `amount` trauma (capped at 1); the trauma
## then falls to zero over max(trauma_decay_time, seconds) real seconds. Purely visual: it offsets
## the rendered view (Camera3D h_offset/v_offset and a view-axis roll), never the node position, so
## `aim_point()` and `camera_basis()` stay exact. Ignored while shake is off or strength is 0.
func add_camera_shake(amount: float, seconds: float = -1.0) -> void:
	if amount <= 0.0 or _effective_shake_strength() <= 0.0:
		return
	var idle: bool = _trauma <= 0.0001
	_trauma = minf(1.0, _trauma + amount)
	var wanted: float = maxf(trauma_decay_time, seconds) if seconds > 0.0 else trauma_decay_time
	_decay_seconds = wanted if idle else maxf(_decay_seconds, wanted)
	_decay_rate = _trauma / maxf(_decay_seconds, 0.05)
	last_shake = {"source": "request", "amount": amount, "kick": Vector2.ZERO}


## Turn shake on/off at runtime (settings gear / checks).
func set_shake_enabled(value: bool) -> void:
	shake_enabled = value
	if not value:
		_clear_shake()


## Amplitude multiplier at runtime.
func set_shake_scale(value: float) -> void:
	shake_scale = maxf(0.0, value)
	if shake_scale <= 0.0:
		_clear_shake()


## Current shake state for settings UIs, checks and debug overlays.
## `amplitude` / `trauma` are the current trauma (0..1) before strength; kick_x / kick_y the
## directional nudge in metres.
func shake_state() -> Dictionary:
	return {
		"enabled": shake_enabled,
		"scale": shake_scale,
		"strength": _effective_shake_strength(),
		"amplitude": _trauma,
		"trauma": _trauma,
		"kick_x": _kick.x,
		"kick_y": _kick.y,
		"h_offset": camera.h_offset,
		"v_offset": camera.v_offset,
		"roll": camera.rotation.z,
	}


## Follow `node` (its origin is the feet). The target's own collider is excluded from the arm and
## the crosshair ray.
func set_target(node: Node3D) -> void:
	if _target != null and is_instance_valid(_target):
		if _target is CollisionObject3D:
			arm.remove_excluded_object((_target as CollisionObject3D).get_rid())
		_set_target_fade(0.0)
	_target = node
	if _target == null:
		return
	if _target is CollisionObject3D:
		arm.add_excluded_object((_target as CollisionObject3D).get_rid())
	global_position = _target.global_position


func target() -> Node3D:
	return _target


## Turn so the camera looks along `direction` (world space); used to start behind a spawn marker.
func face_direction(direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	yaw_node.rotation.y = atan2(-flat.x, -flat.z)


## Look input in radians: x > 0 turns right, y > 0 looks down.
func apply_look(look: Vector2) -> void:
	yaw_node.rotation.y -= look.x
	pitch_node.rotation.x = clampf(
			pitch_node.rotation.x - look.y, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg)
	)


## Yaw-only basis: -Z is camera forward on the ground plane, +X is camera right.
func camera_basis() -> Basis:
	return Basis(Vector3.UP, yaw_node.global_rotation.y)


## World point under the crosshair (screen centre). The ray starts level with the target so
## objects between the camera and the hero do not catch it.
func aim_point() -> Vector3:
	var origin: Vector3 = camera.global_position
	var direction: Vector3 = -camera.global_basis.z
	var start_t: float = 0.0
	if _target != null and is_instance_valid(_target):
		start_t = maxf(0.0, (_target.global_position - origin).dot(direction))
	var from: Vector3 = origin + direction * start_t
	var to: Vector3 = origin + direction * aim_distance
	var query := PhysicsRayQueryParameters3D.create(from, to, aim_mask)
	if _target is CollisionObject3D:
		query.exclude = [(_target as CollisionObject3D).get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return to
	return hit["position"] as Vector3


## Current fade sent to the target (0 = opaque).
func target_fade() -> float:
	return _fade


func _process(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		_apply_shake(delta)
		return
	var goal: Vector3 = _target.global_position
	var y: float = global_position.y
	if vertical_sharpness <= 0.0 or absf(goal.y - y) > 6.0:
		y = goal.y
	else:
		y = lerpf(y, goal.y, 1.0 - exp(-vertical_sharpness * delta))
	global_position = Vector3(goal.x, y, goal.z)
	var hit_length: float = arm.get_hit_length()
	var fade: float = 0.0
	if fade_start > fade_end:
		fade = clampf((fade_start - hit_length) / (fade_start - fade_end), 0.0, 1.0)
	if not is_equal_approx(fade, _fade):
		_set_target_fade(fade)
	_apply_shake(delta)


## Advance the trauma and the directional nudge on the unscaled clock (slow motion does not stretch
## them) and push the result onto the camera's view offset and roll only.
func _apply_shake(delta: float) -> void:
	var real_delta: float = delta / maxf(Engine.time_scale, 0.1)
	if _trauma > 0.0:
		_trauma = maxf(0.0, _trauma - _decay_rate * real_delta)
		if _trauma <= 0.0:
			_decay_seconds = trauma_decay_time
	_kick = _kick.lerp(Vector2.ZERO, clampf(real_delta * kick_return, 0.0, 1.0))
	if _kick.length_squared() < 1e-10:
		_kick = Vector2.ZERO
	# Wrap the noise clock so the float stays precise over a long session.
	_noise_time = fmod(_noise_time + real_delta * shake_noise_speed, 10000.0)
	var strength: float = _effective_shake_strength()
	if strength <= 0.0 or (_trauma <= 0.0 and _kick == Vector2.ZERO):
		_clear_shake()
		return
	var t2: float = _trauma * _trauma
	camera.h_offset = (_noise(0.37) * t2 * shake_offset_per_unit + _kick.x) * strength
	camera.v_offset = (_noise(57.91) * t2 * shake_offset_per_unit + _kick.y) * strength
	camera.rotation.z = deg_to_rad(_noise(113.53) * t2 * shake_roll_per_unit * strength)


## Smooth noise in about [-1, 1] on one of three decorrelated rows.
func _noise(row: float) -> float:
	if shake_noise == null:
		return 0.0
	return clampf(shake_noise.get_noise_2d(_noise_time, row) * 1.6, -1.0, 1.0)


## Drop the trauma and the nudge and zero the view offset.
func _clear_shake() -> void:
	_trauma = 0.0
	_decay_rate = 0.0
	_decay_seconds = trauma_decay_time
	_kick = Vector2.ZERO
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	camera.rotation.z = 0.0


## Directional nudge: `metres` along `world_dir` projected on the screen (camera right / up). The
## view moves with the push (along the shot, or away from the attacker).
func _add_kick(world_dir: Vector3, metres: float) -> Vector2:
	if metres <= 0.0 or world_dir.length_squared() < 0.000001 or _effective_shake_strength() <= 0.0:
		return Vector2.ZERO
	var local: Vector3 = camera.global_basis.inverse() * world_dir.normalized()
	var push: Vector2 = Vector2(local.x, local.y) * metres
	_kick = (_kick + push).limit_length(max_kick)
	return push


## The followed hero is the player's; hits without an attacker (scripted / demo emits) count as the
## player's too, so only AI teammates' hits are left out.
func _is_player(node: Node) -> bool:
	if node == null:
		return true
	return _target != null and is_instance_valid(_target) and node == _target


## Multiplier from the enabled flag, the scene scale and the saved camera_feedback setting.
func _effective_shake_strength() -> float:
	if not shake_enabled:
		return 0.0
	return maxf(0.0, shake_scale) * _feedback_strength


## Read the shared settings node (group "game_settings", e.g. SquadRoot/GameSettings) once and
## follow later changes. Absent -> full strength, so the camera works without any settings node.
func _read_settings() -> void:
	if not is_inside_tree():
		return
	var node: Node = get_tree().get_first_node_in_group(&"game_settings")
	if node == _settings:
		return
	_settings = node
	_feedback_strength = 1.0
	if _settings != null:
		_feedback_strength = clampf(float(_settings.get(&"camera_strength")), 0.0, 1.0)
		if not _settings.is_connected(&"changed", _on_setting_changed):
			_settings.connect(&"changed", _on_setting_changed)


func _on_setting_changed(key: StringName) -> void:
	if key == &"camera_strength" and _settings != null:
		_feedback_strength = clampf(float(_settings.get(&"camera_strength")), 0.0, 1.0)
		if _effective_shake_strength() <= 0.0:
			_clear_shake()


## Wire the shake sources: CombatEvents (hits, explosions), SquadEvents (player hurt, boss phase
## for the boss-blow tier) and the squad effect module that emits `shake_requested` (colossus fall).
func _connect_feedback() -> void:
	if not is_inside_tree():
		return
	var combat: Node = get_node_or_null(^"/root/CombatEvents")
	if combat != null:
		if combat.has_signal(&"hit_landed") and not combat.is_connected(&"hit_landed", _on_hit_landed):
			combat.connect(&"hit_landed", _on_hit_landed)
		if combat.has_signal(&"explosion") and not combat.is_connected(&"explosion", _on_explosion):
			combat.connect(&"explosion", _on_explosion)
	var squad: Node = get_node_or_null(^"/root/SquadEvents")
	if squad != null:
		if squad.has_signal(&"hero_damaged") and not squad.is_connected(&"hero_damaged", _on_hero_damaged):
			squad.connect(&"hero_damaged", _on_hero_damaged)
		if squad.has_signal(&"boss_phase") and not squad.is_connected(&"boss_phase", _on_boss_phase):
			squad.connect(&"boss_phase", _on_boss_phase)
	var source: Node = _shake_source()
	if source != null and source.has_signal(&"shake_requested") \
			and not source.is_connected(&"shake_requested", _on_shake_requested):
		source.connect(&"shake_requested", _on_shake_requested)


## The module that owns `shake_requested`: the exported path first, then any sibling under
## ../Effects that declares the signal.
func _shake_source() -> Node:
	var direct: Node = get_node_or_null(shake_source_path)
	if direct != null and direct.has_signal(&"shake_requested"):
		return direct
	var effects: Node = get_node_or_null(^"../Effects")
	if effects != null:
		for child: Node in effects.get_children():
			if child.has_signal(&"shake_requested"):
				return child
	return null


## Player hits only: trauma from the hit's feel tier (`feel.shake_*`, live) and a nudge along the
## shot direction projected on the screen.
func _on_hit_landed(info: HitInfo) -> void:
	if info == null or not _is_player(info.attacker):
		return
	var tier: StringName = FeelRules.tier_of(info)
	var amount: float = FeelRules.shake_amount(self, tier)
	if amount <= 0.0:
		return
	add_camera_shake(amount, trauma_decay_time)
	var push: Vector2 = _add_kick(info.direction, amount * shot_kick)
	last_shake = {"source": "hit", "amount": amount, "kick": push, "tier": tier}


## Player hero hurt: trauma by damage share and a nudge away from the damage source.
func _on_hero_damaged(hero: Node3D, amount: float, from_position: Vector3) -> void:
	if hero == null or amount <= 0.0 or _target == null or hero != _target:
		return
	var max_hp: float = 100.0
	if hero.has_method(&"max_health"):
		max_hp = maxf(1.0, float(hero.call(&"max_health")))
	var trauma: float = lerpf(hurt_shake_min, hurt_shake_max, clampf(amount / (max_hp * 0.25), 0.0, 1.0))
	add_camera_shake(trauma, trauma_decay_time)
	var away: Vector3 = hero.global_position - from_position
	away.y = 0.0
	var push: Vector2 = _add_kick(away, trauma * hurt_kick)
	last_shake = {"source": "hurt", "amount": trauma, "kick": push}


## Explosions shake by distance: full `explosion_shake` at the blast edge, 0 at `explosion_falloff`
## metres beyond it (measured from the followed hero, or the camera without one).
func _on_explosion(position: Vector3, radius: float) -> void:
	var center: Vector3 = camera.global_position
	if _target != null and is_instance_valid(_target):
		center = _target.global_position
	var beyond: float = maxf(0.0, center.distance_to(position) - maxf(radius, 0.0))
	var fall: float = clampf(1.0 - beyond / maxf(explosion_falloff, 0.01), 0.0, 1.0)
	if fall <= 0.0:
		return
	add_camera_shake(explosion_shake * fall, trauma_decay_time)
	last_shake = {"source": "explosion", "amount": explosion_shake * fall, "kick": Vector2.ZERO}


func _on_boss_phase(boss: Node3D, _phase: int) -> void:
	FeelRules.mark_boss_blow(boss)


func _on_shake_requested(amount: float, seconds: float) -> void:
	add_camera_shake(amount, seconds)


func _set_target_fade(amount: float) -> void:
	_fade = amount
	if _target != null and is_instance_valid(_target) and _target.has_method(&"set_camera_fade"):
		_target.call(&"set_camera_fade", amount)


func _fit() -> void:
	var base_aspect: float = (
			float(ProjectSettings.get_setting("display/window/size/viewport_width"))
			/ float(ProjectSettings.get_setting("display/window/size/viewport_height"))
	)
	var rect: Vector2 = get_viewport().get_visible_rect().size
	var ratio: float = maxf(base_aspect / maxf(rect.x / maxf(rect.y, 1.0), 0.01), 1.0)
	camera.fov = minf(rad_to_deg(2.0 * atan(tan(deg_to_rad(base_fov) * 0.5) * ratio)), max_fov)

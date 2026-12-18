class_name ShotPunch
extends CanvasLayer
## Shot / hit camera punch (FXT-02). One full-screen pass (shaders/shot_punch.gdshader) driven only
## by CombatEvents through EffectsDirector: weapon_fired (per-weapon radial blur + red/blue split,
## 2-3 frames), player_damaged (stronger blur + 0.15 s lateral split), hit_landed tier >= 4 and
## explosion (distance falloff) as big punches with a one-frame white flash. Everything is
## multiplied by FeedbackDirector.camera_strength (settings "镜头反馈强度"); 0 disables the layer.
## Unscaled clock (delta / time_scale: slow motion does not stretch the punch). Layer 0 = above 3D, below HudLayer.
## The overclock start flash belongs to OverclockScreen (scaled by the same strength); this layer
## does not flash on overclock_started, so the two never stack.

## Per-weapon shot punch: {weapon_id: Vector3(blur 0..1, aberration px, frames)}.
@export var weapon_punch: Dictionary = {
	&"glock17": Vector3(0.35, 3.0, 2.0),
	&"ak74n": Vector3(0.45, 4.0, 2.0),
	&"mp133": Vector3(1.0, 9.0, 3.0),
	&"revolver": Vector3(0.7, 6.0, 3.0),
	&"dbs": Vector3(1.0, 12.0, 4.0),
	&"chaingun": Vector3(0.3, 2.5, 2.0),
	&"plasma": Vector3(0.4, 4.0, 2.0),
	&"rail": Vector3(1.0, 14.0, 4.0),
	&"rocket": Vector3(1.0, 12.0, 4.0),
	&"grenade": Vector3(0.6, 5.0, 3.0),
}
## Used for weapon ids missing from weapon_punch (melee ids listed in no_punch get nothing).
@export var default_punch: Vector3 = Vector3(0.3, 2.5, 2.0)
@export var no_punch: Array[StringName] = [&"axe", &"laser_axe", &"laseraxe", &"chainsaw"]
## Contact pulse on hit_landed below tier 4: {weapon_id: Vector3(blur 0..1, aberration px, seconds)}.
## Automatic fire is left out on purpose; the axe, shotgun and pistol get one short pulse per hit.
@export var contact_punch: Dictionary = {
	&"axe": Vector3(0.32, 2.0, 0.07),
	&"laser_axe": Vector3(0.42, 3.0, 0.08),
	&"mp133": Vector3(0.30, 2.0, 0.06),
	&"glock17": Vector3(0.12, 1.0, 0.04),
	&"revolver": Vector3(0.4, 3.0, 0.07),
	&"dbs": Vector3(0.5, 4.0, 0.08),
	&"rail": Vector3(0.6, 5.0, 0.1),
	&"chainsaw": Vector3(0.18, 1.5, 0.05),
}
## Minimum seconds between two contact pulses of the same weapon (one swing/blast = one pulse).
@export var contact_refractory: float = 0.09
## Automatic fire: each shot within `streak_window` s of the previous one lowers the punch by
## `streak_falloff` (down to `streak_floor` of the first shot), so AK bursts never smear.
@export var streak_window: float = 0.2
@export var streak_falloff: float = 0.12
@export var streak_floor: float = 0.55
## Damage punch: blur and lateral split for `full_damage` damage, held `damage_split_time` s.
@export var full_damage: float = 30.0
@export var damage_blur: float = 0.85
@export var damage_split_px: float = 10.0
@export var damage_split_time: float = 0.15
## While the player still has armour (V2 power armour), hits are absorbed by the plates: the
## damage punch is scaled down so a swarm chewing on armour does not blind the screen. Health
## hits (armour 0, and every hit in the classic chapters, which have no armour) are unchanged.
@export var armored_damage_scale: float = 0.3
## Tier >= 4 hits and explosions: blur, aberration, duration, white flash (one frame-ish).
@export var big_blur: float = 1.0
@export var big_aberration_px: float = 12.0
@export var big_time: float = 0.12
@export var big_flash: float = 0.85
## White flash length in rendered frames ("one frame", per design; 2 survives frame pacing).
@export var flash_frames: int = 2
## Minimum seconds between white flashes (overclock kills are tier 5 one after another).
@export var flash_cooldown: float = 0.35
## Flash during overclock is scaled by this (the overclock layer is already busy).
@export var overclock_flash_scale: float = 0.4
## Explosion punch reaches 0 at radius * explosion_reach from the camera.
@export var explosion_reach: float = 3.0
## Overclock shots add this chapter-colour edge glow.
@export var overclock_edge_glow: float = 0.45
@export var chapter_colors: Array[Color] = [Color("#ff2ad6"), Color("#7dff5a")]

## Last effective global strength (read from FeedbackDirector).
var strength: float = 1.0
## Counters for checks.
var shots_seen: int = 0
var flashes: int = 0

var _director: Node = null
var _feedback: Node = null
var _feedback_lookup_at: int = -100000
var _last_ms: int = 0
var _clock: float = 0.0
var _last_shot_at: float = -10.0
var _streak: int = 0
var _last_flash_at: float = -10.0
var _last_contact_at: Dictionary = {}
var _flash_frames_left: int = 0
var _flash_value: float = 0.0
# Active pulses: [start, duration, blur, aberration, lateral, flash, glow]
var _shot: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])
var _hit: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])
var _contact: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])
var _big: PackedFloat32Array = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])

@onready var _rect: ColorRect = $Effect
@onready var _mat: ShaderMaterial = _rect.material as ShaderMaterial


func _ready() -> void:
	_rect.visible = false
	_last_ms = Time.get_ticks_msec()
	add_to_group(&"effects_module")
	# FXT-04: read-only white-flash state for the gore stars (peak budget).
	add_to_group(&"screen_flash")
	var dir_script: Script = load("res://effects/effects_director.gd") as Script
	var director: Node = dir_script.call(&"find", self) if dir_script != null else null
	if director != null:
		effects_director_ready(director)
	else:
		var bus: Node = get_node_or_null(^"/root/CombatEvents")
		if bus != null:
			for pair: Array in _bindings():
				bus.connect(pair[0], pair[1])


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.call(&"unregister_owner", self)


func _bindings() -> Array:
	return [[&"weapon_fired", _on_weapon_fired], [&"player_damaged", _on_player_damaged],
		[&"hit_landed", _on_hit_landed], [&"explosion", _on_explosion],
		[&"overclock_started", _on_overclock_started]]


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	for pair: Array in _bindings():
		if bus != null and bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])
		# Hit and explosion punches run before GoreFX's star (order 0), so the star sees the
		# flash that starts on the same event and dims itself instead of stacking peaks.
		director.call(&"register_handler", pair[0], pair[1], -10 if _flash_first(pair[0]) else 0)
	director.connect(&"cleared", reset)


static func _flash_first(event: StringName) -> bool:
	return event == &"hit_landed" or event == &"explosion"


# ---------------------------------------------------------------- events

func _on_weapon_fired(weapon_id: StringName, _muzzle: Transform3D) -> void:
	if no_punch.has(weapon_id):
		return
	shots_seen += 1
	var p: Vector3 = weapon_punch.get(weapon_id, default_punch)
	if _clock - _last_shot_at < streak_window:
		_streak += 1
	else:
		_streak = 0
	_last_shot_at = _clock
	var k: float = maxf(streak_floor, 1.0 - streak_falloff * float(_streak))
	var glow: float = overclock_edge_glow if _overclock() else 0.0
	_start(_shot, p.z / 60.0, p.x * k, p.y * k, 0.0, 0.0, glow)


func _on_player_damaged(amount: float, from_direction: Vector3, _source_id: StringName) -> void:
	var k: float = clampf(0.35 + 0.65 * amount / maxf(full_damage, 1.0), 0.0, 1.0)
	var player := get_tree().get_first_node_in_group(&"player")
	if player != null and float(player.get(&"armor") if &"armor" in player else 0.0) > 0.0:
		k *= armored_damage_scale
	var side: float = 1.0
	var cam: Camera3D = _camera()
	if cam != null and from_direction.length_squared() > 1e-4:
		side = signf(cam.global_basis.x.dot(from_direction)) if absf(cam.global_basis.x.dot(from_direction)) > 0.05 else 1.0
	_start(_hit, damage_split_time, damage_blur * k, big_aberration_px * 0.5 * k, damage_split_px * k * side, 0.0, 0.0)


func _on_hit_landed(info: Object) -> void:
	if info == null:
		return
	if int(info.get(&"tier")) >= 4:
		_big_punch(1.0)
		return
	var weapon := StringName(info.get(&"weapon_id"))
	var p: Variant = contact_punch.get(weapon)
	if p == null:
		return
	var last: float = float(_last_contact_at.get(weapon, -1000.0))
	if _clock - last < contact_refractory:
		return
	_last_contact_at[weapon] = _clock
	var pulse: Vector3 = p as Vector3
	_start(_contact, pulse.z, pulse.x, pulse.y, 0.0, 0.0, 0.0)


func _on_explosion(position: Vector3, radius: float) -> void:
	var cam: Camera3D = _camera()
	var k: float = 1.0
	if cam != null:
		var reach: float = maxf(radius * explosion_reach, 0.5)
		k = clampf(1.0 - cam.global_position.distance_to(position) / reach, 0.0, 1.0)
	if k > 0.02:
		_big_punch(k)


## OverclockScreen owns the overclock start flash; suppress our flash right after it.
func _on_overclock_started() -> void:
	_last_flash_at = _clock


func _big_punch(k: float) -> void:
	var f: float = 0.0
	if _clock - _last_flash_at >= flash_cooldown:
		f = big_flash * k * (overclock_flash_scale if _overclock() else 1.0)
		if f > 0.0:
			_last_flash_at = _clock
			flashes += 1
			_flash_value = f
			_flash_frames_left = flash_frames
	_start(_big, big_time, big_blur * k, big_aberration_px * k, 0.0, f, 0.0)


## 0..1 white-flash strength running right now (FXT-04 peak budget for other effect layers).
func flash_level() -> float:
	if _flash_frames_left <= 0:
		return 0.0
	return clampf(_flash_value * strength, 0.0, 1.0)


## Immediate stop (level restart).
func reset() -> void:
	for p: PackedFloat32Array in [_shot, _hit, _contact, _big]:
		p[1] = 0.0
	_flash_frames_left = 0
	_last_contact_at.clear()
	_rect.visible = false


# ---------------------------------------------------------------- update

func _start(p: PackedFloat32Array, duration: float, b: float, ab: float, lat: float, fl: float, glow: float) -> void:
	_refresh_strength()
	if strength <= 0.0:
		return
	# A new pulse replaces a weaker running one of the same kind (no stacking).
	var remaining: float = _value(p, 1.0)
	if remaining > 0.0 and p[2] * remaining > b:
		return
	p[0] = _clock
	p[1] = maxf(duration, 0.001)
	p[2] = b
	p[3] = ab
	p[4] = lat
	p[5] = fl
	p[6] = glow
	_rect.visible = true
	_apply()


## Envelope 1 -> 0 over the pulse (holds the peak for the first frame).
func _value(p: PackedFloat32Array, _unused: float = 1.0) -> float:
	if p[1] <= 0.0:
		return 0.0
	var t: float = (_clock - p[0]) / p[1]
	if t >= 1.0:
		return 0.0
	return 1.0 - t * t


func _process(_delta: float) -> void:
	# Unscaled frame time: slow motion / hit-stop do not stretch the punch.
	var dt: float = minf(_delta / maxf(Engine.time_scale, 0.01), 0.1)
	if get_tree().paused:
		return
	_clock += dt
	if _rect.visible:
		_apply()
		if _flash_frames_left > 0:
			_flash_frames_left -= 1


func _apply() -> void:
	var b: float = 0.0
	var ab: float = 0.0
	var lat: float = 0.0
	var fl: float = 0.0
	var glow: float = 0.0
	for p: PackedFloat32Array in [_shot, _hit, _contact, _big]:
		var v: float = _value(p, 1.0)
		if v <= 0.0:
			continue
		b = maxf(b, p[2] * v)
		ab = maxf(ab, p[3] * v)
		if absf(p[4]) > absf(lat):
			lat = p[4] * (1.0 if v > 0.0 else 0.0)
		glow = maxf(glow, p[6] * v)
	if _flash_frames_left > 0:
		fl = _flash_value
	if is_instance_valid(_feedback) and _feedback.get(&"field_mode") == true:
		# Local contacts, detached fragments and hand follow-through carry the hit.
		# Keep moving targets sharp across the whole screen, including peripheral vision.
		b = 0.0
		ab = 0.0
		lat = 0.0
		fl = 0.0
		glow *= _feedback.get_parent().settings.flash_strength
	if b <= 0.001 and ab <= 0.01 and absf(lat) <= 0.01 and fl <= 0.001 and glow <= 0.001:
		_rect.visible = false
		return
	var s: float = strength
	_mat.set_shader_parameter(&"blur", clampf(b * s, 0.0, 1.0))
	_mat.set_shader_parameter(&"aberration_px", ab * s)
	_mat.set_shader_parameter(&"lateral_px", lat * s)
	_mat.set_shader_parameter(&"flash", clampf(fl * s, 0.0, 1.0))
	_mat.set_shader_parameter(&"edge_glow", glow * s)
	if glow > 0.0:
		var ch: int = int(_director.get(&"chapter")) if _director != null else 1
		_mat.set_shader_parameter(&"edge_color", chapter_colors[clampi(ch - 1, 0, chapter_colors.size() - 1)])


func _overclock() -> bool:
	return _director != null and bool(_director.get(&"overclock_active"))


func _camera() -> Camera3D:
	if _director != null and _director.has_method(&"get_camera"):
		return _director.call(&"get_camera") as Camera3D
	return get_viewport().get_camera_3d()


func _refresh_strength() -> void:
	if _feedback == null or not is_instance_valid(_feedback):
		_feedback = null
		var now: int = Time.get_ticks_msec()
		if now - _feedback_lookup_at > 1000:
			_feedback_lookup_at = now
			_feedback = _find_feedback()
	if _feedback == null:
		strength = 1.0
		return
	var v: Variant = _feedback.get(&"camera_strength")
	strength = clampf(float(v), 0.0, 1.0) if v != null else 1.0


## FeedbackDirector (group "feedback_director", or a node named FeedbackDirector under the current
## scene / GameRoot); null when none exists, which means strength 1.
func _find_feedback() -> Node:
	var tree: SceneTree = get_tree()
	var fd: Node = tree.get_first_node_in_group(&"feedback_director")
	if fd == null and tree.current_scene != null:
		fd = tree.current_scene.get_node_or_null(^"FeedbackDirector")
	if fd == null:
		fd = tree.root.get_node_or_null(^"GameRoot/FeedbackDirector")
	if fd == null:
		fd = tree.root.find_child("FeedbackDirector", true, false)
	return fd

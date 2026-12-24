extends Node3D
## First-person hands and held weapon (presentation only). Parented to the camera; mirrors the
## weapon system's state through play_* calls and never changes gameplay state.
## View-model materials use z-clip scaling so the hands never sink into walls.

## A camera handoff also ends the rig's residual impulses. The underlying
## weapon timers stay with their owner, including an unfinished reload.
signal motion_reset

## Z-clip scale for hand and weapon materials (BaseMaterial3D.use_z_clip_scale).
@export var z_clip_scale: float = 0.6
## Sway: how much the hands lag behind fast turns (radians per radian of look).
@export var sway_amount: float = 0.06
@export var sway_return: float = 10.0
@export var bob_amount: float = 0.012
## D54-FEEL (委托 B §二, 01:24): melee weapons rest low and to the right so the crosshair keeps a
## clear window for the nearest enemy's head and shoulders (camera-space metres / degrees,
## +X rotation lifts the tip). Idle, draw and post-swing recovery all settle into this pose; the
## swing itself blends it out and may cross the centre. The weapon scale is unchanged.
@export var melee_rest_position: Vector3 = Vector3(0.10, -0.09, 0.02)
@export var melee_rest_rotation_degrees: Vector3 = Vector3(-12.0, -6.0, -34.0)
## Exit arc after the strike: the weapon dips low/outward on its way back to rest instead of
## retracing the wind-up path (metres at the middle of the exit).
@export var melee_exit_dip: Vector3 = Vector3(0.05, -0.06, 0.0)
## In field chapters, keep the incoming silhouette in the lower
## corner. Start a blade handoff partway between the two rest poses.
@export_range(0.0, 1.0) var field_draw_depth: float = 0.21
@export_range(0.0, 1.0) var field_draw_grip: float = 0.35
## Clear the area immediately below the reticle at hip level. Running
## and the scope already have their own hand positions.
@export_range(0.0, 4.0, 0.1) var field_hip_lower_degrees: float = 2.7
## D54-FEEL: lateral sway and roll of the walk bob (gun side-to-side) scale; 1 = legacy amount.
@export var bob_lateral_scale: float = 0.45
## D54-FEEL recoil rhythm. Automatic weapons: short, stiff gun kick that settles between shots
## (a small continuous cycle) with a light muzzle lift. Heavy single shots (vm_kick_back at least
## heavy_kick_back_min): a bigger single push back and a slower, bounce-free return.
@export var auto_gun_stiffness: float = 500.0
@export var auto_gun_pitch_scale: float = 0.6
@export var auto_gun_rot_factor: float = 0.35
## Share of an automatic shot's kick applied as an instant offset (the rest as spring velocity),
## so the short kick shows on the very next frame instead of being damped away first.
@export var auto_gun_snap: float = 0.6
@export var heavy_kick_back_min: float = 0.08
@export var heavy_back_scale: float = 1.25
@export var heavy_return_scale: float = 0.7
## Field hands ride the same stroke as the gauntlet rig. Leave room for
## the articulated wrist and elbow to finish the compression.
@export_range(0.5, 2.5, 0.05) var field_auto_return: float = 1.55
@export_range(0.5, 2.5, 0.05) var field_single_return: float = 1.95
## D54-FEEL wall retract: a ray from the camera along the view checks the space in front of the
## gun; closer than wall_reach the weapon slides back, drops and tips down (presentation only; the
## shot ray still starts at the camera and is blocked by the wall as before).
@export var wall_reach: float = 0.85
@export var wall_retract_position: Vector3 = Vector3(0.02, -0.10, 0.22)
@export var wall_retract_rotation_degrees: Vector3 = Vector3(-28.0, 6.0, -6.0)
## 0..1 how far the weapon is pulled in by a wall this frame (read by checks).
var wall_retract: float = 0.0

## Z-clip copies shared per source material. Keeping them cached means freeing a view-model
## instance never releases a material the renderer still has queued for an update.
static var _material_cache: Dictionary = {}

var hands: Node3D
var weapon_model: Node3D
var _iron_sight: Node3D
var _shown: Resource
var anim: AnimationPlayer
var _sway: Vector2 = Vector2.ZERO
var _bob_t: float = 0.0
## Damped spring offsets for gun recoil (position in metres, rotation in radians).
var _kick_pos: Vector3 = Vector3.ZERO
var _kick_vel: Vector3 = Vector3.ZERO
var _kick_rot: Vector2 = Vector2.ZERO
var _kick_rot_vel: Vector2 = Vector2.ZERO
var _kick_stiffness: float = 220.0
var _kick_damping: float = 20.0
var _kick_rot_factor: float = 0.12
var _field_return_rate: float = 0.0
var _field_first: bool = false
var _field_carry: float = 0.0
var _prior_rate: float = 1.0
## Kick (boot) shove progress, -1 = idle.
var _boot_t: float = -1.0
var _boot_len: float = 1.0
## Landing dip (short downward shove after a hard landing).
var _land_t: float = -1.0
var _land_len: float = 0.2
var _land_amp: float = 0.0
var _slide: Node3D
var _slide_rest: Vector3
var _slide_travel: float = 0.045
var _slide_t: float = 1.0
var _pump: Node3D
var _pump_rest: Vector3
var _pump_t: float = -1.0
var _pump_len: float = 0.32
var _pump_travel: float = 0.09
var _reload_t: float = -1.0
var _reload_len: float = 1.0
var _reload_empty: bool = false
var _mag: Node3D
var _mag_rest: Vector3
## Melee energy calibration pose (-1 = idle) and its step pulse.
var _calibrate_t: float = -1.0
var _calibrate_len: float = 0.6
var _calibrate_laser: bool = false
var _calibrate_pulse: float = 0.0
var _jump_t: float = -1.0
var _jump_len: float = 0.34
var _interact_t: float = -1.0
var _interact_len: float = 0.38
# V2 defence: the V2-ARMS first-person rig has no guard/parry clip, so it reuses its authored
# `idle_axe` (a held two-handed guard) and `swing_axe` (the parry/impact swing). Classic
# hand rigs keep the procedural offsets below. No keyframes are authored here.
const GUARD_CLIP: StringName = &"idle_axe"
const PARRY_CLIP: StringName = &"swing_axe"
var _guard: bool = false
var _guard_blend: float = 0.0
var _guard_clip: bool = false
var _parry_clip: bool = false
var _impact_t: float = -1.0
var _impact_amp: float = 0.0
var _dodge_t: float = -1.0
var _dodge_len: float = 0.32
var _dodge_side: float = 0.0
var _glory_t: float = -1.0
var _glory_len: float = 0.8
var _was_on_floor: bool = true
var _sprint_blend: float = 0.0
## D-29 animated parts: chaingun barrels (spin), chainsaw chain (cut), revolver / grenade drum.
var _barrels: Node3D
var _chain: Node3D
var _drum: Node3D
var _spin: float = 0.0
var _spin_angle: float = 0.0
var _cutting: bool = false
var _saw_shake: float = 0.0
var _saw_bite: float = 0.0
var _drum_target: float = 0.0
var _drum_angle: float = 0.0
## Heat glow (0..1) on parts named HeatStrip / Core / GlowSpine: rises with firing, cools down.
var _heat: float = 0.0
var _heat_parts: Array[MeshInstance3D] = []
var _fitted_pose: Callable
## Draw animation: -1 = idle, else seconds since the new weapon started rising into view.
var _raise_t: float = -1.0
var _raise_len: float = 0.3
var _raise_weight: float = 1.0
## D-41: procedural first-person arm swing when the hand rig has no melee clip (V2-ARMS), plus
## the sprint / idle holds. These move only the hands node (presentation), never gameplay state.
var _swing_t: float = -1.0
var _swing_len: float = 0.42
## Melee rest blend 0..1 and the rig-independent swing clock that fades it out (D54-FEEL).
var _melee_rest: float = 0.0
var _rest_swing_t: float = -1.0
var _rest_swing_len: float = 0.42
var _hands_rest_pos: Vector3 = Vector3.ZERO
var _hands_rest_rot: Vector3 = Vector3.ZERO
var _idle_t: float = 0.0
## D-41: only the static V2-ARMS rig gets the procedural root pose. Classic HAND-ROOT rigs keep
## their AnimationPlayer-authored root transform untouched (their idle/swing clips own it).
var _procedural_arms: bool = false
## D44-HEAVY: WPN-SQ-MINIGUN is a squad world prop whose origin sits at the rear grip and whose
## barrels point along local -Z, but it has no Grip node. The D43 level-side fit flipped it 180°
## (muzzle toward the camera) at a scale where it filled the lower-right. This per-weapon fit runs
## after every other pose so the level-side fit can never win; the same `d43_heavy_fit` meta is
## kept so the old gate stops touching the model.
const HEAVY_ID: StringName = &"heavy_minigun"
const HEAVY_MODEL_HINT := "WPN-SQ-MINIGUN"
@export var heavy_view_position: Vector3 = Vector3(0.16, -0.10, -0.30)
@export var heavy_view_rotation_degrees: Vector3 = Vector3(1.5, -8.0, 0.0)
@export var heavy_view_scale: float = 0.95


func _ready() -> void:
	CombatEvents.door_opened.connect(_on_interaction)
	CombatEvents.pickup_collected.connect(_on_pickup)


func set_hands(scene: PackedScene) -> void:
	if hands != null:
		hands.queue_free()
	hands = scene.instantiate() as Node3D
	add_child(hands)
	_hands_rest_pos = hands.position
	_hands_rest_rot = hands.rotation
	_procedural_arms = scene.resource_path.contains("V2-ARMS")
	anim = hands.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_apply_view_materials(hands)
	# Real power-armour arms (V2-ARMS) carry their own materials; only the stand-in gloves get
	# the gunmetal tint.
	if armor_look and not scene.resource_path.contains("V2-ARMS"):
		_tint_tree(hands, armor_hand_tint, true)


## V2 power armour look (docs/design_v2.md §5, target B): hands become gunmetal gauntlets and each
## weapon gets its armour tint (bolter gunmetal, chainsword crimson). Presentation only; classic
## chapters keep the protagonist's own hands and weapon materials.
var armor_look: bool = false
@export var armor_hand_tint: Color = Color(0.42, 0.43, 0.47)
@export var armor_weapon_tints: Dictionary = {
	&"bolter": Color(0.5, 0.5, 0.54),
	&"chainsword": Color(0.85, 0.32, 0.28),
}
var _tint_cache: Dictionary = {}


func set_armor_look(enabled: bool) -> void:
	if armor_look == enabled:
		return
	armor_look = enabled
	# The camera's ViewFill / ViewRim lights are tuned for the cyan/pink protagonist hands; the
	# armour look uses a neutral fill and a warm candle rim (target B lighting).
	var cam := get_parent()
	var fill := cam.get_node_or_null("ViewFill") as OmniLight3D if cam != null else null
	var rim := cam.get_node_or_null("ViewRim") as OmniLight3D if cam != null else null
	if fill != null:
		if not fill.has_meta(&"classic_color"):
			fill.set_meta(&"classic_color", fill.light_color)
		fill.light_color = Color(0.85, 0.9, 1.0) if enabled else fill.get_meta(&"classic_color")
	if rim != null:
		if not rim.has_meta(&"classic_color"):
			rim.set_meta(&"classic_color", rim.light_color)
		rim.light_color = Color(1.0, 0.55, 0.3) if enabled else rim.get_meta(&"classic_color")
	if hands != null:
		if enabled and not hands.scene_file_path.contains("V2-ARMS"):
			_tint_tree(hands, armor_hand_tint, true)
		else:
			_clear_tint(hands)
	if weapon_model != null and is_instance_valid(weapon_model) and _shown != null:
		if enabled and armor_weapon_tints.has(_shown.get("id")):
			_tint_tree(weapon_model, armor_weapon_tints[_shown.get("id")])
		else:
			_clear_tint(weapon_model)


## Per-surface tinted copies of the active materials (texture detail kept), cached per source.
func _tint_tree(node: Node, tint: Color, strip_texture: bool = false) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for mesh_instance in node.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_instance as MeshInstance3D
		if mi.mesh == null:
			continue
		if not mi.has_meta(&"armor_tint_base"):
			var bases: Array = []
			for surface in mi.mesh.get_surface_count():
				bases.append(mi.get_surface_override_material(surface))
			mi.set_meta(&"armor_tint_base", bases)
		for surface in mi.mesh.get_surface_count():
			var source := mi.get_active_material(surface)
			var bases: Array = mi.get_meta(&"armor_tint_base")
			if surface < bases.size() and bases[surface] != null:
				source = bases[surface]
			if not source is BaseMaterial3D:
				continue
			var key := "%d|%s|%s" % [source.get_instance_id(), tint.to_html(), strip_texture]
			var copy: BaseMaterial3D = _tint_cache.get(key)
			if copy == null:
				copy = (source as BaseMaterial3D).duplicate() as BaseMaterial3D
				if strip_texture:
					copy.albedo_texture = null
					copy.albedo_color = tint
				else:
					copy.albedo_color = (source as BaseMaterial3D).albedo_color * tint
				copy.metallic = maxf(copy.metallic, 0.55)
				copy.roughness = minf(copy.roughness, 0.5)
				copy.emission_enabled = false
				_tint_cache[key] = copy
			mi.set_surface_override_material(surface, copy)


func _clear_tint(node: Node) -> void:
	for mesh_instance in node.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_instance as MeshInstance3D
		if not mi.has_meta(&"armor_tint_base") or mi.mesh == null:
			continue
		var bases: Array = mi.get_meta(&"armor_tint_base")
		for surface in mini(bases.size(), mi.mesh.get_surface_count()):
			mi.set_surface_override_material(surface, bases[surface])
		mi.remove_meta(&"armor_tint_base")


## Show a weapon in the right-hand grip; `idle_clip` is the hand pose for it.
func show_weapon(data: Resource) -> void:
	if data != _shown and _shown != null:
		if _field_return_rate > 0.0:
			_release_stroke()
		# Doom-style draw: the new gun rises from below the frame; heavier guns settle slower.
		_raise_t = 0.0
		_raise_len = clampf(0.18 + float(data.get("vm_kick_back")) * 1.6, 0.2, 0.42)
		_raise_weight = clampf(float(data.get("vm_kick_pitch_degrees")) / 8.0, 0.5, 1.8)
	if data == _shown and is_instance_valid(weapon_model) and hands != null and hands.is_ancestor_of(weapon_model):
		_reload_t = -1.0
		_sample_fittings()
		_play(StringName(data.get("idle_clip")), true)
		return
	if weapon_model != null:
		weapon_model.queue_free()
		weapon_model = null
	_iron_sight = null
	_shown = null
	_fitted_pose = Callable()
	_slide = null
	_pump = null
	_mag = null
	_barrels = null
	_chain = null
	_drum = null
	_spin = 0.0
	_cutting = false
	_reload_t = -1.0
	if hands == null:
		return
	var grip := hands.find_child("GripR", true, false) as Node3D
	var model_scene: PackedScene = data.get("model_scene")
	if grip != null and model_scene != null:
		var fitter := grip.get_node_or_null(^"Engraver")
		if fitter != null and fitter.has_method(&"fitted_model"):
			model_scene = fitter.call(&"fitted_model", data.get("id"), model_scene)
		weapon_model = model_scene.instantiate() as Node3D
		grip.add_child(weapon_model)
		if not data.get(&"sniper_scope"):
			_iron_sight = weapon_model.get_node_or_null(^"SightMount") as Node3D
		if weapon_model.has_method(&"sample_fittings"):
			_fitted_pose = Callable(weapon_model, &"sample_fittings")
		var weapon_grip := weapon_model.get_node_or_null("Grip") as Node3D
		weapon_model.transform = weapon_grip.transform.affine_inverse() if weapon_grip else Transform3D.IDENTITY
		_apply_view_materials(weapon_model)
		_slide = weapon_model.find_child("Slide", true, false) as Node3D
		if _slide == null:
			_slide = weapon_model.find_child("ChargingHandle", true, false) as Node3D
		if _slide != null:
			_slide_rest = _slide.position
		_slide_travel = float(data.get("vm_slide_travel"))
		_mag = weapon_model.find_child("Magazine", true, false) as Node3D
		if _mag != null:
			_mag_rest = _mag.position
		_pump = weapon_model.find_child("Pump", true, false) as Node3D
		if _pump != null:
			_pump_rest = _pump.position
		_pump_travel = float(data.get("vm_pump_travel"))
		_barrels = weapon_model.find_child("Barrels", true, false) as Node3D
		_chain = weapon_model.find_child("Chain", true, false) as Node3D
		_drum = weapon_model.find_child("Cylinder", true, false) as Node3D
		_drum_angle = 0.0
		_drum_target = 0.0
		_heat = 0.0
		_heat_parts.clear()
		for part_name in ["HeatStrip", "Core", "GlowSpine"]:
			var found := weapon_model.find_child(part_name, true, false) as MeshInstance3D
			if found != null:
				# Own copy: the z-clip cache above is shared between guns, the glow must not be.
				var source := found.get_active_material(0)
				if source is BaseMaterial3D:
					var own := (source as BaseMaterial3D).duplicate() as BaseMaterial3D
					found.set_surface_override_material(0, own)
				_heat_parts.append(found)
		_shown = data
		if armor_look and armor_weapon_tints.has(data.get("id")):
			_tint_tree(weapon_model, armor_weapon_tints[data.get("id")])
	_play(StringName(data.get("idle_clip")), true)
	# Keep the held guard pose across a weapon swap.
	if _guard and _procedural_arms and anim != null and anim.has_animation(GUARD_CLIP):
		_guard_clip = true
		anim.play(GUARD_CLIP, 0.12)
	# D44-HEAVY: fit immediately on draw/raise instead of waiting for the next process tick.
	_apply_weapon_fit()


func muzzle_transform() -> Transform3D:
	if weapon_model != null:
		var muzzle := weapon_model.get_node_or_null("Muzzle") as Node3D
		if muzzle != null:
			# The camera squeezes this node's x/y to hold the on-screen size at any world FOV
			# (fps_camera._fit_view_model); shots and effects get an orthonormal basis.
			var t := muzzle.global_transform
			t.basis = t.basis.orthonormalized()
			return t
	return global_transform


## Gun recoil: the slide/charging handle travels back; the gun spring is driven by add_recoil().
func play_fire(data: Resource = null) -> void:
	if data != null:
		_slide_travel = float(data.get("vm_slide_travel"))
	_slide_t = 0.0
	_heat = minf(1.0, _heat + 0.18)
	if _drum != null:
		_drum_target += TAU / 6.0


## Chaingun barrel spin 0..1 (set by the weapon system every physics tick).
func set_spin(value: float) -> void:
	_spin = clampf(value, 0.0, 1.0)


## Chainsaw: the chain runs and the whole saw vibrates while cutting.
func set_cutting(active: bool) -> void:
	_cutting = active
	if not active:
		_saw_shake = 0.0


## Chainsaw bite: a short, hard shudder when the teeth hit flesh.
func saw_bite() -> void:
	_saw_bite = 1.0
	_kick_vel += Vector3(0.0, 0.0, 0.05)
	_kick_rot_vel += Vector2(0.0, -0.6)


## Damped gun kick per shot (research.md §2.6). `kick` is degrees (x horizontal, y vertical).
func add_recoil(kick: Vector2, data: Resource = null) -> void:
	if data != null:
		_kick_stiffness = maxf(float(data.get("vm_spring_stiffness")), 1.0)
		_kick_damping = maxf(float(data.get("vm_spring_damping")), 0.5)
		_kick_rot_factor = 0.12
		var back := float(data.get("vm_kick_back"))
		var pitch_scale := 1.0
		if bool(data.get("automatic")):
			_kick_stiffness = maxf(_kick_stiffness, auto_gun_stiffness)
			_kick_damping = 1.8 * sqrt(_kick_stiffness)
			_kick_rot_factor = auto_gun_rot_factor
			pitch_scale = auto_gun_pitch_scale
		elif back >= heavy_kick_back_min:
			back *= heavy_back_scale
			_kick_stiffness *= heavy_return_scale
			_kick_damping = 2.0 * sqrt(_kick_stiffness)
		var rot_add := Vector2(
			deg_to_rad(kick.x) * float(data.get("vm_kick_yaw_degrees")) / maxf(float(data.get("recoil_horizontal")), 0.01),
			-deg_to_rad(kick.y) * float(data.get("vm_kick_pitch_degrees")) / maxf(float(data.get("recoil_vertical")), 0.01) * pitch_scale)
		var player: Node = get_node_or_null("../../..")
		if player != null and player.get(&"field_mode") == true:
			_load_stroke(back, rot_add, bool(data.get("automatic")))
			return
		var push := Vector3(rot_add.x, 0.0, back * 10.0)
		if bool(data.get("automatic")):
			# Snap part of the kick in at once: offset = velocity / omega keeps the same energy.
			_kick_pos += push * auto_gun_snap / maxf(sqrt(_kick_stiffness), 1.0)
			push *= 1.0 - auto_gun_snap
		_kick_vel += push
		_kick_rot_vel += rot_add * 4.0
	else:
		_kick_vel += Vector3(0.0, 0.0, 0.02)


func _load_stroke(back: float, tilt: Vector2, automatic: bool) -> void:
	# Establish the first visible pose immediately. A held burst keeps a
	# fraction of its displacement but does not stack spring velocities.
	var base: float = sqrt(_kick_stiffness)
	var snap: float = clampf(auto_gun_snap, 0.0, 1.0) if automatic else 0.08
	var drive: float = clampf(back, 0.0, 0.14)
	var seat: float = drive * snap * (8.2 / base if automatic else 1.0)
	var carry: float = 0.4 if automatic else 0.12
	_kick_pos = Vector3(0.0, 0.0, minf(seat + _kick_pos.z * carry, 0.032))
	_kick_vel = Vector3(0.0, 0.0, drive * (10.0 * (1.0 - snap) if automatic else 11.8))
	var twist: Vector2 = tilt.limit_length(deg_to_rad(12.0))
	_kick_rot = _kick_rot * carry + twist * 0.015
	_kick_rot_vel = twist * (7.2 if automatic else 5.5)
	_field_return_rate = maxf(17.5, base * (field_auto_return if automatic else field_single_return))
	_field_first = true
	_field_carry = 0.0


func _advance_stroke(seconds: float) -> float:
	# Keep the opening stroke through a hitch, then pay back the elapsed
	# time on the next frame. Repeated low frame rates cannot slow the tail.
	var step: float = seconds + _field_carry
	_field_carry = maxf(step - 0.05, 0.0) if _field_first else 0.0
	step -= _field_carry
	_field_first = false
	# Two closed-form critically damped springs. The pitch settles a little
	# later than the depth, so the whole assembly avoids a rigid slide.
	var rate: float = _field_return_rate
	var decay: float = exp(-rate * step)
	var travel: Vector3 = (_kick_vel + rate * _kick_pos) * step
	_kick_pos = (_kick_pos + travel) * decay
	_kick_vel = (_kick_vel - rate * travel) * decay
	rate *= 0.8
	decay = exp(-rate * step)
	var turn: Vector2 = (_kick_rot_vel + rate * _kick_rot) * step
	_kick_rot = (_kick_rot + turn) * decay
	_kick_rot_vel = (_kick_rot_vel - rate * turn) * decay
	if _kick_pos.z < 0.00005 and _kick_rot.length_squared() < 0.00000004 and _kick_vel.z <= 0.0:
		_release_stroke()
	return step


func _release_stroke() -> void:
	_kick_pos = Vector3.ZERO
	_kick_vel = Vector3.ZERO
	_kick_rot = Vector2.ZERO
	_kick_rot_vel = Vector2.ZERO
	_field_return_rate = 0.0
	_field_first = false
	_field_carry = 0.0
	_slide_t = 1.0
	if is_instance_valid(_slide):
		_slide.position = _slide_rest


## A film owns the camera. Keep gameplay and its reload or swing clock
## intact while discarding the outgoing view's transient motion.
func clear_field_motion() -> void:
	_release_stroke()
	motion_reset.emit()
	_prior_rate = Engine.time_scale
	_sway = Vector2.ZERO
	_land_t = -1.0
	_jump_t = -1.0
	_sprint_blend = 0.0
	_bob_t = 0.0
	position = Vector3.ZERO
	rotation = Vector3.ZERO


func play_swing(clip: StringName, length: float, data: Resource = null) -> void:
	_rest_swing_t = 0.0
	_rest_swing_len = maxf(float(data.get("swing_time")) if data != null and float(data.get("swing_time")) > 0.0 else length, 0.1)
	# D-41: the V2-ARMS GLB ships generic animation clips that do not read as a chainsword arc, and
	# its rig has no authored melee clip for our weapon. Always drive V2-ARMS procedurally; classic
	# HAND-ROOT rigs keep their AnimationPlayer clips.
	if _procedural_arms or anim == null or not anim.has_animation(clip):
		_swing_t = 0.0
		_swing_len = maxf(length, 0.1)
		if data != null and float(data.get("swing_time")) > 0.0:
			_swing_len = maxf(float(data.get("swing_time")), 0.1)
		return
	anim.stop()
	anim.play(clip, 0.05, anim.get_animation(clip).length / maxf(length, 0.05))


## Pump action: the fore-end strokes back and forward while the gun dips.
func play_pump(length: float) -> void:
	_pump_t = 0.0
	_pump_len = maxf(length, 0.1)


func stop_pump() -> void:
	_pump_t = -1.0
	if _pump != null:
		_pump.position = _pump_rest


## Kick: the hands and gun shove forward for a moment.
func play_kick(length: float) -> void:
	_boot_t = 0.0
	_boot_len = maxf(length, 0.1)


## V2 block: hold the authored V2-ARMS guard clip while Q is held. Classic hand rigs keep the
## procedural guard offset.
func set_guard(active: bool) -> void:
	_guard = active
	if not _procedural_arms or anim == null:
		return
	if active:
		if anim.has_animation(GUARD_CLIP):
			_guard_clip = true
			_parry_clip = false
			anim.stop()
			anim.play(GUARD_CLIP, 0.12)
	elif _guard_clip:
		_guard_clip = false
		_parry_clip = false
		if _shown != null:
			_play(StringName(_shown.get("idle_clip")), false)


## V2 block/parry impact: V2-ARMS plays its authored parry swing, then returns to the held guard.
func play_block_impact(parry: bool) -> void:
	if _procedural_arms and anim != null and anim.has_animation(PARRY_CLIP):
		_impact_t = -1.0
		_parry_clip = true
		anim.stop()
		anim.play(PARRY_CLIP, 0.03)
		return
	_impact_t = 0.0
	_impact_amp = 1.0 if parry else 0.55


## V2 dodge: the hands dip and lean toward the dodge side for the dodge length.
func play_dodge(length: float, side: float) -> void:
	_dodge_t = 0.0
	_dodge_len = maxf(length, 0.1)
	_dodge_side = clampf(side, -1.0, 1.0)


## V2 glory kill: the chainsword rises over the shoulder and chops down through the target.
func play_glory(length: float) -> void:
	_glory_t = 0.0
	_glory_len = maxf(length, 0.1)
	var actor: Node = get_node_or_null("../../..")
	if actor != null and actor.get(&"field_mode") == true:
		# The field rig has separate blade and empty-hand finishers. Do not
		# also play a half-length axe clip beneath the reaching gauntlet.
		_swing_t = -1.0
		_rest_swing_t = -1.0
		return
	play_swing(&"swing_axe", length * 0.6)


## Presentation state for checks: guard blend and running procedural poses.
func defence_pose() -> Dictionary:
	return {"guard": _guard_blend, "impact": _impact_t >= 0.0, "dodge": _dodge_t >= 0.0, "glory": _glory_t >= 0.0}


func play_landing(impact: float) -> void:
	_land_t = 0.0
	_land_len = 0.2
	_land_amp = 0.016 * clampf(impact, 0.0, 1.5)


## Clear every procedural spring/offset left over from the previous life or level.
func reset_pose() -> void:
	_sway = Vector2.ZERO
	_release_stroke()
	motion_reset.emit()
	_prior_rate = Engine.time_scale
	_boot_t = -1.0
	_pump_t = -1.0
	_reload_t = -1.0
	_sample_fittings()
	_calibrate_t = -1.0
	_calibrate_pulse = 0.0
	_spin = 0.0
	_cutting = false
	_saw_bite = 0.0
	_raise_t = -1.0
	_land_t = -1.0
	_land_amp = 0.0
	_jump_t = -1.0
	_guard = false
	_guard_blend = 0.0
	_guard_clip = false
	_parry_clip = false
	_impact_t = -1.0
	_dodge_t = -1.0
	_glory_t = -1.0
	_interact_t = -1.0
	_was_on_floor = true
	_sprint_blend = 0.0
	_swing_t = -1.0
	wall_retract = 0.0
	_rest_swing_t = -1.0
	_melee_rest = 1.0 if _is_melee(_shown) else 0.0
	if hands != null:
		hands.position = _hands_rest_pos
		hands.rotation = _hands_rest_rot
	if _pump != null:
		_pump.position = _pump_rest
	if _mag != null:
		_mag.position = _mag_rest
	position = Vector3.ZERO
	rotation = Vector3.ZERO
	if _shown != null:
		_play(StringName(_shown.get("idle_clip")), true)


func play_idle(clip: StringName) -> void:
	_play(clip, false)


## Procedural reload: the magazine drops out and back; an empty reload also racks the slide.
func play_reload(length: float, empty: bool, data: Resource = null) -> void:
	_reload_t = 0.0
	_reload_len = maxf(length, 0.1)
	_reload_empty = empty
	if data != null:
		var clip := StringName(data.get("reload_clip"))
		if anim != null and clip != &"" and anim.has_animation(clip):
			anim.stop()
			anim.play(clip, 0.08, anim.get_animation(clip).length / _reload_len)


func stop_reload() -> void:
	_reload_t = -1.0
	_sample_fittings()
	if _mag != null:
		_mag.position = _mag_rest
	if _shown != null:
		_play(StringName(_shown.get("idle_clip")), false)


## Melee R calibration: a short lift and roll of the weapon. Presentational only; the weapon
## system owns progress, cancellation and the real event order.
func play_calibrate(length: float, laser: bool) -> void:
	_calibrate_t = 0.0
	_calibrate_len = maxf(length, 0.1)
	_calibrate_laser = laser
	_calibrate_pulse = 0.0


func calibrate_step() -> void:
	_calibrate_pulse = 1.0


func stop_calibrate() -> void:
	_calibrate_t = -1.0
	_calibrate_pulse = 0.0


func add_sway(look: Vector2) -> void:
	_sway += look * sway_amount


func play_interact() -> void:
	_interact_t = 0.0


func raise_active() -> bool:
	return _raise_t >= 0.0


func action_state() -> Dictionary:
	return {
		"jump_active": _jump_t >= 0.0,
		"land_active": _land_t >= 0.0,
		"interact_active": _interact_t >= 0.0,
		"sprint_blend": _sprint_blend,
		"position": position,
		"rotation": rotation,
	}


func _on_interaction(_door: Node3D) -> void:
	play_interact()


func _on_pickup(_kind: StringName, _amount: int) -> void:
	play_interact()


func _play(clip: StringName, immediate: bool) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	anim.play(clip, 0.0 if immediate else 0.15)


## D-41: procedural arm pose for the V2-ARMS static rig: melee arc, sprint hold and idle breath.
func _hands_pose(delta: float) -> Array:
	_idle_t += delta
	var pos := Vector3.ZERO
	var rot := Vector3.ZERO
	var speed := 0.0
	var player := get_parent().get_parent().get_parent() as CharacterBody3D
	if player != null:
		speed = Vector2(player.velocity.x, player.velocity.z).length()
	# Heavy sprint hold: weapon/arms lower, muzzle dips and angles inward a little.
	var sprint := _sprint_blend
	pos += Vector3(0.0, -0.045, 0.02) * sprint
	rot += Vector3(-0.14, 0.04, -0.05) * sprint
	# Idle breath: tiny vertical float and roll, faded out by fast movement.
	var breathe := (1.0 - clampf(speed / 3.0, 0.0, 1.0)) * 0.0035
	pos.y += sin(_idle_t * 1.7) * breathe
	rot.z += sin(_idle_t * 0.85) * 0.004
	# Melee arc (chainsword): wind-up left/up (blade raised), strike across to the right/down,
	# then settle back. +X rotates the muzzle up, so wind-up is +X and the strike is -X.
	if _swing_t >= 0.0:
		_swing_t += delta
		var k := clampf(_swing_t / _swing_len, 0.0, 1.0)
		var wind := Vector3(-0.08, 0.05, 0.05)
		var wind_rot := Vector3(0.28, 0.26, 0.50)
		var strike := Vector3(0.03, -0.06, -0.04)
		var strike_rot := Vector3(-0.38, -0.05, -0.38)
		if k < 0.34:
			var a := smoothstep(0.0, 0.34, k)
			pos += wind * a
			rot += wind_rot * a
		elif k < 0.60:
			var a := smoothstep(0.34, 0.60, k)
			pos += wind.lerp(strike, a)
			rot += wind_rot.lerp(strike_rot, a)
		else:
			var a := smoothstep(0.60, 1.0, k)
			pos += strike.lerp(Vector3.ZERO, a)
			rot += strike_rot.lerp(Vector3.ZERO, a)
		if k >= 1.0:
			_swing_t = -1.0
	return [pos, rot]


func _apply_hands_pose(delta: float) -> void:
	if hands == null or not _procedural_arms:
		return
	var p := _hands_pose(delta)
	hands.position = _hands_rest_pos + (p[0] as Vector3)
	hands.rotation = _hands_rest_rot + (p[1] as Vector3)


func _advance_spring(delta: float) -> void:
	# Damped spring for the gun kick (stiffness/damping come from the weapon data).
	var steps: int = maxi(1, ceili(delta * 60.0 - 0.0001))
	var dt: float = delta / float(steps)
	for step in steps:
		_kick_vel += (-_kick_pos * _kick_stiffness - _kick_vel * _kick_damping) * dt
		_kick_pos += _kick_vel * dt
		_kick_rot_vel += (-_kick_rot * (_kick_stiffness * _kick_rot_factor) - _kick_rot_vel * _kick_damping) * dt
		_kick_rot += _kick_rot_vel * dt


func _process(delta: float) -> void:
	_sway = _sway.lerp(Vector2.ZERO, clampf(sway_return * delta, 0.0, 1.0))
	_apply_hands_pose(delta)
	_update_defence_clips()
	var elapsed: float = delta / maxf(_prior_rate, 0.001)
	var slide_delta: float = delta
	if _field_return_rate > 0.0:
		slide_delta = _advance_stroke(elapsed)
	else:
		_advance_spring(delta)
	_prior_rate = Engine.time_scale
	var player := get_parent().get_parent().get_parent() as CharacterBody3D
	var speed := Vector2(player.velocity.x, player.velocity.z).length() if player else 0.0
	var on_floor := player.is_on_floor() if player != null else true
	if _was_on_floor and not on_floor and player.velocity.y > 2.5:
		_jump_t = 0.0
	_was_on_floor = on_floor
	var intent: Object = player.get("intent") if player != null else null
	var sprinting := false
	if player != null and intent != null:
		sprinting = bool(intent.get("sprint")) and float((intent.get("move") as Vector2).y) > 0.1 \
				and not bool(intent.get("aim")) and on_floor and speed > 7.65
	_sprint_blend = move_toward(_sprint_blend, 1.0 if sprinting else 0.0, delta * 5.0)
	if player != null and player.is_on_floor() and speed > 0.5:
		_bob_t += delta * speed * 1.6
	var bob := Vector3(sin(_bob_t) * bob_amount * bob_lateral_scale, -absf(cos(_bob_t)) * bob_amount, 0.0) * clampf(speed / 7.5, 0.0, 1.0)
	var reload_dip := 0.0
	if _reload_t >= 0.0:
		_reload_t += delta
		var k := clampf(_reload_t / _reload_len, 0.0, 1.0)
		reload_dip = sin(k * PI) * 0.06
		if _mag != null:
			# Out during the first 40 %, back in by 75 %.
			var out := clampf(k / 0.4, 0.0, 1.0) * (1.0 - clampf((k - 0.45) / 0.3, 0.0, 1.0))
			_mag.position = _mag_rest + Vector3(0.0, -0.18 * out, 0.0)
		if _reload_empty and _slide != null and k > 0.8:
			_slide_t = (k - 0.8) / 0.2 * 0.5
		if k >= 1.0:
			stop_reload()
	var pump_dip := 0.0
	if _pump_t >= 0.0:
		_pump_t += delta
		var pk := clampf(_pump_t / _pump_len, 0.0, 1.0)
		var stroke := sin(pk * PI)
		if _pump != null:
			_pump.position = _pump_rest + Vector3(0.0, 0.0, _pump_travel * stroke)
		pump_dip = float(_shown.get("vm_pump_dip")) * stroke if _shown != null else 0.0
		if pk >= 1.0:
			stop_pump()
	var boot := 0.0
	if _boot_t >= 0.0:
		_boot_t += delta
		boot = sin(clampf(_boot_t / _boot_len, 0.0, 1.0) * PI) * 0.09
		if _boot_t >= _boot_len:
			_boot_t = -1.0
	var land := 0.0
	if _land_t >= 0.0:
		if player != null and player.get(&"field_mode") == true:
			# One display beat behind the helmet. Keep the last part of
			# the hand return shallow so the sight settles before the body.
			_land_t += elapsed
			var weight: float = _land_t / _land_len
			land = (smoothstep(0.0, 0.34, weight) - smoothstep(0.34, 1.0, weight)) * _land_amp
		else:
			_land_t += delta
			land = sin(clampf(_land_t / _land_len, 0.0, 1.0) * PI) * _land_amp
		if _land_t >= _land_len:
			_land_t = -1.0
	var calibrate_lift := 0.0
	var calibrate_roll := 0.0
	if _calibrate_t >= 0.0:
		_calibrate_t += delta
		var ck := clampf(_calibrate_t / _calibrate_len, 0.0, 1.0)
		var envelope := sin(ck * PI)
		calibrate_lift = (0.045 if _calibrate_laser else 0.028) * envelope
		calibrate_roll = sin(ck * PI * 2.0) * envelope * (0.20 if _calibrate_laser else 0.11)
		if ck >= 1.0:
			stop_calibrate()
	_calibrate_pulse = maxf(0.0, _calibrate_pulse - delta * 5.0)
	var jump_lift := 0.0
	var jump_roll := 0.0
	if _jump_t >= 0.0:
		_jump_t += delta
		var jk := clampf(_jump_t / _jump_len, 0.0, 1.0)
		jump_lift = sin(jk * PI) * 0.026
		jump_roll = sin(jk * PI) * 0.025
		if _jump_t >= _jump_len:
			_jump_t = -1.0
	var interact_reach := 0.0
	var interact_roll := 0.0
	if _interact_t >= 0.0:
		_interact_t += delta
		var ik := clampf(_interact_t / _interact_len, 0.0, 1.0)
		interact_reach = sin(ik * PI) * 0.055
		interact_roll = -sin(ik * PI) * 0.045
		if _interact_t >= _interact_len:
			_interact_t = -1.0
	var air_pitch := 0.0
	if not on_floor and player != null:
		air_pitch = clampf(-player.velocity.y / 18.0, -1.0, 1.0) * 0.035
	var raise_drop: float = 0.0
	var raise_pitch: float = 0.0
	var field_draw: bool = false
	if _raise_t >= 0.0:
		_raise_t += delta
		var rk: float = clampf(_raise_t / _raise_len, 0.0, 1.0)
		field_draw = player != null and player.get(&"field_mode") == true
		var drop: float
		if field_draw:
			# Leave time for the support hand to catch the load before the final settle.
			drop = field_draw_depth * (1.0 - smoothstep(0.0, 0.7, rk))
		else:
			drop = pow(1.0 - rk, 3.0)
		var settle: float = sin(rk * PI) * 0.012 * _raise_weight
		raise_drop = drop * 0.34 - settle
		raise_pitch = drop * 0.5 * _raise_weight
		if _raise_t >= _raise_len:
			_raise_t = -1.0
	var sprint_side := sin(_bob_t * 0.5) * 0.009 * _sprint_blend * bob_lateral_scale
	var sprint_roll := sin(_bob_t * 0.5) * 0.018 * _sprint_blend * bob_lateral_scale
	var defence := _defence_offsets(delta, player)
	var rest := _melee_rest_offsets(delta, field_draw)
	_update_wall_retract(delta)
	var wall := smoothstep(0.0, 1.0, wall_retract)
	defence[0] = (defence[0] as Vector3) + (rest[0] as Vector3) + wall_retract_position * wall
	defence[1] = (defence[1] as Vector3) + (rest[1] as Vector3) + Vector3(deg_to_rad(wall_retract_rotation_degrees.x),
		deg_to_rad(wall_retract_rotation_degrees.y), deg_to_rad(wall_retract_rotation_degrees.z)) * wall
	position = Vector3(-_sway.x * 0.1 + sprint_side,
		_sway.y * 0.1 - reload_dip - pump_dip - land - raise_drop + calibrate_lift + 0.012 * _calibrate_pulse + jump_lift,
		_kick_pos.z - interact_reach) + bob + Vector3(0.0, 0.0, -boot) + defence[0]
	rotation = Vector3(_kick_rot.y + _sway.y * 0.5 + air_pitch - raise_pitch,
		_sway.x * 0.5 + _kick_rot.x, calibrate_roll + jump_roll + interact_roll + sprint_roll) + defence[1]
	if player != null and player.get(&"field_mode") == true and _shown != null and not _is_melee(_shown):
		var focus: float = get_parent().call(&"aim_amount")
		rotation.x -= deg_to_rad(field_hip_lower_degrees) * (1.0 - focus) * (1.0 - _sprint_blend)
		if focus > 0.0 and is_instance_valid(_iron_sight) and (not field_draw or intent.aim):
			_align_iron_sight(focus, bob)
	if _slide != null:
		_slide_t = minf(_slide_t + slide_delta * 12.0, 1.0)
		var back := sin(_slide_t * PI) * _slide_travel
		_slide.position = _slide_rest + Vector3(0.0, 0.0, back)
	_animate_arsenal(delta)
	# D44-HEAVY: last word on the heavy minigun pose (overrides the D43 level-side fit).
	_apply_weapon_fit()


## Bring both arms and the receiver onto the sight line. The mount sits
## below the sight posts. Leave room for them and the centre reticle.
func _align_iron_sight(focus: float, bob: Vector3) -> void:
	var mount := global_transform.affine_inverse() * _iron_sight.global_transform
	var align := Quaternion((scale * mount.basis.z).normalized(), Vector3.BACK)
	var anchor := align * (scale * mount.origin)
	var shift := Vector3(-anchor.x, -anchor.y - 0.036 * scale.y, 0.0)
	position += (shift - bob) * focus
	quaternion *= Quaternion.IDENTITY.slerp(align, focus)


## Distance to world geometry straight ahead of the camera (layer 1, the player excluded): inside
## wall_reach the retract target rises linearly; a spring-like approach keeps it smooth.
func _update_wall_retract(delta: float) -> void:
	var cam := get_parent() as Node3D
	var player := cam.get_parent().get_parent() as CollisionObject3D if cam != null and cam.get_parent() != null else null
	if cam == null or player == null or not is_inside_tree() or wall_reach <= 0.0:
		wall_retract = move_toward(wall_retract, 0.0, delta * 6.0)
		return
	var from := cam.global_position
	var forward := -cam.global_basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + forward * wall_reach, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	var target := 0.0
	if not hit.is_empty():
		target = clampf(1.0 - from.distance_to(hit.position) / wall_reach, 0.0, 1.0) / 0.6
		target = clampf(target, 0.0, 1.0)
	wall_retract = move_toward(wall_retract, target, delta * (8.0 if target > wall_retract else 4.0))


static func _is_melee(data: Resource) -> bool:
	return data != null and int(data.get("kind")) == 1


## [position, rotation] of the D54 melee rest pose this frame. The swing clock fades the rest pose
## out over the wind-up, holds it out through the strike (the blade may cross the centre) and
## brings it back over the exit with a low/outward dip, so entry and exit take different arcs.
func _melee_rest_offsets(delta: float, field_draw: bool) -> Array:
	var target := 1.0 if _is_melee(_shown) else 0.0
	_melee_rest = move_toward(_melee_rest, target, delta * 6.0)
	var weight := _melee_rest
	if field_draw:
		# The rest blend completes before even the shortest draw. Keep its clock
		# independent of the swing so interruptions still use the authored arc.
		weight = lerpf(field_draw_grip, 1.0, weight) if target > 0.0 else field_draw_grip * weight
	var dip := Vector3.ZERO
	if _rest_swing_t >= 0.0:
		_rest_swing_t += delta
		var k := clampf(_rest_swing_t / _rest_swing_len, 0.0, 1.0)
		var out := smoothstep(0.0, 0.3, k) * (1.0 - smoothstep(0.6, 1.0, k))
		weight *= 1.0 - out
		if k > 0.6:
			dip = melee_exit_dip * sin((k - 0.6) / 0.4 * PI)
		if k >= 1.0:
			_rest_swing_t = -1.0
	var rot := Vector3(deg_to_rad(melee_rest_rotation_degrees.x), deg_to_rad(melee_rest_rotation_degrees.y),
		deg_to_rad(melee_rest_rotation_degrees.z))
	return [melee_rest_position * weight + dip * _melee_rest, rot * weight]


## D44-HEAVY: heavy-only presentation fit, detected by weapon id or model scene path. WPN-SQ-MINIGUN
## has no Grip node, so its raw parent (the hand bone) leaves the prop aiming ~30° off the camera.
## Rebuild the global transform in view space: the grip stays the anchor, but the barrels face the
## view forward (local -Z), scaled and pushed low-right. Rebuilt after every pose so the D43
## level-side fit cannot win. Presentation only; WeaponData and hit-scan are untouched.
func _apply_weapon_fit() -> void:
	if weapon_model == null or not is_instance_valid(weapon_model) or _shown == null:
		return
	var heavy := String(_shown.get("id")) == String(HEAVY_ID) \
			or weapon_model.scene_file_path.contains(HEAVY_MODEL_HINT)
	if not heavy or weapon_model.has_node(^"Grip"):
		return
	var grip := weapon_model.get_parent() as Node3D
	if grip == null:
		return
	if not weapon_model.has_meta(&"d43_heavy_fit"):
		# Same marker the embedded D43 gate checks, so it never applies its oversized fit again.
		weapon_model.set_meta(&"d43_heavy_fit", true)
	var view := global_transform.basis.orthonormalized()
	# Keep the camera's FOV squeeze (scale x/y) so the heavy holds its on-screen size too.
	var squeeze := Basis.from_scale(scale)
	var turn := Basis.from_euler(Vector3(
		deg_to_rad(heavy_view_rotation_degrees.x),
		deg_to_rad(heavy_view_rotation_degrees.y),
		deg_to_rad(heavy_view_rotation_degrees.z)))
	weapon_model.global_transform = Transform3D(
		view * squeeze * turn * Basis.from_scale(Vector3.ONE * heavy_view_scale),
		grip.global_position + view * (squeeze * heavy_view_position))


## Return from the parry swing to the held guard (or the weapon idle) when the clip ends.
func _update_defence_clips() -> void:
	if not _procedural_arms or anim == null or not _parry_clip:
		return
	if anim.is_playing():
		return
	_parry_clip = false
	if _guard and anim.has_animation(GUARD_CLIP):
		_guard_clip = true
		anim.play(GUARD_CLIP, 0.12)
	elif _shown != null:
		_play(StringName(_shown.get("idle_clip")), false)


## [position offset, rotation offset] of the V2 defence poses for this frame.
func _defence_offsets(delta: float, player: CharacterBody3D) -> Array:
	_guard_blend = move_toward(_guard_blend, 1.0 if _guard else 0.0, delta * 9.0)
	# V2-ARMS shows the block with its authored clip; do not add the classic procedural guard.
	var g := 0.0 if _procedural_arms and _guard_clip else smoothstep(0.0, 1.0, _guard_blend)
	var pos := Vector3(-0.06, 0.05, 0.03) * g
	var rot := Vector3(0.18, 0.25, 0.85) * g
	if _impact_t >= 0.0:
		_impact_t += delta
		var ik := clampf(_impact_t / 0.18, 0.0, 1.0)
		var jolt := sin(ik * PI) * _impact_amp
		pos += Vector3(0.0, 0.01, 0.06) * jolt
		rot += Vector3(0.12, 0.0, 0.05) * jolt
		if ik >= 1.0:
			_impact_t = -1.0
	if _dodge_t >= 0.0:
		_dodge_t += delta
		var dk := clampf(_dodge_t / _dodge_len, 0.0, 1.0)
		var env := sin(dk * PI)
		pos += Vector3(-0.03 * _dodge_side, -0.05, 0.0) * env
		rot += Vector3(0.0, 0.0, 0.12 * _dodge_side) * env
		if dk >= 1.0:
			_dodge_t = -1.0
	if _glory_t >= 0.0:
		var field: bool = player != null and player.get(&"field_mode") == true
		if field:
			# Use the same simulation phase as the camera lunge and wrist
			# constraint. An interrupt hands back a neutral root immediately.
			if player.get(&"locked") != true or player.get(&"execution_kind") != &"glory":
				_glory_t = -1.0
				return [pos, rot]
			var total: float = maxf(float(player.get(&"_execution_total")), 0.01)
			_glory_t = _glory_len * (1.0 - clampf(float(player.get(&"_execution_left")) / total, 0.0, 1.0))
		else:
			_glory_t += delta
		var gk := clampf(_glory_t / _glory_len, 0.0, 1.0)
		# Wind up over the shoulder (0-0.35), chop down hard (0.35-0.55), hold, then settle.
		var rise := smoothstep(0.0, 0.35, gk) * (1.0 - smoothstep(0.35, 0.55, gk))
		var chop := smoothstep(0.35, 0.55, gk) * (1.0 - smoothstep(0.75, 1.0, gk))
		if field:
			rise = 0.38 * (smoothstep(0.03, 0.30, gk) - smoothstep(0.34, 0.52, gk))
			chop = 0.50 * (smoothstep(0.34, 0.52, gk) - smoothstep(0.71, 0.95, gk))
		pos += Vector3(0.04, 0.16, 0.05) * rise + Vector3(-0.02, -0.08, -0.14) * chop
		rot += Vector3(-0.9, 0.0, 0.3) * rise + Vector3(0.7, 0.0, -0.1) * chop
		if gk >= 1.0:
			_glory_t = -1.0
	return [pos, rot]


func _sample_fittings() -> void:
	if _fitted_pose.is_valid():
		_fitted_pose.call(_reload_t, _reload_len, _reload_empty, _heat)


func _animate_arsenal(delta: float) -> void:
	_heat = maxf(0.0, _heat - delta * (0.5 if _spin > 0.05 else 0.9))
	_sample_fittings()
	for part in _heat_parts:
		if not is_instance_valid(part):
			continue
		var base := part.get_surface_override_material(0)
		if base is BaseMaterial3D:
			(base as BaseMaterial3D).emission_energy_multiplier = 1.4 + _heat * 4.5
	if _barrels != null:
		_spin_angle = fmod(_spin_angle + _spin * 34.0 * delta, TAU)
		_barrels.rotation.z = _spin_angle
	if _drum != null:
		_drum_angle = lerpf(_drum_angle, _drum_target, clampf(delta * 22.0, 0.0, 1.0))
		_drum.rotation.z = _drum_angle
	if _chain != null:
		# The teeth crawl along the bar: a small, fast z oscillation reads as chain motion.
		var run: float = 1.0 if _cutting else 0.25
		_chain.position.z = fposmod(Time.get_ticks_msec() * 0.001 * 0.9 * run, 0.05) - 0.025
	_saw_bite = maxf(0.0, _saw_bite - delta * 6.0)
	if _cutting or _spin > 0.05:
		var amp: float = (0.0045 if _cutting else 0.0032 * _spin) * (1.0 + _saw_bite * 2.2)
		var t: float = Time.get_ticks_msec() * 0.001
		position += Vector3(sin(t * 83.0) * amp, cos(t * 71.0) * amp, 0.0)
		rotation.z += sin(t * 59.0) * amp * 4.0


func _apply_view_materials(node: Node) -> void:
	# Headless checks use the dummy renderer, which rejects duplicated materials; the z-clip
	# copies are presentation only, so they are skipped there.
	var headless := DisplayServer.get_name() == "headless"
	for mesh_instance in node.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_instance as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 2
		if mi.mesh == null or headless:
			continue
		for surface in mi.mesh.get_surface_count():
			var source := mi.get_active_material(surface)
			if source is BaseMaterial3D:
				var copy: BaseMaterial3D = _material_cache.get(source)
				if copy == null:
					copy = (source as BaseMaterial3D).duplicate() as BaseMaterial3D
					copy.use_z_clip_scale = true
					copy.z_clip_scale = z_clip_scale
					_material_cache[source] = copy
				mi.set_surface_override_material(surface, copy)

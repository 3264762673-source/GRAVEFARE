extends Node3D
## Third-person cinematic finisher for elites and bosses (docs/design_v2.md §17.2).
## Contract (docs/plan.md "防御 API"): `signal finished()`, `func play(player, target)`,
## `var active`. FpsPlayer instances this scene, calls play(), and settles the kill, armour refill
## and shove when `finished` fires; the stage never deals damage.
## Timeline (about 1.6 s): letterbox 16:9 -> 2.35:1 and a camera pull from the helmet to a 45°
## rear-side shot 4 m out; the full-body V2-MARINE actor lunges at the target playing one of the
## authored execution variants (`finisher_cinematic` first, then `finisher_stomp`,
## `finisher_combo`, `finisher_hammer`, `finisher_sweep`, `finisher_hook`, `finisher_leap`;
## the V2-MARINE library also exposes the original clip under the contract alias `execution`)
## with the chainsword in its right hand; a hit freeze and sparks on contact; the target plays
## its executed reaction; then the camera pushes back into the helmet, the bars retract and the
## first-person camera and view model return.
## D47-ANIM: variants are chosen by weighted random order from a shuffle bag, so every available
## variant appears once before any repeat. Clips that are longer/shorter than the 1.3 s cinematic
## are fitted into the same stage by playback speed (not by changing the stage duration, damage,
## camera or lights); the first variant keeps the original timing.
## D48-ANIM2: `finisher_leap` is enabled with presentation-only root-motion compensation. The
## generated Jumping Punch clip carries 1.54 m of forward root travel on the Hips bone, which used
## to push the actor out of the fixed shot; while a variant listed in
## `root_compensated_variants` plays, the stage subtracts the Hips' local-XZ travel (relative to
## the clip start) from the actor's staged position, so the leap reads as an in-place hop-punch
## inside the same 4 m shot. The clip, mesh and skeleton are untouched; the stage's lunge,
## duration, damage and contact timing stay the same.

signal finished()

const V2Tuning = preload("res://game/v2/v2_tuning.gd")
const SPARK_PATH := "res://game/v2/combat/DefenceSpark.tscn"

@export var duration: float = 1.6
@export var pull_time: float = 0.3
@export var push_start: float = 1.2
@export var camera_distance: float = 4.0
@export var camera_height: float = 1.9
@export var camera_side_degrees: float = 45.0
@export var camera_fov: float = 50.0
## Slow dolly-in while holding the shot (share of camera_distance).
@export var hold_dolly: float = 0.12
@export var finisher_clip: StringName = &"finisher_cinematic"
@export var fallback_clip: StringName = &"melee_swing"
## Execution variants in preference order. `finisher_cinematic` stays first so existing tuning,
## screenshots and the single-variant path remain compatible. Entries missing from the actor
## library are skipped at play time. D48-ANIM2 adds `finisher_sweep` / `finisher_hook` (re-cut
## heavy beats of the generated hammer/combo clips) and enables `finisher_leap`; the leap's root
## travel is compensated in `_update_actor` (see `root_compensated_variants`).
@export var finisher_variants: Array[StringName] = [
	&"finisher_cinematic", &"finisher_stomp", &"finisher_combo", &"finisher_hammer",
	&"finisher_sweep", &"finisher_hook", &"finisher_leap"
]
## Relative weights for the variant order (higher = appears earlier more often). Every available
## variant still appears exactly once per shuffle-bag cycle, so a run of executions covers them.
@export var finisher_weights: Array[float] = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
## Clips whose horizontal Hips travel is cancelled against the staged position (presentation
## only; the clip itself is untouched). Keeping this a list means future provider clips with root
## motion can be framed the same way without editing keyframes.
@export var root_compensated_variants: Array[StringName] = [&"finisher_leap"]
## Peak camera/look-at lift (metres) while a root-compensated leap rises; fades back out with the
## final push into the helmet. Follows the clip, so no stage timing changes.
@export var leap_view_lift: float = 0.85
## Clip-relative contact beats for variants that have no authored stage timing. The original
## cinematic keeps the exact contact_rise_time/contact_chop_time values below.
@export var variant_contact_ratios: Dictionary = {
	&"finisher_stomp": [0.58, 0.78],
	&"finisher_combo": [0.35, 0.60],
	&"finisher_hammer": [0.68, 0.84],
	&"finisher_sweep": [0.55, 0.78],
	&"finisher_hook": [0.42, 0.70],
	&"finisher_leap": [0.55, 0.72],
}
## Fit a variant clip of any length into this share of the stage duration.
@export var variant_fit_scale: float = 0.96
@export var actor_speed: float = 0.8
## Clip seconds of the upward slash peak and the chop (D40-ASSET clip probe).
@export var contact_rise_time: float = 0.4
@export var contact_chop_time: float = 0.72
## Stop this far from the target's centre after the lunge (plus the target's model scale).
@export var contact_distance: float = 1.7
@export var lunge_clip_end: float = 0.35
@export var hitstop: float = 0.08
@export var shake: float = 0.06
## 16:9 -> 2.35:1.
@export var letterbox_aspect: float = 2.35
@export var letterbox_in: float = 0.2
@export var letterbox_out: float = 0.3
## §17.2: time slows for a moment as the shot opens (real seconds; restored only if still ours).
@export var open_slowmo_scale: float = 0.25
@export var open_slowmo_time: float = 0.1
## The actor spawns inside the helmet: reveal it once the camera has started pulling out.
@export var actor_reveal: float = 0.06

var active: bool = false
## Stage seconds since play() (camera, letterbox, end).
var elapsed: float = 0.0
## Actor clip seconds (holds during the hit freeze); contacts and the lunge follow it.
var clip_time: float = 0.0
## Contact frames that fired (presentation; checks read it).
var contacts: int = 0
## First-person state captured at play() and restored at the end.
var view_model_was_visible: bool = true
var player: Node3D
var target: Node3D
var _fp_camera: Camera3D
var _view_model: Node3D
var _actor_start: Vector3
var _actor_end: Vector3
var _tp_transform: Transform3D
var _tp_look: Vector3
var _freeze_left: float = 0.0
var _shake_left: float = 0.0
var _contact_times: Array[float] = []
var _actor_anim: AnimationPlayer
var _actor_clip_ok: bool = false
## Variant picked for the current shot and the playback speed that fits it into the stage.
var _chosen_clip: StringName = &""
var _clip_speed: float = 1.0
## Root-motion compensation state (D48-ANIM2): the Hips' local XZ at clip start and the last
## world-space offset applied, exposed for checks via stage_state().
var _root_comp_active: bool = false
var _root_base_ready: bool = false
var _root_base_local: Vector3 = Vector3.ZERO
var _root_world_offset: Vector3 = Vector3.ZERO
## Hips rise above the clip-start pose, used to lift the shot during a leap.
var _root_rise: float = 0.0
var _actor_skeleton: Skeleton3D
var _hips_bone: int = -1
## Shuffle-bag state is shared by stage instances so successive executions cycle through every
## available variant instead of repeating one at random.
static var _variant_bag: Array[StringName] = []
static var _variant_rng := RandomNumberGenerator.new()
static var _variant_rng_seeded: bool = false
## Number of executions requested in this process. The first unforced execution keeps the
## authored `finisher_cinematic`, so D43's single-execution check and existing tuning stay valid.
static var _execution_serial: int = 0
## Recent picks (oldest first); checks and diagnostics read this read-only history.
static var variant_history: Array[StringName] = []
var _target_anim: AnimationPlayer
var _rng := RandomNumberGenerator.new()
var _slowmo_left: float = 0.0
## Execution-only lighting: a warm key onto the marine/target and a cool rim that catches the
## shoulder plates and helmet. Use scene lights when supplied, or the classic pair of spots.
@export var _key_light: Light3D
@export var _rim_light: Light3D
## Dedicated render layer for the execution actor + victim, so the two stage lights do not
## spill onto the hall and stay independent of its positional-light count.
const LIGHT_LAYER: int = 1 << 18
var _lit_meshes: Array = []

@onready var camera: Camera3D = $Camera
@onready var actor: Node3D = $Actor
@onready var marine: Node3D = $Actor/Marine
@onready var grip: Node3D = $Actor/Marine/Model/Armature/Skeleton3D/SwordAttach/Grip
@onready var top_bar: ColorRect = $Letterbox/Top
@onready var bottom_bar: ColorRect = $Letterbox/Bottom


func _ready() -> void:
	camera.current = false
	actor.visible = false
	_set_bars(0.0)
	set_process(false)
	_actor_anim = marine.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _key_light == null:
		_key_light = _make_spot(Color(1.0, 0.62, 0.34), 26.0, 10.0, 65.0)
	if _rim_light == null:
		_rim_light = _make_spot(Color(0.50, 0.70, 1.0), 7.0, 9.0, 38.0)


## `clip_override` lets checks/diagnostics force one variant; normal gameplay leaves it empty and
## the stage picks the next entry of the weighted shuffle bag.
func play(p: Node3D, t: Node3D, clip_override: StringName = &"") -> void:
	player = p
	target = t
	_rng.seed = hash(String(t.name) if t != null else "finisher")
	_chosen_clip = _select_variant(clip_override)
	duration = V2Tuning.number(self, &"v2.finisher.elite_time", duration)
	_fp_camera = p.get(&"camera") as Camera3D
	_view_model = p.get(&"view_model") as Node3D
	if _view_model != null:
		view_model_was_visible = _view_model.visible
		_view_model.visible = false
	var from := p.global_position
	var to := (
			t.global_position if t != null and is_instance_valid(t)
			else from - p.global_basis.z * 2.0
	)
	var flat := to - from
	flat.y = 0.0
	var dir := flat.normalized() if flat.length() > 0.05 else -p.global_basis.z
	var scale_k := (
			float(t.get(&"model_scale")) if t != null and t.get(&"model_scale") != null
			else 1.0
	)
	_actor_start = from
	var stop := contact_distance * maxf(scale_k, 1.0)
	_actor_end = to - dir * stop if flat.length() > stop else from
	_actor_end.y = from.y
	actor.global_transform = Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), _actor_start)
	actor.visible = false
	if t != null and is_instance_valid(t):
		# The victim squares up to the marine for the shot.
		t.global_rotation = Vector3(0.0, atan2(dir.x, dir.z), 0.0)
		_target_anim = _find_anim(t)
	_pick_shot(from, to, dir)
	_place_execution_lights(from, to, dir)
	_apply_execution_layer.call_deferred()
	camera.global_transform = _fp_camera.global_transform if _fp_camera != null else _tp_transform
	camera.fov = _fp_camera.fov if _fp_camera != null else camera_fov
	camera.current = true
	_contact_times.clear()
	_clip_speed = _fitted_speed(_chosen_clip)
	_root_comp_active = root_compensated_variants.has(_chosen_clip)
	_root_base_ready = false
	_root_base_local = Vector3.ZERO
	_root_world_offset = Vector3.ZERO
	_root_rise = 0.0
	if _root_comp_active:
		_actor_skeleton = marine.find_child("Skeleton3D", true, false) as Skeleton3D
		_hips_bone = _actor_skeleton.find_bone("Hips") if _actor_skeleton != null else -1
		if _hips_bone < 0:
			_root_comp_active = false
	if _chosen_clip == finisher_clip:
		# Original cinematic timing: exact contact beats (stage seconds), unchanged from D43.
		for c: float in [contact_rise_time, contact_chop_time]:
			_contact_times.append(c / maxf(actor_speed, 0.05))
	else:
		var ratios: Array = variant_contact_ratios.get(_chosen_clip, [0.33, 0.58])
		for r: float in ratios:
			_contact_times.append(duration * clampf(r, 0.05, 0.95))
	_actor_clip_ok = _actor_anim != null and _actor_anim.has_animation(_chosen_clip)
	if _actor_anim != null and _actor_clip_ok:
		_actor_anim.play(_chosen_clip, 0.0, _clip_speed)
		_actor_anim.seek(0.0, true)
	_freeze_others()
	_fit_grip.call_deferred()
	if open_slowmo_time > 0.0 and Engine.time_scale >= 0.999:
		Engine.time_scale = open_slowmo_scale
		_slowmo_left = open_slowmo_time
	elapsed = 0.0
	clip_time = 0.0
	contacts = 0
	active = true
	set_process(true)


## Pick the next execution variant. A forced override wins (checks/diagnostics); otherwise the
## weighted shuffle bag yields every available variant once per cycle. The stage always falls
## back to `finisher_clip` then `fallback_clip` when the library lacks the chosen entry.
func _select_variant(clip_override: StringName) -> StringName:
	_execution_serial += 1
	var available: Array[StringName] = []
	for variant: StringName in finisher_variants:
		if _actor_anim != null and _actor_anim.has_animation(variant) and not available.has(variant):
			available.append(variant)
	if clip_override != &"" and (_actor_anim == null or _actor_anim.has_animation(clip_override)):
		available = [clip_override]
	if available.is_empty():
		return finisher_clip if (
			_actor_anim == null or _actor_anim.has_animation(finisher_clip)
		) else fallback_clip
	# First unforced execution: keep the original cinematic exactly as before D47. Seed the bag
	# with the other variants so the next executions introduce variety before any repeat.
	if _execution_serial == 1 and clip_override == &"" and available.has(finisher_clip):
		if _variant_bag.is_empty():
			var rest := available.duplicate()
			rest.erase(finisher_clip)
			_fill_variant_bag(rest)
		return finisher_clip
	if available.size() == 1:
		return available[0]
	# Drop stale entries (e.g. a variant removed from the library) from the shared bag.
	for i in range(_variant_bag.size() - 1, -1, -1):
		if not available.has(_variant_bag[i]):
			_variant_bag.remove_at(i)
	if _variant_bag.is_empty():
		_fill_variant_bag(available)
	var pick: StringName = _variant_bag.pop_back()
	variant_history.append(pick)
	if variant_history.size() > 16:
		variant_history.pop_front()
	return pick


## Weighted sampling without replacement (Efraimidis-Spirakis): every available variant enters the
## bag exactly once, and higher weights tend to be drawn earlier in the cycle.
func _fill_variant_bag(available: Array[StringName]) -> void:
	if not _variant_rng_seeded:
		_variant_rng.randomize()
		_variant_rng_seeded = true
	var keyed: Array = []
	for variant: StringName in available:
		var index := finisher_variants.find(variant)
		var weight: float = 1.0
		if index >= 0 and index < finisher_weights.size():
			weight = maxf(finisher_weights[index], 0.001)
		var roll: float = maxf(_variant_rng.randf(), 0.0001)
		keyed.append([-log(roll) / weight, variant])
	keyed.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for entry: Array in keyed:
		_variant_bag.append(entry[1])


## Playback speed that fits the variant's full clip into the same stage window. The original
## cinematic keeps its authored `actor_speed`; other variants scale by clip length.
func _fitted_speed(clip: StringName) -> float:
	if clip == finisher_clip or _actor_anim == null or not _actor_anim.has_animation(clip):
		return actor_speed
	var clip_len := _actor_anim.get_animation(clip).length
	if clip_len <= 0.05:
		return actor_speed
	return clampf(clip_len / maxf(duration * variant_fit_scale, 0.1), 0.4, 2.5)


## Bone count of the full-body execution actor (24-bone Meshy skeleton); checks read it.
func actor_bone_count() -> int:
	var skeleton := marine.find_child("Skeleton3D", true, false) as Skeleton3D
	return skeleton.get_bone_count() if skeleton != null else 0


## Clip the execution actor is playing (the selected variant, or the fallback when missing).
func execution_clip_name() -> StringName:
	return _actor_anim.current_animation if _actor_anim != null else &""


## Variant chosen for the current shot (may differ from execution_clip_name() before the first
## frame, or when the library fell back).
func selected_variant() -> StringName:
	return _chosen_clip


## Camera, actor and target node for checks: {"camera": Camera3D, "actor": Node3D, "bars": float}.
func stage_state() -> Dictionary:
	return {
		"camera": camera,
		"actor_visible": actor.visible,
		"bars": top_bar.anchor_bottom,
		"elapsed": elapsed,
		"contacts": contacts,
		"clip": _actor_anim.current_animation if _actor_anim != null else &"",
		"variant": _chosen_clip,
		"clip_speed": _clip_speed,
		"root_compensation": _root_comp_active,
		"root_offset": _root_world_offset,
		"actor_position": actor.global_position,
	}


func _process(delta: float) -> void:
	if not active:
		return
	# The stage clock always runs (the shot lasts `duration`); the clip clock holds during the
	# contact hit freeze so actor and victim pause together.
	elapsed += delta
	if _slowmo_left > 0.0:
		_slowmo_left -= delta / maxf(Engine.time_scale, 0.001)
		if _slowmo_left <= 0.0:
			_end_slowmo()
	if _freeze_left > 0.0:
		_freeze_left -= delta
		if _freeze_left <= 0.0:
			_set_frozen(false)
	else:
		clip_time += delta
	if not actor.visible and elapsed >= actor_reveal and elapsed < push_start:
		actor.visible = true
	_update_actor()
	_update_contacts()
	_update_camera(delta)
	_update_bars()
	if target == null or not is_instance_valid(target):
		# The victim vanished (level reset): end cleanly.
		_finish()
		return
	if elapsed >= duration:
		_finish()


func _update_actor() -> void:
	var lunge_end := lunge_clip_end / maxf(_clip_speed, 0.05)
	var k := clampf(clip_time / maxf(lunge_end, 0.01), 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)
	var pos := _actor_start.lerp(_actor_end, k)
	var to := target.global_position if target != null and is_instance_valid(target) else _actor_end
	_place_execution_lights(pos, to, (_actor_end - _actor_start).normalized())
	if not _actor_clip_ok:
		# No authored finisher: a procedural lunge, rise and chop on the whole body.
		var lift := sin(clampf(clip_time / maxf(_contact_times[0], 0.05), 0.0, 1.0) * PI) * 0.25
		pos.y += lift
	pos += _root_motion_offset()
	actor.global_position = pos


## D48-ANIM2: presentation-only root-motion compensation. Meshy's Jumping Punch moves the Hips
## 1.54 m forward inside the clip; the stage keeps the actor's staged lunge but subtracts that
## Hips travel (XZ only, relative to the clip start) so the leap stays inside the fixed shot.
## The Hips' actor-local position is used, so the measurement never includes the stage's own
## lunge; nothing in the clip, skeleton or mesh is edited.
func _root_motion_offset() -> Vector3:
	if not _root_comp_active or _actor_skeleton == null or _hips_bone < 0:
		return Vector3.ZERO
	_actor_skeleton.force_update_all_bone_transforms()
	var world: Vector3 = (
			_actor_skeleton.global_transform
			* _actor_skeleton.get_bone_global_pose(_hips_bone).origin
	)
	var basis := actor.global_transform.basis
	var local := basis.inverse() * (world - actor.global_position)
	if not _root_base_ready:
		_root_base_local = local
		_root_base_ready = true
	_root_rise = maxf(local.y - _root_base_local.y, 0.0)
	var off := local - _root_base_local
	off.y = 0.0
	_root_world_offset = basis * off
	return -_root_world_offset


## Build one execution spotlight (no shadows on gl_compatibility; shadows cost a second pass).
func _make_spot(color: Color, energy: float, reach: float, angle_deg: float) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.spot_range = reach
	light.spot_angle = angle_deg
	light.spot_attenuation = 1.2
	light.shadow_enabled = false
	light.light_cull_mask = LIGHT_LAYER
	light.visible = false
	add_child(light)
	return light


## Put the visible marine, its sword and the victim on the stage's own light layer. The hall's
## lights no longer touch them; only the warm key and cool rim do. Restored on finish.
func _apply_execution_layer() -> void:
	if not active:
		return
	for root_node: Node in [marine, target]:
		if root_node == null or not is_instance_valid(root_node):
			continue
		for node in root_node.find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			if mesh == null:
				continue
			_lit_meshes.append([mesh, mesh.layers])
			mesh.layers = LIGHT_LAYER


## Side-front warm key on both fighters plus a cool rim on the marine's shoulders/helmet.
## Positions follow the lunge; the target's executed reaction stays inside the key cone.
func _place_execution_lights(from: Vector3, to: Vector3, dir: Vector3) -> void:
	if _key_light == null or _rim_light == null:
		return
	_key_light.visible = true
	_rim_light.visible = true
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.01:
		flat = Vector3(0.0, 0.0, -1.0)
	flat = flat.normalized()
	var camera_pos := _tp_transform.origin if _tp_transform.origin != Vector3.ZERO else from - flat * camera_distance
	# Key on the camera's side of the fighters (the side the shot sees), rim from the far side.
	var view := camera_pos - from
	view.y = 0.0
	if view.length() < 0.05:
		view = -flat
	view = view.normalized()
	var side := view.cross(Vector3.UP).normalized()
	_key_light.global_position = from + view * 0.8 + side * 2.6 + Vector3.UP * 3.2
	_key_light.look_at(from + Vector3.UP * 1.2, Vector3.UP)
	_rim_light.global_position = from - view * 2.6 - side * 1.8 + Vector3.UP * 3.8
	_rim_light.look_at(from + Vector3.UP * 1.5, Vector3.UP)


func _update_contacts() -> void:
	while contacts < _contact_times.size() and clip_time >= _contact_times[contacts]:
		contacts += 1
		_on_contact(contacts)


func _on_contact(index: int) -> void:
	_freeze_left = hitstop
	_shake_left = 0.15
	if index == 1 and target != null and is_instance_valid(target):
		if target.has_method(&"play_finisher_reaction"):
			target.call(&"play_finisher_reaction")
		elif _target_anim != null:
			for clip: StringName in [&"executed", &"stagger", &"hit_front"]:
				if _target_anim.has_animation(clip):
					_target_anim.play(clip, 0.05)
					break
	_set_frozen(true)
	_spawn_spark()
	_tap_feel(index)


## D47-FEEL: let the V2 feel node punctuate the actual blade contact (short global hit-stop,
## low impact cue, one more existing gore spray). The stage still owns camera and timing.
func _tap_feel(index: int) -> void:
	var feel := get_tree().get_first_node_in_group(&"v2_feel")
	if feel != null and feel.has_method(&"execution_contact"):
		feel.call(&"execution_contact", target, index)


func _spawn_spark() -> void:
	if not ResourceLoader.exists(SPARK_PATH) or target == null or not is_instance_valid(target):
		return
	var spark := (load(SPARK_PATH) as PackedScene).instantiate() as Node3D
	add_child(spark)
	var at: Vector3 = (
			target.call(&"aim_point") if target.has_method(&"aim_point")
			else target.global_position + Vector3.UP * 1.4
	)
	var blade := grip.get_node_or_null("Chainsword/BladeEdge") as Node3D
	if blade != null and blade.global_position.distance_to(at) < 2.5:
		at = at.lerp(blade.global_position, 0.5)
	spark.global_position = at
	if spark.has_method(&"burst"):
		spark.call(&"burst", &"parried")


func _update_camera(delta: float) -> void:
	if _fp_camera == null:
		return
	var xf: Transform3D
	var fov := camera_fov
	if elapsed < pull_time:
		var k := elapsed / maxf(pull_time, 0.01)
		k = k * k * (3.0 - 2.0 * k)
		xf = _fp_camera.global_transform.interpolate_with(_tp_transform, k)
		fov = lerpf(_fp_camera.fov, camera_fov, k)
	elif elapsed < push_start:
		var hold := (elapsed - pull_time) / maxf(push_start - pull_time, 0.01)
		xf = _tp_transform
		xf.origin = _tp_transform.origin.lerp(_tp_look, hold * hold_dolly)
	else:
		var k := clampf((elapsed - push_start) / maxf(duration - push_start, 0.01), 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		var held := _tp_transform
		held.origin = _tp_transform.origin.lerp(_tp_look, hold_dolly)
		xf = held.interpolate_with(_fp_camera.global_transform, k)
		fov = lerpf(camera_fov, _fp_camera.fov, k)
		# The actor stands ahead of the helmet: hide it before the camera reaches the eye.
		if k > 0.55:
			actor.visible = false
	if _shake_left > 0.0:
		_shake_left -= delta
		var amp := shake * clampf(_shake_left / 0.15, 0.0, 1.0)
		(
				xf.origin
		) += Vector3(
				_rng.randf_range(-amp, amp),
				_rng.randf_range(-amp, amp),
				_rng.randf_range(-amp, amp)
		)
	# D48-ANIM2: follow a compensated leap upward so the hop stays inside the shot; the lift
	# fades out with the final push into the helmet.
	var lift := _leap_view_lift()
	if lift > 0.0001:
		xf.origin.y += lift
		xf = xf.looking_at(_tp_look + Vector3.UP * lift, Vector3.UP)
	camera.global_transform = xf
	camera.fov = fov


## Camera/look-at lift for the current leap rise (0 for every other variant). The lift is faded
## out just before the push back into the helmet so the original camera timeline is untouched.
func _leap_view_lift() -> float:
	if not _root_comp_active or _root_rise <= 0.0:
		return 0.0
	var lift := clampf(_root_rise * leap_view_lift, 0.0, 1.1)
	var fade_start := push_start - 0.25
	if elapsed <= fade_start:
		return lift
	if elapsed >= push_start:
		return 0.0
	return lift * (1.0 - (elapsed - fade_start) / 0.25)


func _update_bars() -> void:
	var k := 1.0
	if elapsed < letterbox_in:
		k = elapsed / maxf(letterbox_in, 0.01)
	elif elapsed > duration - letterbox_out:
		k = clampf((duration - elapsed) / maxf(letterbox_out, 0.01), 0.0, 1.0)
	_set_bars(k)


## k = 0 hides the bars; k = 1 crops the view to letterbox_aspect.
func _set_bars(k: float) -> void:
	var size := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(16, 9)
	var aspect := size.x / maxf(size.y, 1.0)
	var full := maxf(0.0, (1.0 - aspect / maxf(letterbox_aspect, 0.1)) * 0.5)
	var h := full * clampf(k, 0.0, 1.0)
	top_bar.anchor_top = 0.0
	top_bar.anchor_bottom = h
	bottom_bar.anchor_top = 1.0 - h
	bottom_bar.anchor_bottom = 1.0
	top_bar.visible = h > 0.0005
	bottom_bar.visible = h > 0.0005


## Rear-side 45° shot 4 m out, on the side with a clear view of both fighters.
func _pick_shot(from: Vector3, to: Vector3, dir: Vector3) -> void:
	_tp_look = (from + to) * 0.5 + Vector3(0.0, 1.3, 0.0)
	var best := Transform3D()
	var best_len := -1.0
	for side: float in [1.0, -1.0]:
		var back := (-dir).rotated(Vector3.UP, deg_to_rad(camera_side_degrees) * side)
		var want := from + back * camera_distance + Vector3(0.0, camera_height, 0.0)
		var reach := _clear_point(_tp_look, want)
		var length := reach.distance_to(_tp_look)
		if length > best_len + 0.25:
			best_len = length
			best = Transform3D(Basis(), reach).looking_at(_tp_look, Vector3.UP)
	_tp_transform = best


func _clear_point(look: Vector3, want: Vector3) -> Vector3:
	if not is_inside_tree():
		return want
	var query := PhysicsRayQueryParameters3D.create(look, want, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return want
	var p: Vector3 = hit["position"]
	return p + (look - p).normalized() * 0.35


## Other enemies hold their attacks for the whole shot (tokens are also paused by
## execution_started); FpsPlayer shoves the close ones when the stage finishes.
func _freeze_others() -> void:
	for node in get_tree().get_nodes_in_group(&"enemy"):
		if node == target or not is_instance_valid(node) or not node.has_method(&"apply_disarm"):
			continue
		if bool(node.call(&"is_alive")):
			node.call(&"apply_disarm", duration + 0.3)


## The sword hangs under a centimetre-scaled bone: undo the inherited scale.
func _fit_grip() -> void:
	if grip == null or grip.get_parent() == null:
		return
	var parent_scale: Vector3 = (grip.get_parent() as Node3D).global_transform.basis.get_scale()
	if parent_scale.x > 0.0001:
		grip.scale = Vector3.ONE / parent_scale


## Hit freeze: actor and victim hold their pose (clip speeds are set at play time).
func _set_frozen(frozen: bool) -> void:
	if _actor_anim != null:
		_actor_anim.speed_scale = 0.0 if frozen else 1.0
	if _target_anim != null:
		_target_anim.speed_scale = 0.0 if frozen else 1.0


## Restore the render layers even if the stage is torn down without a normal finish.
func _exit_tree() -> void:
	_restore_execution_layer()


func _restore_execution_layer() -> void:
	for entry: Array in _lit_meshes:
		if is_instance_valid(entry[0]):
			(entry[0] as MeshInstance3D).layers = int(entry[1])
	_lit_meshes.clear()


func _find_anim(node: Node) -> AnimationPlayer:
	var model := node.get_node_or_null("Model")
	if model != null:
		var direct := model.get_node_or_null("AnimationPlayer") as AnimationPlayer
		if direct != null:
			return direct
	return node.find_child("AnimationPlayer", true, false) as AnimationPlayer


func _end_slowmo() -> void:
	if _slowmo_left > -1.0 and is_equal_approx(Engine.time_scale, open_slowmo_scale):
		Engine.time_scale = 1.0
	_slowmo_left = -1.0


func _finish() -> void:
	if not active:
		return
	active = false
	set_process(false)
	_end_slowmo()
	_set_bars(0.0)
	actor.visible = false
	if _key_light != null:
		_key_light.visible = false
	if _rim_light != null:
		_rim_light.visible = false
	_restore_execution_layer()
	camera.current = false
	if _fp_camera != null and is_instance_valid(_fp_camera):
		_fp_camera.current = true
	if _view_model != null and is_instance_valid(_view_model):
		_view_model.visible = view_model_was_visible
	if _target_anim != null and is_instance_valid(_target_anim):
		_target_anim.speed_scale = 1.0
	finished.emit()

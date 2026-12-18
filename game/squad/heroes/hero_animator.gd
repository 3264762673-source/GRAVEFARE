class_name SquadHeroAnimator
extends Node
## State-driven upper/lower body animation for a SquadHero's formal model (SQ-HEROANIM).
##
## Layering uses two AnimationPlayers writing the same Skeleton3D:
##   * `player` - the asset's full-body AnimationPlayer (locomotion, jump, downed, revive);
##   * `upper`  - a second AnimationPlayer whose library holds upper-body-only clips (Spine01 and
##                above + both arms), so aim / shot / melee / skill / hit feedback plays while the
##                legs keep stepping.
## The AnimationTree bone filter had no effect on this 4.7.2 build (measured, see
## docs/execution/SQ-HEROANIM.md), so the mask lives in the derived clips
## (docs/execution/SQ-HEROANIM/tools/gen_upper_libraries.gd).
## Reads hero state and SquadEvents only; never writes gameplay.
## Locomotion clips come from hero.move_local while aiming (strafe / backpedal), otherwise "run";
## playback speed = actual horizontal speed / the clip's stride speed.
## Forward locomotion picks, from `run` and the SQ-M3FIX gait clips (gait_walk / gait_trot /
## gait_jog / gait_stride), the clip whose natural stride (`stride_mps` clip metadata) is
## closest to the actual speed, so playback stays near 1 (0.8-1.25 for 3-7.5 m/s). All gait clips
## start at the same foot phase, so a gait change keeps the normalized phase (no foot pop).
## Also mirrors the placeholder weapon mounts (hand_r/Mace, hand_l/Shield, hand_r/Tome …) onto the
## formal model's weapons of the same name, so kits keep toggling the placeholder nodes.

## Path to the formal model scene instance (HERO-*.tscn) under the hero.
@export var model_path: NodePath = ^"../Model"
## Second AnimationPlayer (upper-body-only library) that layers actions over the legs.
@export var upper_player_path: NodePath = ^"../UpperPlayer"
## Stride speeds (m/s) of the locomotion clips at playback speed 1 (SQ-ART-HEROES measurements).
## `run_stride` / `crawl_stride` are fallbacks: clips carrying `stride_mps` metadata use that.
@export var run_stride: float = 7.7
@export var strafe_fwd_stride: float = 5.2
@export var strafe_back_stride: float = 2.3
@export var run_back_stride: float = 1.3
@export var crawl_stride: float = 0.6
## Forward gait clips considered for step matching (missing clips are skipped).
@export var gait_clips: Array[StringName] = [&"gait_walk", &"gait_trot", &"gait_jog", &"gait_stride", &"run"]
## A gait change needs the new clip to be this much closer (log ratio) to the actual speed.
@export var gait_hysteresis: float = 0.06
## Below this horizontal speed (m/s) the hero idles.
@export var idle_speed: float = 0.4
@export var blend_time: float = 0.12
## Seconds a looping fire clip keeps playing after the last primary shot.
@export var fire_hold: float = 0.25
## Step-matching playback clamp (crawling needs about 2.5x).
@export var min_speed_scale: float = 0.2
@export var max_speed_scale: float = 3.0
## Alpha of the model while SUDO's stealth buff is up (presentation only; targeting unchanged).
@export var stealth_alpha: float = 0.34
## Damage at or above this share of max health plays the heavier hit reaction.
@export var heavy_hit_ratio: float = 0.18

var hero: SquadHero
var player: AnimationPlayer
var upper: AnimationPlayer
var current: StringName = &""
var upper_current: StringName = &""
## Seconds of upper-body action left (0 = the upper layer is idle).
var upper_left: float = 0.0
## Seconds of whole-body one-shot left (revive).
var body_left: float = 0.0
var _fire_left: float = 0.0
var _was_downed: bool = false
var _was_floor: bool = true
var _land_left: float = 0.0
var _last_speed: float = 1.0
var _weapons: Dictionary = {}
var _meshes: Array[MeshInstance3D] = []
var _mesh_shadows: Array[int] = []
var _stealth_on: bool = false
## Forward gaits available on this model: [{clip, stride}] sorted by stride.
var _gaits: Array[Dictionary] = []
var _gait: StringName = &""


func _ready() -> void:
	hero = get_parent() as SquadHero
	var model: Node = get_node_or_null(model_path)
	if model != null:
		player = model.get_node_or_null(^"AnimationPlayer") as AnimationPlayer
		_collect_weapons(model)
		_collect_meshes(model)
	upper = get_node_or_null(upper_player_path) as AnimationPlayer
	if upper != null:
		upper.stop()
	_collect_gaits()
	SquadEvents.skill_used.connect(_on_skill_used)
	SquadEvents.hero_revived.connect(_on_revived)
	SquadEvents.hero_damaged.connect(_on_damaged)
	SquadEvents.form_changed.connect(_on_form_changed)


func has_clip(clip: StringName) -> bool:
	return player != null and player.has_animation(clip)


## True when the upper-body library carries this action clip.
func has_upper_clip(clip: StringName) -> bool:
	return upper != null and upper.has_animation(clip)


## Whole-body (locomotion / downed) clip and upper-body action clip currently playing.
func loco_state() -> StringName:
	return current


func upper_state() -> StringName:
	return upper_current


## Playback multiplier currently applied to the locomotion layer.
func loco_speed() -> float:
	return _last_speed


## 1.0 while an upper-body action is layered over the legs, else 0.0.
func upper_weight() -> float:
	return 1.0 if upper_current != &"" and upper != null and upper.is_playing() else 0.0


## Step-matching multiplier for a horizontal speed (m/s) on the forward gait clip the animator
## would play at that speed (same hysteresis against the gait already playing).
func speed_multiplier(speed: float) -> float:
	return clampf(speed / gait_stride(_pick_gait(speed, _gait)), min_speed_scale, max_speed_scale)


## Forward gait clip whose natural stride is closest (log ratio) to `speed`.
func best_gait(speed: float) -> StringName:
	var best: StringName = &"run"
	var best_d: float = INF
	for g: Dictionary in _gaits:
		var d: float = absf(log(maxf(speed, 0.05) / float(g["stride"])))
		if d < best_d:
			best_d = d
			best = g["clip"]
	return best


## Natural ground speed (m/s) of a locomotion clip at playback 1.
func gait_stride(clip: StringName) -> float:
	for g: Dictionary in _gaits:
		if g["clip"] == clip:
			return float(g["stride"])
	if has_clip(clip) and player.get_animation(clip).has_meta(&"stride_mps"):
		return float(player.get_animation(clip).get_meta(&"stride_mps"))
	return run_stride


## True while a forward running gait (run or a gait_* clip) is playing.
func is_forward_gait() -> bool:
	return current == &"run" or String(current).begins_with("gait_")


## True while SUDO's stealth buff drives the model's transparency.
func stealth_active() -> bool:
	return _stealth_on


## Start an upper-body action clip (shot, melee swing, skill, hit); the legs keep stepping.
func play_action(clip: StringName, speed: float = 1.0) -> void:
	if upper == null or hero == null or hero.is_downed() or not hero.is_alive():
		return
	if not has_upper_clip(clip):
		return
	if clip == upper_current and upper_left > 0.0:
		return
	upper_current = clip
	upper_left = upper.get_animation(clip).length / maxf(speed, 0.01)
	_play_upper(clip, speed)


## Start a whole-body one-shot on the locomotion layer (revive).
func play_body(clip: StringName, speed: float = 1.0) -> void:
	if hero == null or player == null or not has_clip(clip):
		return
	body_left = player.get_animation(clip).length / maxf(speed, 0.01)
	_play(clip, speed, true)


func _physics_process(delta: float) -> void:
	if hero == null or player == null:
		return
	_mirror_weapons()
	_sync_stealth()
	_fire_left -= delta
	_land_left -= delta
	var downed: bool = hero.is_downed() or not hero.is_alive()
	if downed:
		_stop_upper()
		body_left = 0.0
		if not _was_downed:
			# Knocked down (or death): collapse once, then hold the resting pose.
			_play(&"downed", 1.0, true)
			_was_downed = true
			return
		if hero.is_alive() and _flat_speed() > 0.2 and has_clip(&"downed_crawl"):
			_play(&"downed_crawl", _flat_speed() / _clip_stride(&"downed_crawl", crawl_stride))
		elif current == &"downed_crawl":
			player.pause()
		elif player.is_playing() and player.current_animation_position >= player.current_animation_length * 0.9:
			player.pause()
		_was_downed = true
		return
	_was_downed = false
	if body_left > 0.0:
		body_left -= delta
		if body_left > 0.0:
			return
		current = &""
	var on_floor: bool = hero.is_on_floor()
	if not on_floor:
		if hero.velocity.y > 1.0 and _was_floor and has_clip(&"jump_start"):
			_play(&"jump_start")
		elif current != &"jump_start" or not player.is_playing():
			_play(&"jump_air")
		_was_floor = false
		_tick_upper(delta)
		return
	if not _was_floor:
		_was_floor = true
		_land_left = 0.25
		_play(&"jump_land", 1.6, true)
	if _land_left > 0.0 and _flat_speed() < idle_speed:
		_tick_upper(delta)
		return
	var speed: float = _flat_speed()
	if speed < idle_speed:
		_play(&"idle")
		_gait = &""
	else:
		var clip: StringName = _forward_gait(speed)
		var stride: float = gait_stride(clip)
		if hero.is_aiming():
			var local: Vector2 = hero.move_local.normalized()
			var angle: float = rad_to_deg(atan2(local.x, local.y))
			if absf(angle) <= 30.0:
				pass
			elif absf(angle) <= 100.0:
				clip = &"strafe_fwd_right" if angle > 0.0 else &"strafe_fwd_left"
				stride = strafe_fwd_stride
			elif absf(angle) <= 150.0:
				clip = &"strafe_back_right" if angle > 0.0 else &"strafe_back_left"
				stride = strafe_back_stride
			else:
				clip = &"run_back"
				stride = run_back_stride
		_play_loco(clip, speed / stride)
	_tick_upper(delta)


func _collect_gaits() -> void:
	_gaits.clear()
	if player == null:
		return
	for clip: StringName in gait_clips:
		if not has_clip(clip):
			continue
		var stride: float = _clip_stride(clip, run_stride if clip == &"run" else 0.0)
		if stride > 0.0:
			_gaits.append({"clip": clip, "stride": stride})
	_gaits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["stride"]) < float(b["stride"]))


func _clip_stride(clip: StringName, fallback: float) -> float:
	if has_clip(clip):
		var anim: Animation = player.get_animation(clip)
		if anim.has_meta(&"stride_mps"):
			return float(anim.get_meta(&"stride_mps"))
	return fallback


## Best forward gait with hysteresis against the gait already playing.
func _forward_gait(speed: float) -> StringName:
	_gait = _pick_gait(speed, _gait)
	return _gait


func _pick_gait(speed: float, playing: StringName) -> StringName:
	var best: StringName = best_gait(speed)
	if playing != &"" and best != playing:
		var cur_d: float = absf(log(maxf(speed, 0.05) / gait_stride(playing)))
		var new_d: float = absf(log(maxf(speed, 0.05) / gait_stride(best)))
		if cur_d - new_d < gait_hysteresis:
			best = playing
	return best


## Locomotion play that keeps the normalized foot phase when switching between gait clips.
func _play_loco(clip: StringName, speed: float) -> void:
	var keep_phase: bool = clip != current and has_clip(clip) and is_forward_gait() \
			and (clip == &"run" or String(clip).begins_with("gait_")) and player.is_playing()
	var phase: float = 0.0
	if keep_phase and player.current_animation_length > 0.0:
		phase = player.current_animation_position / player.current_animation_length
	_play(clip, speed)
	if keep_phase:
		player.seek(phase * player.current_animation_length, false)


## Upper-body layer: a held fire loop, or a timed action that falls back to the legs-only pose.
func _tick_upper(delta: float) -> void:
	if _fire_left > 0.0 and has_upper_clip(&"attack_fire"):
		if upper_current != &"attack_fire":
			upper_current = &"attack_fire"
			_play_upper(&"attack_fire", 1.0)
		upper_left = maxf(upper_left, fire_hold)
		return
	if upper_current != &"":
		upper_left -= delta
		if upper_left <= 0.0:
			_stop_upper()


func _play_upper(clip: StringName, speed: float = 1.0) -> void:
	upper.play(clip, blend_time)
	upper.seek(0.0, true)
	upper.speed_scale = clampf(speed, min_speed_scale, max_speed_scale)


func _stop_upper() -> void:
	upper_left = 0.0
	upper_current = &""
	if upper != null and upper.is_playing():
		upper.stop()


func _flat_speed() -> float:
	return Vector2(hero.velocity.x, hero.velocity.z).length()


func _play(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if not has_clip(clip):
		clip = &"idle"
		if not has_clip(clip):
			return
	if clip != current or restart or not player.is_playing():
		player.play(clip, blend_time)
		if restart:
			player.seek(0.0, true)
		current = clip
	_last_speed = clampf(speed, min_speed_scale, max_speed_scale)
	player.speed_scale = _last_speed


func _on_skill_used(who: Node3D, slot: StringName, _skill_id: StringName) -> void:
	if who != hero:
		return
	if slot == &"primary":
		_on_primary()
		return
	play_action(slot)


func _on_primary() -> void:
	if has_upper_clip(&"attack_fire"):
		_fire_left = fire_hold
		return
	var form: Variant = hero.kit.get(&"form") if hero.kit != null else null
	if form != null and StringName(form) == &"spell" and has_upper_clip(&"attack_cast"):
		play_action(&"attack_cast")
		return
	# Melee three-hit combo: the kit has already advanced combo_step past this swing.
	var steps: int = 3
	if hero.data != null and not hero.data.primary_mults.is_empty():
		steps = hero.data.primary_mults.size()
	var step: int = (int(hero.kit.combo_step) + steps - 1) % steps if hero.kit != null else 0
	play_action(StringName("attack_%d" % (step + 1)))


func _on_revived(who: Node3D, _by: Node3D) -> void:
	if who == hero:
		_was_downed = false
		play_body(&"revive")


func _on_damaged(who: Node3D, amount: float, _from: Vector3) -> void:
	if who != hero or upper == null or not hero.is_alive() or hero.is_downed():
		return
	# A hit plays on the upper body only; a committed swing keeps playing, a fire loop is cut.
	if upper_current != &"" and upper_current != &"attack_fire":
		return
	var clip: StringName = &"hit_heavy" if amount >= maxf(hero.max_health(), 1.0) * heavy_hit_ratio else &"hit"
	play_action(clip)


## PATCH form switch: the weapon-swap gesture plays on the upper body.
func _on_form_changed(who: Node3D, _form: StringName) -> void:
	if who == hero:
		play_action(&"utility")


func _collect_weapons(model: Node) -> void:
	for mount in [&"hand_r", &"hand_l", &"back"]:
		var formal: Node = model.find_child(String(mount), true, false)
		if formal == null:
			continue
		for weapon in formal.get_children():
			_weapons[weapon.name] = weapon


## Model meshes (body + mounted weapons) whose material turns translucent while stealthed.
func _collect_meshes(model: Node) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = node as MeshInstance3D
		if mesh == null:
			continue
		_meshes.append(mesh)
		_mesh_shadows.append(mesh.cast_shadow)


## SUDO stealth reads as slight transparency only: no targeting, damage or speed change.
## SQ-LOOK: the model keeps its toon material override; stealth fades the whole instance with
## GeometryInstance3D.transparency so the toon bands and rim stay while translucent.
func _sync_stealth() -> void:
	var want: bool = hero.has_buff(&"stealth")
	if want == _stealth_on:
		return
	_stealth_on = want
	for i: int in _meshes.size():
		var mesh: MeshInstance3D = _meshes[i]
		if mesh == null or not is_instance_valid(mesh):
			continue
		if not want:
			mesh.transparency = 0.0
			mesh.cast_shadow = _mesh_shadows[i]
			continue
		mesh.transparency = clampf(1.0 - stealth_alpha, 0.0, 1.0)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Placeholder mount node (kit-controlled) → formal weapon visibility.
func _mirror_weapons() -> void:
	for weapon_name in _weapons.keys():
		var formal: Node3D = _weapons[weapon_name] as Node3D
		for mount in [^"hand_r", ^"hand_l", ^"back"]:
			var proxy: Node3D = hero.get_node_or_null(NodePath("%s/%s" % [mount, weapon_name])) as Node3D
			if proxy != null:
				formal.visible = proxy.visible
				break

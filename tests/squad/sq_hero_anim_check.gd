extends SceneTree
## SQ-HEROANIM check (rendered): four heroes' upper/lower body layering, step-frequency matching,
## hit and skill feedback that do not interrupt movement, downed -> crawl -> revive continuity,
## PATCH form-switch gesture and SUDO stealth readability.
##
##   engine-cli check run --project <worktree> --label sq-heroanim --timeout 600
##     --script <worktree>/tests/squad/sq_hero_anim_check.gd
## Prints SQ_HERO_ANIM_RESULT checks=N failures=M. Screenshots in $CHECK_OUT (default
## res://docs/execution/SQ-HEROANIM/shots): <hero>_run, <hero>_aim for the four heroes.
##
## The check only drives the public contracts: `SquadHero.intent` (like BotBrain), `take_damage`,
## `use_skill`, `revive`, `add_buff` and SquadEvents. It never writes gameplay state through the
## animator, and the only health write is the deliberate lethal hit of the downed case.

const STEP := 1.0 / 60.0
## Forward gait stride speeds come from the animator (`gait_stride`, clip metadata, SQ-M3FIX).
const HEROES: Array[Dictionary] = [
	{"id": "root", "scene": "res://game/squad/heroes/HeroRoot.tscn"},
	{"id": "sudo", "scene": "res://game/squad/heroes/HeroSudo.tscn"},
	{"id": "daemon", "scene": "res://game/squad/heroes/HeroDaemon.tscn"},
	{"id": "patch", "scene": "res://game/squad/heroes/HeroPatch.tscn"},
]
## Composite player speeds the design asks for (m/s).
const SPEED_SAMPLES: Array[float] = [3.0, 5.0, 7.0]

var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _out: String = ""

var _world: Node3D
var _camera: Camera3D
## Reached through public methods / get() only: a check script runs before autoloads exist, so it
## must not name game classes (SquadHero, SquadHeroAnimator) at parse time.
var _hero: CharacterBody3D
var _anim: Node
var _skel: Skeleton3D


func _initialize() -> void:
	_out = OS.get_environment("CHECK_OUT")
	if _out.is_empty():
		_out = "res://docs/execution/SQ-HEROANIM/shots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		print("  FAIL: ", label)


func _frames(count: int) -> void:
	for i: int in count:
		await process_frame


func _ticks(count: int) -> void:
	for i: int in count:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(name + ".png")
	var image: Image = root.get_viewport().get_texture().get_image()
	image.save_png(path)
	_shots.append(path)


func _run() -> void:
	await _setup_world()
	for entry: Dictionary in HEROES:
		await _check_hero(entry)
	_finish()


func _setup_world() -> void:
	_world = Node3D.new()
	_world.name = "HeroAnimWorld"
	root.add_child(_world)
	var box := BoxShape3D.new()
	box.size = Vector3(160.0, 2.0, 160.0)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = box
	body.add_child(col)
	body.position = Vector3(0.0, -1.0, 0.0)
	_world.add_child(body)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(160.0, 2.0, 160.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.29, 0.31, 0.35)
	mat.roughness = 0.9
	mesh.surface_set_material(0, mat)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = mesh
	floor_mesh.position = Vector3(0.0, -1.0, 0.0)
	_world.add_child(floor_mesh)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(140.0), 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	_world.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.40, 0.44, 0.50)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.80, 0.86)
	env.ambient_light_energy = 0.8
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_world.add_child(world_env)
	_camera = Camera3D.new()
	_camera.fov = 52.0
	_world.add_child(_camera)
	_camera.current = true
	await _frames(4)


func _camera_on_hero() -> void:
	var base: Vector3 = _hero.global_position
	# Front-right three-quarter view: the strafe/backpedal leg motion and the upper-body pose are
	# both readable (the game camera is shoulder-behind; this is an evidence view, not gameplay).
	_camera.global_position = base + Vector3(3.3, 1.65, -2.5)
	_camera.look_at(base + Vector3(0.0, 0.95, 0.0), Vector3.UP)


func _check_hero(entry: Dictionary) -> void:
	var id: String = String(entry["id"])
	if _hero != null and is_instance_valid(_hero):
		_hero.queue_free()
		await _frames(3)
	var packed: PackedScene = load(String(entry["scene"]))
	_hero = packed.instantiate() as CharacterBody3D
	_world.add_child(_hero)
	_hero.global_position = Vector3(0.0, 0.05, 0.0)
	await _frames(8)
	_anim = _hero.get_node_or_null(^"Animator")
	_skel = _hero.find_child("Skeleton3D", true, false) as Skeleton3D
	_check(_anim != null and _anim.get(&"player") != null, "%s: animator drives the loco player" % id)
	_check(_skel != null, "%s: formal skeleton found" % id)
	if _anim == null or _anim.get(&"player") == null or _skel == null:
		return
	var upper: AnimationPlayer = _anim.get(&"upper") as AnimationPlayer
	var clips: int = upper.get_animation_list().size() if upper != null else -1
	_check(clips >= 7, "%s: upper-body layer library present (%d clips)" % [id, clips])
	var hero_data: Dictionary = {"speeds": [], "aim_deg": 0.0}

	# --- step matching: the run playback multiplier tracks the actual speed (3 / 5 / 7 m/s)
	for target: float in SPEED_SAMPLES:
		var move_speed: float = float(_hero.call(&"move_speed"))
		var drive: float = minf(target, move_speed * 0.98)
		if drive < 1.0:
			continue
		await _reset_hero()
		await _drive(Vector2(0.0, drive / move_speed), Vector3.ZERO, 1.1)
		var v: float = Vector2(_hero.velocity.x, _hero.velocity.z).length()
		var mult: float = float(_anim.call(&"loco_speed"))
		var expect: float = float(_anim.call(&"speed_multiplier", v))
		var clip: StringName = _anim.call(&"loco_state")
		_check(bool(_anim.call(&"is_forward_gait")), "%s: %.1f m/s plays a forward gait clip (%s)" % [id, target, clip])
		_check(absf(mult - expect) <= 0.05,
			"%s: %.1f m/s step match v=%.2f mult=%.3f expect=%.3f" % [id, target, v, mult, expect])
		var stride: float = float(_anim.call(&"gait_stride", clip))
		_check(absf(mult - v / stride) <= 0.06,
			"%s: %.1f m/s multiplier follows speed/stride (%.3f vs %.3f, %s %.2f m/s)" % [id, target, mult, v / stride, clip, stride])
		hero_data["speeds"].append({"target": target, "speed": snappedf(v, 0.01), "mult": snappedf(mult, 0.001)})

	# --- run screenshot
	await _reset_hero()
	await _drive(Vector2(0.0, 0.72), Vector3.ZERO, 0.55)
	_camera_on_hero()
	await _frames(2)
	await _shot("%s_run" % id)

	# --- aiming side-step: the upper body faces the crosshair while the feet step sideways
	await _reset_hero()
	# Aim offset in front of the hero (the crosshair follows it, so the step stays a pure sidestep).
	var aim: Vector3 = Vector3(0.0, 1.2, -12.0)
	await _drive(Vector2(1.0, 0.0), aim, 1.0, true)
	var off: float = _upper_body_off_crosshair(aim)
	_check(off < 15.0, "%s: aim side-step upper body off crosshair %.1f deg" % [id, off])
	var side_clip: StringName = _anim.call(&"loco_state")
	_check(side_clip == &"run" or String(side_clip).begins_with("gait_") or String(side_clip).begins_with("strafe"),
		"%s: aiming side-step uses a strafe/run clip (%s)" % [id, side_clip])
	_check(float(_anim.call(&"upper_weight")) > 0.0,
		"%s: firing layer active while strafing (%s)" % [id, _anim.call(&"upper_state")])
	hero_data["side_clip"] = String(side_clip)
	hero_data["side_upper"] = String(_anim.call(&"upper_state"))
	hero_data["aim_deg"] = snappedf(off, 0.1)
	_camera_on_hero()
	await _frames(2)
	await _shot("%s_aim" % id)

	# --- hit feedback plays on the upper body and does not stop movement
	await _reset_hero()
	await _drive(Vector2(0.0, 0.75), Vector3.ZERO, 0.7)
	await _await_upper_idle(0.8)
	var mark: Vector3 = _hero.global_position
	_hero.call(&"take_damage", float(_hero.call(&"max_health")) * 0.05,
		_hero.global_position + Vector3(0.0, 0.0, 3.0), &"sq_heroanim_check")
	await _drive(Vector2(0.0, 0.75), Vector3.ZERO, 0.08)
	_check(_anim.call(&"upper_state") == &"hit", "%s: hit reaction on the upper layer (%s)" % [id, _anim.call(&"upper_state")])
	await _drive(Vector2(0.0, 0.75), Vector3.ZERO, 0.35)
	var moved: float = _hero.global_position.distance_to(mark)
	_check(moved > 1.5, "%s: kept moving through the hit (%.2f m in 0.43 s)" % [id, moved])
	_check(bool(_anim.call(&"is_forward_gait")), "%s: legs stayed on the run gait through the hit (%s)" % [id, _anim.call(&"loco_state")])
	hero_data["hit_move_m"] = snappedf(moved, 0.01)

	# --- a skill plays on the upper body while the legs keep moving
	await _reset_hero()
	await _drive(Vector2(0.0, 0.75), Vector3.ZERO, 0.5)
	await _await_upper_idle(0.8)
	mark = _hero.global_position
	var used: bool = bool(_hero.call(&"use_skill", &"secondary"))
	_check(used, "%s: secondary skill fired for the animation check" % id)
	await _drive(Vector2(0.0, 0.75), Vector3.ZERO, 0.3)
	_check(_anim.call(&"upper_state") == &"secondary", "%s: skill animation on the upper layer (%s)" % [id, _anim.call(&"upper_state")])
	await _drive(Vector2(0.0, 0.75), Vector3.ZERO, 0.25)
	moved = _hero.global_position.distance_to(mark)
	_check(moved > 1.2, "%s: kept moving through the skill (%.2f m in 0.55 s)" % [id, moved])
	hero_data["skill_move_m"] = snappedf(moved, 0.01)

	# --- downed -> crawl -> revive -> locomotion
	await _reset_hero()
	await _drive(Vector2(0.0, 0.2), Vector3.ZERO, 0.3)
	await _drive(Vector2.ZERO, Vector3.ZERO, 0.5)
	_hero.call(&"take_damage", float(_hero.call(&"max_health")) * 10.0,
		_hero.global_position + Vector3(0.0, 0.0, 3.0), &"sq_heroanim_check")
	await _frames(3)
	_check(bool(_hero.call(&"is_downed")), "%s: lethal damage downs the hero" % id)
	_check(_anim.call(&"loco_state") == &"downed", "%s: collapse clip while downed (%s)" % [id, _anim.call(&"loco_state")])
	_check(float(_anim.call(&"upper_weight")) == 0.0, "%s: upper layer stops while downed" % id)
	await _drive(Vector2(0.0, 1.0), Vector3.ZERO, 0.7)
	_check(_anim.call(&"loco_state") == &"downed_crawl", "%s: crawl loop while downed and moving (%s)" % [id, _anim.call(&"loco_state")])
	_hero.call(&"revive", null, 0.5)
	await _frames(2)
	_check(_anim.call(&"loco_state") == &"revive", "%s: revive clip right after being helped up (%s)" % [id, _anim.call(&"loco_state")])
	_check(not bool(_hero.call(&"is_downed")), "%s: no longer downed after the revive" % id)
	await _drive(Vector2(0.0, 1.0), Vector3.ZERO, 1.1)
	_check(bool(_anim.call(&"is_forward_gait")), "%s: back to locomotion after the revive (%s)" % [id, _anim.call(&"loco_state")])
	hero_data["revive_ok"] = bool(_anim.call(&"is_forward_gait"))

	# --- SUDO stealth readability (presentation only)
	if id == "sudo":
		_hero.call(&"add_buff", &"stealth", 3.0)
		await _frames(4)
		_check(bool(_anim.call(&"stealth_active")), "sudo: stealth turns the model translucent")
		_check(not bool(_hero.call(&"is_targetable")), "sudo: stealth still hides the hero from targeting")
		var alpha: float = _ghost_alpha()
		_check(alpha > 0.0 and alpha < 1.0, "sudo: stealth material alpha %.2f" % alpha)
		_hero.call(&"clear_buff", &"stealth")
		await _frames(4)
		_check(not bool(_anim.call(&"stealth_active")), "sudo: stealth visual cleared when the buff ends")

	# --- PATCH form switch gesture + mirrored weapon swap
	if id == "patch":
		await _reset_hero()
		var kit: Object = _hero.get(&"kit")
		kit.call(&"set_form", &"hammer")
		await _frames(3)
		_check(_anim.call(&"upper_state") == &"utility", "patch: form switch gesture on the upper layer (%s)" % _anim.call(&"upper_state"))
		_check(_weapon_visible("Mace") and _weapon_visible("Shield"), "patch: hammer form shows mace + shield")
		kit.call(&"set_form", &"spell")
		await _frames(3)
		_check(_weapon_visible("Tome"), "patch: spell form shows the tome")

	_data[id] = hero_data


## Reset the hero to a clean standing state at the origin with no intent.
func _reset_hero() -> void:
	_hero.global_position = Vector3(0.0, 0.05, 0.0)
	_hero.velocity = Vector3.ZERO
	var intent: Object = _hero.get(&"intent")
	intent.call(&"clear")
	_hero.set(&"health", float(_hero.call(&"max_health")))
	_hero.call(&"refresh_skills")
	await _ticks(6)


## Drive the hero for `seconds` with a local move vector, optionally aiming and firing.
func _drive(move: Vector2, aim: Vector3, seconds: float, primary: bool = false) -> void:
	var ticks: int = maxi(1, int(round(seconds / STEP)))
	var intent: Object = _hero.get(&"intent")
	for i: int in ticks:
		intent.set(&"move", move)
		intent.set(&"primary", primary)
		# `aim` is an offset from the hero so the crosshair stays in front while the hero moves.
		intent.set(&"aim_point", _hero.global_position + aim if aim != Vector3.ZERO else Vector3.ZERO)
		await physics_frame


## Wait (up to `seconds`) for the upper-body layer to fall back to the legs-only pose.
func _await_upper_idle(seconds: float) -> void:
	var ticks: int = maxi(1, int(round(seconds / STEP)))
	for i: int in ticks:
		if _anim.call(&"upper_state") == &"":
			return
		await physics_frame


func _bone(bone_name: String) -> Vector3:
	return _skel.global_transform * _skel.get_bone_global_pose(_skel.find_bone(bone_name)).origin


## Angle (deg) between the head's forward axis and the crosshair direction.
func _upper_body_off_crosshair(aim: Vector3) -> float:
	var fwd: Vector3 = _bone("headfront") - _bone("Head")
	fwd.y = 0.0
	var want: Vector3 = aim
	want.y = 0.0
	if fwd.length() < 0.0001 or want.length() < 0.0001:
		return 180.0
	return rad_to_deg(fwd.normalized().angle_to(want.normalized()))


## Alpha of the first overridden model material (-1 when the model is not translucent).
func _ghost_alpha() -> float:
	# SQ-LOOK: stealth keeps the toon material and fades the instance (GeometryInstance3D.transparency).
	for mesh in _hero.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = mesh as MeshInstance3D
		if mi == null:
			continue
		if mi.transparency > 0.0:
			return 1.0 - mi.transparency
		if mi.material_override == null:
			continue
		var mat := mi.material_override as StandardMaterial3D
		if mat != null:
			return mat.albedo_color.a
	return -1.0


## Visibility of one formal weapon attached to the model's hand/back mounts.
func _weapon_visible(weapon: String) -> bool:
	var model: Node = _hero.get_node_or_null(^"Model")
	if model == null:
		return false
	var node: Node3D = model.find_child(weapon, true, false) as Node3D
	return node != null and node.visible


func _finish() -> void:
	if _hero != null and is_instance_valid(_hero):
		_hero.queue_free()
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_HERO_ANIM_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}, "  "))
			file.close()
	for i: int in 4:
		await process_frame
	quit(0 if _failures.is_empty() else 1)

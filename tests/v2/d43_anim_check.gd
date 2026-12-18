extends SceneTree
## D-43-ANIM: verify the authored V2-MARINE block / parry / execution clips and their real-input
## wiring. Run rendered (screenshots and the finisher camera need a renderer):
##   engine-cli check run --project <game> --script <game>/tests/v2/d43_anim_check.gd \
##     --resolution 1280x720 --label D43-ANIM
## Prints D43_ANIM_RESULT checks=N failures=M.
##
## Evidence: the V2-MARINE block/parry clips are Meshy tasks selected from the animation catalog
## (Block1 138, Sword Parry 147) and retargeted onto the existing 24-bone skeleton; execution is
## the already-authored finisher_cinematic clip (also aliased `execution` in the library). The
## first-person V2-ARMS rig has no guard/parry clip, so view_model reuses its authored
## `idle_axe` guard and `swing_axe` parry clips. No keyframes are authored here.

const Util = preload("res://tests/doom/check_util.gd")
const MARINE_SCENE := "res://assets/models/V2-MARINE/V2-MARINE.tscn"
const MARINE_LIB := "res://assets/models/V2-MARINE/v2_marine_anims.tres"

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var enemies: Node
var home := Vector3(30, 0.05, 40.5)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_library_checks()
	await _marine_clip_checks()
	await _enter_mission()
	await _first_person_checks()
	await _execution_checks()
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0")
	u.finish("D43_ANIM_RESULT")


# ---------- clip contract ----------


func _library_checks() -> void:
	var lib := load(MARINE_LIB) as AnimationLibrary
	u.check(lib != null, "V2-MARINE animation library loads")
	if lib == null:
		return
	for clip: StringName in [&"block", &"parry", &"execution"]:
		u.check(lib.has_animation(clip), "library has %s" % clip)
	if not lib.has_animation(&"block") or not lib.has_animation(&"parry") or not lib.has_animation(&"execution"):
		return
	var block := lib.get_animation(&"block")
	var parry := lib.get_animation(&"parry")
	var execution := lib.get_animation(&"execution")
	u.check(absf(block.length - 3.4666667) < 0.01, "block length %.3f s" % block.length)
	u.check(block.loop_mode == Animation.LOOP_LINEAR, "block loops")
	u.check(absf(parry.length - 1.8333334) < 0.01, "parry length %.3f s" % parry.length)
	u.check(parry.loop_mode == Animation.LOOP_NONE, "parry is one-shot")
	u.check(absf(execution.length - 1.3) < 0.01, "execution length %.3f s" % execution.length)
	u.check(execution.loop_mode == Animation.LOOP_NONE, "execution is one-shot")
	u.check(
			lib.has_animation(&"finisher_cinematic")
			and lib.get_animation(&"finisher_cinematic") == execution,
			"execution aliases the authored finisher_cinematic clip"
	)
	for clip: StringName in [&"block", &"parry"]:
		var anim := lib.get_animation(clip)
		var paths_ok := anim.get_track_count() > 0
		for i in anim.get_track_count():
			if not String(anim.track_get_path(i)).begins_with("Armature/Skeleton3D:"):
				paths_ok = false
		u.check(paths_ok, "%s tracks target the V2-MARINE skeleton" % clip)
		u.check(anim.get_track_count() >= 24, "%s carries a full-body channel set (%d)" % [clip, anim.get_track_count()])


# ---------- authored clips drive the 24-bone actor ----------


func _marine_clip_checks() -> void:
	var scene := load(MARINE_SCENE) as PackedScene
	var actor := scene.instantiate() as Node3D
	root.add_child(actor)
	await process_frame
	await process_frame
	var skeleton := actor.find_child("Skeleton3D", true, false) as Skeleton3D
	var anim := actor.get_node_or_null("AnimationPlayer") as AnimationPlayer
	u.check(skeleton != null, "V2-MARINE skeleton found")
	u.check(skeleton != null and skeleton.get_bone_count() == 24, "V2-MARINE has the 24-bone skeleton")
	u.check(anim != null, "V2-MARINE AnimationPlayer found")
	if skeleton == null or anim == null:
		actor.queue_free()
		return
	var bone := skeleton.find_bone("RightArm")
	u.check(bone >= 0, "RightArm bone exists")
	for clip: StringName in [&"block", &"parry"]:
		u.check(anim.has_animation(clip), "scene player sees %s" % clip)
		if not anim.has_animation(clip):
			continue
		anim.play(clip, 0.0)
		anim.seek(0.3, true)
		await process_frame
		var a := skeleton.get_bone_global_pose(bone)
		anim.seek(1.2, true)
		await process_frame
		var b := skeleton.get_bone_global_pose(bone)
		var moved := a.origin.distance_to(b.origin) > 0.005
		var turned := a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion()) > 0.03
		u.check(moved or turned, "%s actually poses the 24-bone skeleton" % clip)
		u.check(anim.current_animation == clip, "%s is the current actor clip" % clip)
	anim.stop()
	actor.queue_free()
	await process_frame


# ---------- real mission input ----------


func _enter_mission() -> void:
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	var level: Node = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(4)
	player = game.get("player")
	intent = player.get("intent")
	enemies = level.get_node("Enemies")
	for node in enemies.get_children():
		node.queue_free()
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	player.set(&"defence_enabled", true)
	player.call(&"set_input_owner", &"desktop")
	await u.frames(4)


func _place_player() -> void:
	player.global_position = home
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.set(&"velocity", Vector3.ZERO)
	player.call(&"set_armor_capacity", 100.0)
	player.set(&"armor", 90.0)
	player.set(&"health", 100.0)
	player.set(&"invulnerable", false)
	if intent.has_method(&"clear"):
		intent.call(&"clear")


func _first_person_checks() -> void:
	_place_player()
	await u.frames(20)
	var view_model: Node3D = player.get("view_model")
	u.check(view_model != null and view_model.visible, "first-person view model visible")
	_key(KEY_Q, true)
	await u.frames(12)
	u.check(bool(player.call(&"is_blocking")), "Q held starts block")
	u.check(bool(player.call(&"in_parry_window")), "Q press opens the parry window")
	var pose: Dictionary = view_model.call(&"defence_pose")
	u.check(float(pose.get("guard", 0.0)) > 0.5, "defence_pose reports a guard")
	var anim: AnimationPlayer = view_model.get("anim")
	u.check(anim != null, "V2-ARMS animation player exists")
	if anim != null:
		u.check(
				anim.current_animation == &"idle_axe",
				"block plays the authored V2-ARMS guard clip (%s)" % anim.current_animation
		)
	await u.screenshot("d43_block")
	# A real attack resolved inside the Q window: parried, and the authored swing plays.
	var attacker := Node3D.new()
	attacker.name = "D43Attacker"
	root.add_child(attacker)
	attacker.global_position = player.global_position - player.global_basis.z * 1.2
	u.check(
			String(player.call(&"resolve_enemy_attack", attacker, 10.0, &"parry", &"d43_test")) == "parried",
			"attack inside the Q window is parried"
	)
	await u.frames(2)
	if anim != null:
		u.check(
				anim.current_animation == &"swing_axe",
				"parry plays the authored V2-ARMS swing (%s)" % anim.current_animation
		)
	await u.screenshot("d43_parry")
	await u.frames(40)
	if anim != null:
		u.check(
				anim.current_animation == &"idle_axe",
				"after the parry the guard clip resumes (%s)" % anim.current_animation
		)
	# Timing and damage contract: the window closes, a plain hit is only a block at 20 %.
	await u.frames(30)
	u.check(not bool(player.call(&"in_parry_window")), "parry window closes while Q stays held")
	var before := float(player.get("armor"))
	var result := String(player.call(&"resolve_enemy_attack", attacker, 10.0, &"normal", &"d43_test"))
	var after := float(player.get("armor"))
	u.check(result == "blocked", "attack outside the window is blocked (%s)" % result)
	u.check(absf((before - after) - 2.0) < 0.05, "block still takes 20%% (%.2f damage)" % (before - after))
	u.check(is_equal_approx(float(player.get("block_damage_multiplier")), 0.2), "block multiplier unchanged")
	u.check(is_equal_approx(float(player.get("parry_armor")), 15.0), "parry armour reward unchanged")
	_key(KEY_Q, false)
	await u.frames(6)
	u.check(not bool(player.call(&"is_blocking")), "releasing Q ends the block")
	attacker.queue_free()
	await u.frames(2)


func _execution_checks() -> void:
	for node in enemies.get_children():
		node.queue_free()
	_place_player()
	await u.frames(6)
	var target := Node3D.new()
	target.name = "D43ExecutionDummy"
	target.set_script(_dummy_script())
	target.add_to_group(&"enemy")
	target.set(&"model_scale", 1.0)
	# A visible xeno body makes the contact frame readable; AI/process stays off.
	var visual := (load("res://assets/models/V2-XENO/V2-XENO.tscn") as PackedScene).instantiate() as Node3D
	visual.name = "Model"
	target.add_child(visual)
	enemies.add_child(target)
	target.global_position = home + Vector3(0.0, 0.0, -2.0)
	await u.frames(4)
	u.check(bool(target.call(&"is_executable")), "execution dummy is executable")
	u.check(player.call(&"find_execution_target") != null, "F has an execution target in reach")
	_key(KEY_F, true)
	await u.frames(4)
	_key(KEY_F, false)
	u.check(
			String(player.get("execution_kind")) == "cinematic",
			"F starts the cinematic execution (%s)" % player.get("execution_kind")
	)
	var stage: Node = player.get("_execution_stage")
	u.check(stage != null and stage.scene_file_path == "res://game/v2/finisher/FinisherStage.tscn",
			"real FinisherStage instanced")
	if stage == null:
		return
	await u.frames(16)
	var stage_cam: Camera3D = stage.get_node("Camera")
	u.check(root.get_viewport().get_camera_3d() == stage_cam, "third-person execution camera is current")
	u.check(bool(stage.get("active")), "execution stage active")
	u.check(stage.get_node("Actor").visible, "full-body V2-MARINE actor visible")
	u.check(int(stage.call(&"actor_bone_count")) == 24, "execution actor uses the 24-bone skeleton")
	u.check(
			String(stage.call(&"execution_clip_name")) in ["finisher_cinematic", "execution"],
			"execution actor plays the authored clip (%s)" % stage.call(&"execution_clip_name")
	)
	u.check(not (player.get("view_model") as Node3D).visible, "first-person view model hidden during execution")
	u.check(
			float((stage.get_node("Letterbox/Top") as Control).anchor_bottom) > 0.02,
			"execution letterbox shown"
	)
	# Execution lighting comes from FinisherStage itself (warm key + cool rim).
	await u.frames(2)
	await u.screenshot("d43_execution")
	u.check(bool(player.get("locked")) and bool(player.get("invulnerable")), "player locked and invulnerable")
	u.check(
			String(player.call(&"resolve_enemy_attack", target, 20.0, &"normal", &"d43_test")) == "immune",
			"damage judgement frozen during execution"
	)
	var fp_cam: Camera3D = player.get("camera")
	var guard: int = 0
	while String(player.get("execution_kind")) == "cinematic" and guard < 220:
		await u.frames(1)
		guard += 1
	u.check(String(player.get("execution_kind")) == "none", "execution finishes")
	u.check(root.get_viewport().get_camera_3d() == fp_cam, "first-person camera restored")
	u.check((player.get("view_model") as Node3D).visible, "view model restored")
	u.check(player.get("_execution_stage") == null or not is_instance_valid(player.get("_execution_stage")),
			"stage freed")
	target.queue_free()
	await u.frames(2)


func _dummy_script() -> GDScript:
	var script := GDScript.new()
	script.source_code = """extends Node3D
var model_scale: float = 1.0
func finisher_kind() -> StringName: return &"cinematic"
func execution_is_lethal() -> bool: return false
func is_executable() -> bool: return true
func is_alive() -> bool: return true
func begin_execution(_p: Node3D) -> void: pass
func on_execution_finished(_p: Node3D) -> void: pass
func aim_point() -> Vector3: return global_position + Vector3.UP * 1.4
func apply_disarm(_s: float) -> void: pass
func shove(_v: Vector3, _s: float) -> void: pass
"""
	script.reload()
	return script


func _key(physical: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = physical
	ev.pressed = pressed
	Input.parse_input_event(ev)

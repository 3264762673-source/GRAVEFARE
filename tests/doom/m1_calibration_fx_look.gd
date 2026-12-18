extends SceneTree
## ROLE-05-ART rendered review: real first-person axe / laser-axe calibration frames at 1280x720,
## then the same effect resized to a 844x390 phone landscape window in the same run.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_calibration_fx_look.gd --label ROLE-05-ART-look
## Frames captured: start, 55% step, completion, cancel, laser flow and one per chapter tint.
## Screenshots land in $CHECK_OUT; copy the reviewed set to docs/execution/ROLE-05-ART/.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: CharacterBody3D
var weapons: Node
var director: Node
var fx: Node3D
var intent: Object
var bus: Node
var shots: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	root.size = Vector2i(1280, 720)
	bus = root.get_node("CombatEvents")
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as CharacterBody3D
	weapons = player.get_node("Weapons")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	var tutorial: Node = game.get("tutorial") as Node
	if tutorial != null and bool(tutorial.get("active")):
		tutorial.call(&"stop")
	director = game.get_node("EffectsDirector") as Node
	fx = director.get_node_or_null("CalibrationFX") as Node3D
	var level: Node3D = game.get("level") as Node3D
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node3D).global_position = Vector3(90, 0, 90)
		(enemy as Node).set("target", null)
	await u.frames(6)
	u.check(fx != null, "CalibrationFX is mounted for the rendered review")

	await _axe_sequence()
	await _laser_sequence()
	await _cancel_sequence()
	await _chapter_frames()
	await _phone_frames()

	u.data["shots"] = shots
	u.finish("M1_CALIBRATION_FX_LOOK_RESULT")


func _axe_sequence() -> void:
	await _select_axe()
	var steps_before: int = int(fx.get("step_count"))
	var finishes_before: int = int(fx.get("finish_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	await _shot("axe_start")
	await _wait_for(func() -> bool: return int(fx.get("step_count")) > steps_before, 90)
	await _shot("axe_step")
	await _wait_for(func() -> bool: return int(fx.get("finish_count")) > finishes_before, 150)
	await _shot("axe_finish")
	await u.frames(30)
	u.check(not fx.visible, "the axe effect is gone before the next capture")


func _laser_sequence() -> void:
	player.set(&"overclock", float((player.get("balance") as Object).get("overclock_max")))
	player.call(&"start_overclock")
	await u.frames(8)
	var steps_before: int = int(fx.get("step_count"))
	var finishes_before: int = int(fx.get("finish_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	await _shot("laser_start")
	await _wait_for(func() -> bool: return int(fx.get("step_count")) > steps_before, 120)
	await _shot("laser_step")
	await _wait_for(func() -> bool: return int(fx.get("finish_count")) > finishes_before, 180)
	await _shot("laser_finish")
	await u.frames(40)
	u.check(not fx.visible, "the laser flow is gone before the cancel capture")
	if bool(player.call(&"overclock_active")):
		player.set(&"overclock_remaining", 0.01)
		await u.frames(8)


func _cancel_sequence() -> void:
	weapons.call(&"select_slot", 1)
	await u.frames(20)
	intent.set(&"reload", true)
	await u.frames(6)
	intent.set(&"reload", false)
	intent.set(&"weapon_slot", 2)
	await u.frames(1)
	await _shot("axe_cancel")
	intent.set(&"weapon_slot", 0)
	await u.frames(20)
	u.check(not fx.visible, "the cancelled effect leaves no residue in the review")


func _chapter_frames() -> void:
	var game_state: Node = root.get_node_or_null(^"GameState")
	for chapter: int in [1, 2, 3, 4]:
		if game_state != null:
			game_state.set(&"chapter_theme", load("res://game/data/chapters/c%d.tres" % chapter))
		director.call(&"set_chapter", chapter)
		bus.reload_started.emit(&"axe", false)
		await u.frames(20)
		await _shot("chapter_c%d" % chapter)
		bus.weapon_switched.emit(&"glock")
		await u.frames(20)


func _phone_frames() -> void:
	root.size = Vector2i(844, 390)
	await u.frames(8)
	weapons.call(&"select_slot", 1)
	await u.frames(10)
	var steps_before: int = int(fx.get("step_count"))
	var finishes_before: int = int(fx.get("finish_count"))
	intent.set(&"reload", true)
	await u.frames(3)
	intent.set(&"reload", false)
	await _shot("phone_axe_start")
	await _wait_for(func() -> bool: return int(fx.get("step_count")) > steps_before, 90)
	await _shot("phone_axe_step")
	await _wait_for(func() -> bool: return int(fx.get("finish_count")) > finishes_before, 150)
	await _shot("phone_axe_finish")
	await u.frames(30)
	u.check(not fx.visible, "the phone frame clears the effect before the run ends")


func _select_axe() -> void:
	weapons.call(&"select_slot", 1)
	await u.frames(20)


func _shot(shot_name: String) -> void:
	var path: String = await u.screenshot(shot_name)
	if path != "":
		shots.append(path)
		var evidence: String = "res://docs/execution/ROLE-05-ART/%s.png" % shot_name
		DirAccess.copy_absolute(path, ProjectSettings.globalize_path(evidence))


func _wait_for(predicate: Callable, max_frames: int) -> int:
	var frames: int = 0
	while frames < max_frames and not bool(predicate.call()):
		await u.frames(1)
		frames += 1
	return frames

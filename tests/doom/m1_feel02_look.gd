extends SceneTree
## FEEL-02 rendered review: real first-person frames right after a Glock hit, an AK burst, an
## MP-133 blast and an axe contact, at 1280x720 and (with `-- mobile`) a phone landscape window.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_feel02_look.gd --label FEEL-02-look
## Screenshots land in $CHECK_OUT; copy the reviewed set to docs/execution/FEEL-02/.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var weapons: Node
var camera: Camera3D
var feedback: Node
var punch: Node
var intent: Object
var bus: Node
var hits: Array = []
var mobile: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	mobile = "mobile" in OS.get_cmdline_user_args()
	if mobile:
		root.size = Vector2i(844, 390)
	bus = root.get_node("CombatEvents")
	bus.hit_landed.connect(func(info: Object) -> void: hits.append(String(info.get("weapon_id"))))
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as CharacterBody3D
	level = game.get("level") as Node3D
	weapons = player.get_node("Weapons")
	camera = player.get_node("Head/Camera") as Camera3D
	feedback = game.get_node("FeedbackDirector")
	punch = game.find_child("ShotPunch", true, false)
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	for enemy in level.call(&"members", &"enemy"):
		var e := enemy as Node3D
		e.global_position = Vector3(90, 0, 90)
		e.set("target", null)
	await u.frames(6)

	var tag: String = "phone_" if mobile else ""
	await _capture_idle(tag)
	await _capture_gun(tag, &"glock17", 3.0, 2)
	if not mobile:
		await _capture_gun(tag, &"ak74n", 4.0, 5)
	await _capture_gun(tag, &"mp133", 2.6, 4)
	await _capture_axe(tag)
	u.finish("M1_FEEL02_LOOK_RESULT")


func _capture_idle(tag: String) -> void:
	var enemy := _place_enemy(480)
	await u.frames(3)
	_aim_at(enemy.call(&"aim_point"))
	await u.frames(4)
	var path: String = await u.screenshot(tag + "idle")
	u.data[tag + "idle"] = {"path": path, "fov": camera.fov,
			"viewport": [root.size.x, root.size.y]}
	enemy.queue_free()
	await u.frames(2)


func _capture_gun(tag: String, id: StringName, distance: float, frames: int) -> void:
	await _select(id)
	var enemy := _place_enemy(600, distance)
	await u.frames(3)
	_aim_at(enemy.call(&"aim_point"))
	await u.frames(3)
	hits.clear()
	intent.set(&"fire_pressed", true)
	for i in 4:
		await physics_frame
		if not hits.is_empty():
			break
	intent.set(&"fire_pressed", false)
	var shots: Array = []
	for i in frames:
		var path: String = await u.screenshot("%s%s_f%02d" % [tag, String(id), i])
		shots.append({"path": path, "scale": Engine.time_scale,
				"feel": (feedback.get(&"last_hit_feel") as Dictionary).duplicate(),
				"kick_deg": rad_to_deg((feedback.get(&"_kick") as Vector2).length()),
				"flash": float(punch.call(&"flash_level")) if punch != null else 0.0})
		await process_frame
	u.data[tag + String(id)] = {"distance": distance, "shots": shots}
	var felt := false
	for shot in shots:
		if String((shot as Dictionary).get("feel", {}).get("weapon", "")) == String(id):
			felt = true
	u.check(felt, "%s frames carry the %s hit feel" % [tag, String(id)])
	enemy.queue_free()
	await u.frames(20)
	feedback.call(&"reset")


func _capture_axe(tag: String) -> void:
	await _select(&"glock17")
	var enemy := _place_enemy(600, 1.6)
	await u.frames(3)
	_aim_at(enemy.call(&"aim_point"))
	await u.frames(3)
	hits.clear()
	intent.set(&"melee", true)
	await u.frames(2)
	intent.set(&"melee", false)
	var waited := 0
	while hits.is_empty() and waited < 30:
		await physics_frame
		waited += 1
	var shots: Array = []
	for i in 5:
		var path: String = await u.screenshot("%saxe_contact_f%02d" % [tag, i])
		shots.append({"path": path, "scale": Engine.time_scale,
				"feel": (feedback.get(&"last_hit_feel") as Dictionary).duplicate(),
				"roll": float(camera.call(&"roll_degrees")),
				"kick_deg": rad_to_deg((feedback.get(&"_kick") as Vector2).length())})
		await process_frame
	u.data[tag + "axe"] = {"shots": shots}
	var max_roll := 0.0
	var saw_axe := false
	for shot in shots:
		var s: Dictionary = shot as Dictionary
		max_roll = maxf(max_roll, absf(float(s.get("roll", 0.0))))
		if String((s.get("feel") as Dictionary).get("weapon", "")) == "axe":
			saw_axe = true
	u.check(saw_axe, "%s axe frames carry the axe contact feel" % tag)
	u.check(max_roll > 0.4, "%s axe contact shows a directional camera roll" % tag)
	enemy.queue_free()
	await u.frames(20)
	feedback.call(&"reset")


# ---------------------------------------------------------------- helpers

func _place_enemy(health: float, distance: float = 3.0) -> Node3D:
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		(e as Node3D).global_position = Vector3(90, 0, 90)
		(e as Node3D).set("target", null)
	var enemy: Node3D = enemies[0] as Node3D
	enemy.set("health", health)
	enemy.set("target", null)
	enemy.global_position = player.global_position + _forward() * distance
	enemy.rotation.y = atan2(-_forward().x, -_forward().z)
	return enemy


func _forward() -> Vector3:
	var forward := -player.global_basis.z
	forward.y = 0.0
	return forward.normalized()


func _select(id: StringName) -> void:
	for slot in 4:
		var data: Object = weapons.call(&"weapon_in_slot", slot + 1)
		if data != null and String(data.get("id")) == String(id):
			weapons.call(&"select_slot", slot + 1)
			break
	await u.frames(20)


func _aim_at(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch

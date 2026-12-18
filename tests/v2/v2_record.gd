extends SceneTree
## V2-AC-10 continuous recording driver: one uninterrupted run from the main menu through the
## intro, the approach fight, the relay hold, the gate breach and the evac to the results screen.
## A scripted marine (auto-aim bolter + chainsword when close, invulnerable so the take finishes;
## the death path is covered by v2_flow) plays it with intent input. Run with --write-movie:
##   $GODOT_BIN --path <game> --write-movie <out>.avi --fixed-fps 30 --resolution 1280x720 --script res://tests/v2/v2_record.gd
## Prints V2_RECORD_RESULT. The movie is a presentation record, not a pass/fail gate.

const Util = preload("res://tests/doom/check_util.gd")

var player: CharacterBody3D
var camera: Camera3D
var intent: Object
var _melee_cd: float = 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	await _wait(1.5)
	(menus.call(&"start_mission_button") as Button).pressed.emit()
	await _wait(0.2)
	while bool(game.call(&"v2_intro_playing")):
		await process_frame
	player = game.get("player")
	camera = player.get("camera")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var level: Node3D = game.get("level")
	var mission: Node = level.get_node("Mission")
	var relay: Node3D = mission.get("relay")
	# Approach: walk up the nave fighting the feeding pack.
	var t := 0.0
	while player.global_position.distance_to(relay.global_position) > 3.2 and t < 40.0:
		var engaged := _fight(5.0)
		if not engaged:
			_walk_toward(relay.global_position)
		await process_frame
		t += 1.0 / 30.0
	intent.set(&"move", Vector2.ZERO)
	_face(relay.global_position + Vector3(0, 1.2, 0))
	await _wait(0.3)
	intent.set(&"interact", true)
	await _wait(0.5)
	# Hold the relay and fight the waves until the evac opens.
	t = 0.0
	while mission.get("phase") != &"evac" and t < 90.0:
		if player.global_position.distance_to(relay.global_position) > 4.5:
			_walk_toward(relay.global_position)
		else:
			intent.set(&"move", Vector2.ZERO)
		_fight(30.0)
		await process_frame
		t += 1.0 / 30.0
	# Run for the evac door.
	var evac: Node3D = mission.get("evac")
	t = 0.0
	while not bool(menus.call(&"v2_end_visible")) and t < 30.0:
		_walk_toward(evac.global_position + Vector3(0, 0, -1.5))
		_fight(2.5)
		await process_frame
		t += 1.0 / 30.0
	intent.call(&"clear")
	await _wait(3.0)
	u.data["won"] = bool(menus.call(&"v2_end_visible"))
	u.data["stats"] = mission.get("stats")
	u.check(bool(u.data["won"]), "the take reached the results screen")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_RECORD_RESULT")


func _wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var frames := int(seconds * 30.0)
	for i in maxi(frames, 1):
		await process_frame


func _face(point: Vector3) -> void:
	var to := point - camera.global_position
	player.rotation.y = lerp_angle(player.rotation.y, atan2(-to.x, -to.z), 0.35)
	var flat := Vector2(to.x, to.z).length()
	player.set(&"pitch", clampf(atan2(to.y, flat), -0.6, 0.6))


func _walk_toward(point: Vector3) -> void:
	_face(Vector3(point.x, camera.global_position.y, point.z))
	intent.set(&"move", Vector2(0, 1))
	intent.set(&"fire", false)


## Aim at the nearest visible live xeno within `radius`; fire, or swing when it is close.
func _fight(radius: float) -> bool:
	_melee_cd = maxf(0.0, _melee_cd - 1.0 / 30.0)
	var best: Node3D = null
	var best_d := radius
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null or not e.has_method(&"is_alive") or not bool(e.call(&"is_alive")):
			continue
		var d := e.global_position.distance_to(player.global_position)
		if d < best_d:
			best_d = d
			best = e
	if best == null:
		intent.set(&"fire", false)
		return false
	_face(best.call(&"aim_point") as Vector3)
	if best_d < 2.6 and _melee_cd <= 0.0:
		intent.set(&"melee", true)
		_melee_cd = 0.9
		intent.set(&"fire", false)
	else:
		intent.set(&"fire", true)
		var weapons: Object = player.get("weapons")
		if int((weapons.get("magazine") as Dictionary).get(&"bolter", 0)) <= 0:
			intent.set(&"reload", true)
	return true

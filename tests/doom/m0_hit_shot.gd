extends SceneTree
## Rendered capture of the hit moment: a Scroller 3.5 m ahead takes a Glock body shot; frames
## are captured right after the shot to show the flash, blood and camera kick.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_hit_shot.gd --label IMP-01

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main()
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var hits: Array = []
	root.get_node("CombatEvents").hit_landed.connect(func(info: Object) -> void: hits.append(info.get("tier")))
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		e.global_position = Vector3(60, 0, 60)
	var a: Node3D = enemies[0]
	var forward := -player.global_basis.z
	forward.y = 0.0
	a.global_position = player.global_position + forward.normalized() * 3.5
	a.rotation.y = atan2(forward.x, forward.z)
	await u.frames(10)
	var eye: Vector3 = player.call(&"eye_position")
	var to := a.global_position + Vector3(0, 1.75, 0) - eye
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	intent.set(&"fire_pressed", true)
	await physics_frame
	await physics_frame
	u.data["shot_hit_0"] = await u.screenshot("hit_frame_0")
	await process_frame
	await process_frame
	await process_frame
	u.data["shot_hit_3"] = await u.screenshot("hit_frame_3")
	u.data["hits"] = hits
	u.check(not hits.is_empty(), "the shot hit the Scroller")
	u.finish("M0_HIT_SHOT_RESULT")

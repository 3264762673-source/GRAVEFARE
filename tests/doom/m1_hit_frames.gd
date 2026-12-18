extends SceneTree
## Rendered capture of every frame right after one Glock body shot on a Scroller 3.5 m ahead:
## checks that the hit starburst (FXT-01, two frames) shows in the real game and records which
## frames had a visible star; the captures also show the shot punch (FXT-02).
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_hit_frames.gd --label <ID>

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
	root.get_node("CombatEvents").hit_landed.connect(func(info: Object) -> void: hits.append([info.get("tier"), Engine.get_frames_drawn()]))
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
	var to := a.global_position + Vector3(0, 1.2, 0) - eye
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	intent.set(&"fire_pressed", true)
	var stars_seen: Array = []
	var gore: Node = game.find_child("Gore", true, false)
	for i in 8:
		var shot: String = await u.screenshot("f%02d" % i)
		var visible_stars := 0
		if gore != null:
			for s in gore.find_child("Stars", true, false).get_children():
				if (s as Node3D).visible:
					visible_stars += 1
		stars_seen.append([i, Engine.get_frames_drawn(), visible_stars])
		await process_frame
	u.data["hits"] = hits
	u.data["stars_seen"] = stars_seen
	u.check(not hits.is_empty(), "the shot hit the Scroller")
	var star_frames: int = stars_seen.filter(func(e: Array) -> bool: return int(e[2]) > 0).size()
	var rendered := DisplayServer.get_name() != "headless"
	u.check(not rendered or star_frames >= 1, "a hit starburst is visible right after the hit")
	u.check(not rendered or star_frames <= 3, "the starburst is gone within three frames")
	u.finish("M1_HIT_FRAMES_RESULT")

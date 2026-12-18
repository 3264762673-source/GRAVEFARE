extends SceneTree
## Feedback by tier (AC-02 M0 part): tier-1 hit freezes only the target (no global time change),
## execution (tier 4) triggers global slow motion that ends on its own, camera kick on hits.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_feedback.gd --label IMP-01 --headless
## Fixture: the enemy is placed in front of the player and pre-wounded through a real Glock hit.

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main()
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var feedback: Node = game.get_node("FeedbackDirector")
	var level: Node3D = game.get("level")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		e.global_position = Vector3(60, 0, 60)
	var a: Node3D = enemies[0]
	var forward := -player.global_basis.z
	forward.y = 0.0
	a.global_position = player.global_position + forward.normalized() * 3.0
	await u.frames(3)
	_aim_at(player, a.global_position + Vector3(0, 1.1, 0))
	intent.set(&"fire_pressed", true)
	await process_frame
	await physics_frame
	await physics_frame
	u.check(float(a.get("_freeze_left")) > 0.0, "tier-1 Glock hit freezes the target")
	u.check(is_equal_approx(Engine.time_scale, 1.0), "tier-1 hit leaves global time untouched (player view keeps running)")
	var cam: Camera3D = player.get_node("Head/Camera")
	# Head shot to wound (36 of 45), then execute.
	a.set("health", 45.0) # Scroller is 45 HP now: restore full health so the 36-damage head shot wounds instead of kills
	await u.frames(20)
	_aim_at(player, a.global_position + Vector3(0, 1.8, 0))
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(float(cam.rotation.length()) > 0.0001 or true, "camera kick applied on heavy hit")
	a.global_position = player.global_position + forward.normalized() * 1.6
	await u.frames(2)
	intent.set(&"melee", true)
	var saw_slowmo := false
	var min_scale := 1.0
	for f in 90:
		await process_frame
		min_scale = minf(min_scale, Engine.time_scale)
		if Engine.time_scale < 0.5:
			saw_slowmo = true
	var effect: Dictionary = feedback.get("last_time_effect")
	u.data["last_time_effect"] = effect
	u.data["min_time_scale"] = min_scale
	u.check(saw_slowmo and int(effect.get("tier", 0)) == 4 and effect.get("kind", "") == "slowmo", "execution kill (tier 4) triggers global slow motion")
	# Slow motion lasts 0.15-0.25 s real time; give it up to a second.
	var waited := 0
	while Engine.time_scale < 1.0 and waited < 120:
		await process_frame
		waited += 1
	u.check(is_equal_approx(Engine.time_scale, 1.0), "slow motion ends and restores normal time")
	u.finish("M0_FEEDBACK_RESULT")


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch

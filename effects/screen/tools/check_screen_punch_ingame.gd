extends SceneTree
## FXT-02 in-game look (read only): enters the real game, mounts ShotPunch under the real
## EffectsDirector inside this check process only (the lead agent mounts it in the scene),
## fires the real Glock through PlayerIntent, then emits damage / T4 / explosion / overclock and
## captures peak frames with the real HUD. Also confirms FeedbackDirector.camera_strength = 0
## keeps the layer hidden.
##   engine-cli check run --project <game> --script <game>/effects/screen/tools/check_screen_punch_ingame.gd --label FXT-02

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
	var enemies: Array = level.call(&"members", &"enemy")
	var forward := -player.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	for i: int in enemies.size():
		var e: Node3D = enemies[i]
		e.global_position = Vector3(60, 0, 60)
	if not enemies.is_empty():
		var a: Node3D = enemies[0]
		a.global_position = player.global_position + forward * 5.0
		a.rotation.y = atan2(forward.x, forward.z)
		a.set_physics_process(false)
	var director: Node = game.get_node("EffectsDirector")
	var punch: CanvasLayer = director.get_node_or_null("ShotPunch") as CanvasLayer
	if punch == null:
		punch = (load("res://effects/screen/ShotPunch.tscn") as PackedScene).instantiate() as CanvasLayer
		director.add_child(punch)
	await u.frames(20)
	var rect: CanvasItem = punch.get_node("Effect") as CanvasItem
	var feedback: Node = game.get_node("FeedbackDirector")
	u.data["camera_strength"] = feedback.get("camera_strength")
	# Real Glock shot.
	intent.set(&"fire_pressed", true)
	await physics_frame
	await physics_frame
	u.data["shots_seen"] = punch.get("shots_seen")
	u.check(int(punch.get("shots_seen")) >= 1, "real weapon_fired reached ShotPunch")
	u.data["shot_fire"] = await u.screenshot("ingame_glock_fire")
	await u.frames(30)
	var bus: Node = root.get_node("CombatEvents")
	bus.emit_signal(&"player_damaged", 30.0, -player.global_basis.x, &"check")
	await u.frames(1)
	u.data["shot_damage"] = await u.screenshot("ingame_damage_peak")
	await u.frames(40)
	var info: Object = (load("res://game/core/hit_info.gd") as GDScript).new()
	info.set(&"tier", 4)
	bus.emit_signal(&"hit_landed", info)
	var mat: ShaderMaterial = (rect as CanvasItem).material as ShaderMaterial
	u.data["t4_flash_emit"] = mat.get_shader_parameter(&"flash")
	u.data["t4_flashes"] = punch.get("flashes")
	u.data["t4_time_scale"] = Engine.time_scale
	await u.frames(1)
	u.data["t4_flash_f1"] = mat.get_shader_parameter(&"flash")
	u.data["t4_time_scale_f1"] = Engine.time_scale
	u.data["shot_t4"] = await u.screenshot("ingame_t4_peak")
	await u.frames(40)
	bus.emit_signal(&"explosion", player.global_position + forward * 3.0, 3.0)
	await u.frames(1)
	u.data["shot_explosion"] = await u.screenshot("ingame_explosion_peak")
	await u.frames(40)
	# Strength 0: nothing shows.
	feedback.set("camera_strength", 0.0)
	bus.emit_signal(&"weapon_fired", &"mp133", player.global_transform)
	bus.emit_signal(&"explosion", player.global_position + forward * 2.0, 3.0)
	await u.frames(1)
	u.check(not rect.visible, "camera_strength 0 keeps ShotPunch hidden")
	feedback.set("camera_strength", 1.0)
	await u.frames(5)
	u.check(not rect.visible, "ShotPunch hidden when idle")
	u.finish("FXT02_INGAME_RESULT")

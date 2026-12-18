extends SceneTree
## V2 rendered look shots for art review against docs/art/v2_target_02.png: nave from the start,
## swarm close-up mid-chainsword swing, relay during defence. Screenshots only (no visual pass claim).
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_look.gd --label V2-LOOK

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"start_mission")
	await u.frames(30)
	await u.screenshot("look_intro_a")
	await u.frames(60)
	await u.screenshot("look_intro_b")
	var intro: Node = (game.get("level") as Node).get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(10)
	var player: CharacterBody3D = game.get("player")
	var level: Node3D = game.get("level")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var vm: Node = player.get("view_model")
	u.data["armor_look"] = bool(vm.get("armor_look"))
	var hands: Node = vm.get("hands")
	var probe := ""
	if hands != null:
		for mi in hands.find_children("*", "MeshInstance3D", true, false):
			var mat := (mi as MeshInstance3D).get_active_material(0) as BaseMaterial3D
			probe += "%s:%s:%s " % [mi.name, mat.albedo_color.to_html() if mat else "null", mat.albedo_texture != null if mat else false]
	u.data["hand_probe"] = probe
	await u.frames(30)
	await u.screenshot("look_nave")
	# Swarm close-up: walk the opening pack to 4 m in front and start a swing.
	player.global_position = Vector3(30, 0.05, 30.0)
	player.rotation.y = 0.0
	await u.frames(2)
	var i := 0
	for node in level.get_node("Enemies").get_children():
		if node.has_method(&"is_alive"):
			(node as Node3D).global_position = Vector3(28.6 + 0.7 * float(i % 4), 0.05, 27.2 - 0.9 * float(i / 4))
			i += 1
	await u.frames(12)
	await u.screenshot("look_swarm")
	var intent: Object = player.get("intent")
	intent.set(&"melee", true)
	await u.frames(6)
	await u.screenshot("look_swing")
	await u.frames(4)
	await u.screenshot("look_swing_b")
	await u.frames(40)
	# Relay during defence.
	var mission: Node = level.get_node("Mission")
	var relay: Node3D = mission.get("relay")
	player.global_position = relay.global_position + Vector3(0, 0.05, 5.0)
	player.rotation.y = 0.0
	player.set(&"pitch", -0.08)
	relay.call(&"interact", player)
	await u.frames(60 * 8)
	await u.screenshot("look_defend")
	player.rotation.y = PI * 0.5
	await u.frames(30)
	await u.screenshot("look_gate_left")
	u.check(true, "shots taken")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_LOOK_RESULT")

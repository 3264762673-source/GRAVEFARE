extends SceneTree
## FX-02 in-game look (read only; does not change game files): enters the real game, shows two
## Scrollers with their GlitchHead at 4 m and 8 m, then adds the FX-02 screen layers next to the
## real HUD (scenes are instanced by this check only, as the lead agent will mount them under
## EffectsDirector) and fires overclock / execution / damage through CombatEvents.
##   engine-cli check run --project <game> --script <game>/effects/glitch_head/tools/check_glitch_ingame.gd --label FX-02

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
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		e.global_position = Vector3(60, 0, 60)
	var forward := -player.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	var dists: Array[float] = [4.0, 8.0]
	for i: int in mini(2, enemies.size()):
		var e: Node3D = enemies[i]
		e.global_position = player.global_position + forward * dists[i] + right * (0.9 if i == 0 else -1.2)
		e.rotation.y = atan2(forward.x, forward.z)
		e.set_physics_process(false)
	await u.frames(20)
	var heads: Array[Node] = []
	for e in enemies:
		for n: Node in (e as Node).find_children("*", "Node3D", true, false):
			if n.get_script() != null and String(n.get_script().resource_path).ends_with("glitch_head.gd"):
				heads.append(n)
	u.check(heads.size() == enemies.size(), "every enemy has a GlitchHead (%d/%d)" % [heads.size(), enemies.size()])
	u.data["head_chapter"] = heads[0].get(&"chapter") if not heads.is_empty() else -1
	u.data["game_chapter"] = root.get_node("GameState").get("chapter")
	u.check(int(u.data["head_chapter"]) == int(u.data["game_chapter"]), "head chapter matches GameState")
	u.data["shot_heads"] = await u.screenshot("ingame_heads")
	if heads.size() >= 1:
		heads[0].call(&"set_state", &"alert")
	if heads.size() >= 2:
		heads[1].call(&"set_state", &"executable")
	await u.frames(12)
	u.data["shot_states"] = await u.screenshot("ingame_alert_executable")
	# Screen layers mounted beside the real HUD (CanvasLayer 0, HUD is layer 1).
	var director: Node = game.get_node("EffectsDirector")
	for path: String in ["res://effects/overclock/OverclockScreen.tscn", "res://effects/screen/ExecutionScreen.tscn", "res://effects/screen/DamageScreen.tscn", "res://effects/glitch_head/GlitchShards.tscn"]:
		director.add_child((load(path) as PackedScene).instantiate())
	await u.frames(2)
	u.check(bool(director.call(&"has_provider", &"glitch_shards")), "glitch_shards provider registered in game")
	var bus: Node = root.get_node("CombatEvents")
	bus.emit_signal(&"overclock_started")
	await u.frames(8)
	u.data["shot_oc_start"] = await u.screenshot("ingame_overclock_start")
	await u.frames(50)
	u.data["shot_oc"] = await u.screenshot("ingame_overclock_active")
	bus.emit_signal(&"overclock_ended")
	await u.frames(50)
	bus.emit_signal(&"execution_started", enemies[0])
	await u.frames(6)
	u.data["shot_exec"] = await u.screenshot("ingame_execution")
	await u.frames(45)
	bus.emit_signal(&"player_damaged", 30.0, Vector3.LEFT, &"check")
	await u.frames(3)
	u.data["shot_dmg"] = await u.screenshot("ingame_damage")
	await u.frames(40)
	# Headshot burst on the nearest enemy through the provider path.
	if not heads.is_empty():
		heads[0].call(&"burst", -forward, 1.0)
	await u.frames(6)
	u.data["shot_burst"] = await u.screenshot("ingame_head_burst")
	u.finish("FX02_INGAME_RESULT")

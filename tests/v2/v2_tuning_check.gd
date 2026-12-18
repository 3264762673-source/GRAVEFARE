extends SceneTree
## V2 数值调试 check: the V2 tuning keys reach gameplay. Sets GameTuning values in-process
## (the same live store the Studio panel writes), starts the mission and verifies the relay hold
## time, wave size, alive cap, evac threshold, xeno bite / speed and melee armour follow them;
## then restores the defaults and verifies the defaults come back.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_tuning_check.gd --headless --label V2-TUNE

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _set_tuning(tuning: Node, key: StringName, value: float) -> bool:
	for method in [&"set_value", &"set_number", &"apply_value"]:
		if tuning.has_method(method):
			tuning.call(method, key, value)
			return true
	var fields: Variant = tuning.get(&"_fields")
	if fields is Dictionary and (fields as Dictionary).has(key):
		var field: Dictionary = (fields as Dictionary)[key]
		field["value"] = value
		return true
	return false


func _run() -> void:
	var u := Util.new(self)
	var tuning: Node = root.get_node_or_null("/root/GameTuning")
	u.check(tuning != null, "GameTuning autoload exists")
	var set_ok := true
	for pair in [[&"v2.relay_seconds", 9.0], [&"v2.wave_size", 3.0], [&"v2.alive_cap", 14.0],
			[&"v2.evac_alive_max", 4.0], [&"v2.xeno_bite", 15.0], [&"v2.xeno_speed", 4.0], [&"v2.melee_armor", 20.0]]:
		set_ok = _set_tuning(tuning, pair[0], pair[1]) and set_ok
	u.check(set_ok, "tuning values can be set in-process")
	u.data["methods"] = str(tuning.get_method_list().map(func(m: Dictionary) -> String: return m.name).filter(func(n: String) -> bool: return n.contains("value") or n.contains("set_")))
	await u.enter_main(false)
	var game: Node = u.game_root()
	game.set("v2_intro_enabled", false)
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(5)
	var level: Node3D = game.get("level")
	var mission: Node = level.get_node("Mission")
	u.check(is_equal_approx(float(mission.get("relay_seconds")), 9.0), "relay hold time follows v2.relay_seconds")
	u.check(int(mission.get("wave_size")) == 3, "wave size follows v2.wave_size")
	u.check(int(mission.get("alive_cap")) == 14, "alive cap follows v2.alive_cap")
	u.check(int(mission.get("evac_alive_max")) == 4, "evac threshold follows v2.evac_alive_max")
	var xeno: Node = null
	for node in level.get_node("Enemies").get_children():
		if node.has_method(&"is_alive"):
			xeno = node
			break
	var xd: Resource = xeno.get("data")
	u.check(is_equal_approx(float(xd.get("attack_damage")), 15.0), "xeno bite follows v2.xeno_bite")
	u.check(is_equal_approx(float(xd.get("move_speed")), 4.0), "xeno speed follows v2.xeno_speed")
	var shared: Resource = load("res://game/data/enemies/xeno.tres")
	u.check(is_equal_approx(float(shared.get("attack_damage")), 8.0), "the shared xeno data stays untouched")
	var player: Node = game.get("player")
	player.set(&"armor", 10.0)
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", xeno)
	info.set(&"damage", 999.0)
	info.set(&"weapon_id", &"chainsword")
	info.set(&"is_melee", true)
	info.set(&"direction", Vector3.FORWARD)
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)
	u.check(is_equal_approx(float(player.get("armor")), 30.0), "melee kill armour follows v2.melee_armor (live)")
	# Restore defaults: a restart picks them up.
	for pair in [[&"v2.relay_seconds", 20.0], [&"v2.wave_size", 6.0], [&"v2.alive_cap", 30.0],
			[&"v2.evac_alive_max", 12.0], [&"v2.xeno_bite", 8.0], [&"v2.xeno_speed", 5.2], [&"v2.melee_armor", 6.0]]:
		_set_tuning(tuning, pair[0], pair[1])
	game.get_node("MenuLayer/Menus").emit_signal(&"restart_requested")
	await u.frames(5)
	mission = (game.get("level") as Node).get_node("Mission")
	u.check(is_equal_approx(float(mission.get("relay_seconds")), 20.0) and int(mission.get("wave_size")) == 6, "defaults return after restoring")
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_TUNING_RESULT")

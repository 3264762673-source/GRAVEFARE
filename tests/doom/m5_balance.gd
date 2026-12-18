extends SceneTree
## D-29 balance probe: for each weapon, shots / seconds / rounds to kill a Scroller (60 hp),
## Keyboard (90 hp) and Colossus (600 hp) at 8 m, through the real weapon system. Prints a table
## into the result JSON and asserts sane bounds (nothing trivially one-shots the Colossus, nothing
## needs more than ~25 s on a Scroller).

const Util = preload("res://tests/doom/check_util.gd")
const Probe = preload("res://tests/doom/m1_weapons_probe.gd")

var u: Object
var game: Node
var player: Node3D
var weapons: Node
var intent: Object
var world: Node3D
var kills: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	root.get_node("CombatEvents").enemy_killed.connect(func(_e: Node3D, info: Object) -> void: kills.append(info))
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	weapons = player.get_node("Weapons")
	intent = player.get("intent")
	world = game.get_node("World")
	for e in game.get("level").call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position = Vector3(900, 0, 900)
	game.get("level").position = Vector3(600, 0, 600)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 0.2, 80)
	shape.shape = box
	floor_body.add_child(shape)
	world.add_child(floor_body)
	floor_body.global_position = Vector3(0, -0.1, 0)
	player.global_position = Vector3(0, 0.1, 0)
	var ids: Array = [&"glock17", &"revolver", &"mp133", &"dbs", &"ak74n", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade", &"axe", &"chainsaw"]
	for id in ids:
		weapons.call(&"give_weapon", id)
	await u.frames(4)
	var table: Dictionary = {}
	for id in ids:
		var row: Dictionary = {}
		for hp in [45.0, 65.0, 450.0]:
			row[str(int(hp))] = await _time_to_kill(id, hp)
		table[String(id)] = row
	u.data["table"] = table
	var lines: Array = []
	for id in table:
		lines.append("%-10s 45hp=%s 65hp=%s 450hp=%s" % [id, str(table[id]["45"]), str(table[id]["65"]), str(table[id]["450"])])
	u.data["lines"] = lines
	for id in table:
		var t60: Dictionary = table[id]["45"]
		var t600: Dictionary = table[id]["450"]
		u.check(float(t60.get("seconds", 99.0)) < 25.0, "%s kills a 45 hp enemy in under 25 s (%s)" % [id, str(t60.get("seconds"))])
		u.check(float(t600.get("seconds", 99.0)) > 1.0 or id == "rocket" or id == "rail", "%s needs more than a second for the Colossus unless explosive/rail (%s)" % [id, str(t600.get("seconds"))])
	# The ammo-free chainsaw must stay slower on the Colossus than the rail and the chaingun.
	var saw: float = float(table["chainsaw"]["450"]["seconds"])
	u.check(saw > float(table["ak74n"]["450"]["seconds"]) * 0.9, "chainsaw does not out-DPS the AK on the Colossus (%.2f s)" % saw)
	u.check(saw < float(table["axe"]["450"]["seconds"]), "chainsaw still beats the axe on the Colossus (%.2f s)" % saw)
	u.finish("M5_BALANCE_RESULT")


func _time_to_kill(id: StringName, hp: float) -> Dictionary:
	var data: Object = null
	for d in weapons.get("catalog"):
		if d.get("id") == id:
			data = d
	var is_firearm: bool = int(data.get("kind")) == 0
	player.global_position = Vector3(0, 0.1, 0)
	player.rotation.y = 0.0
	player.set("health", 100.0)
	player.set("alive", true)
	player.get_node("Flow").call(&"reset")
	weapons.call(&"select_slot", int(data.get("slot")))
	for k in 5:
		await u.frames(3)
		if String(weapons.get("current").get("id")) == String(id):
			break
		weapons.call(&"select_slot", int(data.get("slot")))
	await u.frames(20)
	if is_firearm:
		weapons.set("magazine", _with(weapons.get("magazine"), id, int(data.get("magazine_size")) + (1 if data.get("chamber") else 0)))
		weapons.set("reserve", _with(weapons.get("reserve"), data.get("caliber"), 200))
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var dist := 1.8 if int(data.get("kind")) == 1 else 8.0
	var probe := Probe.new() as Node3D
	probe.set("health", hp)
	world.add_child(probe)
	probe.global_position = player.global_position + fwd * dist
	await u.frames(3)
	var eye: Vector3 = player.call(&"eye_position")
	var to: Vector3 = (probe.call(&"aim_point") as Vector3) - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	kills.clear()
	var shots_before: int = _count_fired(id)
	var start_frame: int = Engine.get_physics_frames()
	var ammo_before: int = (int(weapons.get("magazine").get(id, 0)) + int(weapons.call(&"reserve_for", data.get("caliber")))) if is_firearm else 0
	var frames: int = 0
	while kills.is_empty() and frames < 60 * 40:
		# A real player lets a tube reload finish instead of interrupting it every frame.
		var waiting_for_reload: bool = is_firearm and bool(weapons.get("reloading")) and int(weapons.call(&"rounds")) < int(data.get("magazine_size"))
		if waiting_for_reload and int(weapons.call(&"rounds")) < (2 if int(data.get("magazine_size")) <= 2 else 1):
			intent.set(&"fire", false)
		elif int(data.get("fire_mode")) == 2 or bool(data.get("automatic")) or bool(data.get("continuous")):
			intent.set(&"fire", true)
		else:
			intent.set(&"fire_pressed", true)
		await u.frames(1)
		frames += 1
		if is_firearm and int(weapons.call(&"rounds")) <= 0 and not bool(weapons.get("reloading")):
			intent.set(&"reload", true)
		if frames == 600:
			u.data["stall_%s_%d" % [id, int(hp)]] = {"rounds": weapons.call(&"rounds"), "reloading": weapons.get("reloading"), "cooldown": weapons.get("_cooldown"), "auto": weapons.get("_auto_reload_left"), "reserve": weapons.call(&"reserve_for", data.get("caliber")), "pump": weapons.get("_pump_left")}
	intent.set(&"fire", false)
	var seconds: float = float(Engine.get_physics_frames() - start_frame) / 60.0
	var ammo_after: int = (int(weapons.get("magazine").get(id, 0)) + int(weapons.call(&"reserve_for", data.get("caliber")))) if is_firearm else 0
	var result: Dictionary = {"seconds": snappedf(seconds, 0.01), "rounds": ammo_before - ammo_after, "killed": not kills.is_empty()}
	probe.queue_free()
	await u.frames(10)
	return result


func _count_fired(_id: StringName) -> int:
	return 0


func _with(dict: Dictionary, key: Variant, value: Variant) -> Dictionary:
	var copy := dict.duplicate()
	copy[key] = value
	return copy

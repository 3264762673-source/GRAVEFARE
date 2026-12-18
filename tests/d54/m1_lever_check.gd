extends SceneTree
## D54-M1 shared lever (game/d54/common/LeverSwitch.tscn): groups, prompt, real E through the
## FpsPlayer interact path (ray and proximity), one `pulled` per use, repeated E has no effect,
## reset_lever / mark_used / set_enabled, arm swing reaches the down pose.
##   engine-cli check run --project <game> --script <game>/tests/d54/m1_lever_check.gd --label D54-M1-LEVER

const Util = preload("res://tests/doom/check_util.gd")
const LEVER := "res://game/d54/common/LeverSwitch.tscn"

var u: Object
var pulls: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	var world := Node3D.new()
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 0.2, 20)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.1, 0)
	world.add_child(floor_body)
	var lever: Node3D = (load(LEVER) as PackedScene).instantiate() as Node3D
	lever.position = Vector3(0, 0, -2.0)
	world.add_child(lever)
	lever.connect(&"pulled", func() -> void: pulls += 1)
	var player: CharacterBody3D = (load("res://game/player/Player.tscn") as PackedScene).instantiate()
	world.add_child(player)
	player.global_position = Vector3(0, 0.05, 0)
	player.rotation.y = 0.0
	player.call(&"set_input_owner", &"script")
	await u.frames(5)
	for g in [&"interactable", &"proximity_interactable"]:
		u.check(lever.is_in_group(g), "lever in group %s" % g)
	for m in [&"interact", &"interact_prompt", &"aim_point", &"reset_lever", &"mark_used", &"set_enabled"]:
		u.check(lever.has_method(m), "lever has %s()" % m)
	u.check(lever.has_signal(&"pulled") and lever.get("used") == false, "signal pulled, used false")
	u.check(not String(lever.call(&"interact_prompt")).is_empty(), "prompt offered when ready")
	u.check(player.call(&"interact_target") == lever, "player targets the lever (ray / proximity)")
	# Locked lever: no prompt, E ignored.
	lever.call(&"set_enabled", false)
	u.check(String(lever.call(&"interact_prompt")).is_empty(), "locked lever has no prompt")
	_press_e(player)
	await u.frames(4)
	u.check(pulls == 0 and lever.get("used") == false, "E on a locked lever does nothing")
	lever.call(&"set_enabled", true)
	# Real E.
	_press_e(player)
	await u.frames(4)
	u.check(pulls == 1 and lever.get("used") == true, "E pulls the lever once (pulls %d)" % pulls)
	u.check(String(lever.call(&"interact_prompt")).is_empty(), "used lever has no prompt")
	await u.frames(40)
	u.check(float(lever.call(&"arm_progress")) > 0.99, "arm swung to the down pose")
	_press_e(player)
	await u.frames(4)
	_press_e(player)
	await u.frames(4)
	u.check(pulls == 1, "repeated E has no side effect (pulls %d)" % pulls)
	lever.call(&"reset_lever")
	u.check(lever.get("used") == false and float(lever.call(&"arm_progress")) < 0.01, "reset_lever: up, unused")
	u.check(pulls == 1, "reset_lever emits nothing")
	lever.call(&"mark_used")
	u.check(lever.get("used") == true and float(lever.call(&"arm_progress")) > 0.99, "mark_used: down, used")
	u.check(pulls == 1, "mark_used emits nothing")
	var aim: Vector3 = lever.call(&"aim_point")
	u.check(aim.y > 0.8 and aim.distance_to(lever.global_position) < 2.0, "aim point at the handle")
	u.finish("D54_M1_LEVER_RESULT")
	quit(0)


func _press_e(player: Node) -> void:
	var intent: Object = player.get("intent")
	intent.set(&"interact", true)

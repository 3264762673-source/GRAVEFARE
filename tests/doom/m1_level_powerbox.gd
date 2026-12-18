extends SceneTree
## Power cabinet (design.md 电源柜): two Glock body shots (36 >= 30) blow it up; enemies within 4 m
## take 120 through CombatRules (tier 4, killed), the player within 4 m takes 35, `explosion` is
## emitted once, the cabinet shows its broken state, and an enemy flung into another cabinet (fast
## body in the kick sensor) detonates it too. It is in group `kickable` and has `on_kicked`.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_powerbox.gd --label IMP-04 --headless
## Fixtures: cabinet, enemies and player are placed by teleport; damage uses the real weapon ray.

const Util = preload("res://tests/doom/check_util.gd")

var explosions: Array = []
var hits: Array = []
var hurt: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.explosion.connect(func(p: Vector3, r: float) -> void: explosions.append([p, r]))
	bus.hit_landed.connect(func(info: Object) -> void: hits.append({"tier": info.get("tier"), "weapon": info.get("weapon_id"), "damage": info.get("damage"), "killed": info.get("killed")}))
	bus.player_damaged.connect(func(a: float, _d: Vector3, s: StringName) -> void: hurt.append([a, s]))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var boxes: Array = level.call(&"members", &"power_box")
	u.data["boxes"] = boxes.size()
	u.check(boxes.size() >= 2, "C1M1 has power cabinets from the map")
	var box: Node3D = boxes[0]
	u.check(box.is_in_group(&"kickable") and box.has_method(&"on_kicked") and box.has_method(&"receive_hit"), "cabinet is kickable and takes hits (M1 interface)")
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		(e as Node3D).global_position = Vector3(80, 0, 80)
		(e as Node).set("target", null)
	# Stand 3 m from the cabinet, one scroller right beside it, one far away.
	var forward := Vector3(0, 0, -1)
	player.global_position = box.global_position - forward * 3.4
	player.rotation.y = 0.0
	var near: Node3D = enemies[0]
	var far: Node3D = enemies[1]
	near.global_position = box.global_position + Vector3(1.4, 0, 0)
	far.global_position = box.global_position + Vector3(0, 0, -7.0)
	await u.frames(4)
	_aim_at(player, box.global_position + Vector3(0, 0.9, 0))
	player.set("health", 100.0)
	for shot in 3:
		if bool(box.get("is_exploded")):
			break
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	await u.frames(3)
	u.check(bool(box.get("is_exploded")), "two or three Glock shots (>= 30 damage) blow the cabinet")
	u.check(explosions.size() == 1 and is_equal_approx(float(explosions[0][1]), 4.0), "one explosion event with radius 4 m")
	var blast: Array = hits.filter(func(h: Dictionary) -> bool: return h.weapon == &"explosion")
	u.data["blast_hits"] = blast
	u.check(blast.size() == 1 and int(blast[0].tier) == 4 and is_equal_approx(float(blast[0].damage), 120.0) and bool(blast[0].killed), "enemy beside the cabinet takes 120 tier-4 and dies")
	u.check(bool(far.call(&"is_alive")), "enemy 7 m away is unharmed")
	var box_hurt: Array = hurt.filter(func(h: Array) -> bool: return h[1] == &"power_box")
	u.check(box_hurt.size() == 1 and is_equal_approx(float(box_hurt[0][0]), 35.0), "player 3.4 m away takes 35")
	u.check(not (box.get_node("Intact") as Node3D).visible and (box.get_node("Broken") as Node3D).visible, "cabinet swaps to its broken state")
	# Second cabinet: a fast (kicked) enemy hitting it detonates it.
	var box2: Node3D = boxes[1]
	var flung: Node3D = far
	flung.global_position = box2.global_position + Vector3(2.6, 0, 0)
	flung.set_meta(&"kicked", true)
	flung.set("velocity", Vector3(-9, 0, 0))
	player.global_position = box2.global_position + Vector3(0, 0, 12.0)
	var t := 0
	while not bool(box2.get("is_exploded")) and t < 60:
		flung.global_position += Vector3(-0.15, 0, 0)
		await physics_frame
		t += 1
	u.check(bool(box2.get("is_exploded")), "an enemy kicked into a cabinet detonates it")
	u.finish("M1_LEVEL_POWERBOX_RESULT")


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch

extends SceneTree
## D-29 rendered sequence: a rocket, a double-barrel blast and a rail shot at a line of enemies,
## sampled every few frames so the build-up, peak and decay of the effects can be inspected.

const Util = preload("res://tests/doom/check_util.gd")
const SCROLLER := "res://game/enemies/Scroller.tscn"

var u: Object
var game: Node
var player: Node3D
var weapons: Node
var intent: Object
var world: Node3D
var kills: int = 0
var peak_light: float = 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	var bus := root.get_node("CombatEvents")
	bus.explosion.connect(func(p: Vector3, r: float) -> void: u.data["explosion_%d" % u.data.size()] = [str(p), r])
	bus.hit_landed.connect(func(i: Object) -> void: u.data["hit_%d" % u.data.size()] = [String(i.get("weapon_id")), float(i.get("damage")), str(i.get("position"))])
	bus.enemy_killed.connect(func(_e: Node3D, _i: Object) -> void: kills += 1)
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
	for id in [&"dbs", &"rocket", &"rail", &"chainsaw"]:
		weapons.call(&"give_weapon", id)
	await u.frames(5)
	await _scene(&"rocket", 7.0, [0.0, 1.5, -1.5], 14)
	await _scene(&"dbs", 2.6, [0.0], 3)
	await _scene(&"rail", 5.0, [0.0, 0.0, 0.0], 3)
	u.data["player_pos"] = str(player.global_position)
	u.check(kills >= 5, "the demo kills enemies (%d)" % kills)
	u.data["total_kills"] = kills
	u.finish("M5_ARSENAL_SEQ_RESULT")


func _scene(id: StringName, dist: float, sides: Array, wait: int) -> void:
	var data: Object = null
	for d in weapons.get("catalog"):
		if d.get("id") == id:
			data = d
	weapons.call(&"select_slot", int(data.get("slot")))
	for k in 6:
		await u.frames(3)
		if String(weapons.get("current").get("id")) == String(id):
			break
		weapons.call(&"select_slot", int(data.get("slot")))
	await u.frames(20)
	weapons.set("magazine", _with(weapons.get("magazine"), id, int(data.get("magazine_size")) + (1 if data.get("chamber") else 0)))
	var fwd: Vector3 = player.call(&"forward_dir")
	var right := fwd.cross(Vector3.UP)
	var enemies: Array = []
	for i in sides.size():
		var e := (load(SCROLLER) as PackedScene).instantiate() as Node3D
		world.add_child(e)
		e.global_position = player.global_position + fwd * (dist + (i * 2.2 if id == &"rail" else 0.0)) + right * float(sides[i])
		e.set("health", 70.0)
		e.set_physics_process(false)
		enemies.append(e)
	await u.frames(4)
	var eye: Vector3 = player.call(&"eye_position")
	var first: Node3D = enemies[0]
	var to: Vector3 = (first.call(&"aim_point") as Vector3) - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	intent.set(&"fire_pressed", true)
	if id == &"rocket":
		var trace: Array = []
		for i in 36:
			await u.frames(1)
			await RenderingServer.frame_post_draw
			var img := root.get_viewport().get_texture().get_image()
			img.resize(64, 36, Image.INTERPOLATE_BILINEAR)
			var lum := 0.0
			var orange := 0.0
			for y in 36:
				for x in 64:
					var c := img.get_pixel(x, y)
					lum += c.get_luminance()
					if c.r > 0.7 and c.g > 0.3 and c.b < 0.4:
						orange += 1.0
			trace.append([snappedf(lum / 2304.0, 0.001), snappedf(orange / 2304.0, 0.001)])
			if i == 7 or i == 10 or i == 13 or i == 16 or i == 20:
				await u.screenshot("rocket_t%02d" % i)
		u.data["rocket_trace"] = trace
		for e in enemies:
			if is_instance_valid(e):
				e.queue_free()
		await u.frames(30)
		return
	var frames_taken: Array = [1, 2, 4, 8, 12, 18, 26, 40]
	var done := 0
	for step in frames_taken:
		await u.frames(step - done)
		done = step
		await u.screenshot("%s_f%02d" % [id, step])
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	u.data["kills_after_%s" % id] = kills
	await u.frames(30)


func _with(dict: Dictionary, key: Variant, value: Variant) -> Dictionary:
	var copy := dict.duplicate()
	copy[key] = value
	return copy

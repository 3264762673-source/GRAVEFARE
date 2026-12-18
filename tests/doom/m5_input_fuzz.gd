extends SceneTree
## D-29 input fuzz: hammer the real InputMap events a human can produce with the arsenal -- slot
## keys 1-6 in random order, wheel up/down, reload spam, fire taps and holds, melee, kick, aim --
## with a seeded RNG, while enemies spawn around the player. Asserts the weapon system never ends
## in an impossible state (negative ammo, current weapon not owned, stuck reload/cut/spin, NaN
## transforms) and the player never gets stuck unable to fire when ammo exists.

const Util = preload("res://tests/doom/check_util.gd")
const SCROLLER := "res://game/enemies/Scroller.tscn"

var u: Object
var game: Node
var player: Node3D
var weapons: Node
var world: Node3D
var rng := RandomNumberGenerator.new()
var problems: Array[String] = []
var trace: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261119
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	weapons = player.get_node("Weapons")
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
	for id in [&"revolver", &"chainsaw", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade", &"ak74n", &"mp133"]:
		weapons.call(&"give_weapon", id)
	player.global_position = Vector3(0, 0.1, 0)
	player.call(&"set_input_owner", &"desktop")
	# A real player's first click captures the pointer; do that once, then release the button.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await u.frames(10)
	var steps: int = int(OS.get_environment("FUZZ_STEPS")) if OS.has_environment("FUZZ_STEPS") else 600
	var fired_count: Array = [0]
	root.get_node("CombatEvents").weapon_fired.connect(func(_id: StringName, _m: Transform3D) -> void: fired_count[0] += 1)
	var held_fire: bool = false
	var spawned: int = 0
	var frames_at_start: int = Engine.get_physics_frames()
	for step in steps:
		if step % 30 == 0:
			_spawn_pack()
			spawned += 4
			_refill_some()
		var roll: float = rng.randf()
		if roll < 0.16:
			_tap_key(KEY_1 + rng.randi() % 6)
		elif roll < 0.22:
			_wheel(rng.randf() < 0.5)
		elif roll < 0.3:
			_tap_key(KEY_R)
		elif roll < 0.33:
			_tap_key(KEY_F)
		elif roll < 0.36:
			_tap_key(KEY_Q)
		elif roll < 0.66:
			_mouse(MOUSE_BUTTON_LEFT, true)
			held_fire = true
		elif roll < 0.74:
			_mouse(MOUSE_BUTTON_LEFT, false)
			held_fire = false
		elif roll < 0.8:
			_mouse(MOUSE_BUTTON_RIGHT, rng.randf() < 0.5)
		else:
			# Most steps just let the held trigger run, like a player firing while moving.
			pass
		_aim_random()
		await u.frames(1 + rng.randi() % 8)
		if step % 25 == 0 and step < 200:
			var intent_dbg: Object = player.get("intent")
			trace.append("s%d held=%s fire=%s cur=%s rounds=%s reloading=%s busy=%s cd=%.2f swing=%s locked=%s" % [step, str(held_fire), str(intent_dbg.get("fire")), String(weapons.get("current").get("id")), str(weapons.call("rounds")), str(weapons.get("reloading")), str(weapons.call("busy")), float(weapons.get("_cooldown")), str(weapons.get("swinging")), str(player.get("locked"))])
		_audit(step)
		if not bool(player.get("alive")):
			player.set("health", 100.0)
			player.set("alive", true)
	_mouse(MOUSE_BUTTON_LEFT, false)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	await u.frames(120)
	_audit(-1)
	u.data["physics_frames"] = Engine.get_physics_frames() - frames_at_start
	u.data["held_fire"] = held_fire
	u.data["owner"] = String(player.get("input_owner"))
	u.data["mouse_mode"] = int(Input.mouse_mode)
	u.data["current"] = String(weapons.get("current").get("id"))
	u.data["trace"] = trace
	u.data["problems"] = problems.slice(0, 20)
	u.data["steps"] = steps
	u.data["fired"] = fired_count[0]
	u.check(problems.is_empty(), "no impossible weapon state in %d fuzz steps (%d problems)" % [steps, problems.size()])
	u.check(fired_count[0] > 15, "the fuzz actually fired (%d shots)" % fired_count[0])
	# After everything settles the player can still fire a loaded gun.
	await _settle_and_fire()
	u.finish("M5_INPUT_FUZZ_RESULT")


func _audit(step: int) -> void:
	var cur: Object = weapons.get("current")
	if cur == null:
		problems.append("step %d: no current weapon" % step)
		return
	if not (weapons.get("owned") as Array).has(cur) and String(cur.get("id")) != "laser_axe":
		problems.append("step %d: current %s is not owned" % [step, String(cur.get("id"))])
	for id in weapons.get("magazine"):
		var value: int = int(weapons.get("magazine")[id])
		if value < 0:
			problems.append("step %d: negative magazine %s=%d" % [step, String(id), value])
	for cal in weapons.get("reserve"):
		var rv: int = int(weapons.get("reserve")[cal])
		if rv < 0:
			problems.append("step %d: negative reserve %s=%d" % [step, String(cal), rv])
	if float(weapons.get("spin")) < 0.0 or float(weapons.get("spin")) > 1.0:
		problems.append("step %d: spin out of range %f" % [step, float(weapons.get("spin"))])
	if bool(weapons.get("cutting")) and String(cur.get("id")) != "chainsaw":
		problems.append("step %d: saw cutting while holding %s" % [step, String(cur.get("id"))])
	if float(weapons.get("spin")) > 0.0 and String(cur.get("id")) != "chaingun":
		problems.append("step %d: spin %.2f while holding %s" % [step, float(weapons.get("spin")), String(cur.get("id"))])
	var pos: Vector3 = player.global_position
	if is_nan(pos.x) or is_nan(pos.y) or is_nan(pos.z) or absf(pos.x) > 200.0 or absf(pos.z) > 200.0 or pos.y < -5.0:
		problems.append("step %d: player position %s" % [step, str(pos)])
	var cam: Camera3D = player.get("camera")
	if is_nan(cam.global_basis.x.x) or is_nan(cam.fov) or cam.fov < 20.0 or cam.fov > 140.0:
		problems.append("step %d: camera state fov=%f" % [step, cam.fov])
	if bool(weapons.get("reloading")) and not bool(weapons.get("calibrating")) and cur.get("kind") != 0:
		problems.append("step %d: melee weapon reloading" % step)
	var vm: Node3D = player.get_node("Head/Camera/ViewModel")
	if is_nan(vm.position.x) or absf(vm.position.y) > 1.0 or absf(vm.position.z) > 1.0:
		problems.append("step %d: view model offset %s" % [step, str(vm.position)])


func _settle_and_fire() -> void:
	weapons.call(&"select_slot", 2)
	await u.frames(40)
	weapons.call(&"select_slot", 2)
	await u.frames(40)
	weapons.set("magazine", {&"glock17": 18})
	var before: int = int(weapons.call(&"rounds"))
	var intent: Object = player.get("intent")
	intent.set(&"fire_pressed", true)
	await u.frames(6)
	u.check(int(weapons.call(&"rounds")) < before or String(weapons.get("current").get("id")) != "glock17", "after the fuzz a loaded gun still fires")


func _refill_some() -> void:
	for d in weapons.get("catalog"):
		if d.get("kind") != 0:
			continue
		var cal: StringName = d.get("caliber")
		var res: Dictionary = (weapons.get("reserve") as Dictionary).duplicate()
		res[cal] = maxi(int(res.get(cal, 0)), 20)
		weapons.set("reserve", res)
	player.set("health", 100.0)


func _spawn_pack() -> void:
	for n in get_nodes_in_group(&"enemy"):
		if is_instance_valid(n) and (n as Node).get_script() != null and String((n as Node).get_script().resource_path).ends_with("enemy.gd"):
			n.queue_free()
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	for i in 4:
		var e := (load(SCROLLER) as PackedScene).instantiate() as Node3D
		world.add_child(e)
		e.global_position = player.global_position + fwd * (3.0 + i * 1.8) + right * (float(i % 3) - 1.0)
		e.set("health", 120.0)
		e.set_physics_process(false)


func _aim_random() -> void:
	var look := InputEventMouseMotion.new()
	look.relative = Vector2(rng.randf_range(-40.0, 40.0), rng.randf_range(-15.0, 15.0))
	look.screen_relative = look.relative
	look.position = Vector2(640, 360)
	Input.parse_input_event(look)


func _tap_key(code: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)


func _wheel(up: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	event.pressed = true
	event.position = Vector2(640, 360)
	Input.parse_input_event(event)


func _mouse(button: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = Vector2(640, 360)
	Input.parse_input_event(event)

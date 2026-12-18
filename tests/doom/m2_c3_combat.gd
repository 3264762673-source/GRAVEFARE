extends SceneTree
## C3M1 combat and presentation (AC-02/AC-05, D-19): a real paper-doll Scroller fights and dies to
## the real Glock ray, a C3 power cabinet explodes through the normal damage route, the chapter-3
## environment/lamp/glitch colours are active, the floating HUD is up, and a real colossus walks
## through a real C3 door.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c3_combat.gd --label C3-LEVEL --headless

const Util = preload("res://tests/doom/check_util.gd")

var hits: Array = []
var kills: Array = []
var explosions: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.hit_landed.connect(func(info: Object) -> void: hits.append({"weapon": info.get("weapon_id"), "damage": info.get("damage"), "killed": info.get("killed"), "tier": info.get("tier")}))
	bus.enemy_killed.connect(func(_e: Node3D, info: Object) -> void: kills.append(info.get("weapon_id")))
	bus.explosion.connect(func(p: Vector3, r: float) -> void: explosions.append([p, r]))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.call(&"start_level", load("res://game/levels/C3M1.tscn") as PackedScene)
	await u.frames(6)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	var hud: Control = game.get_node("HudLayer/Hud")
	var gs: Node = root.get_node("GameState")
	var theme: Resource = gs.get("chapter_theme")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")

	u.check(int(gs.get("chapter")) == 3 and int(theme.get("chapter")) == 3, "chapter 3 theme is active")
	u.check(String(theme.get("title")) == "童话书堡", "theme title is 童话书堡")
	u.check(int(theme.get("hud_layout")) == 0, "theme selects the floating HUD")
	u.check(hud.call(&"layout_name") == "floating", "HUD is actually in the floating layout")
	u.check(_color_close(theme.get("glitch_color"), Color(0.404, 0.898, 0.929, 1)), "glitch tint is the chapter-3 cyan")
	var gore_colors: PackedColorArray = theme.get("gore_glitch_colors")
	u.check(gore_colors.size() >= 2, "gore carries cyan/gold glitch colours")
	var env := level.get_node_or_null("WorldEnvironment") as WorldEnvironment
	u.check(env != null and env.environment != null, "level has its chapter WorldEnvironment")
	if env != null and env.environment != null:
		u.check(_color_close(env.environment.background_color, theme.get("background_color")), "environment background matches the theme")
		u.check(_color_close(env.environment.ambient_light_color, theme.get("ambient_color")), "environment ambient matches the theme")
	var lights := level.get_node_or_null("Generated/Lights")
	u.check(lights != null and lights.get_child_count() > 0, "C3 ceiling lamps are placed")
	if lights != null and lights.get_child_count() > 0:
		var lamp_glow := lights.get_child(0).get_node_or_null("ChapterGlow") as OmniLight3D
		u.check(lamp_glow != null and _color_close(lamp_glow.light_color, theme.get("lamp_color")), "ChapterGlow uses the C3 lamp colour")
	var director := game.get_node_or_null("EffectsDirector")
	u.check(director != null and int(director.get("chapter")) == 3, "EffectsDirector switched to chapter 3")

	var enemies: Array = level.call(&"members", &"enemy")
	u.check(_enemy_type_count(level, &"scroller") >= 4, "C3M1 places the paper-doll Scroller roster")
	u.check(_enemy_type_count(level, &"keyboard") >= 2, "C3M1 places keyboard warriors")
	u.check(_enemy_type_count(level, &"colossus") >= 1, "C3M1 places a traffic colossus")
	var scroller: Node3D = null
	for e in enemies:
		var data: Resource = (e as Node).get("data")
		if data != null and String(data.get("id")).begins_with("scroller"):
			scroller = e as Node3D
			break
	u.check(scroller != null, "a real Scroller enemy is available for combat")
	if scroller != null:
		var head := scroller.get("_glitch_head") as Node3D
		u.check(head != null and head.is_inside_tree(), "the glitch head is attached to the C3 enemy")
		if head != null:
			var board := head.get_node_or_null("Board") as MeshInstance3D
			u.check(board != null and board.visible, "the glitch head board is visible")
		u.check(scroller.scene_file_path.ends_with("ScrollerC3.tscn"), "the C3 enemy uses the paper-doll wrapper")

	# Park every enemy except the one under test.
	for e in enemies:
		_park(e)
	await u.frames(2)

	# Real Glock fight in the open hall: body shots kill a 60 HP Scroller.
	player.global_position = Vector3(37.5, 0.1, 16.5)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	scroller.global_position = Vector3(37.5, 0.05, 11.5)
	scroller.rotation.y = PI
	scroller.set("velocity", Vector3.ZERO)
	scroller.process_mode = Node.PROCESS_MODE_INHERIT
	scroller.set("target", player)
	scroller.call(&"hear_noise", player.global_position, player)
	await u.frames(3)
	var kills_before := kills.size()
	for shot in 10:
		if kills.size() > kills_before:
			break
		_aim_at(player, scroller.global_position + Vector3(0, 1.1, 0))
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	var glock_hits: Array = hits.filter(func(h: Dictionary) -> bool: return h.weapon == &"glock17")
	u.check(glock_hits.size() >= 3, "the real Glock ray lands multiple hits on the C3 Scroller")
	u.check(kills.size() == kills_before + 1 and kills[-1] == &"glock17", "the Scroller dies to real Glock fire")
	u.check(not bool(scroller.call(&"is_alive")), "the killed Scroller is dead")
	u.check(glock_hits.size() > 0 and int(glock_hits[-1]["tier"]) >= 1, "hit_landed carries a combat tier")

	# Power cabinet: real bullets, real explosion and broken-state swap.
	var boxes: Array = level.call(&"members", &"power_box")
	u.check(boxes.size() == 3, "three C3 power cabinets are available")
	var box: Node3D = boxes[0]
	player.global_position = box.global_position + Vector3(0, 0.1, 3.4)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	for shot in 4:
		if bool(box.get("is_exploded")):
			break
		_aim_at(player, box.global_position + Vector3(0, 0.9, 0))
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	u.check(bool(box.get("is_exploded")), "Glock fire blows the C3 power cabinet")
	u.check(explosions.size() >= 1 and is_equal_approx(float(explosions[-1][1]), 4.0), "the cabinet emits the 4 m explosion event")
	u.check(not (box.get_node("Intact") as Node3D).visible and (box.get_node("Broken") as Node3D).visible,
		"the cabinet swaps to its broken state")

	# Colossus door passage: use the C3 map's real colossus and a real C3 door.
	var colossus: Node3D = null
	for e in enemies:
		var data: Resource = (e as Node).get("data")
		if data != null and String(data.get("id")).begins_with("colossus"):
			colossus = e as Node3D
			break
	var door: Node3D = null
	for d in level.call(&"members", &"door"):
		if String((d as Node).get("required_key")) == "":
			door = d as Node3D
			break
	u.check(door != null, "C3M1 has a normal door for the colossus")
	if door != null and colossus != null:
		door.set("auto_close_delay", 99.0)
		door.call(&"open_door")
		var normal := door.global_basis.z
		normal.y = 0.0
		normal = normal.normalized()
		player.global_position = door.global_position - normal * 3.2 + Vector3(0, 0.1, 0)
		player.rotation.y = atan2(-normal.x, -normal.z)
		colossus.process_mode = Node.PROCESS_MODE_INHERIT
		colossus.global_position = door.global_position + normal * 4.0
		colossus.set("target", player)
		colossus.set("_charge_cool", 99.0)
		colossus.set("_attack_cooldown", 99.0)
		colossus.call(&"hear_noise", player.global_position, player)
		await u.frames(20)
		var start_side := _side(door, colossus.global_position)
		var start_dist := _flat(colossus.global_position, door.global_position)
		var min_dist := start_dist
		var wait := 0
		while wait < 300:
			await physics_frame
			wait += 1
			var dist := _flat(colossus.global_position, door.global_position)
			min_dist = minf(min_dist, dist)
			if _side(door, colossus.global_position) != start_side and dist > 1.0:
				break
		var end_side := _side(door, colossus.global_position)
		u.data["door_pass_frames"] = wait
		u.data["door_min_distance"] = min_dist
		u.data["door_start_side"] = start_side
		u.data["door_end_side"] = end_side
		u.check(end_side != start_side and min_dist < 0.4, "the colossus walks through an open C3 door without sticking")
	u.finish("M2_C3_COMBAT_RESULT")


func _park(e: Node3D) -> void:
	e.process_mode = Node.PROCESS_MODE_DISABLED
	e.set("target", null)
	e.set("velocity", Vector3.ZERO)
	e.global_position = Vector3(60, 0, 60) + Vector3(randf() * 2.0, 0, randf() * 2.0)


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var flat := Vector2(to.x, to.z).length()
	var pitch := atan2(to.y, flat)
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch


func _side(door: Node3D, point: Vector3) -> float:
	var normal := door.global_basis.z
	normal.y = 0.0
	return signf((point - door.global_position).dot(normal.normalized()))


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _enemy_type_count(level: Node3D, id_prefix: StringName) -> int:
	var count := 0
	for e in level.call(&"members", &"enemy"):
		var data: Resource = (e as Node).get("data")
		if data != null and String(data.get("id")).begins_with(String(id_prefix)):
			count += 1
	return count


func _color_close(a, b) -> bool:
	var ca: Color = a
	var cb: Color = b
	return ca.is_equal_approx(cb)

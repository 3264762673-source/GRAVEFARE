extends SceneTree
## C4M1 combat (C4-LEVEL): a real C4 scroller fights with real Glock rays, a power cabinet blows
## up, the chapter palette/glitch heads are live, and the colossus walks through an open door.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c4_combat.gd --label C4-LEVEL --headless

const Util = preload("res://tests/doom/check_util.gd")

var kills: Array = []
var explosions: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("CombatEvents").enemy_killed.connect(
		func(enemy: Node3D, info: Object) -> void: kills.append([enemy, info]))
	root.get_node("CombatEvents").explosion.connect(
		func(position: Vector3, radius: float) -> void: explosions.append([position, radius]))
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	game.call(&"_on_start_requested", &"root", "res://game/levels/C4M1.tscn")
	await u.frames(6)
	var level: Node3D = game.get("level") as Node3D
	var player: Node3D = game.get("player") as Node3D
	var gs: Node = root.get_node("GameState")
	player.call(&"set_input_owner", &"script")
	_test_palette(u, game, level)
	await _test_scroller_fight(u, level, player, gs)
	await _test_powerbox(u, level, player)
	await _test_colossus_door(u, level, player)
	u.finish("M2_C4_COMBAT_RESULT")


func _test_palette(u: Object, game: Node, level: Node3D) -> void:
	var theme: Resource = (root.get_node("GameState") as Node).get("chapter_theme")
	var bg: Color = theme.get("background_color")
	var glitch: Color = theme.get("glitch_color")
	var gore: PackedColorArray = theme.get("gore_glitch_colors")
	u.check(bg.r > bg.b and bg.r > 0.4, "chapter background is warm dust")
	u.check(glitch.r > 0.8 and glitch.g < 0.6, "chapter glitch tint is red-orange")
	u.check(gore.size() >= 2 and gore[1].g > gore[1].r and gore[1].g > 0.7,
		"gore glitch keeps the wasteland green pixels")
	var hud: Control = game.get_node("HudLayer/Hud")
	u.check(hud.call(&"layout_name") == "status_bar", "C4 uses the status-bar HUD")
	u.check((hud.get_node("%StatusBar") as Control).visible, "status bar is visible")
	var tower := level.get_node_or_null("Backdrop/CoolingTower") as Node3D
	u.check(tower != null, "cooling tower is present while playing")
	if tower != null:
		var beacon := tower.find_child("BeaconTop", true, false) as Node3D
		u.check(beacon != null, "cooling tower beacon marker survives")
	u.check(level.get_node_or_null("Generated/Ceilings/Ceil_16_2") == null,
		"the tower is visible through the open courtyard")


func _test_scroller_fight(u: Object, level: Node3D, player: Node3D, gs: Node) -> void:
	var scroller: Node3D = null
	for enemy in level.call(&"members", &"enemy"):
		if String((enemy as Node).scene_file_path).ends_with("ScrollerC4.tscn"):
			scroller = enemy as Node3D
			break
	u.check(scroller != null, "a C4 scroller is available to fight")
	if scroller == null:
		return
	for enemy in level.call(&"members", &"enemy"):
		if enemy != scroller:
			(enemy as Node3D).global_position = Vector3(90, 0, 90)
			(enemy as Node).set(&"target", null)
			(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	scroller.set_physics_process(false)
	scroller.global_position = Vector3(52.5, 0.0, 25.5)
	scroller.set(&"target", null)
	player.global_position = Vector3(43.5, 0.0, 25.5)
	player.rotation.y = -PI * 0.5
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	var head := scroller.find_child("GlitchHead", true, false) as Node3D
	u.check(head != null and head.is_visible_in_tree(), "the C4 scroller wears a visible glitch head")
	if head != null:
		var board := head.find_child("Board", true, false) as GeometryInstance3D
		u.check(board != null and board.is_visible_in_tree(), "glitch head board is drawn")
	var health_before: float = float(scroller.get(&"health"))
	_aim_at(player, scroller.call(&"aim_point"))
	var intent: Object = player.get(&"intent")
	for shot in 8:
		if not bool(scroller.call(&"is_alive")):
			break
		intent.set(&"fire_pressed", true)
		await u.frames(8)
	u.check(float(scroller.get(&"health")) < health_before, "real Glock rays damage the scroller")
	u.check(not bool(scroller.call(&"is_alive")), "real Glock rays kill the scroller")
	u.check(int(gs.get("kills")) == 1 and kills.size() >= 1, "the scroller kill is counted once")


func _test_powerbox(u: Object, level: Node3D, player: Node3D) -> void:
	var box: Node3D = null
	for candidate in level.call(&"members", &"power_box"):
		var cell: Vector2i = (candidate as Node).get_meta(&"cell", Vector2i(-1, -1))
		if cell == Vector2i(17, 10):
			box = candidate as Node3D
	if box == null:
		var boxes: Array = level.call(&"members", &"power_box")
		box = boxes[0] as Node3D if not boxes.is_empty() else null
	u.check(box != null, "a power cabinet is available")
	if box == null:
		return
	player.global_position = box.global_position + Vector3(-3.0, 0.0, 0.0)
	player.rotation.y = -PI * 0.5
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	_aim_at(player, box.global_position + Vector3(0, 0.9, 0))
	var intent: Object = player.get(&"intent")
	for shot in 4:
		if bool(box.get(&"is_exploded")):
			break
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	u.check(bool(box.get(&"is_exploded")), "real Glock rays detonate the C4 power cabinet")
	u.check(explosions.size() == 1, "the cabinet emits one explosion event")
	u.check(get_nodes_in_group(&"debris").size() == 4, "the cabinet spawns four debris bodies")


func _test_colossus_door(u: Object, level: Node3D, player: Node3D) -> void:
	var colossus: Node3D = null
	for enemy in level.call(&"members", &"enemy"):
		if String((enemy as Node).scene_file_path).ends_with("Colossus.tscn"):
			colossus = enemy as Node3D
	u.check(colossus != null, "the colossus is present")
	var door: Node3D = null
	for candidate in level.call(&"members", &"door"):
		if (candidate as Node).get_meta(&"cell", Vector2i(-1, -1)) == Vector2i(16, 11):
			door = candidate as Node3D
	u.check(door != null, "the token-room door is available for the colossus")
	if colossus == null or door == null:
		return
	for enemy in level.call(&"members", &"enemy"):
		if enemy != colossus:
			(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	colossus.process_mode = Node.PROCESS_MODE_INHERIT
	colossus.global_position = Vector3(49.5, 0.0, 39.5)
	colossus.set(&"target", null)
	colossus.set(&"velocity", Vector3.ZERO)
	door.call(&"open_door")
	player.global_position = Vector3(49.5, 0.0, 29.0)
	player.rotation.y = PI
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(4)
	colossus.set(&"target", player)
	colossus.call(&"_set_state", &"chase")
	for i in 270:
		await u.frames(1)
	var z := colossus.global_position.z
	u.data["colossus_z"] = z
	u.check(z < 34.2, "the colossus crosses the 3 m doorway instead of sticking")
	u.check(bool(colossus.call(&"is_alive")), "the colossus survives the doorway")


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch

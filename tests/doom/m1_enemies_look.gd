extends SceneTree
## Render evidence for AC-08: the three enemies in first person (keyboard mid-windup with the
## red screen head, colossus mid charge-windup with LOADING, C2 scroller) and the FX-02 hit flash
## overlay. Run without --headless; screenshots land in CHECK_OUT.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_enemies_look.gd --label IMP-03

const Util = preload("res://tests/doom/check_util.gd")

var shots: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.call(&"start_level", load("res://game/levels/C2M1.tscn") as PackedScene)
	await u.frames(4)
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	player.call(&"set_input_owner", &"script")
	var keyboards: Array = []
	var colossi: Array = []
	var scrollers: Array = []
	for e in level.call(&"members", &"enemy"):
		var id := String((e.get("data") as Resource).get("id")) if (e as Node).get("data") != null else ""
		if id.begins_with("keyboard"):
			keyboards.append(e)
		elif id.begins_with("colossus"):
			colossi.append(e)
		elif id.begins_with("scroller"):
			scrollers.append(e)
	u.check(not keyboards.is_empty() and not colossi.is_empty() and not scrollers.is_empty(), "C2M1 has all three enemy types")
	for e in level.call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED

	# C2 scroller, 4 m.
	var scroller: Node3D = scrollers[0]
	scroller.process_mode = Node.PROCESS_MODE_INHERIT
	_frame(level, player, scroller, 4.0, 1.3)
	await u.frames(3)
	shots.append(await u.screenshot("enemy_scroller_c2"))
	u.check(scroller.find_child("GlitchHead", true, false) != null, "scroller has the FX-02 glitch head")
	scroller.process_mode = Node.PROCESS_MODE_DISABLED

	# Keyboard warrior, 4 m, mid ranged windup: red mojibake screen.
	var kb: Node3D = keyboards[0]
	kb.process_mode = Node.PROCESS_MODE_INHERIT
	_frame(level, player, kb, 4.0, 1.55)
	kb.set("target", player)
	kb.set("_attack_kind", &"ranged")
	kb.set("_attack_cooldown", 99.0)
	kb.call(&"_set_state", &"windup")
	await u.frames(22)
	shots.append(await u.screenshot("enemy_keyboard_windup"))
	var screen := kb.find_child("ScreenGlitch", true, false)
	u.check(screen != null and StringName(screen.get("state")) == &"alert", "keyboard screen head is in alert during the windup")
	kb.process_mode = Node.PROCESS_MODE_DISABLED

	# Colossus, 6 m, mid charge windup: LOADING screen + crouch.
	var col: Node3D = colossi[0]
	col.process_mode = Node.PROCESS_MODE_INHERIT
	_frame(level, player, col, 6.0, 2.4)
	col.set("target", player)
	col.set("_attack_kind", &"charge")
	col.set("_charge_cool", 99.0)
	col.set("_attack_cooldown", 99.0)
	col.call(&"_set_state", &"windup")
	await u.frames(26)
	shots.append(await u.screenshot("enemy_colossus_charge"))
	var col_screen := col.find_child("ScreenGlitch", true, false)
	u.check(col_screen != null and StringName(col_screen.get("state")) == &"alert", "colossus LOADING screen is in alert during the charge windup")
	col.process_mode = Node.PROCESS_MODE_DISABLED

	# FX-02 hit flash overlay on the scroller (render-only path; headless skips it by design).
	var head_mesh: MeshInstance3D = scroller.find_child("HeadPlaceholder", true, false)
	scroller.process_mode = Node.PROCESS_MODE_INHERIT
	_frame(level, player, scroller, 4.0, 1.3)
	await u.frames(3)
	scroller.call(&"flash", 0.2)
	await u.frames(2)
	var flash_mat: Material = null
	for mi in scroller.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.material_overlay != null and not m.is_in_group(&"no_hit_flash"):
			flash_mat = m.material_overlay
			break
	u.check(flash_mat is ShaderMaterial, "enemy hit flash uses the FX-02 overlay material")
	shots.append(await u.screenshot("enemy_hit_flash"))
	await u.frames(25)
	var cleared := true
	for mi in scroller.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).material_overlay != null:
			cleared = false
	u.check(cleared, "hit flash overlay clears after its timer")
	u.data["screenshots"] = shots
	u.data["head_mesh"] = head_mesh != null
	u.finish("M1_ENEMIES_LOOK_RESULT")


func _frame(level: Node3D, player: Node3D, enemy: Node3D, dist: float, aim_height: float) -> void:
	player.global_position = _open_spot_near(level, enemy, dist) + Vector3(0, 0.1, 0)
	var to_player := player.global_position - enemy.global_position
	enemy.rotation.y = atan2(-to_player.x, -to_player.z)
	_aim_at(player, enemy.global_position + Vector3(0, aim_height, 0))
	_shot_light(enemy, player)


## Temporary key light for the evidence shots (test-only; never written to a scene).
func _shot_light(enemy: Node3D, player: Node3D) -> void:
	var holder := enemy.get_parent() as Node3D
	if holder == null:
		return
	var light := holder.get_node_or_null("ShotLight") as OmniLight3D
	if light == null:
		light = OmniLight3D.new()
		light.name = "ShotLight"
		holder.add_child(light)
	var toward := player.global_position - enemy.global_position
	toward.y = 0.0
	light.global_position = enemy.global_position + toward.normalized() * 2.2 + Vector3(0, 2.2, 0)
	light.light_color = Color(1.0, 0.93, 0.82)
	light.light_energy = 4.0
	light.omni_range = 12.0
	light.shadow_enabled = false


## Walkable cell near the enemy with a clear line of sight to its chest.
func _open_spot_near(level: Node3D, target: Node3D, want: float) -> Vector3:
	var cell: Vector2i = level.call(&"cell_of", target.global_position)
	var best := target.global_position + Vector3(0, 0, 3.0)
	var best_err := INF
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			if dx == 0 and dz == 0:
				continue
			var c: Vector2i = cell + Vector2i(dx, dz)
			if "#=WDRBS".contains(String(level.call(&"map_char", c))):
				continue
			var pos := Vector3(c.x * 3.0 + 1.5, 1.6, c.y * 3.0 + 1.5)
			var err := absf(Vector2(pos.x - target.global_position.x, pos.z - target.global_position.z).length() - want)
			if err >= best_err:
				continue
			var query := PhysicsRayQueryParameters3D.create(pos, target.global_position + Vector3(0, 1.2, 0), 1)
			if not target.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
				continue
			best_err = err
			best = Vector3(pos.x, 0.0, pos.z)
	return best


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch

extends "res://tests/induction/field_phone.gd"
## Compare the production camera and controls across the five field chapters.
## Each capture uses the opening spawn and the same fixed simulation step.

var _desktop := false
var _inspect := false
var _view := Vector2i.ZERO
var _snapshots: Dictionary = {}
var _quality := &"high"
var _exercise_grade := false
const LIGHT_KEYS: Array[StringName] = [
	&"tonemap_exposure", &"tonemap_white", &"glow_enabled", &"glow_hdr_threshold",
	&"glow_bloom", &"glow_intensity", &"fog_light_color", &"fog_density", &"fog_light_energy",
	&"adjustment_enabled", &"adjustment_contrast", &"adjustment_saturation",
]


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		push_error("Set CHECK_OUT to an isolated evidence directory")
		quit(2)
		return
	_desktop = _arg("input", "touch") == "desktop"
	_inspect = _arg("inspect", "no") == "yes"
	_view = Vector2i(_arg("width", "1280").to_int(), _arg("height", "720").to_int())
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for i in 1200:
			if not game.boot_loading():
				break
			await process_frame
	_quality = StringName(_arg("quality", "high"))
	_exercise_grade = _arg("grade", "no") == "yes"
	game.graphics.apply(_quality)
	root.size = _view
	pad = game.touch
	pad.force_visible = not _desktop
	if _arg("notch", "no") == "yes":
		pad.safe_insets_override = Vector4(68, 8, 42, 24)
	var chapters := _arg("chapters", "1").split(",")
	for chapter in chapters:
		game.start_induction(int(chapter))
		var env: Environment = game.level.get_node("WorldEnvironment").environment
		var original := _light(env)
		await _show_chapter(int(chapter))
		if _exercise_grade:
			await _quality_check(env, original, chapter)
		game.open_main_menu()
		await u.frames(8)
		u.check(_light(env) == original, "world restored on exit " + chapter)
	u.data["captures"] = _snapshots
	u.finish("VISOR_RESULT")


func _show_chapter(chapter: int) -> void:
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	for i in 350:
		if not film.preparing and (not film.active or film.elapsed >= 0.24):
			break
		await process_frame
	if film.active:
		film.skip()
	await u.frames(20)
	if _desktop and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player.set_input_owner(&"desktop")
	await u.frames(6)
	u.check(player.field_mode and pad.field_mode and not paused, "field active %d" % chapter)
	var name := "chapter_%d" % chapter
	var world := level.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var lens := root.get_camera_3d()
	var env := lens.environment if lens.environment != null else (world.environment if world != null else null)
	print("VISOR ", name, " ", level.scene_file_path, " ", root.size, " ", pad.size, " ", player.input_owner, " ", lens.get_path(), " MSAA=",root.msaa_3d)
	if env != null:
		print("VISOR env ", [env.tonemap_mode, env.tonemap_exposure, env.tonemap_white, env.glow_enabled, env.glow_hdr_threshold, env.glow_bloom, env.glow_intensity, env.fog_enabled, env.fog_density, env.adjustment_enabled])
	if _inspect:
		var tree := FileAccess.open(u.out_dir.path_join(name + "_ui.txt"), FileAccess.WRITE)
		for c in game.find_children("*", "Control", true, false):
			if c.is_visible_in_tree() and c.modulate.a > 0.01:
				tree.store_line("%s  %s  z%d  mouse=%d  %s" % [game.get_path_to(c), c.get_global_rect(), c.z_index, c.mouse_filter, c.text if c is Label else ""])
		tree.close()
	_check_transparency(name)
	await _capture_view(name)
	if chapter != 1 or _arg("cycle", "no") == "no":
		return
	mission.set_physics_process(false)
	for enemy in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await u.frames(4)
	var at: Vector3 = player.global_position
	_face(at + Vector3(0.6, 2.35, -10.0))
	await u.frames(4)
	await _capture_view("lane")
	var w: Node = player.weapons
	var rifle: Resource = w.current
	w.magazine[rifle.id] = 4
	player.armor = player.max_armor * 0.42
	await u.frames(32)
	await _capture_view("low_ammo")
	intent.reload = true
	await u.frames(36)
	u.check(w.reloading and game.hud.reload_ring.is_active()
			and game.hud.reload_ring.ammo_row == game.v2_hud._ammo_label, "one reload meter by ammo")
	u.check(not film.get_node("HudLayer/Guidance/Bar").is_visible_in_tree(), "no reload tutorial overlap")
	await _capture_view("refill")
	w.select_weapon_id(&"rail")
	await u.frames(35)
	await _capture_view("rail")
	if not _desktop:
		var aim := _point(&"aim")
		_tap(1, aim, true)
		await u.frames(22)
		await _capture_view("scope")
		_tap(1, aim, false)
	w.select_weapon_id(&"bolter")
	w.magazine[rifle.id] = 24
	await u.frames(32)
	var foe: Node3D = mission._spawn_enemy(at + Vector3.FORWARD * 1.9, &"xeno", &"gallery", false)
	_face(foe.aim_point())
	foe.stagger_for(6.0)
	await u.frames(5)
	await _capture_view("melee")
	foe.queue_free()
	await u.frames(4)
	var lever := level.get_node("Belfry/BridgeLever") as Node3D
	await _teleport(LEVER_STAND, lever.aim_point())
	lever.set_enabled(true)
	await u.frames(8)
	await _capture_view("use")
	if not _desktop:
		await _keeper_case(at)


func _check_transparency(tag: String) -> void:
	var v: Control = game.v2_hud
	for zone: Control in [v._vitals_zone, v._ammo_zone, v._objective_zone,
			film.get_node("HudLayer/Guidance/Bar"), game.hud.notice_card,
			game.hud.notice_card.get_node("Body/IconBox")]:
		u.check(zone.get_theme_stylebox("panel") is StyleBoxEmpty, tag + " no panel " + zone.name)
		u.check(zone.mouse_filter == Control.MOUSE_FILTER_IGNORE, tag + " passive " + zone.name)
	for label: Label in [film.transmission, game.hud.prompt_label]:
		u.check(label.get_theme_stylebox("normal") is StyleBoxEmpty
				and label.mouse_filter == Control.MOUSE_FILTER_IGNORE, tag + " text only " + label.name)
	u.check(not v._keeper.get_node("Seals").visible, tag + " no keeper frame")
	u.check(v._quest_tab.get_theme_stylebox("normal") is StyleBoxEmpty, tag + " no quest backing")
	u.check(game.hud.get_node("Crosshair").get_global_rect().get_center().distance_to(
			v.size * 0.5) < 0.5, tag + " centre sight")
	if _desktop:
		u.check(not pad.is_visible_in_tree(), tag + " desktop free of controls")
		return
	for action: StringName in pad.SLOTS:
		var button: Button = pad.button(action)
		var box := button.get_global_rect()
		u.check(button.mouse_filter == Control.MOUSE_FILTER_IGNORE
				and button.focus_mode == Control.FOCUS_NONE, tag + " touch only " + action)
		u.check(box.size.x >= 96.0 and box.get_center().distance_to(v.size * 0.5) >
				box.size.x * 0.5 + 110.0, tag + " clear target " + action)
		if action in [&"fire", &"melee", &"aim"]:
			u.check(box.get_center().distance_to(v.size * 0.5) > v.size.y * 0.362 +
					button.circle_radius() * 0.78, tag + " outside lens " + action)
	u.check(not v._quest_tab.get_global_rect().intersects(pad.pause_button().get_global_rect()),
			tag + " journal clears pause")


func _keeper_case(at: Vector3) -> void:
	await _teleport(at, at + Vector3(0, 1.4, -6))
	var guard: Node3D = mission._spawn_enemy(at + Vector3.FORWARD * 4.7, &"elite", &"hold", false)
	guard.set_physics_process(false)
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(4)
	film.transmission.message("field.aboard", 2.5)
	_press(&"fire")
	await u.frames(10)
	game.v2_hud.show_streak(10)
	await u.frames(4)
	var keeper: Control = game.v2_hud._keeper
	var radio: Label = film.transmission
	var streak: Label = game.v2_hud._streak_label
	u.check(keeper.is_visible_in_tree() and radio.is_visible_in_tree() and streak.is_visible_in_tree(),
			"confirmed heavy contact, radio and streak visible")
	u.check(not keeper.get_global_rect().intersects(radio.get_global_rect()), "radio clears keeper")
	u.check(not streak.get_global_rect().intersects(keeper.get_global_rect()), "streak clears keeper")
	u.check(not film.get_node("HudLayer/Guidance/Bar").is_visible_in_tree(), "movement hint retired")
	await _capture_view("keeper")


func _light(env: Environment) -> Dictionary:
	var values := {}
	for key in LIGHT_KEYS:
		values[key] = env.get(key)
	return values


func _quality_check(env: Environment, original: Dictionary, tag: String) -> void:
	var applied := _light(env)
	var post: Node = game._v2_post_fx
	u.check(post._field_grade and post._env == env, "correct scene grade " + tag)
	u.check(not env.glow_enabled or (env.glow_hdr_threshold >= 1.0 and env.glow_bloom <= 0.02),
			"glow headroom " + tag)
	for key: StringName in [&"grade_enabled", &"grade_env_adjust", &"intensity"]:
		var value: Variant = post.get(key)
		post.set(key, 0.0 if key == &"intensity" else false)
		post._apply_grade()
		u.check(_light(env) == original, "restore " + key + tag)
		post.set(key, value)
		post._apply_grade()
		u.check(_light(env) == applied, "reapply " + key + tag)
	for tier: StringName in [&"low", &"medium", &"high"]:
		game.graphics.apply(tier)
		await u.frames(3)
		u.check(post._field_tier == tier and env.glow_enabled ==
				(bool(original.glow_enabled) and tier != &"low"), "quality " + tier + tag)
		u.check(env.tonemap_exposure == applied.tonemap_exposure, "stable exposure " + tier + tag)
	game.graphics.apply(_quality)


func _capture_view(id: String) -> void:
	var sample: Dictionary = {}
	for key: StringName in pad.SLOTS:
		var b: Button = pad.button(key)
		if b.is_visible_in_tree():
			sample[key] = str(b.get_global_rect())
	_snapshots[id] = sample
	await u.screenshot(id)

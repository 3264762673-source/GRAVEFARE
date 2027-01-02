extends SceneTree
## External --script probe against a mobile boot PCK and a loopback pack server.
## Run via tools/field/test_stream_foundry.py. No unlocks, fake wins or purchases.

const PICKUP := "res://assets/models/PICK-AMMO-9/PICK-AMMO-9"
var game: Node
var delivery: Node
var started := Time.get_ticks_msec()
var peak_texture := 0
var peak_static := 0
var last_texture := 0
var failed := false
var station_samples := {}
var _phase := ""
var _frame_us := 0
var _samples := {}


func _measure_frame() -> void:
	var now := Time.get_ticks_usec()
	if _frame_us > 0:
		var gap := now - _frame_us
		if not _samples.has(_phase):
			_samples[_phase] = []
		_samples[_phase].append([gap, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		if gap > 100000:
			print("DIRECT_STALL ", _phase, " ms=", Time.get_ticks_msec(), " gap_us=", gap)
	_frame_us = now


func _profile_entry(menu: Node, chapter: int) -> bool:
	if not game._mobile_entry or not game._mobile_audio:
		return false
	# Test-only admission fixture. The shipping PCK never contains it.
	var fixture := OS.get_environment("CHECK_OUT").path_join("night.zip")
	if not ProjectSettings.load_resource_pack(fixture):
		return false
	var policy: RefCounted = load("res://tests/seven/night_ticket.gd").open(game)
	var cinema := load("res://game/greyline/transit/cinema.gd") as Script
	var profile := OS.get_environment("PROBE_PROFILE")
	delivery.cinema_tier = cinema.delivery_tier(true, profile)
	game.settings.can_save = false
	game.settings.quality = {"mobile-low": &"low", "mobile-mid": &"medium", "mobile-high": &"high"}[profile]
	game.graphics.apply(game.settings.quality)
	var buttons := [menu.induction_button, menu.foundry_button, menu.yard_button, menu.registry_button, menu.dawn_button]
	_phase = "click"
	RenderingServer.frame_post_draw.connect(_measure_frame)
	_mark("click%d" % chapter)
	_click(buttons[chapter - 1])
	if not await _play(chapter):
		return false
	if chapter >= 3 and policy.calls.is_empty():
		return false
	_phase = "play"
	var origin: Vector3 = game.player.global_position
	var start := Time.get_ticks_msec()
	Input.action_press(&"move_forward")
	while Time.get_ticks_msec() - start < 5000:
		await RenderingServer.frame_post_draw
		if Time.get_ticks_msec() - start >= 950:
			Input.action_release(&"move_forward")
	Input.action_release(&"move_forward")
	RenderingServer.frame_post_draw.disconnect(_measure_frame)
	var travel := origin.distance_to(game.player.global_position)
	_screen("after_move%d" % chapter)
	print("DIRECT_RESULT ", JSON.stringify({"chapter": chapter, "tier": game.graphics.tier,
			"movie": delivery.cinema_tier, "travel": travel, "samples": _samples}))
	return not paused and delivery.mounted("map%d" % chapter) and not game.player.locked \
			and travel > 0.1 and game.graphics.tier == game.settings.quality


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if current_scene != null and game == null:
		var panel := current_scene.get_node_or_null("BootVeil/Transfer")
		if panel != null and panel._done > 0 and panel._done < panel._total:
			station_samples[panel._done] = true
	var texture := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
	peak_texture = maxi(peak_texture, texture)
	peak_static = maxi(peak_static, OS.get_static_memory_usage())
	if absi(texture - last_texture) > 1024 * 1024:
		print("TEXTURE_SAMPLE ", Time.get_ticks_msec(), " ", texture)
		last_texture = texture
	return false


func _mark(stage: String) -> void:
	print("COLD_STAGE ", JSON.stringify({"stage": stage, "ms": Time.get_ticks_msec(),
			"unix_ms": roundi(Time.get_unix_time_from_system() * 1000),
			"heap_max": OS.get_static_memory_peak_usage(),
			"texture_peak": peak_texture, "static_peak": peak_static}))


func _pack(id: String, result: RefCounted) -> void:
	print("COLD_PACK ", JSON.stringify({"id": id, "ok": result.ok, "source": result.cache_source,
			"end": Time.get_ticks_msec(), "network_ms": result.network_ms, "bytes": result.network_bytes,
			"heap_max": OS.get_static_memory_peak_usage(),
			"verify_decode_ms": result.verify_decode_ms, "write_ms": result.file_write_ms,
			"mount_ms": result.mount_ms, "total_ms": result.elapsed_ms}))


func _click(button: Button) -> void:
	if not button.is_visible_in_tree() or button.disabled:
		push_error("Unavailable control " + str(button.get_path()))
		failed = true
		return
	var point: Vector2 = root.get_final_transform() * button.get_global_rect().get_center()
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		Input.parse_input_event(event)


func _weapons_ready() -> bool:
	for weapon: Resource in [game.v2_bolter, game.v2_chainsword]:
		if weapon == null:
			return false
		var model := weapon.get(&"model_scene") as PackedScene
		if model == null or not model.can_instantiate():
			return false
	return true


func _play(chapter: int) -> bool:
	var seen := false
	var mark_ready := false
	var skip_sent := false
	var args := OS.get_cmdline_user_args()
	var last_draw := 0
	var gaps: Array[int] = []
	var main_gaps: Array[int] = []
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline and not failed:
		await RenderingServer.frame_post_draw
		var film := game.get_node_or_null("FieldCover/Transit") as Node
		if not _phase.is_empty():
			if is_instance_valid(game.level):
				_phase = "warm"
			elif game.player != null:
				_phase = "rig"
			elif delivery.mounted("map%d" % chapter) and delivery.mounted("field"):
				_phase = "scene"
		if chapter >= 2 and film != null and film.running:
			if not film._focused:
				film._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
			if not film._window_active:
				film._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
			if film.first_drawn:
				var now := Time.get_ticks_usec()
				if not seen:
					seen = true
					var picture: TextureRect = film.get_node("%Picture")
					if not picture.is_visible_in_tree() or picture.texture != film._decoder.get_video_texture() \
							or game.hud.get_node("Crosshair").is_visible_in_tree():
						return false
					var size: Vector2 = film._decoder.get_video_texture().get_size()
					var expected := Vector2(1920, 1080) if delivery.cinema_tier == &"high" else Vector2(854, 480)
					print("COLD_MOVIE ", film._decoder.stream.file, " ", size)
					if delivery._groups.has("cinema-low-t12") and size != expected:
						return false
					_mark("video%d" % chapter)
				if last_draw != 0:
					gaps.append(now - last_draw)
					if film.playing_main():
						main_gaps.append(now - last_draw)
				last_draw = now
				if film.map_ready and not mark_ready:
					mark_ready = true
					_mark("ready%d" % chapter)
				if ("--revisit" in args or "--skip-film" in args) and not skip_sent:
					skip_sent = true
					for down in [true, false]:
						var event := InputEventAction.new()
						event.action = &"tutorial_skip"
						event.pressed = down
						Input.parse_input_event(event)
		if game.field_chapter() != chapter or is_instance_valid(game._field_cover) or game.player == null:
			continue
		var orders: Node = game.level.get_node("Orders")
		if chapter == 1 and orders.active and orders.index == 0:
			if not orders.preparing and orders.elapsed > 0.42 and orders._skip_age >= orders.skip_guard:
				orders.skip()
			continue
		if not paused and not orders.blocks_play() and not game.desktop_input.blocked \
				and game.player.camera.current and game.gameplay_hud_visible() and not game.ticket.visible \
				and game.player.input_owner in [&"desktop", &"touch"] and not game.player.locked:
			if chapter >= 2:
				if not seen:
					return false
				if not main_gaps.is_empty():
					main_gaps.sort()
					print("MAIN_GAPS count=", main_gaps.size(), " p95_us=", main_gaps[floori(main_gaps.size() * 0.95)],
							" max_us=", main_gaps.back(), " above50=", main_gaps.filter(func(g: int) -> bool: return g > 50000).size())
				if not gaps.is_empty():
					gaps.sort()
					print("MOVIE_GAPS count=", gaps.size(), " p95_us=", gaps[floori(gaps.size() * 0.95)],
							" max_us=", gaps.back(), " above50=", gaps.filter(func(g: int) -> bool: return g > 50000).size())
			_mark("play%d" % chapter)
			return game.hud.get_node("Crosshair").is_visible_in_tree() and delivery.mounted("field") \
					and _weapons_ready() and game.get_node("Player") == game.player \
					and game.get_node("AudioDirector") is not InstancePlaceholder \
					and game.get_node("EffectsDirector") is not InstancePlaceholder \
					and game.get_node("HudLayer/ImpactReadout") is not InstancePlaceholder \
					and game.player.aim_toggle == game.settings.aim_toggle
	return false


func _clear_belfry() -> bool:
	# These four existing test scripts are mounted only for the real combat run.
	var helpers := OS.get_environment("CHECK_OUT").path_join("pilot.zip")
	if not ProjectSettings.load_resource_pack(helpers, false):
		return false
	var driver: SceneTree = load("res://tests/induction/field_run.gd").new()
	driver.u = load("res://tests/doom/check_util.gd").new(self)
	driver.game = game
	driver.menus = game.menus
	driver.level = game.level
	driver.objective = game.objective
	driver.mission = game.level.get_node("Mission")
	driver.player = game.player
	driver.intent = game.player.intent
	driver.mode = "pilot"
	driver.rng.seed = 5401
	var owner: StringName = game.player.input_owner
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var last_step: StringName
	while not game.menus.v2_end_visible() and game.player.alive and driver._game_t < 300.0:
		await physics_frame
		if paused or game.level.get_node("Orders").active:
			continue
		if NavigationServer3D.map_get_iteration_id(game.player.get_world_3d().navigation_map) == 0:
			continue
		if last_step != game.objective.step_id:
			last_step = game.objective.step_id
			print("BELFRY_STEP ", last_step)
		if game.player.input_owner != &"script":
			game.player.set_input_owner(&"script")
		driver._game_t += dt
		driver._pilot(dt)
	game.player.set_input_owner(owner)
	driver.free()
	for frame in 35:
		await process_frame
	if not game.last_results.get("won", false) or not game.menus.v2_end_visible():
		return false
	_mark("won1")
	_click(game.menus._field_end.forward)
	return not failed


func _check_pickup() -> bool:
	var prefab := load("res://game/level/PickupAmmo9.tscn") as PackedScene
	if prefab == null:
		return false
	var item := prefab.instantiate()
	var textures := {}
	for mesh: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(i) as BaseMaterial3D
			if mat != null:
				for tex in [mat.albedo_texture, mat.emission_texture]:
					if tex is Texture2D and tex.get_width() > 0:
						textures[tex.resource_path] = true
	item.free()
	print("PICKUP_TEXTURES ", textures.keys())
	for suffix in ["_pk_ammo9_print_albedo.png", "_pk_ammo9_print_emission.png", "_pk_palette_albedo.png"]:
		if not textures.has(PICKUP + suffix):
			return false
	return true


func _only_station() -> bool:
	return game.player == null and game.get_node("Player") is InstancePlaceholder \
			and game.get_node("AudioDirector") is InstancePlaceholder \
			and game.get_node("EffectsDirector") is InstancePlaceholder \
			and not FileAccess.file_exists(PICKUP + ".glb.import") \
			and delivery.mounted("station") and not delivery.mounted("field")


func _empty_quay(menu: Node) -> bool:
	var backdrop: Node = game.menus.menu_backdrop()
	if backdrop == null or not backdrop.camera.current or not backdrop.floor_mesh.is_visible_in_tree() \
			or not backdrop.get_node("Set").is_visible_in_tree():
		return false
	for button: Button in [menu.induction_button, menu.foundry_button, menu.settings_button]:
		if not button.is_visible_in_tree() or button.disabled:
			return false
	for id in delivery._groups.showcase:
		if delivery._loader.is_mounted(id):
			return false
	for path in ["res://assets/models/V2-MARINE/V2-MARINE.tscn",
			"res://assets/models/V2-MARINE-HD/v2_marine_anims.tres",
			"res://assets/models/ENM-SCROLLER-C1/enm_scroller_c1_anims.tres",
			"res://assets/models/V2-BOLTER/V2-BOLTER.tscn",
			"res://assets/models/V2-CHAINSWORD/V2-CHAINSWORD.tscn"]:
		if ResourceLoader.has_cached(path):
			return false
	return backdrop.marine == null and game.v2_bolter == null and game.v2_chainsword == null


func _screen(stage: String) -> void:
	_mark(stage)
	var dir := OS.get_environment("CHECK_OUT")
	if dir.is_absolute_path() and root.get_texture().get_image().save_png(dir.path_join(stage + ".png")) != OK:
		failed = true


func _wait_showcase() -> bool:
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		var backdrop: Node = game.menus.menu_backdrop()
		if backdrop == null or not game.menus.v2_menu_visible():
			return false
		if backdrop.marine == null:
			continue
		var skeleton: Node = backdrop.marine.get_node("Model/Armature/Skeleton3D")
		return delivery.mounted("showcase") and backdrop.marine.is_visible_in_tree() \
				and backdrop._idle.is_playing() and backdrop._pose != null \
				and skeleton.has_node("BolterAttach/Grip/Bolter") and skeleton.has_node("SwordAttach/Grip/Chainsword")
	return false


func _stay_in_menu(menu: Node) -> bool:
	if delivery._groups.has("showcase"):
		while game.has_node("BootVeil"):
			await process_frame
		await RenderingServer.frame_post_draw
		if not _empty_quay(menu):
			return false
		_screen("menu_interactive")
	_click(menu.settings_button)
	for frame in 8:
		await process_frame
	if not game.pause_menu.settings_open():
		return false
	game.settings.set_value(&"aim_toggle", not game.settings.aim_toggle)
	game.pause_menu.close()
	if delivery._groups.has("showcase"):
		if not await _wait_showcase() or not _only_station():
			return false
		_screen("showcase_ready")
	# An existing checkpoint must present a choice before any download.
	game.settings.furnace_first = &"high"
	for button: Button in [menu.foundry_button, menu.yard_button]:
		_click(button)
		for tick in 180:
			await process_frame
			if game.ticket.visible and not game.ticket.waiting and game.ticket._guard <= 0.0:
				break
		if not game.ticket.visible or not _only_station():
			return false
		game.ticket._back()
		for tick in 6:
			await process_frame
		if game.ticket.visible or not game.menus.v2_menu_visible():
			return false
	return _only_station()


## Alternate the actual chapter buttons in a single process. The station
## keeps the current map as a backdrop until the next map takes its place.
func _revisit(menu: Node) -> bool:
	game.settings.can_save = false
	var previous: WeakRef
	for cycle in range(1, 9):
		for chapter in [1, 2]:
			_click(menu.induction_button if chapter == 1 else menu.foundry_button)
			if not await _play(chapter):
				return false
			for frame in 30:
				await RenderingServer.frame_post_draw
			var retained := previous != null and previous.get_ref() != null
			print("MEMORY_CYCLE ", JSON.stringify({
				"stage": "round%d_play%d" % [cycle, chapter],
				"unix_ms": roundi(Time.get_unix_time_from_system() * 1000),
				"prev_level_alive": retained, "nodes": get_node_count(),
				"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
				"static": OS.get_static_memory_usage(),
				"texture": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED),
				"buffer": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED),
			}))
			if retained or (cycle == 1 and chapter == 1 and delivery.mounted("map2")):
				return false
			previous = weakref(game.level)
			game.open_main_menu()
			for frame in 12:
				await RenderingServer.frame_post_draw
			if not paused or not game.menus.v2_menu_visible():
				return false
			if cycle == 1 and chapter == 1 and delivery._groups.has("showcase") and not await _wait_showcase():
				return false
	return delivery.mounted("map2") and _check_pickup()


func _run() -> void:
	if not OS.get_environment("CHECK_OUT").is_absolute_path() \
			or not OS.get_user_data_dir().begins_with(OS.get_environment("CHECK_OUT") + "/"):
		quit(2)
		return
	seed(424242)
	var fixture := OS.get_environment("CHECK_OUT").path_join("later.zip")
	if FileAccess.file_exists(fixture) and not ProjectSettings.load_resource_pack(fixture):
		quit(2)
		return
	_mark("script")
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	var deadline := started + 120000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene == null:
			continue
		if delivery == null:
			delivery = current_scene.get_node_or_null("FieldDelivery")
			if delivery != null:
				delivery._loader.pack_finished.connect(_pack)
		game = current_scene.get_node_or_null("GameRoot")
		if game != null and not game.boot_loading() and game.menus.v2_menu_visible():
			break
	if game == null or delivery == null or game.boot_loading() or not game.menus.v2_menu_visible():
		push_error("Cold station unavailable")
		quit(1)
		return
	await RenderingServer.frame_post_draw
	_mark("menu")
	print("STATION_PARTIAL_UPDATES ", station_samples.size())
	if not _only_station():
		push_error("Combat nodes or resources present before selection")
		quit(1)
		return
	var menu: Node = game.menus.v2_main_menu()
	if delivery._groups.has("showcase") and not _empty_quay(menu):
		push_error("Incomplete station or premature display load")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var ok := true
	var selected := OS.get_environment("PROBE_CHAPTER").to_int()
	if selected > 0:
		ok = await _profile_entry(menu, selected)
	elif "--revisit" in args:
		ok = await _revisit(menu)
	elif "--menu-only" in args:
		ok = await _stay_in_menu(menu)
	elif "--direct" in args:
		_mark("click2")
		_click(menu.foundry_button)
	else:
		_mark("click1")
		_click(menu.induction_button)
		ok = await _play(1)
		if ok and "--entry-only" not in args:
			ok = await _clear_belfry()
	if ok and selected == 0 and "--entry-only" not in args and "--menu-only" not in args and "--revisit" not in args:
		var first_player: Node = game.player
		ok = await _play(2)
		if first_player != null:
			ok = ok and game.player == first_player
		if ok:
			ok = delivery.mounted("map2") and _check_pickup()
			if delivery._groups.has("later"):
				ok = ok and delivery.mounted("later")
	for chapter in range(3, 6):
		if chapter != selected:
			ok = ok and not delivery.mounted("map%d" % chapter)
	if delivery._groups.has("showcase") and ("--direct" in args or "--entry-only" in args):
		var backdrop: Node = game.menus._backdrop
		ok = ok and delivery.mounted("showcase") and (not is_instance_valid(backdrop) or backdrop.marine == null)
	ok = ok and not failed
	print("COLD_FOUNDRY_RESULT ok=", ok, " direct=", "--direct" in args, " later=", delivery._groups.has("later"))
	current_scene.queue_free()
	for tick in 6:
		await process_frame
	quit(0 if ok else 1)

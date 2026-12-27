extends SceneTree


## Launch each sample in a fresh process and isolated user directory with CHECK_OUT.
## Real-time rendered route, e.g. -- android_audio_test android_loading_test tier=medium
## Optional menu_only stops before chapter input. full_story plays the prologue uncut.
## Draw stamps measure frame_post_draw, not physical display scanout or GPU duration.
## The probe takes no screenshots and writes its data only after measurement.

# This file is also run externally against real release PCKs. It must stay
# independent of the tests, tools and source tree excluded from those packs.
class Receipt:
	var out_dir := OS.get_environment("CHECK_OUT")
	var data: Dictionary = {}
	var failures: Array[String] = []
	var passes := 0

	func check(condition: bool, label: String) -> void:
		if condition:
			passes += 1
		else:
			failures.append(label)
			push_error("STARTUP_CHECK_FAILED " + label)

	func finish(marker: String) -> void:
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		var tree := Engine.get_main_loop() as SceneTree
		if file == null:
			push_error("Cannot write the isolated startup receipt")
			tree.quit(2)
			return
		data["passes"] = passes
		data["failures"] = failures
		file.store_string(JSON.stringify({ "ok": failures.is_empty(), "data": data }))
		file.close()
		print("%s checks=%d failures=%d" % [marker, passes + failures.size(), failures.size()])
		tree.quit(0 if failures.is_empty() else 1)


const MARK := "STARTUP_COMPARISON_RESULT"
const LIMIT_MS := 90000
const COMBAT_LIMIT_MS := 5000

var _check: Receipt
var _game: Node
var _menu_button: Button
var _start_us: int
var _stamps: Dictionary = {}
var _draws: Array[int] = []
var _ticket_serial: int
var _focus_changes: Array[String] = []
var _watch: Array[String] = []
var _cached: Dictionary = {}
var _strict := false
var _shot_id: StringName
var _shot_count := 0
var _flare_serial: int = -1
var _edge: Node3D
var _blast_count := 0
var _blast_at: Vector3
var _blast_radius: float
var _measured_foe: Node3D
var _chapter_enemies: Node


func _initialize() -> void:
	_run.call_deferred()


func _observe(label: String) -> void:
	for path: String in _watch:
		if (
				not _cached.has(path)
				and (ResourceLoader.has_cached(path) or ResourceLoader.has_cached(path + "c"))
		):
			_cached[path] = label


func _focus_change(state: String) -> void:
	_focus_changes.append("%s@%d" % [state, Time.get_ticks_msec()])


func _option(prefix: String, fallback: String) -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(prefix + "="):
			return arg.trim_prefix(prefix + "=")
	return fallback


func _mark(label: String, stamp: int = 0) -> void:
	if not _stamps.has(label):
		_stamps[label] = stamp if stamp > 0 else Time.get_ticks_usec()


func _draw() -> void:
	var now := Time.get_ticks_usec()
	_draws.append(now)
	if _draws.size() == 1:
		_mark("first_draw", now)
	if current_scene == null:
		return
	if not _stamps.has("first_content"):
		# Exclude the blank SceneTree bootstrap frame. Require a rendered loading
		# curtain or a visible menu before recording the first content stamp.
		var cover: CanvasLayer = current_scene.get_node_or_null("BootVeil") as CanvasLayer
		if cover == null and is_instance_valid(_game):
			cover = _game.get_node_or_null("BootVeil") as CanvasLayer
		if cover != null and cover.visible and cover.has_node("Veil"):
			_mark("first_content", now)
			_check.data["first_content"] = "loading_curtain"
		elif is_instance_valid(_game) and _game.menus.v2_menu_visible():
			_mark("first_content", now)
			_check.data["first_content"] = "menu"
	if _shot_count > 0 and not _stamps.has("shot_draw"):
		_mark("shot_draw", now)
		if is_instance_valid(_edge):
			var flash: MeshInstance3D = _edge.get_node("Flare")
			_check.data["muzzle"] = {
				"primed": _edge.primed,
				"serial_delta": _edge._serial - _flare_serial,
				"visible_on_shot_draw": flash.is_visible_in_tree(),
			}
	if _blast_count > 0:
		_mark("blast_draw", now)
	if (
			_stamps.has("control")
			and not _stamps.has("first_enemy")
			and is_instance_valid(_chapter_enemies)
	):
		for node: Node3D in _chapter_enemies.get_children():
			if (
					node.has_meta(&"kind")
					and node.get_meta(&"segment", &"") != &"probe"
					and node.is_visible_in_tree()
			):
				if not _game.player.camera.is_position_in_frustum(node.aim_point()):
					continue
				_mark("first_enemy", now)
				_check.data["first_enemy_kind"] = String(node.get_meta(&"kind"))
				(
						_check.data["enemy_in_frustum"]
				) = _game.player.camera.is_position_in_frustum(node.aim_point())
				break


func _run() -> void:
	_check = Receipt.new()
	if not _check.out_dir.is_absolute_path():
		push_error("Use an isolated absolute CHECK_OUT directory")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_check.out_dir)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_check.check(DisplayServer.get_name() != "headless", "a rendered viewport is required")
	_check.check(not OS.get_cmdline_args().has("--fixed-fps"), "real time is required")
	_check.check(
			not args.has("--session") and not args.has("--local-direct"),
			"single-player route"
	)
	if not _check.failures.is_empty():
		_check.finish(MARK)
		return
	_strict = args.has("strict_entry")
	var paths := OS.get_environment("GRAVEFARE_AUDIT_PATHS")
	if not paths.is_empty():
		for path: String in FileAccess.get_file_as_string(paths).split("\n", false):
			if path.strip_edges().begins_with("res://"):
				_watch.append(path.strip_edges())
	root.focus_exited.connect(_focus_change.bind("out"))
	root.focus_entered.connect(_focus_change.bind("in"))
	# Observe at the start of dispatch, before the level registers its audio
	# and effect receivers. Count only the first real shot and blast.
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_fired.connect(_shot)
	bus.explosion.connect(_burst)
	_observe("autoload")
	var quick := args.has("menu_only")
	var uncut := args.has("full_story")
	_check.data["route"] = "menu" if quick else ("full_story" if uncut else "skip")
	_check.data["audio_driver"] = AudioServer.get_driver_name()
	_check.data["rendering_method"] = RenderingServer.get_current_rendering_method()
	_check.data["engine"] = Engine.get_version_info().string
	_check.data["viewport"] = str(root.size)
	_check.data["requested_tier"] = _option("tier", "medium")
	_start_us = Time.get_ticks_usec()
	_mark("request", _start_us)
	RenderingServer.frame_post_draw.connect(_draw)
	var start_error := change_scene_to_file(
			ProjectSettings.get_setting("application/run/main_scene")
	)
	_check.check(start_error == OK, "request normal entry scene")
	if start_error == OK and await _open_menu():
		if not quick and await _enter_chapter(uncut):
			if await _move_and_fire():
				await _blast()
	await _finish()


func _open_menu() -> bool:
	var deadline: int = Time.get_ticks_msec() + LIMIT_MS
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene == null:
			continue
		_mark("main")
		_game = current_scene.get_node_or_null("GameRoot")
		if _game != null:
			break
	_check.check(_game != null, "campaign mounted")
	if _game == null:
		return false
	_mark("game_root")
	_game.settings.can_save = false
	_game.touch.force_visible = true
	_game.graphics.apply(StringName(_check.data["requested_tier"]))
	_check.data["android_route"] = bool(_game._mobile_entry)
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		if _game.boot_loading() or _game.has_node("BootVeil") or current_scene.has_node("BootVeil"):
			continue
		if not paused or not _game.menus.v2_menu_visible() or _game.menus.field_loading:
			continue
		_menu_button = _game.menus.v2_main_menu().induction_button
		if _menu_button.disabled or not _menu_button.is_visible_in_tree():
			continue
		var bounds: Rect2 = _menu_button.get_global_rect()
		if not bounds.has_area() or not root.get_visible_rect().has_point(bounds.get_center()):
			continue
		_mark("menu_draw", _draws.back())
		_observe("menu")
		if _strict:
			_check.check(
					not ResourceLoader.has_cached("res://game/Player.tscn"),
					"no dormant network Player"
			)
			_check.check(
					not ResourceLoader.has_cached("res://client/session_root.gd"),
					"no dormant session UI"
			)
			_check.check(
					not ResourceLoader.has_cached(_game.v2_level_path),
					"legacy level stayed unloaded"
			)
			_check.check(_game.level == null, "station owns the campaign backdrop")
		_check.check(_stamps.has("first_content"), "rendered loading curtain or menu")
		_check.check(_game.menus.menu_backdrop() != null, "station present")
		_check.data["tier"] = String(_game.graphics.tier)
		_check.data["scale"] = root.scaling_3d_scale
		_check.data["max_fps"] = Engine.max_fps
		return true
	_check.check(false, "menu ready before timeout")
	return false


func _contact(id: int, pos: Vector2, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = id
	touch.pressed = down
	touch.position = pos
	root.push_input(touch, true)


func _tap(button: Button) -> void:
	var center: Vector2 = button.get_global_rect().get_center()
	_contact(1, center, true)
	_contact(1, center, false)


func _enter_chapter(uncut: bool) -> bool:
	# The main-menu tap and chapter transition are real. No live Host is involved.
	_ticket_serial = _game.ticket._serial
	_menu_button.pressed.connect(func() -> void: _mark("tap_accepted"), CONNECT_ONE_SHOT)
	await process_frame
	_mark("chapter_tap")
	_tap(_menu_button)
	_mark("tap_returned")
	var deadline: int = Time.get_ticks_msec() + LIMIT_MS + (180000 if uncut else 0)
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		if _game.field_chapter() != 1 or _game.menus.v2_menu_visible():
			continue
		var now: int = _draws.back()
		_mark("chapter_mounted", now)
		var orders: Node = _game.level.get_node("Orders")
		if orders.active and not orders.preparing and not _game.has_node("FieldCover"):
			_mark("opening_ready", now)
			var shutter: ColorRect = orders.get_node("HudLayer/Film/Shutter")
			if (
					orders._beat != null
					and shutter.color.a < 0.25
					and orders.get_node("Camera").current
			):
				_mark("story_draw", now)
			if (
					not uncut
					and not _stamps.has("skip")
					and orders.elapsed > 0.25
					and _stamps.has("story_draw")
			):
				_mark("skip")
				orders.skip()
			continue
		if paused or _game.player.locked or not _game.gameplay_hud_visible():
			continue
		if (
				not _game.touch.visible
				or not _game.player.camera.current
				or _game.desktop_input.blocked
		):
			continue
		if _game.has_node("FieldCover") or _game.menus.field_loading:
			continue
		_mark("control", now)
		_chapter_enemies = _game.level.get_node("Enemies")
		_check.check(_stamps.has("tap_accepted"), "chapter button accepted the touch")
		_check.check(_stamps.has("story_draw"), "opening camera drew the first story beat")
		_check.check(_stamps.has("skip") != uncut, "requested story route")
		_check.check(
				_game.ticket._serial == _ticket_serial and not _game.ticket.visible,
				"chapter one stays free"
		)
		_check.check(
				is_equal_approx(root.scaling_3d_scale, float(_check.data["scale"])),
				"cover restores 3D resolution"
		)
		_observe("control")
		return true
	_check.check(false, "chapter handoff before timeout")
	return false


func _shot(id: StringName, _muzzle: Transform3D) -> void:
	_shot_count += 1
	if _shot_count == 1:
		_mark("shot")
		_shot_id = id


func _burst(pos: Vector3, radius: float) -> void:
	_blast_count += 1
	if _blast_count == 1:
		_mark("blast")
		_blast_at = pos
		_blast_radius = radius


func _move_and_fire() -> bool:
	var player: Node3D = _game.player
	var pad: Control = _game.touch
	_edge = _game.get_node("FieldEdge")
	_flare_serial = _edge._serial
	var origin: Vector3 = player.global_position
	var stick: Vector2 = pad.size * Vector2(0.17, 0.58)
	var tab: Button = _game.get_node("HudLayer/QuestTab")
	var map_area: Rect2 = tab.get_global_rect()
	_check.data["first_map_rect"] = [map_area.position.x, map_area.position.y, map_area.size.x, map_area.size.y]
	if _strict:
		var label_area: Rect2 = _game.v2_hud._objective_box.get_global_rect()
		_check.check(
				tab.is_visible_in_tree() and not tab.disabled and map_area.encloses(label_area)
				and root.get_visible_rect().encloses(map_area) and not map_area.has_point(stick),
				"map fits the first interactive draw and leaves the stick free"
		)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.relative = Vector2.UP * float(pad.stick_radius) * 0.8
	drag.screen_relative = drag.relative
	drag.position = stick + drag.relative
	_mark("move_input")
	_contact(0, stick, true)
	root.push_input(drag, true)
	var deadline: int = Time.get_ticks_msec() + COMBAT_LIMIT_MS
	var distance := 0.0
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		var moved: Vector3 = player.global_position - origin
		distance = Vector2(moved.x, moved.z).length()
		if player.input_owner == &"touch" and player.intent.move.y > 0.0 and distance > 0.01:
			_mark("moved", _draws.back())
			break
	_contact(0, drag.position, false)
	_check.data["moved_m"] = distance
	_check.check(_stamps.has("moved"), "touch walk translated the player")
	if not _stamps.has("moved"):
		return false
	var fire: Button = pad.button(&"fire")
	var before: int = player.weapons.rounds()
	_check.check(fire.is_visible_in_tree() and not fire.disabled, "fire button enabled")
	_mark("fire_input")
	_tap(fire)
	deadline = Time.get_ticks_msec() + COMBAT_LIMIT_MS
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		if (
				_stamps.has("shot_draw")
				and _stamps.has("first_enemy")
				and Time.get_ticks_usec() - int(_stamps["shot_draw"]) >= 500000
		):
			break
	var spent: int = before - int(player.weapons.rounds())
	_check.data["ammunition_spent"] = spent
	_check.data["weapon"] = String(_shot_id)
	_check.check(
			_shot_count == 1 and spent == 1 and _stamps.has("shot_draw"),
			"one real shot and one round consumed"
	)
	var muzzle: Dictionary = _check.data.get("muzzle", {})
	_check.check(
			int(muzzle.get("serial_delta", -1)) == 1 and int(muzzle.get("primed", 0)) > 0,
			"one primed muzzle discharge"
	)
	_check.check(
			bool(muzzle.get("visible_on_shot_draw", false)),
			"muzzle is visible on the shot draw"
	)
	_check.check(_stamps.has("first_enemy"), "mission spawned an enemy in the camera frustum")
	return _stamps.has("shot_draw")


func _blast() -> void:
	# Same mission and damage pipeline as a regular Bloater. The placement and
	# windup trigger are a deterministic encounter fixture, not campaign pacing.
	var player: Node3D = _game.player
	var mission: Node = _game.level.get_node("Mission")
	var fx: Node = get_first_node_in_group(&"effects_director").get_node("ExplosionFX")
	var fx_before: int = fx.stats().played
	var durability: float = player.health + player.armor
	var target := player.global_position - player.global_basis.z * 1.9
	_check.check(_blast_count == 0, "no unrelated gameplay explosion before the fixture")
	_mark("spawn_bloater")
	_measured_foe = mission._spawn_enemy(target, &"bloater", &"probe", false)
	var expected_radius: float = _measured_foe.blast_radius
	_measured_foe.start_swell()
	_mark("windup")
	var deadline: int = Time.get_ticks_msec() + COMBAT_LIMIT_MS
	while Time.get_ticks_msec() < deadline:
		await RenderingServer.frame_post_draw
		if _stamps.has("blast_draw"):
			break
	_check.check(_blast_count == 1 and _stamps.has("blast_draw"), "one observed gameplay explosion")
	if not _stamps.has("blast_draw"):
		return
	var damage: float = durability - float(player.health) - float(player.armor)
	var visible_pool := false
	for slot: Node3D in fx._pool():
		if slot.is_visible_in_tree() and slot.global_position.is_equal_approx(_blast_at):
			visible_pool = true
			break
	(
			_check.data["explosion"]
	) = {
		"kind": "scripted_bloater",
		"damage": damage,
		"radius": _blast_radius,
		"slot_visible": visible_pool,
	}
	_check.check(
			is_equal_approx(_blast_radius, expected_radius) and damage > 0.0,
			"blast radius and gameplay damage"
	)
	_check.check(
			int(fx.stats().played) > fx_before and visible_pool,
			"matched explosion FX in the event frame"
	)
	while Time.get_ticks_usec() - int(_stamps["blast_draw"]) < 500000:
		await RenderingServer.frame_post_draw


func _delta(values: Dictionary, name: String, begin: String, end: String) -> void:
	if _stamps.has(begin) and _stamps.has(end):
		values[name] = (int(_stamps[end]) - int(_stamps[begin])) * 0.001


func _finish() -> void:
	RenderingServer.frame_post_draw.disconnect(_draw)
	_observe("finish")
	_check.data["cache_first_hit"] = _cached
	_check.data["watched_scripts"] = _watch.size()
	_check.data["focus_changes"] = _focus_changes
	if _strict:
		_check.check(
				not _watch.is_empty() and _cached.is_empty(),
				"no observed server script through gameplay"
		)
	var elapsed: Dictionary = {}
	var totals: Dictionary = {}
	for label: String in _stamps:
		totals[label] = int(_stamps[label]) * 0.001
		_delta(elapsed, label, "request", label)
	var durations: Dictionary = {}
	_delta(durations, "menu_to_accept", "menu_draw", "tap_accepted")
	_delta(durations, "chapter_to_opening", "chapter_tap", "opening_ready")
	_delta(durations, "chapter_to_story", "chapter_tap", "story_draw")
	_delta(durations, "chapter_to_control", "chapter_tap", "control")
	_delta(durations, "story_to_control", "story_draw", "control")
	_delta(durations, "chapter_to_movement", "chapter_tap", "moved")
	_delta(durations, "move_to_draw", "move_input", "moved")
	_delta(durations, "fire_to_event", "fire_input", "shot")
	_delta(durations, "fire_to_draw", "fire_input", "shot_draw")
	_delta(durations, "windup_to_blast", "windup", "blast")
	_delta(durations, "blast_to_draw", "blast", "blast_draw")
	_delta(durations, "skip_to_control", "skip", "control")
	_check.data["engine_ms"] = totals
	_check.data["since_request_ms"] = elapsed
	_check.data["durations_ms"] = durations
	var gaps: Array[float] = []
	for i in range(1, _draws.size()):
		gaps.append((_draws[i] - _draws[i - 1]) * 0.001)
	_check.data["frame_gaps_ms"] = gaps
	var windows: Dictionary = {}
	for key: String in ["menu_draw", "control", "first_enemy", "shot_draw", "blast_draw"]:
		if not _stamps.has(key):
			continue
		var at: int = _stamps[key]
		var center := _draws.find(at)
		if center <= 0:
			continue
		var subset: Array[float] = gaps.slice(center - 1, center + 5)
		(
				windows[key]
		) = {
			"draw_index": center,
			"trigger_frame_ms": gaps[center - 1],
			"peak_including_trigger_ms": subset.max(),
			"frames": subset.size(),
		}
	_check.data["frame_windows"] = windows
	if is_instance_valid(_game):
		_check.data["boot"] = _game.boot_steps.duplicate(true)
		_game.queue_free()
		# Let Dummy consume the last stop commands before retiring the scene.
		var deadline := Time.get_ticks_msec() + 100
		await process_frame
		await process_frame
		while AudioServer.get_driver_name() == "Dummy" and Time.get_ticks_msec() < deadline:
			await process_frame
	print(
			"STARTUP_COMPARISON_MS ",
			JSON.stringify(
					{ "engine_ms": totals, "durations_ms": durations, "frame_windows": windows }
			)
	)
	_check.finish(MARK)

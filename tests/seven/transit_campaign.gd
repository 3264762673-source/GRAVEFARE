extends SceneTree
## One editor launch, one live campaign. Only clicks, keys and ordinary
## movement/weapon intent drive the game. The chapter drivers are borrowed
## as synchronous strategy objects. Never initialize their own main loops.
## Rendered engine-cli check run, fresh CHECK_OUT, -- --v2-seed=54 --language=en
## Add alternate to exercise the opposite valve, yard, shutter and train routes.

const Util = preload("res://tests/doom/check_util.gd")
const Cinema = preload("res://game/greyline/transit/cinema.gd")
const Mix = preload("res://tests/induction/film_audio.gd")
const ReplayTrace = preload("res://tests/seven/transit_replay_trace.gd")
const BELFRY = preload("res://tests/seven/cg_free_route.gd").BelfryPilot
const Foundry = preload("res://tests/induction/field_foundry_run.gd")
const Yard = preload("res://tests/seven/yard_pilot.gd")
const Archive = preload("res://tests/seven/archive_pilot.gd")
const Dawn = preload("res://tests/seven/dawn_pilot.gd")
const MARKER := "TRANSIT_CAMPAIGN_RESULT"
const TRAIL := "user://field_review/run0.jsonl"
const SAVE := "user://brainrot_settings.cfg"
const SESSION_CAP_MS := 575000
const IDS := [
	&"field_belfry",
	&"field_foundry",
	&"field_railyard",
	&"field_reliquary",
	&"field_dawn",
]

var u: Util
var game: Node
var menus: Node
var player: CharacterBody3D
var observer: Node
var policy: RefCounted
var mission: Node
var orders: Node
var driver: Object
var owner: StringName
var alternate: bool
var began: int
var chapter: int
var stage: Dictionary
var route: Array[Dictionary] = []
var covers: Array[Dictionary] = []
var starts: Array[StringName] = []
var projection: Dictionary
var projector: WeakRef
var old_map: WeakRef
var last_draw: int
var last_tick: int
var release_seen: bool
var gates: Array[Dictionary] = []
var stills: Dictionary = {}
var milestones: Array[int] = []
var checkpoints: Array[StringName] = []
var goals: Array[StringName] = []
var shots: int
var hits: int
var wins: int
var next_count: int
var was_foreground := true


func _initialize() -> void:
	began = Time.get_ticks_usec()
	_run.call_deferred()


func _ms() -> int:
	return int((Time.get_ticks_usec() - began) / 1000.0)


func _run() -> void:
	u = Util.new(self)
	if (
			not OS.has_feature("editor")
			or DisplayServer.get_name() == "headless"
			or not u.out_dir.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(u.out_dir + "/")
	):
		push_error("Use an isolated, rendered editor check.")
		quit(1)
		return
	if FileAccess.file_exists(SAVE) or FileAccess.file_exists(TRAIL):
		u.check(false, "fresh private profile required")
		u.finish(MARKER)
		return
	seed(424242)
	alternate = OS.get_cmdline_user_args().has("alternate")
	u.data["alternate"] = alternate
	u.data["profile"] = "fresh"
	u.data["route"] = route
	u.data["covers"] = covers
	u.data["gates"] = gates
	u.data["starts"] = starts
	await u.enter_main(false)
	game = u.game_root()
	if game == null:
		return
	menus = game.menus
	player = game.player
	observer = game.campaign_metrics
	var deadline := _ms() + 60000
	while game.boot_loading() and _ms() < deadline:
		await process_frame
	await u.frames(32)
	u.data["entry"] = current_scene.scene_file_path
	u.data["menu_ms"] = _ms()
	u.data["size"] = str(root.size)
	u.data["quality"] = game.graphics.tier
	u.data["physics_hz"] = Engine.physics_ticks_per_second
	u.data["audio"] = AudioServer.get_driver_name()
	u.check(
			current_scene.scene_file_path == "res://scenes/Launch.tscn" and not game.boot_loading(),
			"ordinary campaign launch"
	)
	u.check(
			paused
			and menus.v2_menu_visible()
			and game.settings.route_stamps == 0
			and game.settings.furnace_first == &"",
			"station menu and blank route"
	)
	u.check(
			observer.output.channel == "test"
			and observer.output._monitor == null
			and not observer._eligible,
			"private local observations only"
	)
	if u.failures.is_empty():
		policy = load("res://tests/seven/night_ticket.gd").open(game)
		var bus := root.get_node("CombatEvents")
		bus.level_started.connect(_level)
		bus.weapon_fired.connect(_shot)
		bus.hit_landed.connect(_hit)
		game.ticket.visibility_changed.connect(_ticket)
		menus.next_requested.connect(_next)
		await _journey()
		u.data["admissions"] = policy.calls
		bus.level_started.disconnect(_level)
		bus.weapon_fired.disconnect(_shot)
		bus.hit_landed.disconnect(_hit)
	u.data["wall_ms"] = _ms()
	u.data["next_clicks"] = next_count
	if is_instance_valid(driver):
		_release()
		driver.free()
	game.queue_free()
	await Mix.release_mix(self)
	var rows := _trail()
	u.check(not rows.is_empty() and rows.back().event == "stop", "observer closed cleanly")
	if u.failures.is_empty():
		_verify_rows(rows, true)
	for label: String in stills:
		var image: Image = stills[label]
		u.check(image.save_png(u.out_dir.path_join(label + ".png")) == OK, "write " + label)
	u.finish(MARKER)


func _journey() -> void:
	for n in range(1, 6):
		if not await _enter(n) or not await _drive():
			return
		await u.frames(32)
		if not _report():
			return
	await _screening()
	if not u.failures.is_empty():
		return
	_verify_rows(_trail(), false)
	if not u.failures.is_empty():
		return
	u.data["through_ms"] = _ms()
	var stamps: int = game.settings.route_stamps
	_click(menus.v2_end_button(&"menu"))
	await u.frames(40)
	u.check(
			menus.v2_menu_visible() and not menus.v2_end_visible() and paused,
			"returned to station"
	)
	if not u.failures.is_empty() or not await _enter(1):
		return
	u.check(
			game.settings.route_stamps == stamps and game.settings.furnace_first == &"",
			"restart kept completed route"
	)
	u.check(not mission.has_checkpoint() and policy.calls.size() == 4, "new playable chapter one")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await u.frames(8)
	if not game.pause_menu.is_open():
		u.check(false, "pause opens on replayed chapter")
		return
	_click(game.pause_menu._pause.body.get_child(-1))
	await u.frames(36)
	u.check(
			menus.v2_menu_visible() and paused and not menus.v2_end_visible(),
			"clean exit from replayed chapter"
	)


func _next() -> void:
	next_count += 1


func _level(id: StringName, _number: int) -> void:
	starts.append(id)


func _shot(_weapon: StringName, _pose: Transform3D) -> void:
	shots += 1


func _hit(info: RefCounted) -> void:
	if info.attacker == player:
		hits += 1


func _ticket() -> void:
	if game.ticket.visible:
		gates.append({ "chapter": chapter, "present_ms": _ms() })
	else:
		if not gates.is_empty():
			gates.back()["closed_ms"] = _ms()


func _key(code: Key, down: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.keycode = code
	key.pressed = down
	Input.parse_input_event(key)


func _click(button: Button) -> void:
	if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
		u.check(false, "missing, hidden or disabled control in chapter %d" % chapter)
		return
	var point: Vector2 = root.get_final_transform() * button.get_global_rect().get_center()
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		Input.parse_input_event(event)


func _enter(n: int) -> bool:
	chapter = n
	shots = 0
	hits = 0
	milestones = []
	checkpoints = []
	goals = []
	stage = { "chapter": n, "orders": milestones, "checkpoints": checkpoints }
	stage["steps"] = goals
	stage["click_ms"] = _ms()
	route.append(stage)
	print("JOURNEY_CLICK ", n, " at ", _ms())
	if n == 1:
		_click(menus.v2_main_menu().induction_button)
	else:
		await _cross()
	if not u.failures.is_empty():
		return false
	var deadline := mini(_ms() + 65000, SESSION_CAP_MS)
	var skip := false
	while _ms() < deadline:
		await RenderingServer.frame_post_draw
		if (
				not is_instance_valid(game.level)
				or game.field_chapter() != n
				or is_instance_valid(game._field_cover)
		):
			continue
		mission = game.level.get_node("Mission")
		orders = game.level.get_node("Orders")
		if n == 1 and orders.active and orders.index == 0:
			if milestones.is_empty():
				milestones.append(0)
			if (
					not skip
					and not orders.preparing
					and orders.elapsed > 0.42
					and orders._skip_age >= orders.skip_guard
					and observer._film_first
			):
				stage["opening_skip_ms"] = _ms()
				skip = true
				_click(orders.get_node("HudLayer/Film/Skip"))
			continue
		if (
				not paused
				and not orders.blocks_play()
				and not game.desktop_input.blocked
				and player.camera.current
				and game.gameplay_hud_visible()
		):
			if not stage.has("live_ms"):
				stage["live_ms"] = _ms()
			if observer._eligible and observer.play_state == GameWave.PlayState.PLAYING:
				stage["ready_ms"] = _ms()
				break
			if _ms() - int(stage.live_ms) > 2500:
				break
	if not stage.has("live_ms"):
		u.check(
				false,
				"no playable reveal for %d, actual=%d paused=%s" % [n, game.field_chapter(), paused]
		)
		return false
	stage["focus"] = [observer._focused, observer._window_active, observer._awake]
	if not stage.has("ready_ms"):
		# Never forge focus on a window owned by the host. Preserve the
		# observable route, but fail the eligibility assertion at teardown.
		was_foreground = false
	stage["control"] = player.input_owner
	u.check(
			game.campaign_metrics == observer
			and u.game_root() == game
			and get_nodes_in_group(&"campaign_review").size() == 1,
			"one campaign controller"
	)
	u.check(
			game.level.level_id == IDS[n - 1]
			and game.campaign_index == -1
			and starts.size() == route.size()
			and starts.back() == IDS[n - 1],
			"single field mount"
	)
	u.check(
			not game.ticket.visible
			and not menus.v2_end_visible()
			and not menus.v2_menu_visible()
			and game.last_results.is_empty(),
			"no remaining report or gate"
	)
	u.check(
			not player.intent.fire
			and not player.intent.dodge
			and not player.intent.interact
			and player.intent.move.is_zero_approx()
			and shots == 0,
			"no leaked action"
	)
	u.check(
			player.input_owner == &"desktop" and game.player == player and player.alive,
			"live desktop owner"
	)
	if n == 1:
		u.check(skip and not orders.active, "saw and skipped prologue by button")
	if n == 2:
		u.check(
				mission.steam_on and not mission.has_checkpoint() and policy.calls.is_empty(),
				"unlocked approach, fresh furnace"
		)
	if not u.failures.is_empty():
		return false
	owner = player.input_owner
	_order()
	var from: Vector3 = player.global_position
	stage["key_ms"] = _ms()
	_key(KEY_W, true)
	for i in 9:
		await RenderingServer.frame_post_draw
		var delta := player.global_position - from
		var distance := Vector2(delta.x, delta.z).length()
		if distance > 0.05 and not stage.has("movement_ms"):
			stage["movement_ms"] = _ms()
			stage["metres"] = snappedf(distance, 0.001)
		if stage.has("movement_ms") and observer._acted:
			break
	_key(KEY_W, false)
	await RenderingServer.frame_post_draw
	u.check(
			stage.has("movement_ms") and not Input.is_action_pressed("move_forward"),
			"W moved and released"
	)
	if not observer._acted:
		was_foreground = false
	if n == 3:
		stills["yard"] = root.get_texture().get_image()
	print("JOURNEY_LIVE ", JSON.stringify(stage))
	return u.failures.is_empty()


func _cross() -> void:
	projection = {
		"to": chapter,
		"click_ms": stage.click_ms,
		"skip": chapter == 2,
		"draws": 0,
		"moving": 0,
		"actors": 0,
		"scene_while_visible": 0.0,
		"counter": 0,
		"surfaces": 0,
		"safe": true,
		"last_s": 0.0,
		"peak_loop_ms": 0,
		"peak_draw_ms": 0,
		"long_loops": 0,
		"long_draws": 0,
	}
	covers.append(projection)
	last_tick = _ms()
	last_draw = last_tick
	release_seen = false
	projector = null
	old_map = weakref(game.level)
	game.level_loaded.connect(_mount, CONNECT_ONE_SHOT)
	RenderingServer.frame_post_draw.connect(_covered_draw)
	process_frame.connect(_loop)
	_click(menus.v2_end_button(&"next"))
	while _ms() < mini(stage.click_ms + 65000, SESSION_CAP_MS):
		await process_frame
		if projection.skip and not projection.has("skip_ms") and projection.moving >= 4:
			projection["skip_ms"] = _ms()
			_key(KEY_T, true)
			_key(KEY_T, false)
		if (
				game.field_chapter() == chapter
				and not is_instance_valid(game._field_cover)
				and not paused
		):
			projection["release_ms"] = _ms()
			break
		if not is_instance_valid(game._field_cover) and _ms() - int(stage.click_ms) > 3000:
			break
	process_frame.disconnect(_loop)
	RenderingServer.frame_post_draw.disconnect(_covered_draw)
	await process_frame
	print("JOURNEY_TRANSIT ", JSON.stringify(projection))
	u.check(
			projection.has("release_ms") and next_count == chapter - 1 and not menus.field_loading,
			"one active Next and reveal"
	)
	u.check(projection.safe and release_seen, "staging blocked through full-depth draw")
	u.check(
			projector != null and projector.get_ref() == null and old_map.get_ref() == null,
			"decoder and old map released"
	)
	u.check(
			projection.moving > 1
			and projection.has("first_ms")
			and projection.first_ms < projection.get("mount_ms", 0),
			"real picture before destination"
	)
	if projection.skip:
		u.check(
				projection.has("skip_ms") and projection.has("progress_ms"),
				"T returned to the live progress display"
		)
	else:
		u.check(
				projection.scene_while_visible > 0 and projection.last_ms >= projection.mount_ms,
				"projection overlapped preparations"
		)
	if chapter > 2:
		u.check(
				gates.size() == chapter - 1
				and gates.back().chapter == chapter
				and gates.back().closed_ms <= projection.first_ms,
				"ticket closed before projection"
		)


func _loop() -> void:
	var now := _ms()
	var gap := now - last_tick
	last_tick = now
	projection.peak_loop_ms = maxi(projection.peak_loop_ms, gap)
	if gap > 500:
		projection.long_loops += 1
		print("JOURNEY_LOOP ", chapter, " at ", now, " gap ", gap)


func _mount(_level_node: Node) -> void:
	projection["mount_ms"] = _ms()
	projection["depth"] = player.camera.far


func _hide_film() -> void:
	if not projection.has("closed_ms"):
		projection["closed_ms"] = _ms()


func _covered_draw() -> void:
	var now := _ms()
	var gap := now - last_draw
	last_draw = now
	projection.peak_draw_ms = maxi(projection.peak_draw_ms, gap)
	if gap > 500:
		projection.long_draws += 1
		print("JOURNEY_DRAW ", chapter, " at ", now, " gap ", gap)
	var cover: CanvasLayer = game._field_cover
	if not is_instance_valid(cover):
		return
	var film: Node = cover.get_node_or_null("Transit")
	if film == null:
		projection.safe = false
		return
	if projector == null:
		projector = weakref(film)
		film.get_node("Film").hidden.connect(_hide_film, CONNECT_ONE_SHOT)
	projection.draws += 1
	(
			projection.safe
	) = (
			projection.safe
			and paused
			and game.desktop_input.blocked
			and not game.gameplay_hud_visible()
			and not game.touch.visible
			and not game.ticket.visible
	)
	var picture: TextureRect = film.get_node("%Picture")
	if picture.is_visible_in_tree() and picture.texture != null:
		var at: float = film._position
		if not projection.has("first_ms"):
			projection["first_ms"] = now
			projection["first_s"] = at
			projection["file"] = film._decoder.stream.resource_path.get_file()
			(
					projection.safe
			) = (
					projection.safe
					and film._decoder.is_playing()
					and picture.texture == film._decoder.get_video_texture()
					and picture.texture.get_size() == Vector2(Cinema.CLIPS["transit%d%d" % [chapter - 1, chapter]].size)
			)
		if at > projection.last_s:
			projection.moving += 1
		projection.last_s = at
		projection["last_ms"] = now
		projection["cycle"] = film._cycle
		projection.scene_while_visible = maxf(projection.scene_while_visible, cover._scene_share)
		if chapter == 3 and at > 0.2 and not stills.has("transit23"):
			stills["transit23"] = root.get_texture().get_image()
	elif (
			projection.has("skip_ms")
			and not film.running
			and film._decoder.stream == null
			and cover.visible
			and not projection.has("progress_ms")
	):
		projection["progress_ms"] = now
	if game.field_chapter() != chapter or not projection.has("mount_ms"):
		return
	var map: Node = game.level
	var warm: Node = map.get_node("RuntimeMonsterPrewarm" if chapter == 5 else "MonsterPrewarm")
	var pass_view: Node = map.get_node_or_null("SurfaceWarm")
	var story: Node = map.get_node("Orders")
	if is_instance_valid(pass_view):
		projection.surfaces = maxi(projection.surfaces, pass_view.draws)
	if warm.is_processing():
		projection.actors += 1
	if cover._shader_block.visible:
		projection.counter = maxi(projection.counter, int(cover._shader_bar.value))
	(
			projection.safe
	) = (
			projection.safe
			and is_zero_approx(map.get_node("Mission").stats.time)
			and not story.transmission.visible
	)
	(
			release_seen
	) = (
			map.get_node("LoadStager").is_done()
			and not warm.is_processing()
			and not story.waiting_for_surfaces
			and is_equal_approx(player.camera.far, projection.depth)
	)
	if release_seen:
		projection["final_draw_ms"] = now


func _order() -> void:
	if milestones.is_empty() or milestones.back() != orders.index:
		milestones.append(orders.index)
		print("JOURNEY_ORDER ", chapter, " ", orders.index, " at ", _ms())
		if orders.active:
			u.check(
					orders.index == 53 and paused and not game.gameplay_hud_visible(),
					"final roll call owns view"
			)
		else:
			u.check(not paused and player.camera.current, "live order retains player view")
	var step: StringName = game.objective.step_id
	if step != &"" and (goals.is_empty() or goals.back() != step):
		goals.append(step)


func _completed(_result: Dictionary) -> void:
	wins += 1
	_release()


func _saved(id: StringName) -> void:
	checkpoints.append(id)


func _release() -> void:
	if player.input_owner == &"script":
		player.set_input_owner(owner)


func _bind() -> void:
	match chapter:
		1:
			driver = BELFRY.new()
			driver.listen = true
			driver.guard_bridge = true
		2:
			driver = Foundry.new()
			driver.order.assign([&"low", &"high"] if alternate else [&"high", &"low"])
			driver._guide = true
			driver.orders = orders
		3:
			driver = Yard.new()
			driver.route = "shed" if alternate else "follow"
			driver.cart = game.level.get_node("Track/Cart")
		4:
			driver = Archive.new()
			driver.route = "express" if alternate else "reserve"
		5:
			driver = Dawn.new()
			driver.route = "wing" if alternate else "yard"
	driver.u = u
	driver.game = game
	driver.menus = menus
	driver.level = game.level
	driver.objective = game.objective
	driver.mission = mission
	driver.player = player
	driver.intent = player.intent
	driver.mode = "pilot"
	driver.rng.seed = 5400 + chapter
	if chapter >= 4:
		driver._prepare_route()
	wins = 0
	mission.completed.connect(_completed)
	mission.checkpoint_reached.connect(_saved)
	player.set_input_owner(&"script")


func _drive() -> bool:
	_bind()
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var previous: StringName = &""
	var changed := 0.0
	var threshold := 15.0
	while _ms() < SESSION_CAP_MS:
		await physics_frame
		if wins != 0 or not player.alive or menus.v2_end_visible():
			break
		_order()
		if chapter == 2 and mission.core_state == &"open" and not stage.has("opened_ms"):
			u.check(mission.core_door.is_open(), "clear furnace exit before evacuation")
			stage["opened_ms"] = _ms()
		if chapter == 2 and mission.gate_held and not stage.has("hold_ms"):
			stage["hold_ms"] = _ms()
			stage["wheel"] = game.settings.furnace_first
			u.check(
					paused
					and mission.shut_order == driver.order
					and game.settings.furnace_first == driver.order[0]
					and mission.core_state == &"hot"
					and policy.calls.is_empty(),
					"saved first wheel, both closed before gate"
			)
		if orders.active or paused or game.ticket.visible:
			_release()
			continue
		if NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map) == 0:
			continue
		if player.input_owner != &"script":
			player.set_input_owner(&"script")
		var step: StringName = game.objective.step_id
		if previous != step:
			previous = step
			changed = driver._game_t
		if driver._game_t - changed > 90.0 or driver._game_t > 300.0:
			break
		if driver._game_t > threshold:
			var state := [chapter, step, threshold, player.health, player.position.snappedf(0.1)]
			print("JOURNEY_TRACE %d step=%s seconds=%d hp=%d pos=%s" % state)
			threshold += 15.0
		driver._game_t += dt
		driver._pilot(dt)
		if chapter >= 4 and player.intent.block:
			player.intent.block = false
			player.intent.dodge = true
		if (
				chapter == 5
				and mission.bridge_down
				and not mission.departed
				and not stage.has("board_ms")
		):
			stage["board_ms"] = _ms()
		if chapter == 5 and mission.departed and not stage.has("depart_ms"):
			stage["depart_ms"] = _ms()
			u.check(mission.is_aboard(), "standing on rear deck at departure")
	_release()
	mission.completed.disconnect(_completed)
	mission.checkpoint_reached.disconnect(_saved)
	stage["result_ms"] = _ms()
	stage["pilot_s"] = snappedf(driver._game_t, 0.01)
	stage["end_order"] = orders.index
	stage["shots"] = shots
	stage["hits"] = hits
	stage["kills"] = mission.stats.get("kills", 0)
	stage["position"] = str(player.global_position.snappedf(0.1))
	stage["alive"] = player.alive
	stage["health"] = player.health
	if wins != 1 or not player.alive or not game.last_results.get("won", false):
		print("JOURNEY_STOP ", JSON.stringify(stage))
		u.check(
				false,
				"chapter %d did not win, last goal %s, elapsed %d ms" % [chapter, previous, _ms()]
		)
	else:
		u.check(shots > 0 and hits > 0 and not goals.is_empty(), "real combat and objective chain")
		_route_result()
	driver.free()
	driver = null
	print("JOURNEY_RESULT ", JSON.stringify(stage))
	return u.failures.is_empty()


func _route_result() -> void:
	match chapter:
		1:
			u.check(
					milestones == range(12) and orders.index == 12,
					"opening, eleven live calls, evacuation"
			)
			u.check(
					checkpoints == [&"bridge", &"relay"] and mission.bridge_down,
					"bridge and relay checkpoints"
			)
		2:
			stage["valves"] = mission.shut_order.duplicate()
			var expected := [20, 22 if alternate else 21, 23]
			u.check(
					milestones == expected and orders.index == 24,
					"one valve branch, cooling and exit"
			)
			u.check(
					mission.shut_order == driver.order
					and stage.has("opened_ms")
					and mission.core_state == &"won",
					"chosen order and open door"
			)
			var first := StringName("m2_valve_%s" % driver.order[0])
			var second := StringName("m2_valve_%s" % driver.order[1])
			u.check(checkpoints == [first, second], "two distinct saves")
			u.check(
					stage.has("hold_ms")
					and gates.size() == 1
					and gates[0].chapter == 2
					and gates[0].present_ms >= stage.hold_ms,
					"held wheels before access"
			)
			u.check(
					not mission.gate_held and game.settings.furnace_first == &"",
					"bookmark retired at win"
			)
		3:
			stage["switches"] = mission.switch_order.duplicate()
			stage["cart_m"] = snappedf(driver.cart.progress_m, 0.01)
			stage["stops"] = mission.waited_at.duplicate()
			stage["breakdowns"] = mission.cart_disables
			stage["s1_wait"] = mission.stats.get("s1_cart_waiting")
			u.check(milestones == [30, 31, 32] and orders.index == 33, "yard milestones")
			u.check(
					mission.switch_order.size() == 2 and mission.s1_thrown and mission.s2_thrown,
					"both levers"
			)
			u.check(
					mission.door_broken
					and driver.cart.at_end()
					and mission._in_lift(player.global_position),
					"cart parked, door broken, marine in lift"
			)
		4:
			stage["brake"] = mission.brake.used
			stage["rescues"] = mission.dock_recoveries
			u.check(milestones == [40, 41, 42, 43], "archive milestones")
			driver._verify_route()
		5:
			stage["lane"] = mission.stats.get("core_route")
			stage["brake"] = mission.brake_used
			stage["rail_catches"] = mission.stats.get("rail_catches", 0)
			stage["taps"] = driver._knocks
			u.check(milestones == [50, 51, 52, 53], "bridge, train and original ending")
			u.check(
					stage.has("board_ms")
					and stage.has("depart_ms")
					and mission.departed
					and checkpoints == [&"core", &"bridge"],
					"bridge, boarding hold and train"
			)
			driver._verify_route()


func _report() -> bool:
	var panel: Control = menus.v2_end_panel()
	var payload: Dictionary = menus.v2_end_data()
	u.check(
			paused
			and menus.v2_end_visible()
			and panel.name == &"FieldEpilogue"
			and not orders.active,
			"victory UI controls input"
	)
	u.check(
			payload.get("kind") == &"won"
			and payload.stats.mission_id == IDS[chapter - 1]
			and panel.forward.visible == (chapter < 5),
			"matching result and Next availability"
	)
	u.check(
			panel.replay.visible == (chapter == 5) and not is_instance_valid(panel._screen),
			"opt-in only after last victory"
	)
	u.check(
			policy.calls.size() == chapter - 1 and game.settings.furnace_first == &"",
			"no premature or stale ticket"
	)
	u.check(
			player.input_owner == owner
			and not player.intent.fire
			and player.intent.move.is_zero_approx(),
			"strategy released"
	)
	stage["stamps"] = game.settings.route_stamps
	var saved := ConfigFile.new()
	u.check(
			saved.load(SAVE) == OK
			and saved.get_value("progress", "greyline_v1", 0) == stage.stamps
			and ((int(stage.stamps) >> (2 * (chapter - 1))) & 3) > 0,
			"chapter stamp saved locally"
	)
	return u.failures.is_empty()


func _screening() -> void:
	var panel: Control = menus.v2_end_panel()
	var receipt: Dictionary = menus.v2_end_data().duplicate(true)
	var score: AudioStreamPlayer = game.get_node("CampaignScore")
	await RenderingServer.frame_post_draw
	stills["victory"] = root.get_texture().get_image()
	var trace := ReplayTrace.new()
	u.data["opt_in_ms"] = _ms()
	_click(panel.replay)
	await process_frame
	await process_frame
	if not is_instance_valid(panel._screen):
		u.check(false, "replay action opened a screen")
		return
	var screen: Control = panel._screen
	var last := 0.0
	var held := true
	var seen := false
	var deadline := mini(_ms() + 60000, SESSION_CAP_MS)
	while is_instance_valid(screen) and _ms() < deadline:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(screen) or not screen._running:
			break
		if screen._ready_to_show:
			last = screen._last_time
			trace.observe(screen, _ms() - int(u.data.opt_in_ms), root, stills)
			held = held and paused and score.stream_paused and screen._video.is_playing()
			if not seen and last > 0.5:
				seen = not screen._caption.text.is_empty()
				stills["replay"] = root.get_texture().get_image()
	u.data["replay_last_s"] = last
	u.data["replay_end_ms"] = _ms()
	trace.verify(u, OS.get_cmdline_user_args().has("verify_clock"))
	await u.frames(8)
	u.check(seen and held and last >= 28.0, "optional film played through under pause")
	u.check(
			not is_instance_valid(screen)
			and panel._screen == null
			and panel.replay.has_focus()
			and not score.stream_paused,
			"player removed, focus and score restored"
	)
	u.check(
			menus.v2_end_panel() == panel
			and menus.v2_end_data() == receipt
			and game.field_chapter() == 5
			and policy.calls.size() == 4,
			"same report, no new gate"
	)


func _trail() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var file := FileAccess.open(TRAIL, FileAccess.READ)
	if file == null:
		return rows
	while file.get_position() < file.get_length():
		var row: Dictionary = JSON.parse_string(file.get_line())
		rows.append(row)
	file.close()
	return rows


func _verify_rows(rows: Array[Dictionary], restarted: bool) -> void:
	var total := 6 if restarted else 5
	var events := {}
	var films := {}
	var calls: Array[String] = []
	var link := load("res://game/greyline/through/grey_line.gd")
	for index in range(1, total + 1):
		events[index] = { "step": 0, "gate": [] }
	var single: bool = not rows.is_empty() and rows.front().event == "launch"
	for i in rows.size():
		var row: Dictionary = rows[i]
		single = single and row.channel == "test" and row.run == rows[0].run and row.seq == i + 1
		if not row.has("attempt"):
			continue
		var index := int(row.attempt)
		if not events.has(index):
			u.check(false, "extra attempt")
			return
		var ledger: Dictionary = events[index]
		single = single and row.chapter == (1 if index == 6 else index)
		match row.event:
			"request":
				ledger["source"] = row.source
				if index > 1 and index < 6:
					single = single and row.get("prior") == index - 1
			"action":
				ledger["action"] = row.action
			"end":
				ledger["reason"] = row.reason
			"ready":
				ledger["ready"] = int(ledger.get("ready", 0)) + 1
			"step":
				ledger.step += 1
			"gate":
				ledger.gate.append(row.result)
			"film":
				var key := str(index) + "." + str(row.film)
				if not films.has(key):
					films[key] = []
				films[key].append(row.phase)
			"death", "cancel", "continue", "reuse":
				single = false
	if not restarted:
		u.data["campaign"] = events
	else:
		u.data["restart"] = events[6]
		u.data["films"] = films
	u.check(single and next_count == 4, "one launch and four linked victories")
	u.check(was_foreground, "every handoff produced a normal eligible action")
	for index in range(1, total + 1):
		var item: Dictionary = events[index]
		var natural := index < 6
		var source := "select" if index == 1 else ("next" if natural else "replay")
		u.check(
				item.get("source") == source
				and item.get("reason") == ("win" if natural else "menu"),
				"matched attempt %d" % index
		)
		u.check(
				item.get("ready") == 1 and item.get("action") == "move" and item.step > 0,
				"one ready, movement, objective %d" % index
		)
		if index > 1 and natural:
			calls.append(link.chapter_name(index))
			u.check(item.gate == ["present", "approved"], "editor gate %d" % index)
			var terminal := "skip" if index == 2 else "finish"
			u.check(
					films.get("%d.transit%d" % [index, index]) == ["start", "first", terminal],
					"projection lifecycle %d" % index
			)
	u.check(policy.calls == calls and gates.size() == 4, "four stage decisions, in order")
	u.check(
			films.get("1.opening") == ["start", "first", "skip"]
			and films.get("5.ending") == ["start", "first", "finish"],
			"original prologue and ending"
	)
	u.check(films.get("5.replay") == ["start", "first", "finish"], "explicit replay lifecycle")
	if restarted:
		u.check(films.get("6.opening") == ["start", "first", "skip"], "fresh prologue after replay")
	u.check(films.size() == (8 if restarted else 7), "no extra films")

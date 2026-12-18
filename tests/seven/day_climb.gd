extends "res://tests/induction/field_foundry_matrix.gd"
## Sample the opening encounter through the guided route without frame readbacks.

var _climb_events: Array[Dictionary] = []
var _climb_rows: Array[Dictionary] = []
var _climb_actors: Array[Node3D] = []
var _climb_signals: Array[Array] = []
var _climb_started: bool = false
var _waiting_for_draw: bool
var _skipped_draws: int
var _wrong_size: bool
var _observed_far: Array[String] = []
var _arrival_draws: Array[int] = []
var _contact_draws: Array[int] = []
var _contacts_in_progress: int
var _restored: bool
var _first_valve: StringName = &"high"
var _opening_seconds: float = 3.0


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or Engine.max_fps != 30
			or OS.get_cmdline_args().has("--write-movie")
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use an isolated rendered client with a 30 Hz cap.")
		quit(2)
		return
	await super._run()


func _result_marker() -> String:
	return "DAY_CLIMB_RESULT"


func _mark_climb(label: String) -> void:
	if label == "hit_landed":
		_contacts_in_progress += 1
	_climb_events.append(
			{
				"name": label,
				"time": snappedf(mission.stats.time, 0.001),
				"since_draw": snappedf((Time.get_ticks_usec() - _last_us) * 0.001, 0.01),
			}
	)


func _on_added(foe: Node) -> void:
	if not foe is Node3D or foe.get_meta(&"segment", &"") != &"start":
		return
	_climb_actors.append(foe)
	_mark_climb("spawn_%d_%s" % [_climb_actors.size(), foe.get_meta(&"kind", &"")])


func _journey() -> void:
	if _arg("patrol", "on") == "off":
		# Repeat the original presentation in this isolated instance only.
		var warmer: Node = level.get_node("MonsterPrewarm")
		warmer.prime_distant_scout = false
	mission.encounters.child_entered_tree.connect(_on_added)
	var bus: Node = root.get_node("CombatEvents")
	for key: StringName in [
		&"weapon_fired",
		&"enemy_state_changed",
		&"enemy_attack",
		&"enemy_cue",
		&"hit_landed",
		&"explosion",
		&"surface_hit",
		&"melee_swung",
		&"player_damaged",
		&"player_footstep",
		&"player_landed",
		&"pickup_collected",
		&"weapon_switched",
		&"door_opened",
	]:
		for spec: Dictionary in bus.get_signal_list():
			if spec.name == key:
				var watch: Callable = _mark_climb.bind(String(key)).unbind(spec.args.size())
				bus.connect(key, watch)
				_climb_signals.append([key, watch])
				break
	process_frame.connect(_expect_climb_draw)
	_climb_started = true
	for tick in 1200:
		await physics_frame
		if orders.active:
			_watch()
			continue
		if _game_t >= _opening_seconds or not player.alive:
			break
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		_pilot(dt)
		_track_pilot_metrics(dt)
	_climb_started = false
	process_frame.disconnect(_expect_climb_draw)
	RenderingServer.frame_post_draw.disconnect(_display)
	RenderingServer.frame_pre_draw.disconnect(_before_draw)
	mission.encounters.child_entered_tree.disconnect(_on_added)
	for pair: Array in _climb_signals:
		bus.disconnect(pair[0], pair[1])
	intent.clear()
	u.check(_primed and _live_samples == 0, "opening monster preparation")
	u.check(seen == [20] and player.camera.current, "opening returns camera")
	u.check(player.alive and _game_t >= _opening_seconds, "opening interval played")
	u.check(_climb_actors.size() == 9 and _arrival_draws.size() == 9, "all nine arrivals drawn")
	u.check(_arrival_draws.size() > 7 and _arrival_draws[3] < _arrival_draws[7], "separate waves")
	u.check(not _contact_draws.is_empty() and _contact_draws[0] > 0, "live hit")
	u.check(not _wrong_size and _skipped_draws == 0 and not _waiting_for_draw, "draw coverage")
	u.check(_guide and not _film and order[0] == _first_valve, "selected route via HUD with skip")
	u.check(_tier == &"low" and game.graphics.setting == _tier, "low throughout")
	u.check(_arg("seed", "") == "5403" and _arg("--v2-seed", "") == "54", "opening seeds")
	u.check(_arg("--language", "") == "en", "English opening")
	var required: Array[String] = []
	if _arg("patrol", "on") != "off":
		required.append("FieldXeno.tscn")
	u.check(_observed_far == required, "covered distant surfaces")
	u.check(_restored == (not required.is_empty()), "light and proxy restored on next draw")
	u.data["far"] = _observed_far
	u.data["skipped"] = _skipped_draws
	u.data["arrivals"] = _arrival_draws
	u.data["contacts"] = _contact_draws
	u.data["title"] = _times.get("title", [])
	u.data["menu_to_title"] = _first_title
	u.check(_climb_rows.size() > 30, "live draws")
	u.check(root.size == Vector2i(844, 390) and Engine.max_fps == 30, "opening clock")
	u.data["rows"] = _climb_rows
	u.data["slow"] = _visible_slow
	u.data["resolution"] = str(root.size)
	u.data["tier"] = _tier
	game.open_main_menu()
	await u.frames(6)


func _expect_climb_draw() -> void:
	if _waiting_for_draw:
		_skipped_draws += 1
	_waiting_for_draw = true


func _inspect_staging() -> void:
	var heat: Node = level.get_node("MonsterPrewarm")
	for actor: Node3D in heat._spawned:
		var scene: String = actor.scene_file_path.get_file()
		if scene != "FieldXeno.tscn" or _restored:
			continue
		if _observed_far.has(scene):
			_restored = (
					heat._camera.global_position.distance_to(actor.global_position) < 8.0
					and actor.get_node("SilhouetteFill").visible
					and actor.get_node("TelegraphGlow/GlowLight").visible
			)
			u.check(_restored, "proxy returned to the key")
			return
		if heat._camera.global_position.distance_to(actor.global_position) < 13.0:
			continue
		_observed_far.append(scene)
		var screen: ColorRect = orders.get_node("HudLayer/Film/Shutter")
		u.check(paused and screen.color.a >= 0.999 and mission.stats.time == 0.0, "covered staging")
		u.check(heat._camera.is_position_in_frustum(actor.global_position), "inside offstage lens")
		u.check(not actor.get_node("SilhouetteFill").is_visible_in_tree(), "no nearby fill")
		u.check(
				not actor.get_node("TelegraphGlow/GlowLight").is_visible_in_tree(),
				"no telegraph light"
		)
		u.check(
				actor.get_node("TelegraphGlow/Marker").is_visible_in_tree(),
				"finisher marker retained"
		)


func _display() -> void:
	var stamp: int = Time.get_ticks_usec()
	var elapsed_ms: float = (stamp - _last_us) * 0.001
	var inside_ms: float = (stamp - _pre_draw_us) * 0.001
	super()
	if not _climb_started:
		return
	_waiting_for_draw = false
	_wrong_size = _wrong_size or root.size != Vector2i(844, 390)
	if orders.active:
		if orders.preparing:
			_inspect_staging()
		return
	while _arrival_draws.size() < _climb_actors.size():
		_arrival_draws.append(_climb_rows.size())
	while _contact_draws.size() < _contacts_in_progress:
		_contact_draws.append(_climb_rows.size())
	# A centre outside the lens can still contribute geometry at the edge.
	var in_view: Array[int] = []
	for i: int in _climb_actors.size():
		var foe: Node3D = _climb_actors[i]
		if (
				is_instance_valid(foe)
				and foe.is_inside_tree()
				and player.camera.is_position_in_frustum(foe.global_position + Vector3.UP)
		):
			in_view.append(i + 1)
	_climb_rows.append(
			{
				"n": _climb_rows.size(),
				"at": snappedf(mission.stats.time, 0.001),
				"gap": snappedf(elapsed_ms, 0.01),
				"draw": snappedf(inside_ms, 0.01),
				"position": str(player.global_position.snappedf(0.05)),
				"view": str(player.camera.global_rotation.snappedf(0.001)),
				"actors": _climb_actors.size(),
				"centres": in_view,
				"calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				"prims": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				"events": _climb_events,
			}
	)
	_climb_events = []

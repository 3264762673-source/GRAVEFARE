extends "res://tests/induction/field_phone.gd"
## Staged positive and negative controls for the last three journeys.
## Check the real ObjectiveState against the physical lift and deck limits.
## The three pilot runs separately establish traversal without overrides.

var _snapshots: Array[Dictionary] = []
var _sign_changes: int = 0


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/travel_signs")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	game.settings.can_save = false
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 1500:
			if not game.boot_loading():
				break
			await process_frame
	root.size = Vector2i(844, 390)
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	objective = game.get_node("ObjectiveState")
	objective.changed.connect(func(_key: StringName, _caption: String) -> void: _sign_changes += 1)
	var policy: RefCounted = await load("res://tests/seven/night_ticket.gd").open(game)
	for chapter in [3, 4, 5]:
		await game.start_induction(chapter)
		level = game.level
		mission = level.get_node("Mission")
		player = game.player
		intent = player.intent
		film = level.get_node("Orders")
		for frame in 600:
			await process_frame
			if film.active and not film.preparing and film.elapsed > 0.4:
				film.skip()
				break
		await u.frames(6)
		u.check(
				game.field_chapter() == chapter and not paused,
				"controlled arrival in %d" % chapter
		)
		mission.set_physics_process(false)
		player.set_physics_process(false)
		match chapter:
			3:
				_yard_stop()
			4:
				_archive_lift()
			5:
				_dawn_deck()
		player.set_physics_process(true)
		game.open_main_menu()
		await u.frames(4)
	u.data["samples"] = _snapshots
	u.check(policy.calls.size() == 3, "three isolated test admissions")
	u.finish("TRAVEL_SIGNS_RESULT")


func _sample(tag: String, key: StringName) -> String:
	objective._refresh_mission()
	var arrow: String = (
			String(objective.target.name) if is_instance_valid(objective.target)
			else "-"
	)
	var caption: String = objective.text
	var row: Dictionary = {
		"tag": tag,
		"key": objective.step_id,
		"caption": caption,
		"arrow": arrow,
		"fraction": snappedf(objective.progress, 0.001),
		"position": str(player.global_position),
		"changes": _sign_changes,
	}
	if "details" in OS.get_cmdline_user_args():
		print("SIGN ", JSON.stringify(row))
	_snapshots.append(row)
	var changes: int = _sign_changes
	var before: float = objective.progress
	objective._refresh_mission()
	u.check(
			objective.step_id == key
			and not caption.strip_edges().is_empty()
			and changes == _sign_changes
			and is_equal_approx(before, objective.progress),
			tag + " has an idempotent live objective"
	)
	return caption


func _yard_stop() -> void:
	var cart: Node3D = mission.cart
	cart.restore_state(cart.track_length() - 4.0, true)
	mission.s1_thrown = true
	mission.s2_thrown = true
	mission.door_broken = true
	var centre: Vector3 = mission.lift_center.global_position
	var half: Vector2 = mission.lift_half_extents
	var edge: Vector3 = centre + Vector3(-2.4, 0.0, half.y)
	player.global_position = edge + Vector3.BACK * 2.0
	var walk: String = _sample("yard.walk", &"m3_lift")
	u.check(objective.target == mission.lift_stand, "approach the actual lift")
	player.global_position = edge + Vector3.FORWARD * 0.8
	var hold: String = _sample("yard.wait", &"m3_lift")
	u.check(
			hold != walk and objective.target == null,
			"waiting must not direct the rider back out of the lift"
	)
	var changes: int = _sign_changes
	for offset: float in [0.08, -0.07, 0.01, -0.12, 0.12, -0.10]:
		player.global_position = edge + Vector3.BACK * offset
		u.check(
				mission._in_lift(player.global_position) == (offset < 0.0),
				"lift volume unchanged at %.2f m" % offset
		)
		_sample("yard.edge%.2f" % offset, &"m3_lift")
	u.check(changes == _sign_changes, "no return or wait flips within 12 cm at lift mouth")
	player.global_position = edge + Vector3.BACK * 2.0
	u.check(
			_sample("yard.return", &"m3_lift") == walk and objective.target == mission.lift_stand,
			"leaving lift restores route"
	)
	for outside: Vector3 in [
		Vector3(half.x + 0.05, 0, 0),
		Vector3(-half.x - 0.05, 0, 0),
		Vector3(0, 2.01, 0),
		Vector3(0, 0, -half.y - 0.05),
	]:
		u.check(not mission._in_lift(centre + outside), "strict carriage bounds %s" % outside)
	cart.snap_to(cart.track_length())
	player.global_position = edge + Vector3.BACK * 0.08
	_sample("yard.arrived", &"m3_lift")
	u.check(
			objective.target == mission.lift_stand and not mission.finished_run,
			"cart arrival still requires entry"
	)
	mission.finished_run = true
	_sample("yard.clear", &"done")
	u.check(objective.target == null, "clear yard guidance")


func _archive_lift() -> void:
	var lift: Node3D = mission.lift
	mission.stage = &"lift_down"
	lift.snap_closed()
	lift.move_to_open(4.0)
	lift._physics_process(1.2)
	_sample("archive.lowering", &"d54_m4_power")
	u.check(
			objective.target != null and absf(objective.progress - 0.3) < 0.005,
			"descending progress follows opening fraction"
	)
	mission.stage = &"lift_ready"
	lift.snap_open()
	player.global_position = lift.global_position + Vector3(0, 0.1, -1.04)
	_sample("archive.walk", &"d54_m4_lift")
	u.check(objective.target != null and not mission._on_car(), "walk to dock before boarding")
	for outside: Vector3 in [
		Vector3(1.46, 0, 0),
		Vector3(-1.46, 0, 0),
		Vector3(0, 0, 0.96),
		Vector3(0, 1.01, 0),
	]:
		player.global_position = lift.global_position + outside
		u.check(not mission._on_car(), "strict lift bounds %s" % outside)
	mission.stage = &"lift_up"
	lift.move_to_closed(4.0)
	for sample in 5:
		if sample != 0:
			lift._physics_process(0.9)
		player.global_position = lift.global_position + Vector3.UP * 0.1
		_sample("archive.ride%d" % sample, &"d54_m4_ride")
		u.check(
				mission._on_car() and objective.target == null,
				"no marker at rider's feet %d" % sample
		)
		u.check(
				absf(objective.progress - float(sample) * 0.225) < 0.005,
				"ascending progress %d" % sample
		)
	lift.snap_closed()
	mission.stage = &"lever"
	_sample("archive.lever", &"d54_m4_lever")
	u.check(objective.target == mission.lever, "point to lever after ride")
	mission.stage = &"open"
	_sample("archive.evac", &"d54_m4_evac")
	u.check(objective.target == mission.evac, "point to platform after grate")
	mission.stage = &"won"
	_sample("archive.clear", &"done")
	u.check(objective.target == null, "clear archive guidance")


func _dawn_gallery() -> void:
	var marks: Node3D = level.get_node("DawnMarks")
	var corner: Node3D = marks.get_node("WingCorner")
	var top: Node3D = marks.get_node("RampTop")
	mission.brake_used = true
	player.global_position = Vector3(-19.3, 4.0, -16.2)
	_sample("gallery.approach", &"m5_core")
	u.check(
			objective.target == corner,
			"approach along the side gallery instead of through the wall"
	)
	player.global_position = Vector3(-19.7, 4.0, -20.8)
	_sample("gallery.turn", &"m5_core")
	u.check(objective.target == top, "point east after rounding railing")
	var changed_at: int = _sign_changes
	for x: float in [-18.5, -19.2, -17.6]:
		player.global_position = Vector3(x, 4.0, -20.6 if x > -19.0 else -20.8)
		_sample("gallery.pass%.1f" % x, &"m5_core")
		u.check(objective.target == top, "hold forward at gallery corner %.1f" % x)
	u.check(_sign_changes == changed_at, "avoid 128-degree arrow reversal near gallery elbow")
	player.global_position = Vector3(-19.7, 4.0, -18.5)
	_sample("gallery.reverse", &"m5_core")
	u.check(objective.target == corner, "returning down the gallery resets corner guidance")
	mission.brake_used = false


func _dawn_deck() -> void:
	_dawn_gallery()
	var cart: Node3D = mission.cart
	mission.core_loaded = true
	mission.lever_pulled = true
	mission.bridge_down = false
	mission.departed = false
	player.global_position = cart.to_global(Vector3(0, 1.3, 4.0))
	_sample("dawn.bridge", &"m5_bridge")
	u.check(objective.target != null, "walk to deck before bridge ready")
	mission.bridge_down = true
	var walk: String = _sample("dawn.board", &"m5_board")
	u.check(objective.target != null, "walk to deck after bridge ready")
	for outside: Vector3 in [
		Vector3(1.36, 1.3, 2.9),
		Vector3(0, 1.3, 3.255),
		Vector3(0, 1.3, -1.26),
		Vector3(0, 0.65, 2.9),
		Vector3(0, 2.61, 2.9),
	]:
		player.global_position = cart.to_global(outside)
		u.check(not mission.is_aboard(), "strict boarding bounds %s" % outside)
	player.global_position = cart.to_global(Vector3(0, 1.3, 3.20))
	mission.board_time = mission.board_hold * 0.5
	var hold: String = _sample("dawn.hold", &"m5_board")
	u.check(
			hold != walk
			and objective.target == null
			and mission.is_aboard()
			and is_equal_approx(objective.progress, 0.5),
			"on deck hold without arrow"
	)
	mission.departed = true
	cart.current_speed = 2.52
	player.global_position = cart.to_global(Vector3(0, 1.3, 3.27))
	u.check(mission.is_aboard(), "moving carriage accounts for one pending physics step")
	var underway: String
	for ratio: float in [0.0, 0.25, 0.5, 0.8]:
		cart.snap_to(lerpf(mission._start_m, mission._exit_m, ratio))
		player.global_position = cart.to_global(Vector3(0, 1.3, 2.9))
		underway = _sample("dawn.ride%.2f" % ratio, &"m5_ride")
		u.check(
				mission.is_aboard() and objective.target == null,
				"no exit arrow during ride %.2f" % ratio
		)
		u.check(absf(objective.progress - ratio) < 0.005, "forward progress %.2f" % ratio)
	player.global_position = cart.to_global(Vector3(0, 1.3, 3.85))
	var rejoin: String = _sample("dawn.lost", &"m5_ride")
	u.check(
			not mission.is_aboard()
			and rejoin != underway
			and objective.target != null
			and objective.target != mission.exit_marker,
			"genuine departure points back to carriage"
	)
	player.global_position = cart.to_global(Vector3(0, 1.3, 2.9))
	u.check(
			_sample("dawn.rejoin", &"m5_ride") == underway and objective.target == null,
			"rejoin clears stale guidance"
	)
	mission.finished_run = true
	_sample("dawn.clear", &"done")
	u.check(objective.target == null, "clear dawn guidance")

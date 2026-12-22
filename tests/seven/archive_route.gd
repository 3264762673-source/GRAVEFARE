extends "res://tests/d54/m4_check.gd"
## Real controller route through The Registry. The actor walks every floor, boards
## the moving deck and uses the normal interact and checkpoint paths. As in M4's
## fixture, only the combat clear is assisted (invulnerable + CombatRules).
##   route=express recover=off          no deaths, main path
##   route=reserve recover=on           brake, deaths during copy, return and gate
##   watch=on shots=on reduced=on       optional natural read, captures and low tier

const RESULT = "ARCHIVE_ROUTE_RESULT"

var _orders: Node3D
var _marks: Node3D
var _reserve: bool
var _recover: bool
var _steps: Array[int] = []
var _breach_units: Array[StringName] = []
var _wins: int = 0
var _last_shot: String


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/shift48/radio/archive/qa")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_reserve = _arg("route", "express") == "reserve"
	_recover = _arg("recover", "off") == "on"
	u.data["reserve"] = _reserve
	u.data["recover"] = _recover
	await _enter_registry()
	if u.failures.is_empty():
		await _descend()
	if u.failures.is_empty():
		await _record()
	if u.failures.is_empty():
		await _ride()
	if u.failures.is_empty():
		await _platform()
	u.data["beats"] = _steps
	u.data["completed"] = _wins
	u.data["last"] = _last_shot
	await _leave_registry()
	u.finish(RESULT)


func _leave_registry() -> void:
	# Fixed-step runs finish before the last rail and radio buffers drain.
	game.open_main_menu()
	await u.frames(6)
	if AudioServer.get_driver_name() == "Dummy" and not OS.get_cmdline_user_args().has("film_audio=on"):
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)


func _enter_registry() -> void:
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	game.settings.can_save = false
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 900:
			if not game.boot_loading():
				break
			await process_frame
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	if _arg("reduced", "off") == "on":
		game.settings.set_value(&"camera_strength", 0.0)
		game.settings.set_value(&"flash_strength", 0.0)
		game.settings.set_value(&"impact_detail", false)
		game.settings.set_value(&"quality", &"low")
	await load("res://tests/seven/night_ticket.gd").open(game)
	await game.start_induction(4)
	level = game.level
	u.check(level != null and level.level_id == &"field_reliquary", "chapter four selected")
	if not u.failures.is_empty():
		return
	player = game.player
	intent = player.intent
	mission = level.get_node("Mission")
	mission.completed.connect(_report)
	mission.encounters.child_entered_tree.connect(_entered_shaft)
	_orders = level.get_node("Orders")
	_marks = level.get_node("ArchiveMarks")
	for part: String in [
		"FieldSound", "Machines/LiftCar/RegistryDrive", "FieldQuality", "FieldWarning", "FieldDash",
		"FieldHit", "FieldShards", "GreyBlast"
	]:
		u.check(level.has_node(part), "field service %s" % part)
	u.check(mission.stats.mission_id == &"field_reliquary", "statistics identify the Registry")
	u.check(_marks.get_node("Selector/Reeds").multimesh.instance_count == 47, "47 voices")
	await _beat(40)
	u.check(game.touch.visible and game.touch.field_mode, "mobile control strip available")
	await _look("entry", Vector3(0, 2.6, 23.5))
	u.check(mission.brake.interact_prompt().is_empty(), "no lower switch prompt in hall")


func _report(data: Dictionary) -> void:
	_wins += 1
	u.data["stats"] = data.duplicate()


func _entered_shaft(actor: Node) -> void:
	if actor.get_meta(&"segment", &"") == &"side":
		_breach_units.append(actor.get_meta(&"kind"))


func _beat(which: int) -> void:
	# All four orders play on the radio. In particular the last call
	# begins when the lift goes up, while the evacuation is still locked.
	for tick in 240:
		if mission.step == which and _orders.index == which:
			break
		await physics_frame
	u.check(mission.step == which and _orders.index == which, "live order %d" % which)
	u.check(_wins == 0 and not _orders.active and not paused, "no cut or report %d" % which)
	if not u.failures.is_empty():
		return
	_steps.append(which)
	player.invulnerable = true
	player.set_input_owner(&"script")
	var clock: float = mission._clock
	var car: float = mission.lift.progress()
	var channel: Node = _orders.get_node("HudLayer/Transmission")
	u.check(not channel.current_key().is_empty(), "call received %d" % which)
	var held := true
	for tick in 1800:
		await physics_frame
		if _orders.active or paused or root.get_camera_3d() != player.camera:
			held = false
			break
		if tick >= 7 and (_arg("watch", "off") != "on" or channel.current_key().is_empty()):
			break
	u.check(held and mission._clock > clock and player.alive, "live camera and clock %d" % which)
	if _arg("watch", "off") == "on":
		u.check(channel.current_key().is_empty(), "call completed %d" % which)
	if which == 43:
		u.check(mission.lift.progress() < car and player.global_position.y > -5.04, "riding during call")
	if _arg("shots", "off") == "on":
		await u.screenshot("order_%d" % which)


func _go(to: Vector3, order: int = -1) -> void:
	if not u.failures.is_empty():
		return
	for frame in 480:
		var d: Vector3 = to - player.global_position
		d.y = 0.0
		if d.length() < 0.31 or _orders.active or _wins > 0:
			break
		player.rotation.y = atan2(-d.x, -d.z)
		intent.move = Vector2(0, 1)
		if frame % 16 == 0:
			_kill_all()
		await physics_frame
	intent.move = Vector2.ZERO
	await u.frames(3)
	var arrived: bool = player.global_position.distance_to(to) < 0.84 and not _orders.active
	if order != -1:
		arrived = not _orders.active and mission.step == order and (arrived or _wins == 1)
	u.check(arrived, "walk to %s, actual %s, stage %s" % [to, player.global_position, mission.stage])


func _look(label: String, at: Vector3) -> void:
	_last_shot = label
	_face(at)
	await u.frames(3)
	var count: Array = _lights_in_view(player.camera)
	u.data["lights_" + label] = count
	u.check(int(count[0]) <= 32, "mobile light limit at %s, %s" % [label, count])
	if _arg("shots", "off") == "on":
		await u.screenshot(label)
	_face(Vector3(at.x, player.eye_position().y, at.z))


func _use(target: Node3D) -> void:
	_face(target.aim_point())
	await u.frames(2)
	u.check(player.interact_target() == target, "player faces %s" % target.name)
	u.check(not target.interact_prompt().is_empty(), "interact prompt for %s" % target.name)
	intent.interact = true
	await u.frames(3)
	u.check(target.interact_prompt().is_empty(), "one activation of %s" % target.name)


func _pass_lock(lock: StringName) -> void:
	if not u.failures.is_empty():
		return
	var seal: Node3D = mission.seals[lock]
	for frame in 480:
		if seal.is_open():
			break
		if frame % 10 == 0:
			_kill_all()
		await physics_frame
	u.check(seal.is_open() and mission._seal_left(lock) == 0, "seal %s released" % lock)


func _descend() -> void:
	for name: String in ["HallCross", "HallTurn", "RampFoot", "RampHead"]:
		await _go(_marks.get_node(name).global_position)
	await _go(mission._route[0].global_position)
	if not u.failures.is_empty():
		return
	await _look("selector", Vector3(0, 1.4, 0))
	await _go(_marks.get_node("EastTurn").global_position)
	await _go(mission._route[1].global_position)
	await _pass_lock(&"r2")
	await _go(mission._route[2].global_position)
	await _go(_marks.get_node("WestTurn").global_position)
	await _go(mission._route[3].global_position, 41)
	if not u.failures.is_empty():
		return
	await _beat(41)
	u.check(mission.checkpoint_id == &"grate" and not mission.lever.enabled, "outbound lock")
	await _look("grate", Vector3(0, 2, 24))
	await _pass_lock(&"r3")
	await _lower_gallery()


func _lower_gallery() -> void:
	await _go(mission._route[4].global_position)
	await _go(mission._route[5].global_position)
	await _pass_lock(&"r4")
	await _go(mission._route[6].global_position)
	if not u.failures.is_empty():
		return
	u.check(mission.route_branch() == mission.brake and mission.objective_info().target == mission.core,
			"brake shown alongside the main route")
	await _go(Vector3(-7.52, -5, -2.68))
	await _look("shutters", mission.brake.aim_point())
	if _reserve:
		await _use(mission.brake)
	u.check(mission.brake.used == _reserve, "selected route")
	u.check(mission.objective_info().target == mission.core, "main route resumes after choice")
	await _go(Vector3(-2.47, -5, 1.91))
	await _go(Vector3(0, -5, 1.91))
	await _look("cylinder", mission.core.aim_point())
	await _use(mission.core)
	await u.frames(18)
	u.check(mission.extract_progress > 0.0 and not mission.brake.enabled, "copy locks choice")


func _retry(id: StringName, after: int) -> void:
	u.check(mission.checkpoint_id == id, "saved " + String(id))
	await _die_and_continue()
	u.check(player.alive and not paused and game.player == mission.player, "recovered " + String(id))
	u.check(not _orders.active and mission.step == after, "no stale order after " + String(id))
	var spawn: Node3D = level.get_node("Checkpoints/CP_" + String(id))
	u.check(player.global_position.distance_to(spawn.global_position) < 0.75, "spawn " + String(id))


func _record() -> void:
	await _go(Vector3(-5.04, -5, 1.91))
	var partial: float = mission.extract_progress
	u.check(mission.extract_paused and partial > 0.0, "out of ring pauses copy")
	await u.frames(17)
	u.check(is_equal_approx(mission.extract_progress, partial), "no progress outside ring")
	var lights: MultiMesh = _marks.get_node("Selector/Contacts").multimesh
	u.check(lights.visible_instance_count == floori(partial * 47), "physical copy counter")
	if _recover:
		await _retry(&"grate", 41)
		u.check(mission.route_index == 3 and not mission.core_taken, "lower route reset")
		u.check(not mission.brake.used and mission.brake.enabled, "brake reset")
		u.check(mission.extract_progress < 0.0 and lights.visible_instance_count == 0, "copy reset")
		await _lower_gallery()
	else:
		await _go(Vector3(0, -5, 1.91))
	if not u.failures.is_empty():
		return
	for frame in 540:
		if mission.core_taken:
			break
		if frame % 12 == 0:
			_kill_all()
		await physics_frame
	await _beat(42)
	u.check(mission.core_taken and mission.carried.visible, "actual portable cylinder")
	u.check(lights.visible_instance_count == 47 and not mission.ramp_link.enabled, "all 47 copied")
	await _check_breach("side rush choice")
	u.check(is_equal_approx(mission.lift_down_seconds, 15.0 if _reserve else 9.5), "lift speed")
	await _look("return", Vector3(0, -2.7, 10.5))
	if _recover:
		_breach_units.clear()
		await _retry(&"core", 42)
		u.check(mission.core_taken and mission.brake.used == _reserve, "saved brake and voices")
		await _check_breach("restored side rush")


func _check_breach(label: String) -> void:
	# Watch the actual arrivals. A bloater can already have detonated
	# by the end of the long radio check. Queued enemies have not arrived.
	var window: float = mission.cue_lead + 2.0 * mission.spawn_stagger
	await u.frames(ceili(window * Engine.physics_ticks_per_second) + 6)
	var expected: Array[StringName] = []
	if not _reserve:
		expected.assign([&"xeno", &"xeno", &"bloater"])
	u.data[label] = {"arrived": _breach_units.duplicate(), "remaining": mission._segment_alive(&"side")}
	u.check(_breach_units == expected, label)
	u.check(mission.side_door.is_open() != _reserve, "return well access " + label)


func _ride() -> void:
	for frame in 1440:
		if mission.stage == &"lift_ready":
			break
		if mission.lift.progress() < 0.85 and frame % 12 == 0:
			_kill_all()
		await physics_frame
	u.check(mission.side_door.is_open() != _reserve, "physical breach agrees with route")
	u.check(_marks.get_node("Interlock").visible == _reserve, "visible bar follows brake")
	u.check(mission.stage == &"lift_ready", "lift down")
	u.check(mission.current_step() == &"d54_m4_brute", "keeper blocks boarding")
	u.check(mission.lever.interact_prompt().is_empty(), "no pulling from underneath")
	await _look("keeper", Vector3(0, -3.3, 11.5))
	_kill_all()
	await u.frames(6)
	u.check(mission.current_step() == &"d54_m4_lift", "boarding authorized after keeper")
	await _go(Vector3(0, -5, 11.6))
	u.check(mission.stage == &"lift_up", "boarding sends deck up")
	if not u.failures.is_empty():
		return
	await _beat(43)
	for frame in 540:
		if mission.stage == &"lever":
			break
		await physics_frame
	u.check(mission.lever.enabled and player.global_position.y > -0.35, "lift carries player")
	_kill_all()
	if _recover:
		await _retry(&"top", 43)
	await _look("platform_gate", mission.lever.aim_point())
	await _use(mission.lever)
	u.check(mission.lever.used and mission.grate.is_moving(), "lever drives grate")
	if _recover:
		await _retry(&"top", 43)
	for frame in 180:
		if mission.stage == &"open":
			break
		await physics_frame
	u.check(mission.stage == &"open" and mission.grate.is_open(), "gate open")


func _platform() -> void:
	await _look("platform", Vector3(0, 1.5, 23.0))
	await _go(mission.evac.global_position, 43)
	if not u.failures.is_empty():
		return
	u.check(_steps == [40, 41, 42, 43], "ordered, unique story beats")
	u.check(_wins == 1 and mission.stage == &"won", "one report after final handoff")
	u.check(game.last_results.get("won", false), "chapter report reached")
	u.check(game.last_v2_stats.get("mission_id") == &"field_reliquary", "chapter report identity")

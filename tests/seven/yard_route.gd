extends "res://tests/induction/field_phone.gd"
## Both point orders, actual touch packets and real cart travel. This fixture
## moves the escort between test marks, uses invulnerability and resolves
## attackers via CombatRules. It never advances the cart, calls a lever or
## completes the mission directly. Pass "east" to reverse, "full" to follow
## live calls, "record" for stills. Use a fresh isolated HOME and CHECK_OUT.

var _van: Node3D
var _west: Node3D
var _east: Node3D
var _receipts: Array[int] = []
var _wins: int = 0
var _east_first: bool = false
var _watch_full: bool = false
var _record: bool = false
var _types: Dictionary = {}


func _run() -> void:
	u = Util.new(self)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	_east_first = args.has("east")
	_watch_full = args.has("full")
	_record = args.has("record") and DisplayServer.get_name() != "headless"
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/yard/review")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	u.data["east_first"] = _east_first
	u.data["full"] = _watch_full
	if await _open_yard():
		await _yard_route()
	u.data["orders"] = _receipts
	u.data["spawns"] = _types
	if is_instance_valid(game):
		game.open_main_menu()
		await u.frames(4)
		if AudioServer.get_driver_name() == "Dummy" and not args.has("film_audio=on"):
			game.queue_free()
			await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("YARD_ROUTE_RESULT")


func _open_yard() -> bool:
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 1500:
			if not game.boot_loading():
				break
			await process_frame
		u.check(not game.boot_loading(), "boot settled")
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	await load("res://tests/seven/night_ticket.gd").open(game)
	await game.start_induction(3)
	level = game.level
	u.check(level != null and level.level_id == &"field_railyard", "third field ticket accepted")
	if level == null or level.level_id != &"field_railyard":
		return false
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	objective = game.get_node("ObjectiveState")
	_van = level.get_node("Track/Cart")
	_west = level.get_node("Switches/LeverS1")
	_east = level.get_node("Switches/LeverS2")
	mission.completed.connect(func(_result: Dictionary) -> void: _wins += 1)
	u.check(game.is_field_level() and mission.stats.mission_id == level.level_id, "field rules and stats")
	u.check(game.campaign_index < 0, "no campaign write")
	player.invulnerable = true
	for frame in 90:
		if level.get_node("LoadStager").is_done():
			break
		await process_frame
	u.check(level.get_node("LoadStager").is_done(), "staged reveal complete")
	u.check(_van.visible and not _van.get_node("Coffin").visible, "cargo shell replaced")
	u.check(_van.get_node("LetterBox/Body").is_visible_in_tree(), "letter press visible")
	u.check(level.get_node("Register/Body").is_visible_in_tree(), "register visible")
	u.check(_west != _east and not _west.enabled and not _east.enabled, "guards lock both points")
	u.check(_van.has_stop(&"s1") and _van.has_stop(&"s2"), "two scheduled stops")
	if _record:
		await u.screenshot("entry")
	# Inspect the initial guard locks before the extended call fixture
	# starts removing attackers. Radio time is live combat time.
	return await _order(30)


func _order(id: int) -> bool:
	# The yard has live radio orders. No sequence takes the camera and
	# delivery happens only when the player joins the cart in the lift.
	var kept_control := true
	for tick in 240:
		if film.active or (id != 33 and paused):
			kept_control = false
			break
		if mission.step == id and film.index == id:
			break
		await physics_frame
	var received: bool = mission.step == id and film.index == id
	u.check(kept_control and received, "live yard order %d" % id)
	if not kept_control or not received:
		return false
	_receipts.append(id)
	if id == 33:
		u.check(_van.at_end() and _wins == 1, "delivery owns the result")
		return true
	var clock: float = mission.stats.time
	var at: float = _van.progress_m
	var channel: Node = film.get_node("HudLayer/Transmission")
	u.check(not channel.current_key().is_empty(), "radio received %d" % id)
	for tick in 1800:
		await physics_frame
		if film.active or paused or root.get_camera_3d() != player.camera:
			kept_control = false
			break
		if tick >= 7 and (not _watch_full or channel.current_key().is_empty()):
			break
		if _watch_full:
			_clear_yard()
	u.check(kept_control and pad.visible and pad.field_mode, "touch retained %d" % id)
	u.check(_wins == 0 and mission.stats.time > clock and _van.progress_m >= at,
			"live clock and forward travel %d" % id)
	if _watch_full:
		u.check(channel.current_key().is_empty(), "call completed %d" % id)
	if _record:
		await u.screenshot("order_%d" % id)
	return kept_control


func _yard_route() -> void:
	if not _east_first:
		await _ride_to(&"s1")
		u.check(_van.waiting_at() == &"s1", "held at west stop")
		var parked: float = _van.progress_m
		await u.frames(42)
		u.check(is_equal_approx(parked, _van.progress_m), "stop does not creep")
	var first: Node3D = _east if _east_first else _west
	var second: Node3D = _west if _east_first else _east
	if not await _throw_point(first, 31):
		return
	await _restore_point(31)
	if not _east_first:
		_van.take_damage(_van.max_health + 1.0)
		u.check(_van.is_disabled() and mission.current_step() == &"m3_repair", "repair interrupts objective")
		for tick in 780:
			_clear_yard()
			await physics_frame
			if not _van.is_disabled():
				break
		u.check(_van.health_ratio() > 0.999 and mission.cart_repairs == 1, "self repair complete")
	if not await _throw_point(second, 32):
		return
	await _restore_point(32)
	u.check(not _van.has_stop(&"s1") and not _van.has_stop(&"s2"), "no phantom stops")
	u.check(mission.current_step() == &"m3_door", "escort resumes")
	await _ride_to(&"end")
	u.check(_van.at_end() and mission.door_broken, "cart opened gate and entered lift")
	u.check(_wins == 0 and not film.active, "no delivery without Seven")
	u.check(level.get_node("YardDoor/GapGuard").collision_layer == 0, "lift open")
	u.check(not mission.waited_at.has(&"s2"), "east switch thrown before arrival")
	u.check(mission.waited_at.has(&"s1") != _east_first, "west switch early and late cases")
	var stand: Node3D = level.get_node("Waypoints/LiftStand")
	await _teleport(stand.global_position, _van.aim_point())
	if not await _order(33):
		return
	await u.frames(5)
	u.check(_wins == 1 and mission.finished_run and mission.phase == &"done", "one final result")
	u.check(game.last_v2_stats.get("mission_id") == &"field_railyard", "result belongs to yard")
	u.check(_receipts == [30, 31, 32, 33], "one copy of each order")
	u.check(mission.stats.peak_alive <= mission.alive_cap, "encounter budget")
	u.check(mission.stats.express_m > 3.0, "close escort accelerated cart")
	u.data["stats"] = mission.stats


func _ride_to(stop: StringName) -> void:
	var road: Path3D = _van.rail_path()
	var recorded: bool = false
	for tick in 7200:
		_clear_yard()
		if _van.waiting_at() == stop or _van.at_end():
			return
		if tick % 12 == 0:
			# Stay safely behind the wagon. Leave its nose sensor free and
			# stop short of the trigger until the last order is requested.
			var progress: float = clampf(_van.progress_m - 6.55, 0.0, mission._door_break_m - 1.0)
			var mark: Vector3 = road.to_global(road.curve.sample_baked(progress))
			player.global_position = mark + Vector3.UP * 0.15
			player.velocity = Vector3.ZERO
			_face(_van.aim_point())
		if _record and not recorded and _van.progress_m > (103.0 if stop == &"end" else 18.0):
			await u.screenshot("track_" + String(stop))
			recorded = true
		await physics_frame
	u.check(false, "route stalled at %.2f in %s" % [_van.progress_m, String(_van.state)])


func _throw_point(lever: Node3D, id: int) -> bool:
	await _teleport(lever.global_position + lever.global_basis.z * 1.78, lever.aim_point())
	for tick in 600:
		_clear_yard()
		await physics_frame
		if lever.enabled:
			break
	await u.frames(4)
	u.check(lever.enabled and not lever.used and player.interact_target() == lever, "lever in reach")
	u.check(pad.button(&"interact").visible, "use button offered")
	if _record:
		await u.screenshot("lever_%d" % id)
	_press(&"interact")
	await u.frames(4)
	u.check(lever.used and mission.has_checkpoint(), "physical switch throw via touch")
	u.check(mission.checkpoint_id == (&"m3_s1" if lever == _west else &"m3_s2"), "checkpoint id")
	if not lever.used:
		return false
	if not await _order(id):
		return false
	var mark: Node3D = level.get_node("Waypoints/Yard%d" % id)
	u.check((-mark.global_basis.z).dot(mark.global_position.direction_to(lever.global_position)) > 0.998, "cast faces current lever")
	u.check(lever.interact_prompt().is_empty(), "switch consumed")
	return true


func _restore_point(id: int) -> void:
	var count: int = mission.switch_order.size()
	var snapshot: float = mission._checkpoint.cart_m
	await _die_and_continue()
	u.check(mission.step == id and not film.active, "checkpoint does not replay order")
	u.check(mission.switch_order.size() == count, "switch history restored")
	u.check(absf(_van.progress_m - snapshot) < 0.25, "cart at checkpoint")
	var locks := Vector2(float(mission.s1_thrown), float(mission.s2_thrown))
	u.check(level.get_node("Register").raised == locks, "register restored to point state")
	u.check(_van.get_node("LetterBox").sealed == locks, "letter clasps restored")


func _clear_yard() -> void:
	for unit: Node in level.get_node("Encounters").get_children():
		if unit.has_method(&"is_alive") and unit.is_alive():
			var kind: StringName = unit.get_meta(&"kind", &"")
			_types[kind] = int(_types.get(kind, 0)) + 1
			if kind == &"raider":
				u.check(unit.decoy == _van and unit.has_node("Contact"), "field raider targets real cart")
			_kill(unit)

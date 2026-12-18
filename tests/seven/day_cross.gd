extends "res://tests/induction/field_phone.gd"
## Exercise the real cast in the opening encounter. Only the incoming damage
## is injected so the plating can fail on either side of the same pulse.

var _cross_marker: String = "DAY_CROSS_RESULT"

var _bank: Node
var _relay: Node
var _side: String
var _quiet: bool
var _released_at: int = -1
var _pulses: int
var _losses: int
var _scans: int
var _trace: Array[String] = []
var _seen: int
var _prev: int
var _before: int
var _waiting: bool
var _invalid: bool
var _events_started: bool
var _sampled: bool
var _record: Array[Dictionary] = []
var _residual: int
var _signal: Node3D


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or Engine.max_fps <= 0
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a rendered capped run in an isolated profile.")
		quit(2)
		return
	_side = _arg("break", "before")
	_quiet = OS.get_cmdline_user_args().has("quiet")
	process_frame.connect(_expect)
	RenderingServer.frame_pre_draw.connect(_start_drawing)
	RenderingServer.frame_post_draw.connect(_present)
	await _enter_phone()
	_bank = level.get_node("GreyBlast")
	_relay = game.get_node("RelayCast")
	_relay.released.connect(_departure)
	_relay.scanned.connect(_scan)
	var bus: Node = root.get_node("CombatEvents")
	bus.explosion.connect(_burst)
	bus.player_damaged.connect(_damage)
	if _quiet:
		game.settings.set_value(&"flash_strength", 0.0)
		game.settings.set_value(&"camera_strength", 0.0)
	_face(player.global_position - player.global_basis.z * 4.2)
	u.check(_side in ["before", "after", "alone"], "known case")
	u.check(game.graphics.tier == StringName(_arg("tier", "")), "graphics match")
	u.check(player.armor > 0.0, "live plating")
	await u.frames(6)
	var stick: Vector2 = pad._resting_stick_center()
	var walk: bool = u.data.chapter == 2
	if not walk:
		var mouth: Node3D = level.get_node("Waypoints/GalleryMouth")
		var origin: Vector3 = player.global_position
		_face(mouth.global_position)
		_tap(0, stick, true)
		_drag(0, stick + Vector2(0, -65), Vector2(0, -65))
		for index in 435:
			await RenderingServer.frame_post_draw
			if film.active:
				break
		_tap(0, stick + Vector2(0, -65), false)
		u.data["distance"] = player.global_position.distance_to(origin)
		u.check(mission.gallery_entered and film.active, "reached fire lesson")
		for index in 70:
			await process_frame
			if film.active and film.elapsed > 0.23:
				film.skip()
				break
		await u.frames(10)
		u.check(not paused and not film.active, "camera returned")
		_face(Vector3(8, 1.5, 25))
	if walk:
		var d: Vector3 = Vector3(28, 2, 33) - player.global_position
		_face(player.eye_position() + d)
		var origin: Vector3 = player.global_position
		var move_tick: int = Engine.get_physics_frames()
		_tap(0, stick, true)
		_drag(0, stick + Vector2(0, -65), Vector2(0, -65))
		for index in 130:
			await RenderingServer.frame_post_draw
			if Engine.get_physics_frames() - move_tick >= 49:
				break
		u.data["distance"] = player.global_position.distance_to(origin)
		u.check(u.data.distance > 2.0, "left thumb advanced from the landing")
	var slot: Vector2 = _point(&"throw")
	_events_started = true
	_tap(7, slot, true)
	u.check(_relay.hand.holding and _relay.hand.lamp.is_visible_in_tree(), "preview")
	var begin: int = Engine.get_physics_frames()
	for i in 96:
		await RenderingServer.frame_post_draw
		if Engine.get_physics_frames() - begin >= 15:
			break
	_tap(7, slot, false)
	if walk:
		_tap(0, stick + Vector2(0, -65), false)
	u.check(_relay.lamp.airborne and _released_at > 0, "real departure")
	var inspected: bool = false
	var held_ticks: int = 0
	for i in 260:
		await process_frame
		if _sampled and not inspected:
			inspected = true
			var start_tick: int = Engine.get_physics_frames()
			_events_started = false
			await _inspect_contact()
			_events_started = true
			held_ticks = Engine.get_physics_frames() - start_tick
		if _sampled and Engine.get_physics_frames() - _released_at - held_ticks >= 183:
			break
	_events_started = false
	process_frame.disconnect(_expect)
	RenderingServer.frame_pre_draw.disconnect(_start_drawing)
	RenderingServer.frame_post_draw.disconnect(_present)
	bus.explosion.disconnect(_burst)
	bus.player_damaged.disconnect(_damage)
	_relay.released.disconnect(_departure)
	_relay.scanned.disconnect(_scan)
	u.check(not _invalid and _sampled and _record.size() > 24, "uninterrupted draw coverage")
	u.check(player.alive and player.camera.current and not paused, "live camera")
	u.check(_pulses == 1 and _scans == 1 and _seen > 0, "one pulse among active enemies")
	var expected: Array[String] = ["release", "scan", "pulse"]
	if _side != "alone":
		expected.insert(2 if _side == "before" else 3, "loss")
	u.check(_trace == expected, "exact event order")
	u.check(_losses == (0 if _side == "alone" else 1), "fixture fracture count")
	u.check(_residual == 0, "no persistent bright light or halo control")
	u.data["residual"] = _residual
	for jet: Node3D in _bank.slots:
		u.check(not jet.has_pulse() and not jet._pulse.visible and jet._halo == 1.0, "retirement")
	u.data["rows"] = _record
	u.data["trace"] = _trace
	u.data["enemies"] = _seen
	u.data["quiet"] = _quiet
	u.data["tier"] = game.graphics.tier
	game.open_main_menu()
	await u.frames(6)
	u.finish(_cross_marker)


func _departure(_at: Vector3) -> void:
	_released_at = Engine.get_physics_frames()
	_trace.append("release")


func _scan(at: Vector3, targets: Array[Node3D]) -> void:
	_scans += 1
	_trace.append("scan")
	_seen = get_nodes_in_group(&"enemy").size()
	u.data["targets"] = targets.size()
	u.data["stop"] = str(player.global_position)
	u.data["signal"] = str(at)
	if u.data.chapter == 2:
		u.check(not targets.is_empty(), "at least one live scout marked")
	if _side == "before":
		_fracture()


func _burst(_at: Vector3, _radius: float) -> void:
	_pulses += 1
	_trace.append("pulse")
	u.check(Engine.get_physics_frames() - _released_at == 77, "scan tick")
	if _side == "after":
		_fracture()


func _fracture() -> void:
	player.take_damage(player.armor + 7.0, player.global_position - Vector3.RIGHT, &"fixture_left")


func _damage(_amount: float, _from: Vector3, source: StringName) -> void:
	if source == &"fixture_left" and player.shell_broken and player.armor_loss > 0.0:
		_losses += 1
		_trace.append("loss")


func _expect() -> void:
	if not is_instance_valid(film):
		return
	if _waiting:
		u.data["can_draw"] = DisplayServer.window_can_draw()
		u.data["title_step"] = film._lead_frame
		u.check(false, "discard a client missing a draw")
		u.finish(_cross_marker)
		return
	_invalid = _invalid or root.size != Vector2i(844, 390)
	_waiting = true


func _start_drawing() -> void:
	_before = Time.get_ticks_usec()


func _present() -> void:
	var now: int = Time.get_ticks_usec()
	var gap: float = (now - _prev) * 0.001
	_prev = now
	_waiting = false
	if not _events_started:
		return
	var row: Dictionary = {
		"tick": Engine.get_physics_frames() - _released_at if _released_at > 0 else -1,
		"gap": snappedf(gap, 0.01),
		"draw": snappedf((now - _before) * 0.001, 0.01),
	}
	if _pulses == 1 and not _sampled:
		_sampled = true
		var active: int = 0
		for jet: Node3D in _bank.slots:
			if not jet.has_pulse():
				continue
			active += 1
			_signal = jet
			row["halo"] = jet._halo
			row["light"] = jet._pulse.is_visible_in_tree()
			row["return"] = jet._contact.is_visible_in_tree()
			var dim: bool = _side != "alone" and not _quiet
			u.check(is_equal_approx(jet._halo, _bank.break_halo if dim else 1.0), "shared halo")
			u.check(
					jet._pulse.is_visible_in_tree()
					== (not _quiet and game.graphics.tier != &"low"),
					"light budget"
			)
			u.check(jet._contact.is_visible_in_tree(), "readable return")
		u.check(active == 1, "one active relay slot")
	if is_instance_valid(_signal) and _signal.has_pulse():
		if _signal._age >= _signal.pulse_seconds and _signal._pulse.visible:
			_residual += 1
		if _signal._age >= maxf(_signal.HOT_END, _signal.pulse_seconds) and _signal._halo != 1.0:
			_residual += 1
	_record.append(row)


## The image study holds one live contact, then returns to the same clock.
## Normal runs do no readback and never pause inside this hook.
func _inspect_contact() -> void:
	pass

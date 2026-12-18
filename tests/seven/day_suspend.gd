extends "res://tests/induction/field_phone.gd"
## Pause the real chapter and deliver the focus notifications to the
## two input owners. The OS continues to run.

const MENU := 0
const CASES := [
	MENU,
	Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
	Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
	Node.NOTIFICATION_APPLICATION_PAUSED,
]

var _cast: Node
var _open: StringName
var _next: StringName
var _switches: Array[StringName] = []
var _departures: int
var _scans: int
var _inputs: Array[Dictionary] = []
var _draws: int
var _requested: int
var _waiting: bool
var _missed: bool


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a rendered isolated profile.")
		quit(2)
		return
	await _enter_phone()
	_cast = game.get_node("RelayCast")
	_open = player.weapons.current.id
	_next = player.weapons.cycle_target().id
	u.check(_cast._available and _next == pad._preview, "live relay and initial preview")
	u.check(game.graphics.tier == StringName(_arg("tier", "")), "correct profile")
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_switched.connect(_equipped)
	_cast.released.connect(_thrown)
	_cast.scanned.connect(_scanned)
	process_frame.connect(_expect_draw)
	RenderingServer.frame_post_draw.connect(_draw)
	for reason: int in CASES:
		await _cancel(reason, &"throw")
		await _cancel(reason, &"swap")
	await _commit()
	process_frame.disconnect(_expect_draw)
	RenderingServer.frame_post_draw.disconnect(_draw)
	bus.weapon_switched.disconnect(_equipped)
	_cast.released.disconnect(_thrown)
	_cast.scanned.disconnect(_scanned)
	u.check(
			not _missed and not _waiting and _draws == _requested and _draws > 0,
			"uninterrupted rendering"
	)
	u.check(_switches == [_next] and _departures == 1 and _scans == 1, "one action each")
	u.check(not paused and not film.active and player.alive, "camera returned")
	u.data["views"] = _draws
	u.data["updates"] = _requested
	u.data["tier"] = game.graphics.tier
	u.data["sequence"] = _inputs
	u.data["initial"] = _open
	u.data["selected"] = _switches
	u.data["preview"] = pad._preview
	u.data["signals"] = [_departures, _scans]
	game.open_main_menu()
	await u.frames(5)
	u.finish("DAY_SUSPEND_RESULT")


func _expect_draw() -> void:
	_requested += 1
	_missed = _missed or _waiting or root.size != Vector2i(844, 390)
	_waiting = true


func _draw() -> void:
	_waiting = false
	_draws += 1


func _equipped(id: StringName) -> void:
	_switches.append(id)


func _thrown(_at: Vector3) -> void:
	_departures += 1


func _scanned(_at: Vector3, _targets: Array[Node3D]) -> void:
	_scans += 1


func _resume_code(reason: int) -> int:
	match reason:
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT:
			return Node.NOTIFICATION_APPLICATION_FOCUS_IN
		Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			return Node.NOTIFICATION_WM_WINDOW_FOCUS_IN
	return Node.NOTIFICATION_APPLICATION_RESUMED


func _cancel(reason: int, action: StringName) -> void:
	var name: String = str(reason) + " " + action
	u.check(not paused and pad.visible and _cast._available, name + " ready")
	var stick: Vector2 = pad._resting_stick_center()
	var at: Vector2 = _point(action)
	_tap(0, stick, true)
	_drag(0, stick + Vector2.UP * 41.0, Vector2.UP * 41.0)
	_tap(1, at, true)
	u.check(pad._stick_index == 0 and pad._fingers.get(1) == action, name + " dual input")
	if action == &"throw":
		await RenderingServer.frame_post_draw
		u.check(
				_cast.hand.holding and _cast.hand.lamp.is_visible_in_tree(),
				name + " first preview"
		)
	else:
		u.check(intent.weapon_cycle == 1, name + " queued before physics")
	if reason == MENU:
		game.pause()
		u.check(paused and game.is_paused(), name + " menu open")
	elif reason == Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_cast.notification(reason)
		pad.notification(reason)
	else:
		pad.notification(reason)
		_cast.notification(reason)
	u.check(_cast._owner == &"" and not _cast.hand.visible, name + " preview cleared")
	u.check(
			pad._contacts.is_empty()
			and pad._pending_edges.is_empty()
			and pad._fingers.is_empty()
			and pad._stick_index < 0
			and intent.weapon_cycle == 0
			and intent.look.is_zero_approx(),
			name + " no pending intent"
	)
	await u.frames(2)
	if reason == MENU:
		game.resume()
	else:
		_cast.notification(_resume_code(reason))
		pad.notification(_resume_code(reason))
	var yaw: float = player.rotation.y
	_drag(1, at + Vector2.RIGHT * 42.0, Vector2.RIGHT * 42.0)
	_tap(1, at, false)
	_tap(0, stick, false)
	await u.frames(4)
	u.check(is_equal_approx(yaw, player.rotation.y), name + " stale drag ignored")
	u.check(_departures == 0 and _scans == 0 and _cast.cooldown == 0.0, name + " charge kept")
	u.check(
			_switches.is_empty() and player.weapons.current.id == _open and pad._preview == _next,
			name + " selection unchanged"
	)
	_inputs.append({ "code": reason, "action": action, "view": _draws, "yaw": player.rotation.y })


func _commit() -> void:
	var at: Vector2 = _point(&"throw")
	_tap(1, at, true)
	await RenderingServer.frame_post_draw
	u.check(_cast.hand.holding and _cast.hand.lamp.is_visible_in_tree(), "same finger reused")
	_tap(1, at, false)
	u.check(_cast.lamp.airborne and _departures == 1 and _cast.cooldown > 0.0, "accepted cast")
	await RenderingServer.frame_post_draw
	var origin: Vector3 = _cast.lamp.global_position
	var remaining: float = _cast.cooldown
	game.pause()
	await u.frames(4)
	u.check(paused and _cast.lamp.airborne and not _cast.hand.visible, "world lamp held")
	u.check(
			_cast.lamp.global_position.is_equal_approx(origin) and _cast.cooldown == remaining,
			"clock held"
	)
	game.resume()
	await u.frames(3)
	_tap(1, at, false)
	_press_with(1, &"swap")
	for frame in 24:
		await RenderingServer.frame_post_draw
		if not _switches.is_empty():
			break
	u.check(_switches == [_next] and _cast.lamp.airborne, "one accepted selection in flight")
	u.check(
			pad._preview == player.weapons.cycle_target().id and pad._preview != _next,
			"preview advanced"
	)
	u.check(player.view_model.weapon_model.is_visible_in_tree(), "visible on first accepted draw")
	for frame in 200:
		await RenderingServer.frame_post_draw
		if _scans > 0:
			break
	await u.frames(4)
	u.check(
			not _cast.hand.visible and not _cast.lamp.airborne and _cast.cooldown > 0.0,
			"single cost"
	)

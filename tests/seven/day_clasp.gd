extends "res://tests/induction/field_phone.gd"
## Test a last shot, held primary, stagger, fresh press, finish and recovery.
## Read the desktop vibration deadline without submitting a device command.

var _tool: Node
var _events_seen: Array[Dictionary] = []
var _cue_count: int
var _dry_ticks: Array[int] = []
var _resolved: int
var _complete: int
var _primary: Vector2
var _anchor: Vector2
var _lost: Array[Dictionary] = []
var _hits: int
var _dry_start: int
var _vibrate: bool
var _interrupt_case: String
var _offer: Node3D
var _first_after: bool
var _edge_draw: int
var _last_contact: int
var _first_press: int
var _before: String
var _take_images: bool
var _recorded: Dictionary = {}
var _committed_views: int
var _mismatched_views: int
var _watch_offer: bool
var _ready_on_return: bool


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
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	game.settings.can_save = false
	_vibrate = "disabled" not in OS.get_cmdline_user_args()
	_take_images = "images" in OS.get_cmdline_user_args()
	_interrupt_case = _arg("stop", "cancel")
	game.settings.set_value(&"vibration", _vibrate)
	u.data["vibration"] = _vibrate
	u.data["stop"] = _interrupt_case
	u.check(
			_interrupt_case in ["cancel", "pause", "focus", "recycle", "suspend"],
			"known interruption"
	)
	player.invulnerable = true
	_tool = player.weapons
	_anchor = pad._resting_stick_center()
	_primary = _point(&"fire")
	_before = _arg("prior", "hit")
	u.data["prior"] = _before
	u.data["tier"] = game.graphics.tier
	u.check(game.graphics.tier == StringName(_arg("tier", "")), "correct profile")
	u.check(_before in ["none", "hit", "miss"], "known condition")
	var events: Node = root.get_node("CombatEvents")
	events.melee_swung.connect(_swipe)
	events.hit_landed.connect(_impact)
	events.weapon_fired.connect(_shot_sent)
	events.dry_fire.connect(_empty_cue)
	events.execution_started.connect(_start_lock)
	events.execution_finished.connect(_end_lock)
	events.reload_started.connect(_loading)
	events.reload_finished.connect(_filled)
	get_first_node_in_group(&"audio_director").cue_played.connect(_audio_cue)
	await u.frames(5)
	await _previous_cut()
	RenderingServer.frame_post_draw.connect(_observe_faces)
	await _follow_press()
	RenderingServer.frame_post_draw.disconnect(_observe_faces)
	u.data["stale"] = _lost
	u.check(_lost.is_empty(), "settled button faces on all displayed updates")
	u.data["locked_draws"] = _committed_views
	u.data["wrong_faces"] = _mismatched_views
	u.check(_committed_views > 0 and _mismatched_views == 0, "only usable actions look ready")
	if _take_images:
		u.check(_recorded.size() == 5, "all five states shown")
		u.data["images"] = _recorded
	await _empty_hold()
	if "supply" in OS.get_cmdline_user_args():
		await _replenish()
	u.data["steps"] = _events_seen
	u.data["empty"] = _dry_ticks
	u.data["sounds"] = _cue_count
	print(
			"CLASP ",
			_shots,
			" ",
			_executions,
			" ",
			_resolved,
			" ",
			_complete,
			" ",
			_dry_ticks,
			" ",
			_cue_count
	)
	game.open_main_menu()
	await u.frames(6)
	u.finish("DAY_CLASP_RESULT")


func _state(label: String) -> void:
	var primary: Button = pad.button(&"fire")
	var prompt: Label = game.hud.prompt_label
	_events_seen.append(
			{
				"event": label,
				"tick": Engine.get_physics_frames(),
				"draw": Engine.get_process_frames(),
				"now": Time.get_ticks_msec(),
				"ready": pad._pulse_enabled(),
				"gate": pad._next_pulse,
				"contact": pad._swing_contact,
				"request": pad._pulse_priority,
				"length": pad._pulse_length,
				"ammo": _tool.rounds(),
				"spare": _tool.reserve_for(_tool.current.caliber),
				"loading": _tool.reloading,
				"label": primary.label_text,
				"status": primary._field_status,
				"reload": pad.button(&"reload")._field_status,
				"pressed": pad.execution_needs_lift(),
				"message": prompt.text if prompt.visible else "",
				"locked": player.locked,
				"stick": pad._stick_index,
				"move": intent.move.length(),
				"yaw": player.rotation.y,
			}
	)


func _swipe(_id: StringName) -> void:
	_state("swing")


func _impact(info: RefCounted) -> void:
	if info.is_melee and info.attacker == player:
		_hits += 1
		_last_contact = Engine.get_process_frames()
		_state("contact")


func _shot_sent(_id: StringName, _place: Transform3D) -> void:
	_shots += 1
	_state("shot")


func _empty_cue(_id: StringName) -> void:
	_dry_ticks.append(Engine.get_physics_frames())


func _audio_cue(id: StringName, _pos: Vector3, _spatial: bool) -> void:
	if id == &"dry_fire":
		_cue_count += 1


func _start_lock(_actor: Node3D) -> void:
	_executions += 1
	_state("begin")


func _end_lock(_actor: Node3D) -> void:
	_resolved += 1
	_edge_draw = Engine.get_process_frames()
	_first_after = true
	_state("finish")


func _loading(id: StringName, _empty: bool) -> void:
	_reloads.append(id)
	_state("refill")


func _filled(_id: StringName) -> void:
	_complete += 1
	_state("loaded")


func _near() -> Node3D:
	var point: Vector3 = player.global_position + Vector3.FORWARD * 1.9
	var actor: Node3D = mission._spawn_enemy(point, &"xeno", &"gallery", false)
	actor.set_physics_process(false)
	_face(actor.aim_point())
	return actor


func _previous_cut() -> void:
	var body: Node3D
	if _before == "hit":
		body = _near()
	await u.frames(6)
	if _before != "none":
		_press(&"melee")
	await u.frames(60)
	if is_instance_valid(body):
		body.queue_free()
	await u.frames(5)
	u.check(_hits == int(_before == "hit"), "confirmed preceding contact or miss")
	u.check(_tool.current.id == &"bolter" and not _tool.swinging, "returned to the primary")
	_state("ready")


func _observe_faces() -> void:
	if not pad.is_visible_in_tree() or paused:
		return
	var reload_face: StringName = pad.button(&"reload")._field_status
	var execute: bool = pad.button(&"fire")._field_status == &"execute"
	if _watch_offer:
		_watch_offer = false
		(
				_ready_on_return
		) = (
				execute
				and not pad.execution_needs_lift()
				and game.hud.prompt_label.text == "Tap Execute"
		)
		u.data["offer_draw"] = Engine.get_process_frames()
	var wrong: bool = player.locked and reload_face != &"idle"
	if player.locked:
		_committed_views += 1
	for id: StringName in [&"fire", &"melee", &"aim", &"swap", &"dodge"]:
		if pad.button(id).is_dimmed() != player.locked:
			wrong = true
	if wrong:
		_mismatched_views += 1
	if (reload_face == &"loading") != _tool.reloading or (player.locked and execute):
		_state("stale")
		_lost.append(_events_seen.back())
	if _take_images:
		_capture_face(execute)
	if _first_after:
		_first_after = false
		_state("resolved")
		var row: Dictionary = _events_seen.back()
		u.check(row.draw == _edge_draw and _last_contact == _edge_draw, "finish on this draw")
		if _vibrate:
			u.check(row.length == 32 and row.gate > _first_press, "one new finish response")
		else:
			u.check(row.gate == 0, "no disabled response")


func _capture_face(execute: bool) -> void:
	var key: String = ""
	if player.locked:
		key = "accepted"
	elif _complete == 1:
		key = "restored"
	elif _first_after:
		key = "contact"
	elif execute and _tool.reloading:
		key = "held" if pad.execution_needs_lift() else "offered"
	if key.is_empty() or _recorded.has(key):
		return
	_recorded[key] = Engine.get_process_frames()
	var image: Image = root.get_texture().get_image()
	u.check(image.save_png(u.out_dir.path_join(key + ".png")) == OK, "capture " + key)


func _move_stick() -> void:
	_tap(0, _anchor, true)
	_drag(0, _anchor + Vector2.LEFT * 28.0, Vector2.LEFT * 28.0)


func _cancel_offer() -> void:
	_tap(1, _primary, true)
	if _interrupt_case in ["focus", "pause"]:
		if _interrupt_case == "focus":
			pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		else:
			game.pause()
		await RenderingServer.frame_post_draw
		u.check(pad._contacts.is_empty() and not intent.fire_pressed, "old fingers dropped")
		if _interrupt_case == "focus":
			pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
		else:
			game.resume()
		_drag(1, _primary + SWIPE, SWIPE)
		_tap(1, _primary + SWIPE, false)
		_tap(0, _anchor, false)
		_move_stick()
	else:
		_tap(1, _primary, false, true)
	_watch_offer = true
	await u.frames(4)
	# At 15 Hz the fourth physics tick after resume can still precede the
	# first visible update. Check that very draw before sending the press.
	if _watch_offer:
		await RenderingServer.frame_post_draw
	_state("cancel")
	u.check(_ready_on_return, "first unpaused draw offers a fresh press")
	u.check(_executions == 0 and _shots == 1, "no acceptance on cancel or stale lift")
	u.check(
			game.hud.prompt_label.text == "Tap Execute" and not pad.execution_needs_lift(),
			"ready again"
	)
	u.check(_tool.reloading and _tool.rounds() == 0, "cancel preserves the refill")


func _follow_press() -> void:
	var gun: Resource = _tool.current
	_tool.magazine[gun.id] = 1
	_tool.reserve[gun.caliber] = 48
	_move_stick()
	_tap(1, _primary, true)
	await u.frames(3)
	u.check(_tool.rounds() == 0 and _shots == 1, "last shot accepted")
	_offer = _near()
	_offer.stagger_for(6.0)
	await u.frames(8)
	var yaw: float = player.rotation.y
	_drag(1, _primary + Vector2.RIGHT * 14.0, Vector2.RIGHT * 14.0)
	await u.frames(4)
	_state("held")
	u.check(player.rotation.y < yaw and intent.move.x < 0.0, "move and turn through the prompt")
	u.check(pad._execute and pad.execution_needs_lift() and _executions == 0, "hold only offers")
	u.check(game.hud.prompt_label.text == "Lift and tap Execute", "explicit lift prompt")
	u.check(_tool.reloading and _reloads.size() == 1 and _shots == 1, "one automatic refill")
	_tap(1, _primary + Vector2.RIGHT * 14.0, false)
	await _cancel_offer()
	_first_press = pad._next_pulse
	_tap(1, _primary, true)
	if _interrupt_case == "recycle":
		_tap(1, _primary, false)
		_tap(1, _primary, true)
		_tap(1, _primary, false, true)
	await u.frames(3)
	_state("in")
	u.check(_executions == 1 and player.execution_target == _offer, "one manual confirmation")
	u.check(not _tool.reloading and _complete == 0, "interrupted without credit")
	u.check(
			pad._stick_index == 0 and not pad._execute and not pad.execution_needs_lift(),
			"consume only the right press"
	)
	if _interrupt_case == "suspend":
		game.pause()
		await u.frames(4)
		game.resume()
		_move_stick()
	var overlap: bool = false
	for i: int in 180:
		if not player.locked:
			break
		overlap = overlap or _tool.reloading
		await physics_frame
	await RenderingServer.frame_post_draw
	_state("out")
	u.check(_resolved == 1 and not player.locked and not overlap and not _first_after, "one finish")
	u.check(_hits == 1 + int(_before == "hit"), "one real finish contact")
	var returned: float = player.rotation.y
	_drag(1, _primary + SWIPE, SWIPE)
	_tap(1, _primary + SWIPE, false)
	await u.frames(4)
	_state("lift")
	u.check(is_equal_approx(player.rotation.y, returned), "discard old motion after the lock")
	u.check(pad._stick_index == 0 and intent.move.x < 0.0, "left thumb still moves")
	_tap(0, _anchor, false)
	await u.frames(170)
	_state("restored")
	u.check(_shots == 1 and _executions == 1 and _dry_ticks.is_empty(), "no replay")
	u.check(_complete == 1 and _reloads.size() == 2 and not _tool.reloading, "one credited refill")
	u.check(
			_tool.rounds() == gun.magazine_size
			and _tool.rounds() + _tool.reserve_for(gun.caliber) == 48,
			"exact accounting"
	)


func _empty_hold() -> void:
	var gun: Resource = _tool.current
	_tool.magazine[gun.id] = 0
	_tool.reserve[gun.caliber] = 0
	var gate: int = pad._next_pulse
	_dry_start = Engine.get_physics_frames()
	_tap(2, _primary, true)
	await u.frames(120)
	_state("empty")
	u.check(_dry_ticks == [_dry_start] and _cue_count == 1, "one click for an empty hold")
	u.check(pad.button(&"reload")._field_status == &"idle", "no false refill")
	_tap(2, _primary, false)
	_tap(2, _primary, true)
	_tap(2, _primary, false)
	await u.frames(20)
	u.check(_dry_ticks == [_dry_start, _dry_start + 120] and _cue_count == 2, "immediate new tap")
	u.check(pad._next_pulse == gate and _shots == 1 and _complete == 1, "no false impact or credit")


func _replenish() -> void:
	var gun: Resource = _tool.current
	_tap(2, _primary, true)
	await u.frames(48)
	u.check(_dry_ticks.size() == 3 and _shots == 1, "one new empty hold")
	u.check(_tool.add_reserve(gun.caliber, 3) == 3, "small supply accepted")
	await u.frames(8)
	u.check(_tool.reloading and _tool.rounds() == 0, "held empty input allows refill")
	await u.frames(200)
	_tap(2, _primary, false)
	u.check(_complete == 2 and _reloads.size() == 3, "supply refilled once")
	u.check(
			_shots == 4 and _tool.rounds() == 0 and _tool.reserve_for(gun.caliber) == 0,
			"three spent"
	)
	u.check(_dry_ticks.size() == 4, "empty after spending reopens one cue")

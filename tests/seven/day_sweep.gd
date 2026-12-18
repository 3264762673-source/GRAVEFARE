extends "res://tests/induction/field_phone.gd"
## Replay one moving quick cut in the first gallery. The extra non-presented
## draws happen between a real presentation and the next physics step.

const SURFACE: Script = preload("res://game/induction/impact_surface.gd")
var _actor: Node3D
var _witness: Node3D
var _strip: MeshInstance3D
var _rack: Node3D
var _frame: int = -1
var _trigger: int = -1
var _arrival: int = -1
var _contacts: int
var _mode: String
var _quiet: bool
var _detail: bool
var _hands: Node
var _pixels: bool
var _steps: Array[Dictionary] = []
var _swung: int
var _drifts: int
var _touches: int
var _floor_frames: int
var _lights: int
var _original_weapon: StringName


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a rendered clock and an isolated profile.")
		quit(2)
		return
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	game.settings.set_value(&"camera_strength", 0.0)
	_quiet = "quiet" in OS.get_cmdline_user_args()
	if _quiet:
		game.settings.set_value(&"flash_strength", 0.0)
	_mode = _arg("mode", "plate")
	_detail = "simple" not in OS.get_cmdline_user_args()
	if not _detail:
		game.settings.set_value(&"impact_detail", false)
	_hands = player.view_model.hands.get_node("RoomLight")
	_pixels = _arg("images", "on") == "on"
	_strip = game.get_node("FieldEdge")._ink
	_rack = game.get_node("StrikeRack")
	var bus: Node = root.get_node("CombatEvents")
	var reverse: bool = "reverse" in OS.get_cmdline_user_args()
	if reverse:
		_tap(4, _point(&"melee"), true)
		await u.frames(2)
		_tap(4, _point(&"melee"), false)
		await u.frames(52)
	bus.melee_swung.connect(_start_swing)
	bus.hit_landed.connect(_land)
	var rate: int = _arg("hz", "30").to_int()
	u.data["mode"] = _mode
	u.data["reverse"] = reverse
	u.data["detail"] = _detail
	u.data["images"] = _pixels
	u.data["pitch"] = _arg("pitch", "1.31").to_float()
	u.check(_mode in ["miss", "soft", "plate"] and rate in [15, 30, 60], "known run")
	u.check(
			game.settings.impact_detail == _detail and _hands.region == u.data.chapter,
			"hand and detail"
	)
	u.data["rate"] = rate
	u.data["quiet"] = _quiet
	u.data["tier"] = game.graphics.tier
	_face(player.eye_position() + Vector3(0, -float(u.data.pitch), -4.2))
	await u.frames(6)
	u.check(game.graphics.tier == StringName(_arg("tier", "low")), "quality")
	if u.data.chapter == 1:
		_check_runner()
	_original_weapon = player.weapons.current.id
	await _walk(rate)
	bus.melee_swung.disconnect(_start_swing)
	bus.hit_landed.disconnect(_land)
	_review()
	game.open_main_menu()
	await u.frames(6)
	u.finish(_sweep_marker())


func _sweep_marker() -> String:
	return "DAY_SWEEP_RESULT"


func _check_runner() -> void:
	var hall: Node = level.get_node("GlassHall")
	for at: Vector3 in [Vector3(30, 0.012, 32), Vector3(30, 0.012, 17), Vector3(31.6, 0.012, 34)]:
		var patch := AABB(at - Vector3(0.64, 0, 0.46), Vector3(1.28, 0, 0.92))
		u.check(is_equal_approx(hall.deck_light_height(patch), 0.026), "runner and seam")
	for at: Vector3 in [Vector3(32, 0.012, 32), Vector3(30, 0.012, 24), Vector3(30, 2.0, 32)]:
		var patch := AABB(at - Vector3(0.64, 0, 0.46), Vector3(1.28, 0, 0.92))
		u.check(is_equal_approx(hall.deck_light_height(patch), at.y), "bare or raised deck")


func _walk(rate: int) -> void:
	var btn: Vector2 = _point(&"melee")
	var stick: Vector2 = pad._resting_stick_center()
	_tap(0, stick, true)
	var prev: Vector2 = Vector2.ZERO
	var goal: float = 23.18 if u.data.chapter == 2 else 30.14
	for i: int in 330:
		var p: Vector3 = player.global_position
		var dx: float = goal - p.x
		var v: Vector2 = (
				Vector2(clampf(dx * 2.4, -1.0, 1.0), -0.4 if dx > 0.46 else -1.0).normalized()
				* 65.0
		)
		if p.z <= 37.7 and not is_instance_valid(_witness):
			_witness = _spawn(Vector3(goal - 1.56, 0, 30.82), &"elite")
			if _mode != "miss":
				(
						_actor
				) = _spawn(
						Vector3(goal + 0.48, 0, 32.23),
						&"elite" if _mode == "plate" else &"xeno"
				)
		if p.z <= 35.35 and _trigger < 0:
			_trigger = i
			_tap(4, btn, true)
		_frame = i - _trigger if _trigger >= 0 else -1
		if _frame == 1:
			_tap(4, btn, false)
		if _frame >= roundi(0.18 * rate):
			v = Vector2(-61.0, 5.0)
		_drag(0, stick + v, v - prev)
		prev = v
		await RenderingServer.frame_post_draw
		if _frame >= 0:
			_observe()
			if _frame <= rate * 0.36 and _pixels:
				await physics_frame
				_probe()
			if _frame > 0.67 * rate:
				break
	_tap(0, stick + prev, false)
	await u.frames(5)
	u.check(player.global_position.x < goal - 0.6 and not film.active, "strafed through recovery")


func _review() -> void:
	var expected: int = 0 if _mode == "miss" else 1
	var marks: int = expected if _detail else 0
	var floor_count: int = marks if not _quiet else 0
	u.data["path"] = _steps
	u.data["stats"] = {
		"trigger": _trigger,
		"swing": _swung,
		"arrival": _arrival,
		"contacts": _contacts,
		"seats": _rack.placements,
		"marks": _rack.accents,
		"floor": _floor_frames,
		"approach": _drifts,
		"after": _touches,
		"local": _lights,
	}
	print("SWEEP ", JSON.stringify(u.data.stats))
	u.check(_swung == 1 and player.weapons.current.id == _original_weapon, "single cut then return")
	u.check(
			_contacts == expected and _rack.placements == marks,
			"one receiver per confirmed contact"
	)
	u.check(
			(_lights > 0) == (marks == 1) and _rack.accents == floor_count,
			"local lifetime and deck limit"
	)
	u.check((_floor_frames > 0) == (floor_count == 1), "deck visible only when requested")
	u.check((_touches > 0) == (floor_count == 1), "contact edge only with visible hit")
	u.check(
			(_touches + _drifts > 0) == (_detail and not _quiet),
			"weak arc on miss, preferences respected"
	)
	u.check(
			not _rack.is_processing() and not _strip.visible and not _rack._floor.visible,
			"no stale cast"
	)
	u.check(
			not player.weapons.swinging
			and is_instance_valid(_witness)
			and not _witness.is_queued_for_deletion(),
			"witness still present"
	)


func _spawn(at: Vector3, id: StringName) -> Node3D:
	var actor: Node3D = mission._spawn_enemy(at, id, &"test", false)
	actor.set_physics_process(false)
	actor.look_at(player.global_position)
	return actor


func _start_swing(id: StringName) -> void:
	if id == &"chainsword":
		_swung += 1


func _land(info: RefCounted) -> void:
	if info.attacker != player or not info.is_melee:
		return
	_arrival = _frame
	_contacts += 1
	u.check(
			info.target == _actor and info.weapon_id == &"chainsword" and info.damage > 0.0,
			"right target"
	)
	u.check(
			SURFACE.for_hit(info) == (&"metal" if _mode == "plate" else &"flesh"),
			"correct material"
	)
	(
			u.data["hit"]
	) = [
		str(info.position),
		SURFACE.for_hit(info),
		info.region,
		info.damage,
		info.killed,
		info.distance,
		info.target == _actor,
	]
	print("SWEEP ", JSON.stringify(u.data.hit))


func _observe() -> void:
	var f: String = "f%02d" % _frame
	if u.data.rate == 15 and _frame <= 5:
		_slow_edge()
	if _pixels:
		var im: Image = root.get_texture().get_image()
		u.check(
				im.get_size() == root.size and im.save_png(u.out_dir.path_join(f + ".png")) == OK,
				"frame " + f
		)
	var strength: float = 0.0
	if _strip.visible:
		strength = _strip.knots[2 * _strip.newest + 1].w
		if is_equal_approx(strength, _strip.contact_gain):
			_touches += 1
			u.check(_arrival >= 0 and _frame >= _arrival, "no advance indication")
		else:
			_drifts += 1
			u.check(is_equal_approx(strength, _strip.drift_gain), "weak edge")
	var receiver: Array = []
	for seat: Node in _rack._pool:
		if seat.event:
			_lights += 1
			u.check(
					seat.actor_id != _witness.get_instance_id()
					and seat.metal == (_mode == "plate"),
					"isolated contact"
			)
			(
					receiver
			) = [
				seat.age,
				seat.metal,
				seat._carriers.size(),
				str(
						player.camera.unproject_position(seat._frame.origin) * Vector2(root.size)
						/ root.get_visible_rect().size
				),
			]
	if _rack._floor.visible:
		_floor_frames += 1
	var blade: float = player.weapons.swing_left
	var foot: Vector3 = _rack._floor.global_position
	if _rack._floor.visible:
		var expected: float = 0.026 if u.data.chapter == 1 else 0.012
		u.check(absf(foot.y - expected) < 0.001, "aligned to visible deck")
	var deck: Vector2 = (
			player.camera.unproject_position(foot) * Vector2(root.size)
			/ root.get_visible_rect().size if _rack._floor.visible
			else Vector2.ZERO
	)
	_steps.append(
			{
				"id": f,
				"pos": str(player.global_position),
				"left": blade,
				"edge": strength,
				"witness": str(_witness.global_position),
				"seat": receiver,
				"scale": Engine.time_scale,
				"floor": _rack._floor.visible,
				"height": foot.y,
				"anchor": [deck.x, deck.y],
			}
	)


## On this fixed walk, the first draw is three physics ticks into the cut.
## It can seed the strip, but it cannot show a result. The next three
## draws must use real tip positions before the final unrefreshed fade.
func _slow_edge() -> void:
	if _quiet or not _detail:
		u.check(not _strip.visible and _strip.count == 0, "preference disables the entire strip")
		return
	var fx: Node3D = _strip.get_parent()
	u.check(is_equal_approx(fx.get_process_delta_time(), 1.0 / 15.0), "fixed slow interval")
	if _frame == 5:
		u.check(_strip.count == 0 and not _strip.visible, "tail expired")
		return
	var root_point: Vector4 = _strip.knots[_strip.newest * 2]
	var tip: Vector4 = _strip.knots[_strip.newest * 2 + 1]
	var age: float = _strip.elapsed - root_point.w
	if _frame == 4:
		u.check(_strip.visible and is_equal_approx(age, 1.0 / 15.0), "no sample on return")
		return
	u.check(_strip.count > 0 and is_zero_approx(age), "current pose in the ring")
	u.check(_strip.visible == (_frame > 0), "first sample stays hidden")
	var point: Vector3 = player.camera.to_local(fx._tip.global_position)
	u.check(Vector3(tip.x, tip.y, tip.z).distance_to(point) < 0.0002, "at the animated tip")
	var gain: float = _strip.contact_gain if _arrival >= 0 else _strip.drift_gain
	u.check(is_equal_approx(tip.w, gain), "only confirmed contacts can brighten")
	if _frame == _arrival:
		var previous: int = posmod(_strip.newest - 1, _strip.CAPACITY)
		var before: Vector4 = _strip.knots[previous * 2 + 1]
		u.check(is_equal_approx(before.w, _strip.drift_gain), "approach remained weak")


func _probe() -> void:
	var key: String = "s%02d_" % _frame
	_save_draw(key + "lit")
	if _strip.visible:
		var prior: int = _strip.layers
		_strip.layers = 0
		_save_draw(key + "edge")
		_strip.layers = prior
	for s: MeshInstance3D in _rack._pool:
		if not s.event:
			continue
		var w: Vector4 = s.temper.get_shader_parameter(&"pulse")
		s.temper.set_shader_parameter(&"pulse", Vector4.ZERO)
		_save_draw(key + "seal")
		s.temper.set_shader_parameter(&"pulse", w)
		var bits: int = s.layers
		s.layers = 0
		_save_draw(key + "chip")
		s.layers = bits
	if _rack._floor.visible:
		var pos: Vector3 = _rack._floor.global_position
		# Both reference landings use the flat deck at y = 0. The old
		# bias was measured from that collider, below the runner.
		if u.data.chapter == 1:
			_rack._floor.global_position.y = 0.012
			_rack._floor.force_update_transform()
			_save_draw(key + "prior")
			_rack._floor.global_position = pos
			_rack._floor.force_update_transform()
		_rack._floor.hide()
		_save_draw(key + "floor")
		_rack._floor.show()
	_hands.set_window_enabled(false)
	_save_draw(key + "hand")
	_hands.set_window_enabled(true)
	if _mode == "plate":
		var shell: Node = _actor.get_node("RoomLight")
		shell.set_window_enabled(false)
		_save_draw(key + "shell")
		shell.set_window_enabled(true)
	_save_draw(key + "again")


func _save_draw(key: String) -> void:
	RenderingServer.force_draw(false)
	var im: Image = root.get_texture().get_image()
	u.check(im.save_png(u.out_dir.path_join(key + ".png")) == OK, key)

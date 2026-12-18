extends "res://tests/induction/field_phone.gd"
## Follow the relay from a real pad press through the first scan and the next
## charge. Fixed runs capture one cast. Clock runs never read the framebuffer.

const RESULT := "DAY_CAST_RESULT"
const DIGITS := [1, 4, 7, 10, 13]

var _relay: Node
var _glove: Node3D
var _lamp: CharacterBody3D
var _sleeve: MeshInstance3D
var _elbow: Vector3
var _quiet: bool
var _pixels: bool
var _mask: bool
var _interval: float
var _pending: bool
var _title_draws: int
var _take: int
var _active_take: bool
var _ordinal: int
var _departure: int
var _pulse_at: int
var _pulse_count: int
var _scan_count: int
var _release_count: int
var _start_tick: int
var _release_tick: int
var _zero_us: int
var _previous_us: int
var _pre_us: int
var _rows: Array[Dictionary] = []
var _events: Array[Dictionary] = []


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	_quiet = "quiet" in OS.get_cmdline_user_args()
	_pixels = "pixels" in OS.get_cmdline_user_args()
	_mask = "mask" in OS.get_cmdline_user_args()
	if (
			DisplayServer.get_name() == "headless"
			or (not _pixels and OS.get_cmdline_args().has("--fixed-fps"))
			or (not _pixels and (Engine.max_fps <= 0 or _mask))
			or OS.get_cmdline_args().has("--write-movie")
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use isolated rendered play with --max-fps or --fixed-fps and pixels.")
		quit(2)
		return
	process_frame.connect(_expect_cast)
	RenderingServer.frame_pre_draw.connect(_before_cast_draw)
	RenderingServer.frame_post_draw.connect(_cast_draw)
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	_relay = game.get_node("RelayCast")
	_glove = _relay.hand
	_lamp = _relay.lamp
	_sleeve = _glove.get_node("Wrist/Sleeve")
	var box: AABB = _sleeve.get_aabb()
	_elbow = box.get_center()
	_elbow.z = box.end.z
	if _mask:
		_glove.lamp.layers = 0
		_lamp.shell.layers = 0
	_relay.released.connect(_released)
	_relay.reflected.connect(_bounce)
	_relay.scanned.connect(_scanned)
	root.get_node("CombatEvents").explosion.connect(_pulse)
	if _quiet:
		game.settings.set_value(&"camera_strength", 0.0)
		game.settings.set_value(&"flash_strength", 0.0)
	var fov: float = _arg("fov", "63").to_float()
	game.settings.set_value(&"fov", fov)
	_face(player.global_position - player.global_basis.z * 4.2)
	await u.frames(39)
	u.check(_title_draws == (18 if u.data.chapter == 2 else 16), "complete covered opening")
	u.check(game.graphics.tier == StringName(_arg("tier", "low")), "held tier")
	u.check(is_equal_approx(player.camera.base_fov, fov), "requested lens")
	u.data["profile"] = {
		"tier": game.graphics.tier,
		"fov": fov,
		"quiet": _quiet,
		"size": [root.size.x, root.size.y],
		"title": _title_draws,
	}
	await RenderingServer.frame_post_draw
	for turn in 1 if _pixels else 2:
		_take = turn
		await _cast_once()
	process_frame.disconnect(_expect_cast)
	RenderingServer.frame_pre_draw.disconnect(_before_cast_draw)
	RenderingServer.frame_post_draw.disconnect(_cast_draw)
	u.data["rows"] = _rows
	u.data["events"] = _events
	u.data["pixels"] = _pixels
	u.data["mask"] = _mask
	game.open_main_menu()
	await u.frames(5)
	u.finish(RESULT)


func _cast_once() -> void:
	var slot: Vector2 = _point(&"throw")
	var finger: int = 10 + _take
	u.check(_relay._available and not pad.button(&"throw").disabled, "charge available")
	_active_take = true
	_ordinal = 0
	_departure = -1
	_pulse_at = -1
	_start_tick = Engine.get_physics_frames()
	_zero_us = Time.get_ticks_usec()
	_previous_us = _zero_us
	_log_cast("press")
	_tap(finger, slot, true)
	u.check(_glove.holding and _glove.lamp.is_visible_in_tree(), "held lamp")
	for i in 100:
		await RenderingServer.frame_post_draw
		if Engine.get_physics_frames() - _start_tick >= 15:
			break
	u.check(_glove.lifted > 0.99 and _glove.holding, "full hold")
	var grip: Array[Quaternion] = []
	for bone: int in DIGITS:
		grip.append(_glove.palm.get_bone_pose_rotation(bone))
	var socket: Vector3 = _glove.lamp.global_position
	_departure = _ordinal
	_log_cast("lift")
	_tap(finger, slot, false)
	u.check(_lamp.airborne and _lamp.is_visible_in_tree() and not _glove.lamp.visible, "one lamp")
	u.check(_lamp.global_position.distance_to(socket) < 0.001, "free release at the same socket")
	for i in DIGITS.size():
		var open: Quaternion = _glove.palm.get_bone_pose_rotation(DIGITS[i])
		u.check(grip[i].angle_to(open) > 0.01, "finger starts opening on release %d" % i)
	for i in 640:
		await RenderingServer.frame_post_draw
		if _pulse_at >= 0 and _ordinal >= _pulse_at + 15:
			break
	_active_take = false
	u.check(_pulse_at > _departure and _release_count == _take + 1, "one release")
	u.check(_scan_count == _take + 1 and _pulse_count == _scan_count, "one scan and pulse")
	u.check(_lamp.rebounds > 0 and not _lamp.visible and not _glove.visible, "settled and clear")
	if _take == 0 and not _pixels:
		for i in 900:
			await RenderingServer.frame_post_draw
			if _relay._available:
				break


func _log_cast(key: String) -> void:
	var row: Dictionary = {
		"key": key,
		"take": _take,
		"frame": _ordinal,
		"tick": Engine.get_physics_frames() - _start_tick,
	}
	if not _pixels:
		row.ms = (Time.get_ticks_usec() - _zero_us) * 0.001
	_events.append(row)


func _released(_at: Vector3) -> void:
	_release_tick = Engine.get_physics_frames()
	_release_count += 1
	_log_cast("released")


func _bounce(_at: Vector3, kind: StringName, _weight: float) -> void:
	_log_cast("bounce." + String(kind))


func _scanned(_at: Vector3, _targets: Array[Node3D]) -> void:
	_scan_count += 1
	_log_cast("scan")


func _pulse(_at: Vector3, _radius: float) -> void:
	_pulse_count += 1
	_pulse_at = _ordinal
	_log_cast("pulse")
	var ticks: int = ceili(_lamp.cycle_time * Engine.physics_ticks_per_second)
	u.check(Engine.get_physics_frames() - _release_tick == ticks, "existing charge timing")


func _expect_cast() -> void:
	if not is_instance_valid(film):
		return
	if _pending or root.size != Vector2i(844, 390):
		u.check(false, "missed draw or viewport changed")
		u.finish(RESULT)
		return
	_pending = true


func _before_cast_draw() -> void:
	_pre_us = Time.get_ticks_usec()


func _cast_draw() -> void:
	var now: int = Time.get_ticks_usec()
	_pending = false
	if is_instance_valid(film) and film.preparing:
		_title_draws += 1
	if not _active_take:
		return
	var item: MeshInstance3D = _glove.lamp if _glove.holding else _lamp.shell
	var row: Dictionary = { "take": _take, "frame": _ordinal, "arm": _glove.visible }
	if not _pixels:
		row.gap = (now - _previous_us) * 0.001
		row.draw = (now - _pre_us) * 0.001
		row.ms = (now - _zero_us) * 0.001
	if _glove.visible:
		var elbow: Vector3 = _sleeve.to_global(_elbow)
		u.check(not player.camera.is_position_in_frustum(elbow), "sleeve continues past edge")
	if _pixels and _glove.holding:
		if _ordinal == 0:
			_interval = _glove._elapsed
			u.data["rate"] = roundi(1.0 / maxf(_interval, 0.0001))
		u.check(is_equal_approx(_glove._elapsed, _interval * (_ordinal + 1)), "fixed capture rate")
	if _quiet and _glove.holding:
		var energy: float = item.material_override.get_shader_parameter(&"signal_energy")
		u.check(is_equal_approx(energy, 0.48), "no modulation in steady mode")
	if _pixels and (_departure < 0 or _ordinal - _departure < 10):
		var point: Vector2 = player.camera.unproject_position(item.global_position)
		var unit: Vector2 = point / root.get_visible_rect().size
		row.xy = [unit.x * root.size.x, unit.y * root.size.y]
		row.distance = player.camera.global_position.distance_to(item.global_position)
		var image: Image = root.get_texture().get_image()
		var path: String = u.out_dir.path_join("%03d.png" % _ordinal)
		u.check(image.save_png(path) == OK, "capture active draw")
	_rows.append(row)
	_previous_us = now
	_ordinal += 1

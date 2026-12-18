extends "res://tests/seven/day_lamp.gd"
## Move from the normal entrance past the right edge of the service runner.
## Release through the regular touch controls. No synthetic contact or scan.

const RELEASE_AT: Dictionary = { "inside": 30.97, "seam": 31.42, "outer": 32.36 }
var _spot: MeshInstance3D
var _slots: Node
var _depart: int = -1
var _close: int = -1
var _at_rest: Vector3
var _at_scan: Vector3
var _jet: Node3D
var _side: String
var _quiet: bool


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
	u.check(u.data.chapter == 1 and root.size == Vector2i(844, 390), "entrance")
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	_cast = game.get_node("RelayCast")
	_sled = _cast.lamp
	_spot = _sled.get_node("Spill")
	_slots = level.get_node("GreyBlast")
	_cast.released.connect(_release)
	_cast.scanned.connect(_scan)
	_side = _arg("side", "seam")
	u.check(
			RELEASE_AT.has(_side) and is_equal_approx(root.get_process_delta_time(), 1.0 / 30.0),
			"fixed 30 Hz route"
	)
	_quiet = "quiet" in OS.get_cmdline_user_args()
	game.settings.set_value(&"camera_strength", 0.0)
	if _quiet:
		game.settings.set_value(&"flash_strength", 0.0)
	_face(player.global_position + Vector3.FORWARD * 1.45)
	await u.frames(6)
	u.data["side"] = _side
	u.data["quiet"] = _quiet
	u.data["tier"] = game.graphics.tier
	u.check(game.graphics.tier == StringName(_arg("tier", "low")), "tier")
	await _cross()
	_cast.released.disconnect(_release)
	_cast.scanned.disconnect(_scan)
	for i: int in 120:
		await physics_frame
	u.check(not _sled.airborne and not _spot.visible and not _cast.hand.visible, "receiver idle")
	for jet: Node3D in _slots.slots:
		u.check(not jet.has_pulse() and not jet._pulse.visible, "retired pulse")
	game.open_main_menu()
	await u.frames(6)
	u.finish("DAY_SEAM_RESULT")


func _cross() -> void:
	var grip: Vector2 = _point(&"throw")
	var origin: Vector2 = pad._resting_stick_center()
	var slide := Vector2(65, 0)
	var release_at: float = RELEASE_AT.get(_side, 31.42)
	_tap(0, origin, true)
	_drag(0, origin + slide, slide)
	_tap(4, grip, true)
	for i: int in 150:
		await RenderingServer.frame_post_draw
		if player.global_position.x >= release_at:
			break
	u.check(_cast.hand.holding and player.velocity.x > 2.0, "left thumb still moving")
	u.data["release"] = str(player.global_position)
	_tap(4, grip, false)
	u.check(
			_sled.airborne
			and _depart >= 0
			and not _cast.hand.holding
			and not _cast.hand.lamp.visible,
			"committed"
	)
	for i: int in 12:
		await RenderingServer.frame_post_draw
		if Engine.get_physics_frames() - _depart >= 6:
			break
	_tap(0, origin + slide, false)
	for i: int in 130:
		await RenderingServer.frame_post_draw
		if _sled.landed and _sled.airborne:
			break
	u.check(_sled.landed and _sled.airborne, "settled")
	_at_rest = _sled.global_position
	u.data["landing"] = str(_at_rest)
	u.data["foot"] = str(_spot.global_position)
	u.data["eye"] = str(player.camera.global_position)
	u.data["screen"] = str(_project(_at_rest))
	u.data["local"] = _spot.visible
	u.check(_spot.visible != _quiet, "lamp follows flash preference")
	var offset: float = _at_rest.x - 31.3
	match _side:
		"inside":
			u.check(offset < -0.33, "whole patch on runner")
		"seam":
			u.check(absf(offset) < 0.05, "straddling the seam")
		"outer":
			u.check(offset > 0.33, "entire patch on bare deck")
	await physics_frame
	_check_return()
	await _follow_scan()


func _check_return() -> void:
	var live: Image = _sample_floor("rest")
	if _spot.visible:
		var mat: ShaderMaterial = _spot.material_override
		var saved: Vector3 = _spot.global_position
		var gain: float = mat.get_shader_parameter(&"gain")
		mat.set_shader_parameter(&"gain", 0.0)
		var blank: Image = _sample_floor("dark")
		mat.set_shader_parameter(&"gain", gain)
		_spot.global_position.y = 0.011
		_spot.force_update_transform()
		var prior: Image = _sample_floor("prior")
		_spot.global_position = saved
		_spot.force_update_transform()
		var restored: Image = _sample_floor("restored")
		u.check(live.get_data() == restored.get_data(), "lamp draw restored")
		var height: float = 0.011 if _side == "outer" else 0.026
		u.check(absf(saved.y - height) < 0.0005, "return height")
		var area: int = _area(live, blank)
		var old: int = _area(prior, blank)
		u.data["pixels"] = [old, area]
		u.check(area > 650 and area < 2300, "local light")
		match _side:
			"inside":
				u.check(old == 0, "old light below runner")
			"seam":
				u.check(old > area * 0.15 and old < area * 0.85, "partial occlusion removed")
			"outer":
				u.check(prior.get_data() == live.get_data(), "untouched deck")


func _follow_scan() -> void:
	for i: int in 90:
		await RenderingServer.frame_post_draw
		if _close >= 0:
			break
	u.check(
			_close - _depart == 77 and _at_scan.distance_to(_at_rest) < 0.001,
			"same landing and flight"
	)
	u.check(not _spot.visible and not _sled.airborne, "lamp ends at scan")
	for obj: Node3D in _slots.slots:
		if obj.has_pulse():
			u.check(_jet == null, "single pulse")
			_jet = obj
	u.check(is_instance_valid(_jet), "actual pulse")
	if not is_instance_valid(_jet):
		return
	var batch: MultiMesh = _jet._contact.multimesh
	var anchor: Vector3 = _jet._contact.to_global(batch.get_instance_transform(0).origin)
	var clock: Vector4 = _jet.cloud.get_shader_parameter(&"burst")
	(
			u.data["receipt"]
	) = [
		str(anchor),
		str(_project(anchor)),
		_jet._patches,
		_jet._wall,
		_jet._contact.visible,
		clock.x,
		_close - _depart,
	]
	var expected := Vector3(_at_rest.x, 0.026, _at_rest.z)
	u.check(
			anchor.distance_to(expected) < 0.001 and _jet._patches == 1 and not _jet._wall,
			"one floor contact on the landing"
	)
	await physics_frame
	var live: Image = _sample_floor("pulse")
	var layers: int = _jet._contact.layers
	_jet._contact.layers = 0
	var masked: Image = _sample_floor("masked")
	_jet._contact.layers = layers
	var resumed: Image = _sample_floor("resumed")
	u.check(live.get_data() == resumed.get_data(), "pulse draw restored")
	var changed: int = _area(live, masked)
	u.data["pulse_area"] = changed
	u.check(
			changed == 0 if _quiet else changed > 1500 and changed < 45000,
			"floor pulse respects flash setting"
	)


func _project(at: Vector3) -> Vector2:
	return player.camera.unproject_position(at) * Vector2(root.size) / root.get_visible_rect().size


func _area(live: Image, blank: Image) -> int:
	var count: int = 0
	for y: int in live.get_height():
		for x: int in live.get_width():
			if (
					live.get_pixel(x, y).get_luminance() - blank.get_pixel(x, y).get_luminance()
					>= 0.045
			):
				count += 1
	return count


func _release(_at: Vector3) -> void:
	u.check(_depart < 0, "one throw")
	_depart = Engine.get_physics_frames()


func _scan(at: Vector3, _targets: Array[Node3D]) -> void:
	u.check(_close < 0, "one scan")
	_close = Engine.get_physics_frames()
	_at_scan = at

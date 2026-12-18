extends "res://tests/seven/cinder_overlap.gd"
## Two advancing actors frame the same opening at both chapter piers.
## Use the player camera, real touch turn, loss, relay, HUD and effect clocks.

const MILL := Vector3(26.02, 0.34, 36.26)
const LOOK: Array[int] = [0, 35, 140, 450, 600]
const STEP := 0.00001

var _signal_at: Vector3
var _out: Vector3
var _across: Vector3
var _pair: Array[Node3D] = []
var _motion: Array[AnimationPlayer] = []
var _rigs: Array[Skeleton3D] = []
var _elapsed: float
var _weight: float
var _timed: bool
var _stock: bool
var _hands: SkeletonModifier3D
var _samples_by_tag: Dictionary = {}
var _taking: bool
var _draw_us: int
var _last_us: int
var _deltas: Array[float] = []
var _presented: int
var _wanted: int


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var dest: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or not dest.is_absolute_path()
			or home != dest.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Render in a fresh CHECK_OUT with a private home.")
		quit(2)
		return
	_timed = OS.get_cmdline_user_args().has("timed")
	_stock = OS.get_cmdline_user_args().has("stock")
	_weight = 0.0 if OS.get_cmdline_user_args().has("quiet") else 1.0
	await _enter_phone()
	_tier = StringName(_arg("tier", "low"))
	u.check(
			game.graphics.tier == _tier and root.size == Vector2i(844, 390),
			"same quality and frame"
	)
	_attach()
	_subscribe()
	u.check(not _timed or Engine.max_fps > 0, "cap the live measurement")
	_hands = player.view_model.hands.get_node("Model/Skeleton3D/Performance")
	u.check(_hands.fracture_drop > 0.0, "configured recoil on loss")
	if _stock:
		_hands.fracture_drop = 0.0
	u.data["stock"] = _stock
	u.data["drop"] = _hands.fracture_drop
	game.settings.set_value(&"flash_strength", _weight)
	game.settings.set_value(&"camera_strength", _weight)
	_signal_at = CUE if u.data.chapter == 1 else MILL
	_out = Vector3.LEFT if u.data.chapter == 1 else Vector3.BACK
	_across = Vector3.UP.cross(_out)
	await u.frames(5)
	_build_pair()
	RenderingServer.frame_pre_draw.connect(_advance_pair)
	process_frame.connect(_count_update)
	await _follow("first", true)
	await _follow("last", false)
	process_frame.disconnect(_count_update)
	RenderingServer.frame_pre_draw.disconnect(_advance_pair)
	for actor: Node3D in _pair:
		actor.queue_free()
	await u.frames(3)
	if not _timed:
		await _pillar("front", false)
		await _pillar("back", true)
	u.check(_scans == _receipts and _releases == _receipts, "single receipts")
	u.data["timed"] = _timed
	u.data["tier"] = _tier
	u.data["weight"] = _weight
	u.data["receipts"] = _receipts
	u.data["series"] = _samples_by_tag
	game.open_main_menu()
	await u.frames(4)
	u.finish("DAY_WAKE_RESULT")


func _build_pair() -> void:
	for sign_side: float in [-1.0, 1.0]:
		var actor: CharacterBody3D = load(
				"res://game/induction/creatures/FieldXeno.tscn"
		).instantiate()
		level.add_child(actor)
		actor.set_physics_process(false)
		actor.target = player
		actor.velocity = _out * 1.7 - _across * sign_side * 0.81
		actor.global_position = _path_for(sign_side, 0.0)
		actor.look_at(actor.global_position + actor.velocity)
		actor._set_state(&"chase")
		var clip: AnimationPlayer = actor.get_node("Model/AnimationPlayer")
		clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var bones: Skeleton3D = actor.get_node("Model/Model/Armature/Skeleton3D")
		bones.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
		_motion.append(clip)
		_rigs.append(bones)
		_pair.append(actor)


func _path_for(side: float, age: float) -> Vector3:
	return (
			Vector3(_signal_at.x, 0.0, _signal_at.z)
			+ _out * (age * 1.7 - 0.82)
			+ _across * side * (1.34 - 0.81 * minf(age, 0.6))
	)


func _pose(age: float) -> void:
	for i: int in _pair.size():
		var side: float = -1.0 if i == 0 else 1.0
		var actor: Node3D = _pair[i]
		actor.global_position = _path_for(side, age)
		actor._state_time = 0.14 + age
		_motion[i].advance(age - _elapsed)
		_rigs[i].advance(age - _elapsed)
	_elapsed = age


func _count_update() -> void:
	if _taking:
		_wanted += 1


func _advance_pair() -> void:
	if not _taking:
		return
	if _slot.has_pulse():
		var sample: Vector4 = _slot.cloud.get_shader_parameter(&"burst")
		_pose(sample.x)
	_draw_us = Time.get_ticks_usec()


func _stand(rear: bool) -> void:
	_director.clear()
	_restore()
	player.global_position = (
			Vector3(_signal_at.x, 0.02, _signal_at.z)
			+ _out * (-6.20 if rear else 5.12)
	)
	player.velocity = Vector3.ZERO
	_face(_signal_at + Vector3.UP * 0.54)
	await u.frames(26)
	_face(_signal_at + Vector3.UP * 0.54)
	await u.frames(3)
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(player.camera.global_position, _signal_at, 1)
	var wall: Dictionary = space.intersect_ray(ray)
	u.check(wall.is_empty() != rear, "unblocked front or occluded rear")


func _follow(tag: String, first: bool) -> void:
	await _stand(false)
	for anim: AnimationPlayer in _motion:
		anim.seek(0.0, true)
	_elapsed = -0.14
	_pose(0.0)
	_wanted = 1
	_presented = 0
	_deltas.clear()
	await RenderingServer.frame_post_draw
	_last_us = Time.get_ticks_usec()
	await process_frame
	var delta_x: float = 0.0
	var preview: Array[Dictionary] = []
	var reset_at: float = -1.0
	var peak: float = 0.0
	var heading: float = player.rotation.y
	var previous: float = -1.0
	_tap(3, _free, true)
	_receipt(_signal_at, first, _weight)
	u.check(_slot._wall and _slot._room.normal.dot(_out) > 0.99, "front face")
	u.check(_readout._targets.has(_pair[0]) and _readout._targets.has(_pair[1]), "both marked")
	_taking = true
	for i: int in 300:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		_deltas.append(snappedf((now - _last_us) * 0.001, 0.01))
		_last_us = now
		_presented += 1
		if not _slot.has_pulse():
			break
		var ink: Vector4 = _slot.cloud.get_shader_parameter(&"burst")
		var age: float = ink.x
		if _hands._fracture_age < 0.0 and reset_at < 0.0:
			reset_at = age
		peak = maxf(peak, absf(angle_difference(heading, player.rotation.y)))
		if preview.size() < LOOK.size() and age + STEP >= LOOK[preview.size()] * 0.001:
			var mark: int = LOOK[preview.size()]
			u.check(previous < mark * 0.001, "first sample at " + str(mark))
			var key: String = "%s_%04d" % [tag, mark]
			var point: Dictionary = {
				"ms": mark,
				"age": age,
				"prior": previous,
				"frame": i,
				"brace": _hands._fracture_age,
				"angle": _slot._turn,
				"dt": _deltas.back(),
				"draw": snappedf((now - _draw_us) * 0.001, 0.01),
				"yaw": angle_difference(heading, player.rotation.y),
				"halo": _slot._halo,
				"arc": _hud._arcs.size(),
				"crack": _readout._crack,
				"energy": _slot._pulse.light_energy,
				"lamp": _slot._pulse.visible,
				"origin": str(player.camera.global_position),
				"direction": str(-player.camera.global_basis.z),
			}
			preview.append(point)
			_verify_point(point, key)
			if not _timed:
				var image: Image = root.get_texture().get_image()
				u.check(image.save_png(u.out_dir.path_join(key + ".png")) == OK, key)
				_aim_and_rim(image, key)
				if mark <= 140:
					_direction(image, point, key)
			if mark == 600:
				_tap(3, _free + Vector2(delta_x, 0.0), false)
				if not _timed:
					_taking = false
					await _silhouettes(tag, point)
					_taking = true
		previous = age
		if age < 0.60:
			var shift: float = 24.0 * (smoothstep(0.0, 0.13, age) - smoothstep(0.18, 0.40, age))
			if not is_equal_approx(shift, delta_x):
				_drag(3, _free + Vector2(shift, 0), Vector2(shift - delta_x, 0))
				delta_x = shift
	_taking = false
	u.check(_wanted == _presented and preview.size() == LOOK.size(), "uninterrupted passage")
	u.check(peak > 0.06 and pad._contacts.is_empty(), "turn under loss and release")
	u.check(
			_slot._halo == 1.0 and not _slot._pulse.visible and not _slot.has_pulse(),
			"dark at rest"
	)
	u.check(_hud._arcs.is_empty() and _readout._crack == 0.0, "direction retires")
	u.check(_fx.stats().active == 0 and _hands._fracture_age < 0.0, "empty pool and idle grip")
	if _timed and not _stock:
		u.check(reset_at >= 0.80 and reset_at < 1.0, "natural recovery")
	if not _timed and preview.size() == LOOK.size():
		var turn: float = angle_difference(
				preview[0].get("bearing", 0.0),
				preview[2].get("bearing", 0.0)
		)
		u.check(absf(turn - preview[2].yaw) < 0.02, "bearing moves with turn")
	_samples_by_tag[tag] = {
		"points": preview,
		"max_turn": peak,
		"updates": _wanted,
		"draws": _presented,
		"reset_at": reset_at,
		"times": _deltas.duplicate() if _timed else [],
	}


func _verify_point(point: Dictionary, key: String) -> void:
	var active: bool = point.ms < 450
	u.check(
			(point.arc == 1 and point.crack > 0.0) if active
			else (point.arc == 0 and point.crack == 0.0),
			key + " loss timing"
	)
	u.check(point.halo == (0.25 if active and _weight > 0.0 else 1.0), key + " halo")
	if _tier == &"low" or not active or _weight == 0.0:
		u.check(not point.lamp and point.energy == 0.0, key + " light budget")
	if not _timed:
		u.check((point.brace >= 0.0) != _stock, key + " brace follows the break")
	if point.ms >= 450:
		u.check(absf(point.yaw) < 0.01, key + " no residual turn")


func _direction(image: Image, point: Dictionary, key: String) -> void:
	if _hud._arcs.size() != 1:
		u.check(false, "one direction at " + key)
		return
	var arc: Dictionary = _hud._arcs.front()
	var angle: float = Bearing.bearing(player.camera.global_basis.z, arc.dir)
	var size: Vector2 = _readout.size
	var reach: float = Bearing.radius_for(
			size,
			angle,
			_hud._bearing_clearance,
			_hud._stick_clearance
	)
	var drift: float = (1.0 - float(arc.left) / arc.duration) * 18.0 * _hud._motion_scale
	var forward := Vector2.from_angle(angle)
	var tip: Vector2 = size * 0.5 + forward * (reach - drift)
	point["bearing"] = angle
	point["split"] = arc.crack
	var scale: Vector2 = Vector2(root.size) / size
	point["tip"] = str(tip * scale)
	if key.ends_with("0000") or key.ends_with("0035"):
		for side: int in [-1, 1]:
			var flank: Vector2 = tip + forward * 10.0 + forward.orthogonal() * (24.0 * side)
			_sample(image, Rect2(flank, Vector2.ZERO).grow(12), true, key + "_side" + str(side))
	_sample(image, Rect2(tip + forward * 12.0, Vector2.ZERO).grow(16), false, key + "_tooth")


func _silhouettes(tag: String, point: Dictionary) -> void:
	paused = true
	var hold: float = _slot._age
	var pose: Transform3D = player.camera.global_transform
	var wet: Image = await _image()
	_slot.hide()
	var dry: Image = await _image()
	for actor: Node3D in _pair:
		actor.hide()
	var empty: Image = await _image()
	for actor: Node3D in _pair:
		actor.show()
	_slot.show()
	var repeat: Image = await _image()
	u.check(_slot._age == hold and player.camera.global_transform == pose, "held camera and plume")
	for i: int in _pair.size():
		var at: Vector3 = _pair[i].global_position
		var area: Rect2i = _area(at, 0.85, 0.55)
		point["foot" + str(i)] = _visibility(area, empty, dry, wet, repeat, true)
	var gap: Vector3 = (_pair[0].global_position + _pair[1].global_position) * 0.5
	point["gap"] = _visibility(_area(gap, 0.88, 0.24), empty, dry, wet, repeat, false)
	for part: String in ["foot0", "foot1", "gap"]:
		var region: Dictionary = point[part]
		u.check(region.noise <= region.pixels * 0.01, tag + " stable bracket " + part)
		u.check(region.pixels > 60 and region.clear >= 0.80, tag + " visible " + part)
	u.check(point.gap.fraction >= 0.85 and point.gap.clear >= 0.95, tag + " background visible")
	if not _stock:
		u.check(point.foot1.pixels > 380, tag + " space above the grip")
	for item: String in ["wet", "dry", "empty"]:
		var image: Image = { "wet": wet, "dry": dry, "empty": empty }[item]
		u.check(image.save_png(u.out_dir.path_join(tag + "_" + item + ".png")) == OK, tag + item)
	paused = false


func _area(p: Vector3, height: float, width: float) -> Rect2i:
	var area := Rect2(_project(p), Vector2.ZERO)
	for step: float in [0.0, height]:
		for side: float in [-width, width]:
			area = area.expand(_project(p + Vector3.UP * step + _across * side))
	return Rect2i(area).intersection(Rect2i(Vector2i.ZERO, root.size))


func _distance(a: Color, b: Color) -> float:
	var diff: Color = a - b
	return (absf(diff.r) + absf(diff.g) + absf(diff.b)) * 85.0


func _visibility(
		area: Rect2i,
		empty: Image,
		dry: Image,
		wet: Image,
		repeat: Image,
		leg: bool
) -> Dictionary:
	var total: int = 0
	var clear: int = 0
	var noise: int = 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var a: Color = dry.get_pixel(x, y)
			if (_distance(a, empty.get_pixel(x, y)) >= 12.0) != leg:
				continue
			total += 1
			var b: Color = wet.get_pixel(x, y)
			clear += int(_distance(a, b) < 10.0)
			noise += int(_distance(b, repeat.get_pixel(x, y)) >= 10.0)
	return {
		"pixels": total,
		"clear": float(clear) / maxi(1, total),
		"noise": noise,
		"area": str(area),
		"fraction": float(total) / maxi(1, area.get_area()),
	}


func _pillar(tag: String, rear: bool) -> void:
	await _stand(rear)
	_receipt(_signal_at, rear, _weight)
	await RenderingServer.frame_post_draw
	paused = true
	var at: Vector2 = _project(_signal_at)
	var full: Image = await _image()
	_slot.hide()
	var blank: Image = await _image()
	_slot.show()
	var gain: float = _window(blank, full, at, 0.0, 6.0)
	u.check(gain < 1.0 if rear else gain > (70.0 if _weight > 0.0 else 1.0), tag + " core")
	u.data[tag] = {
		"gain": gain,
		"center": str(at),
		"age": _slot._age,
		"eye": str(player.camera.global_position),
	}
	u.check(full.save_png(u.out_dir.path_join(tag + ".png")) == OK, "save " + tag)
	paused = false
	_director.clear()

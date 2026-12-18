extends "res://tests/seven/contacts.gd"
## Uses actual fired rounds and a six-victim sweep. A separate pair tests
## material isolation and pool recycling without dealing gameplay damage.

var _rack: Node3D
var _marks_before: int
var _accents_before: int
var _proof: Array[Dictionary] = []
var _clock: Array[Dictionary] = []
var _dark: bool


func _sweep() -> void:
	_rack = game.get_node("StrikeRack")
	_dark = OS.get_cmdline_user_args().has("dark")
	game.settings.flash_strength = 0.0 if _dark else 1.0
	await _twins()
	await super._sweep()
	u.check(_rack.placements - _marks_before == 6, "six contacts accepted")
	u.check(_rack.accents - _accents_before == (0 if _dark else 1), "one or zero ground responses")
	u.check(not _rack._floor.visible, "no stale environment light")
	u.check(not _rack.is_processing(), "pool retired")
	u.check(_proof.size() == 6, "all contacts had a local receiver")
	u.data["strike"] = {
		"dark": _dark,
		"contacts": _proof,
		"accents": _rack.accents - _accents_before,
	}
	if DisplayServer.get_name() != "headless":
		u.check(_clock.size() >= 3, "post draw samples exist")
		if _clock.size() >= 3:
			u.check(_clock[1].used == 6, "all six events survive until presentation")
			u.check(_clock[1].t < 0.04, "first contact age follows the action clock")
			u.check(_clock[2].used == 6, "all six survive the second displayed frame")
	u.data["clock"] = _clock
	print("STRIKE_CLOCK ", JSON.stringify(_clock))
	print("STRIKE_SWEEP ", JSON.stringify(u.data["strike"]))


func _twins() -> void:
	var left: Node3D = mission._spawn_enemy(
			player.global_position + Vector3(-0.97, 0, -4.35),
			&"elite",
			&"test",
			false
	)
	var right: Node3D = mission._spawn_enemy(
			player.global_position + Vector3(0.97, 0, -4.35),
			&"elite",
			&"test",
			false
	)
	for actor: Node3D in [left, right]:
		actor.set_physics_process(false)
		actor.look_at(player.global_position)
	_face(player.global_position + Vector3(0, 1.15, -4.35))
	await u.frames(14)
	var path: NodePath = ^"Model/Model/Armature/Skeleton3D/char1"
	var skin: MeshInstance3D = left.get_node_or_null(path)
	var other: MeshInstance3D = right.get_node_or_null(path)
	u.check(skin != null and other != null, "both skinned receivers exist")
	if skin == null or other == null:
		print(left.get_tree_string())
		left.queue_free()
		right.queue_free()
		return
	u.check(skin.get_active_material(0) == other.get_active_material(0), "same base material")
	var previous: Material = other.material_overlay
	var hit_class: Script = load("res://game/core/hit_info.gd")
	var hit: RefCounted = hit_class.new()
	hit.attacker = player
	hit.target = left
	hit.region = &"torso"
	hit.position = left.global_position + Vector3(0, 1.5, 0.385)
	hit.normal = Vector3.BACK
	var base: int = _rack.placements
	_rack._strike(hit)
	u.check(base == _rack.placements, "zero damage rejected")
	hit.damage = 1.0
	_rack.enabled = false
	_rack._strike(hit)
	u.check(base == _rack.placements, "independent budget switch")
	_rack.enabled = true
	_rack.mask_only = OS.get_cmdline_user_args().has("mask")
	var before: Transform3D
	if DisplayServer.get_name() != "headless":
		for actor: Node3D in [left, right]:
			actor.process_mode = Node.PROCESS_MODE_DISABLED
		await u.frames(4)
		await u.screenshot("before_pair")
		before = root.get_camera_3d().global_transform
	_rack._strike(hit)
	_rack._strike(hit)
	u.check(base + 1 == _rack.placements, "one placement per event")
	var seat: Node3D = _find(hit)
	u.check(seat != null, "one seat found for the left twin")
	if seat == null:
		left.queue_free()
		right.queue_free()
		return
	var unique: Dictionary = {}
	for sample: Node3D in _rack._pool:
		unique[sample.temper.get_instance_id()] = true
	u.check(unique.size() == _rack._pool.size(), "per slot material")
	u.check(seat._bone >= 0 and seat.metal and seat._carriers.size() == 3, "attached to chest")
	u.check(skin.material_overlay == seat.temper, "left only")
	u.check(other.material_overlay == previous, "shared right untouched")
	u.check(seat._frame.origin.is_equal_approx(hit.position), "stamp starts at contact")
	u.check(seat.temper.get_shader_parameter(&"mask_only") == _rack.mask_only, "debug channel")
	var peak: Vector4 = seat.temper.get_shader_parameter(&"pulse")
	u.check(peak.z > 0.0 and peak.z <= (0.18 if _dark else 0.86), "limited peak")
	if DisplayServer.get_name() != "headless":
		await u.screenshot("left_only")
		u.check(seat.event != 0, "contact survived the first presented frame")
		u.check(before.is_equal_approx(root.get_camera_3d().global_transform), "stable twin camera")
		_project_pair(hit.position, right.global_position - left.global_position, seat, peak)
	# Godot restores the unmodified rest pose after skeleton_updated. Compare
	# both sides of the rotation within the same phase instead of combining
	# the final rendered pose with the next animation input.
	seat._pose()
	var old: Vector3 = seat._frame.origin
	var local: Vector3 = left.to_local(old)
	var turn: float = 0.68
	left.rotate_y(turn)
	seat._pose()
	var predicted: Vector3 = left.to_global(local)
	u.data["turn_distance"] = old.distance_to(seat._frame.origin)
	u.data["turn_error"] = predicted.distance_to(seat._frame.origin)
	u.check(u.data["turn_distance"] > 0.19, "receiver travelled with the plate")
	u.check(predicted.distance_to(seat._frame.origin) < 0.002, "bone-local point follows turn")
	_face(right.aim_point())
	left._set_state(&"stagger")
	left.reset_enemy()
	left.set_physics_process(false)
	u.check(not seat.visible and seat.event == 0, "pool return")
	u.check(skin.material_overlay == null and other.material_overlay == previous, "clean twins")
	var next: RefCounted = hit_class.new()
	next.target = right
	next.attacker = player
	next.damage = 1.0
	next.region = &"head"
	next.is_weakpoint = true
	next.position = right.global_position + Vector3(0, 1.84, 0.25)
	_rack._strike(next)
	var exposed: Node3D = _find(next)
	u.check(exposed != null and not exposed.metal, "weak point uses exposed response")
	u.check(skin.material_overlay == null, "recycled actor stays clean")
	_rack._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	u.check(not _rack.is_processing() and other.material_overlay == previous, "focus loss")
	_rack.mask_only = false
	left.queue_free()
	right.queue_free()
	await u.frames(10)


func _project_pair(contact: Vector3, separation: Vector3, seat: Node3D, peak: Vector4) -> void:
	# The expanded canvas and a Low render target both differ from PNG pixels.
	# Measure where the event landed, independently of the overlay placement.
	var lens: Camera3D = root.get_camera_3d()
	var frame: Vector2 = Vector2(root.size)
	var canvas: Vector2 = root.get_visible_rect().size
	var scale: Vector2 = frame / canvas
	var pulse: Vector4 = seat.temper.get_shader_parameter(&"pulse")
	var left: Vector2 = lens.unproject_position(contact) * scale
	var right: Vector2 = lens.unproject_position(contact + separation) * scale
	var placed: Vector2 = lens.unproject_position(seat._frame.origin) * scale
	var edge: Vector3 = contact + lens.global_basis.x * pulse.y
	var radius: float = left.distance_to(lens.unproject_position(edge) * scale)
	var margin: Rect2 = Rect2(Vector2.ZERO, frame).grow(-radius)
	u.check(margin.has_point(left) and margin.has_point(right), "both contacts in frame")
	u.check(left.distance_to(placed) < 0.25, "contact attached in display pixels")
	u.check(radius > 0.0 and left.distance_to(right) > 2.0 * radius, "separate contacts")
	u.data["projection"] = {
		"left": [left.x, left.y],
		"right": [right.x, right.y],
		"attached": [placed.x, placed.y],
		"frame": [int(frame.x), int(frame.y)],
		"canvas": [canvas.x, canvas.y],
		"radius": radius,
		"peak": peak.z,
		"draw_weight": pulse.z,
		"flash": game.settings.flash_strength,
		"quiet": OS.get_cmdline_user_args().has("quiet"),
		"mask": _rack.mask_only,
		"tier": String(game.graphics.tier),
		"step": root.get_process_delta_time(),
	}


func _find(hit: RefCounted) -> Node3D:
	for seat: Node3D in _rack._pool:
		if seat.event == hit.get_instance_id():
			return seat
	return null


func _armour() -> void:
	await super._armour()
	_marks_before = _rack.placements
	_accents_before = _rack.accents


func _record_plate(info: RefCounted) -> void:
	super._record_plate(info)
	if info.target == _heavy and info.attacker == player:
		var seat: Node3D = _find(info)
		u.check(seat != null, "live shot accepted")
		if seat != null:
			u.check(seat.stamp == info.position, "same sound and shader anchor")
			u.check(seat.metal == (Surface.for_hit(info) == &"metal"), "same surface")


func _new_swing(id: StringName) -> void:
	super._new_swing(id)
	u.check(_marks_before == _rack.placements, "no premature hit at windup")


func _report(info: RefCounted) -> void:
	super._report(info)
	var seat: Node3D = _find(info)
	u.check(seat != null, "contact marked at resolution")
	if seat != null:
		u.check(seat.stamp == info.position, "sweep position")
		_proof.append(
				{ "target": seat.actor_id, "at": seat.stamp, "frame": Engine.get_physics_frames() }
		)
	if _proof.size() == 6:
		u.screenshot("sweep_six")
		if DisplayServer.get_name() != "headless":
			_watch_contact()


func _watch_contact() -> void:
	for n: int in 10:
		var used: int = 0
		var fresh: float = 0.0
		for seat: Node3D in _rack._pool:
			if seat.event != 0:
				fresh = seat.age
				used += 1
		_clock.append(
				{
					"used": used,
					"t": fresh,
					"floor": _rack._floor.visible,
					"winner": _rack._winner,
					"active": _rack.is_physics_processing(),
					"step": _rack.get_process_delta_time(),
					"scale": Engine.time_scale,
					"n": Engine.get_process_frames(),
					"tick": Engine.get_physics_frames(),
				}
		)
		await RenderingServer.frame_post_draw

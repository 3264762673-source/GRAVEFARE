extends "res://tests/seven/day_wake.gd"
## Four fresh clients show the same moment with and without the actors and
## the plume. The real contact batch, HUD, lights and cadence stay active.

const REGION := Rect2i(126, 56, 592, 238)
var _plate_mode: String
var _no_plume: bool
var _no_actors: bool
var _pending_frame: Dictionary = {}
var _slices: Array[Dictionary] = []


func _build_pair() -> void:
	super()
	_plate_mode = _arg("plate", "live")
	_no_plume = _plate_mode in ["empty", "dry"]
	_no_actors = _plate_mode in ["empty", "fog"]
	u.check(not _timed and not _stock, "fixed rate and normal hand reaction")
	u.check(_plate_mode in ["empty", "dry", "fog", "live"], "known exposure")
	u.data["plate"] = _plate_mode
	u.data["region"] = [REGION.position.x, REGION.position.y, REGION.size.x, REGION.size.y]
	RenderingServer.frame_post_draw.connect(_store_plate)


func _follow(tag: String, first: bool) -> void:
	var start: int = _slices.size()
	await super(tag, first)
	u.check(
			_slices.size() - start >= 5 and _pending_frame.is_empty(),
			tag + " through one third second"
	)
	if not first:
		RenderingServer.frame_post_draw.disconnect(_store_plate)
		u.data["slices"] = _slices


func _advance_pair() -> void:
	super()
	if not _taking or not _slot.has_pulse():
		return
	var ink: Vector4 = _slot.cloud.get_shader_parameter(&"burst")
	if ink.x > 0.334:
		return
	var left: Vector3 = _pair[0].global_position
	var right: Vector3 = _pair[1].global_position
	var name_key: String = "pair_%d_%02d" % [_receipts, _presented]
	_pending_frame = {
		"name": name_key,
		"order": _receipts,
		"frame": _presented,
		"age": ink.x,
		"angle": ink.z,
		"lamp": _slot._pulse.light_energy,
		"halo": _slot._halo,
		"patches": _slot._contact.multimesh.visible_instance_count,
		"camera": str(player.camera.global_transform),
		"brace": _hands._fracture_age,
		"left": _box(left),
		"right": _box(right),
		"toe": _xy_pixel(_signal_at - Vector3.UP * _slot._drop),
		"stone": _xy_pixel(_slot._room.foot + Vector3.UP * 0.3),
		"clip_time": _motion[0].current_animation_position,
		"joints": [str(_rigs[0].get_bone_global_pose(1)), str(_rigs[1].get_bone_global_pose(1))],
	}
	# Hide only for this draw, after the contact and animation updates.
	# Restore both actors before the next physics or presentation tick.
	if _no_plume:
		_slot._sheet.hide()
	if _no_actors:
		for actor: Node3D in _pair:
			actor.hide()


func _xy_pixel(point: Vector3) -> Array[float]:
	var xy: Vector2 = _project(point)
	return [xy.x, xy.y]


func _box(at: Vector3) -> Array[int]:
	var area: Rect2i = _area(at, 1.89, 0.6)
	return [
		area.position.x,
		area.position.y,
		area.end.x,
		area.end.y,
		roundi(_project(at + Vector3.UP * 0.85).y),
	]


func _store_plate() -> void:
	if _pending_frame.is_empty():
		return
	var image: Image = root.get_texture().get_image().get_region(REGION)
	if _no_actors:
		for actor: Node3D in _pair:
			actor.show()
	if _no_plume:
		_slot._sheet.show()
	var path: String = u.out_dir.path_join(_pending_frame.name + ".png")
	u.check(image.save_png(path) == OK, _pending_frame.name)
	_slices.append(_pending_frame)
	_pending_frame = {}

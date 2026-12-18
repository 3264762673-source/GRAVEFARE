extends "res://tests/seven/day_cross.gd"
## Compare one real Foundry scan from the same six views with the original
## and extended wall return. All image samples belong to a paused study.

var _anchor: Vector3
var _lens: Camera3D
var _angles: Dictionary = {}
var _series: Dictionary = {}


func _run() -> void:
	_cross_marker = "DAY_PIER_RESULT"
	if _arg("chapter", "") != "2":
		push_error("Use chapter=2 for the Foundry pillar study.")
		quit(2)
		return
	await super._run()


func _ray(eye: Vector3, point: Vector3) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, point, 1)
	return space.intersect_ray(ray)


func _scan(at: Vector3, targets: Array[Node3D]) -> void:
	super(at, targets)
	_anchor = at
	_lens = player.camera
	var sight: Dictionary = _ray(_lens.global_position, at)
	u.check(sight.is_empty(), "eye ray reaches lamp")
	_angles["play"] = _lens.global_position
	_angles["bare"] = _lens.global_position
	_angles["aim"] = _lens.global_position
	for key: String in ["front", "pillar", "side"]:
		var i: int = { "front": 7, "pillar": 18, "side": 12 }[key]
		var a: float = TAU * float(i) / 24.0
		var p: Vector3 = at + Vector3(cos(a), 0.0, sin(a)) * 6.5
		var ground: Dictionary = _ray(p + Vector3.UP * 7, p - Vector3.UP)
		u.check(not ground.is_empty() and ground.normal.y > 0.9, "floor " + key)
		if ground.is_empty():
			continue
		var eye: Vector3 = ground.position + Vector3.UP * 1.65
		_angles[key] = eye
		for height: float in [0.0, 0.25, 0.9, 1.5]:
			var hit: Dictionary = _ray(eye, at + Vector3.UP * height)
			if key == "pillar":
				u.check(
						not hit.is_empty() and "Pillar_26_34" in str(hit.collider.get_path()),
						"pillar covers source"
				)
			else:
				u.check(hit.is_empty(), "clear " + key)


func _xy(p: Vector3) -> Vector2:
	return _lens.unproject_position(p) * Vector2(root.size) / root.get_visible_rect().size


func _grab_frame(label: String) -> void:
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	var path: String = u.out_dir.path_join(label + ".png")
	u.check(frame.get_size() == Vector2i(844, 390) and frame.save_png(path) == OK, label)


func _inspect_contact() -> void:
	if not is_instance_valid(_signal) or not _signal._wall or _signal._patches == 0:
		u.check(false, "missing pulse slot")
		return
	var hero: Transform3D = _lens.global_transform
	var show_weapon: bool = player.view_model.visible
	var hud_visible: bool = game.gameplay_hud_visible()
	var prev: Vector4 = _signal.cloud.get_shader_parameter(&"burst")
	var halo: float = _signal._halo
	var stamp: float = mission.stats.time
	var saved: float = _signal._age
	u.check(_angles.size() == 6, "all six viewing positions")
	u.check(
			_signal._room.supports_rise(_signal._room.foot + Vector3.UP * 0.31, 1.34, 1.34),
			"full pier"
	)
	u.check(
			not _signal._room.supports_rise(_signal._room.foot + Vector3.UP * 0.31, 2.4, 1.34),
			"no wrap round a corner"
	)
	u.check(
			not _signal._room.supports_rise(_signal._room.foot + Vector3.UP * 15.0, 1.34, 1.34),
			"no projection over the top"
	)
	var poses: Array[float] = [0.018, 0.035, 0.08, 0.14, 0.224, 0.45, 0.6, 1.48]
	paused = true
	u.data["paused_only"] = true
	u.data["viewport_size"] = str(root.get_visible_rect().size)
	u.data["turn"] = _signal._turn
	u.data["layer"] = _signal._halo
	u.data["radius"] = _signal._pulse.omni_range
	u.data["wall"] = str(_signal._room.foot)
	u.data["drop"] = _signal._drop
	var batch: MultiMesh = _signal._contact.multimesh
	var wi: int = _signal._patches - 1
	var original: Transform3D = batch.get_instance_transform(wi)
	var ink: Color = batch.get_instance_custom_data(wi)
	# Remove only the extra wall height for the paired control. Keep the
	# same emitted jet, material, lighting, random turn and damage receipt.
	var plain: Color = ink
	plain.a = 0.0
	u.data["rise"] = ink.a
	u.check(_signal._wall and ink.g > 0.99, "qualified wall")
	u.check(is_equal_approx(ink.a, 0.0 if _quiet else 1.0), "supported rise")
	for key: String in _angles:
		# Preserve the actual camera for play and bare. Aim looks down from
		# the same eye. The three scene views are an equal distance away.
		var render_hud: bool = key in ["play", "aim"]
		player.view_model.visible = show_weapon and render_hud
		game._set_gameplay_hud_visible(hud_visible and render_hud)
		if key in ["play", "bare"]:
			_lens.global_transform = hero
		else:
			_lens.look_at_from_position(_angles[key], _anchor + Vector3.UP * 0.45, Vector3.UP)
		_lens.reset_physics_interpolation()
		var xy: Vector2 = _xy(_anchor)
		var cap: Vector2 = _xy(_anchor + Vector3.UP * 0.5)
		var foot: Vector2 = _xy(_signal._room.foot + Vector3.UP * 0.31)
		(
				_series[key]
		) = {
			"eye": str(_lens.global_position),
			"xy": [xy.x, xy.y],
			"cap": [cap.x, cap.y],
			"wall": [foot.x, foot.y],
		}
		_signal.hide()
		await RenderingServer.frame_post_draw
		await _grab_frame(key + "_off")
		_signal.show()
		if halo < 1.0:
			_signal.shade_halo(_lens, halo)
		for age: float in poses:
			_signal._draw_at(age)
			await _grab_frame("%s_%04d" % [key, roundi(age * 1000.0)])
			batch.set_instance_custom_data(wi, plain)
			await _grab_frame("%s_prior_%04d" % [key, roundi(age * 1000.0)])
			batch.set_instance_custom_data(wi, ink)
		_signal.hide()
		await _grab_frame(key + "_off2")
		u.check(_lens.current and is_equal_approx(_signal._age, saved), "camera and clock")
	u.data["views"] = _series
	u.check(batch.get_instance_transform(wi) == original, "receiver transform untouched")
	u.check(
			_signal._contact.extra_cull_margin >= _signal.reflection_rise,
			"rise fits culling margin"
	)
	u.check(not _invalid and _signal.has_pulse(), "the same slot survived every pair")
	_lens.global_transform = hero
	_lens.reset_physics_interpolation()
	player.view_model.visible = show_weapon
	game._set_gameplay_hud_visible(hud_visible)
	_signal.show()
	if halo < 1.0:
		_signal.shade_halo(_lens, halo)
	_signal._draw_at(prev.x)
	u.check(is_equal_approx(stamp, mission.stats.time), "frozen combat")
	paused = false

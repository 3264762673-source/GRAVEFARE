extends "res://tests/induction/field_motion_sample.gd"
## Compare each heavy creature with and without its new surfaces at identical
## clip times. Run rendered with MOTION_FPS equal to --fixed-fps (24,30,60).

const RESULT := "FIELD_DEEP_RESULT"

var _parts: Array[MeshInstance3D]
var _peer: Node3D
var _record: Dictionary
var _largest_lag: float
var _sampled: Array[StringName]


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/deep/proof")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	if DisplayServer.get_name() == "headless":
		_u.check(false, "requires a rendered viewport")
		_u.finish(RESULT)
		return
	var player_script: Script = load("res://game/player/fps_player.gd") as Script
	_player = (load("res://game/player/Player.tscn") as PackedScene).instantiate()
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_player.hide()
	root.add_child(_player)
	_u.check(_player.get_script() == player_script, "real player target")
	var stage: Node3D = (
			load("res://tests/induction/field_visual.tscn") as PackedScene
	).instantiate()
	stage.position = Vector3.ZERO
	root.add_child(stage)
	stage.get_node("PortraitLights").show()
	_lens = stage.get_node("Camera")
	_lens.make_current()
	var fps: int = OS.get_environment("MOTION_FPS").to_int()
	_dt = 1.0 / float(fps if fps > 0 else 60)
	_u.data["step"] = _dt
	for kind: int in [2, 3]:
		_kind = kind
		await _place()
		_prepare()
		await _tick(0.21, 6)
		await _compare("idle")
		await _compare("range", true)
		var held: Vector4 = _read_wake()
		paused = true
		_actor._state_time = 0.76
		_skin.advance(_dt)
		await process_frame
		_check(held.is_equal_approx(_read_wake()), "pause holds tips")
		paused = false
		await _stride()
		await _reaction()
		await _attack()
		_check(_sampled.size() == (2 if _kind == 2 else 4), "all gesture comparisons")
		_check(_largest_lag > 0.025, "secondary movement")
		_actor._set_state(&"dead")
		await _tick(0.0)
		_check(
				_read_wake().is_zero_approx() and _hinge().is_zero_approx(),
				"no movement after death"
		)
		_check(_actor.health == _actor.data.max_health, "no health updates")
		_check(_actor.position.is_zero_approx(), "no root movement")
		_record["peak_lag"] = _largest_lag
		_record["subposes"] = _sampled.duplicate()
		_u.data[TYPES[_kind]] = _record
		_peer.free()
		_actor.queue_free()
		await process_frame
	_player.queue_free()
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish(RESULT)


func _prepare() -> void:
	_parts.clear()
	_sampled.clear()
	_largest_lag = 0.0
	_record = {}
	_peer = (load(_actor.scene_file_path) as PackedScene).instantiate()
	var triangles: int = 0
	for part: Node in _motion.shell.get_children():
		if part is not MeshInstance3D:
			continue
		_parts.append(part)
		var peer_part: MeshInstance3D = _peer.get_node(_actor.get_path_to(part))
		var paint: ShaderMaterial = part.material_override
		_check(
				part.mesh == peer_part.mesh and part.mesh.get_surface_count() == 1,
				"one shared mesh"
		)
		_check(
				paint != peer_part.material_override and paint.resource_local_to_scene,
				"isolated paint"
		)
		_check(part.is_in_group(&"no_hit_flash") and paint.next_pass == null, "no overlay")
		_check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow draw")
		var array: Array = part.mesh.surface_get_arrays(0)
		var indices: PackedInt32Array = array[Mesh.ARRAY_INDEX]
		triangles += indices.size() / 3
	_check(_parts.size() == (2 if _kind == 2 else 1), "surface budget")
	_check(triangles > 0 and triangles <= (2950 if _kind == 2 else 2200), "triangle budget")
	_record["triangles"] = triangles


func _read_wake() -> Vector4:
	return _parts.front().material_override.get_shader_parameter(&"wake") as Vector4


func _stride() -> void:
	_actor._set_state(&"chase")
	_actor.velocity = _actor.global_basis * Vector3(2.0, 0, -2.0)
	var speed: float = absf(_clip.get_playing_speed())
	_check(speed > 0.0, "chase clip advances")
	var cycle: float = minf(_clip.current_animation_length / maxf(0.01, speed), 2.0)
	var roll: Array[float]
	for frame in ceili(cycle / _dt) + 2:
		await _tick(0.45 + frame * _dt)
		roll.append(_read_wake().y)
	_check(roll.min() < -0.025 and roll.max() > 0.025, "alternating stride")
	_record["stride_swing"] = roll.max() - roll.min()
	_actor.velocity = Vector3.ZERO
	_actor._set_state(&"idle")
	await _tick(0.21, ceili(0.55 / _dt))
	_check(absf(_read_wake().y) < 0.01, "stride settles after stopping")


func _tick(t: float, count: int = 1) -> void:
	var held: Vector4 = _read_wake()
	var frozen: bool = _actor._freeze_left > 0.0
	await super._tick(t, count)
	var current: Vector4 = _read_wake()
	if frozen:
		_check(current.is_equal_approx(held), "hit-stop holds the tips")
	elif _lens.global_position.distance_to(_actor.global_position) > _motion.fade_distance:
		_check(current.is_zero_approx(), "far LOD drops only secondary motion")
	var displacement: float = Vector3(current.x, current.y, current.z).length()
	_largest_lag = maxf(_largest_lag, displacement)
	_check(current.is_finite() and displacement < 1.0, "bounded lag")
	var action: StringName = _motion.gesture_state()
	var marked: bool = _material.get_shader_parameter(&"finishable") == true
	for part: MeshInstance3D in _parts:
		var paint: ShaderMaterial = part.material_override
		var hinge: Vector4 = paint.get_shader_parameter(&"hinge")
		var cue: bool = paint.get_shader_parameter(&"finishable") == true
		_check(hinge == _hinge() and cue == marked, "no delayed cue")
	_ensure_peer_quiet()
	if (
			action in [&"tuck", &"drive", &"wind_across", &"flare", &"cradle", &"drop_guard"]
			and not _sampled.has(action)
	):
		_sampled.append(action)
		await RenderingServer.frame_post_draw
		_capture(action)
		if action != &"drive":
			await _compare(String(action))


func _ensure_peer_quiet() -> void:
	for part: MeshInstance3D in _parts:
		var other: MeshInstance3D = _peer.get_node(_actor.get_path_to(part))
		var paint: ShaderMaterial = other.material_override
		var hinge: Vector4 = paint.get_shader_parameter(&"hinge")
		_check(
				hinge.is_zero_approx() and not paint.get_shader_parameter(&"finishable"),
				"peer quiet"
		)


func _compare(tag: String, distant: bool = false) -> void:
	var pose: Transform3D = _lens.global_transform
	if distant:
		var aim: Vector3 = Vector3.UP * HEIGHTS[_kind] * 0.54
		_lens.position = aim + Vector3(0.37, 0.12, 0.93) * HEIGHTS[_kind] * 8.0
		_lens.look_at(aim)
	var calls: Array[int]
	var frames: Array[Image]
	for active: bool in [false, true]:
		for part: MeshInstance3D in _parts:
			part.visible = active
		for i in 3:
			await RenderingServer.frame_post_draw
		calls.append(
				root.get_render_info(
						Viewport.RENDER_INFO_TYPE_VISIBLE,
						Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
				)
		)
		var name: String = tag + ("_after" if active else "_before")
		frames.append(_still(name))
	if not tag in ["idle", "range"]:
		var model: Node3D = _actor.get_node("Model")
		model.hide()
		await RenderingServer.frame_post_draw
		var warning: Image = _still(tag + "_warning")
		model.show()
		_measure_contrast(tag, frames[0], frames[1], warning)
		await RenderingServer.frame_post_draw
	else:
		_measure_contrast(tag, frames[0], frames[1])
	var change: int = calls[1] - calls[0]
	_check(change == _parts.size(), "%s measured draw increase %d" % [tag, change])
	_record[tag + "_draw_delta"] = change
	_lens.global_transform = pose


func _still(tag: String) -> Image:
	var image: Image = root.get_texture().get_image()
	var path: String = _u.out_dir.path_join("%s_%s.png" % [TYPES[_kind], tag])
	_check(image != null and not image.is_empty() and image.save_png(path) == OK, tag + " frame")
	return image


func _different(a: Color, b: Color) -> bool:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b)) > 0.032


func _measure_contrast(tag: String, before: Image, after: Image, cue: Image = null) -> void:
	# Compare unprocessed rendered pixels. The rig's backdrop is flat grey.
	# Isolate the ring above the floor, which otherwise dominates the result.
	var background: Color = before.get_pixel(0, 0)
	var old: int = 0
	var count: int = 0
	var width: int = before.get_width()
	var height: int = before.get_height()
	if cue != null:
		height = roundi(height * 0.71)
	for y in height:
		for x in width:
			if cue == null:
				if _different(before.get_pixel(x, y), background):
					old += 1
				elif _different(after.get_pixel(x, y), background):
					count += 1
			else:
				var signal_color: Color = cue.get_pixel(x, y)
				if not _different(signal_color, background):
					continue
				# Ignore pixels already occluded by the inherited body.
				if not _different(before.get_pixel(x, y), signal_color):
					old += 1
					if not _different(after.get_pixel(x, y), signal_color):
						count += 1
	var ratio: float = count / float(maxi(1, old))
	if cue == null:
		_check(old > 0 and ratio > 0.055 and ratio < 0.48, "%s distinct contour" % tag)
		_record[tag + "_new_outline_pixels"] = count
		_record[tag + "_base_pixels"] = old
	else:
		_check(old > 0 and ratio >= 0.80, "%s warning retained %.2f" % [tag, ratio])
		_record[tag + "_visible_cue"] = ratio

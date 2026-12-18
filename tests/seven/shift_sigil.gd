extends "res://tests/induction/field_phone.gd"
## Isolate the inherited world stamp from the real field HUD. No fake
## buttons or subject transforms inside the sampled pairs. Rendered only.

const TEST_LAYER: int = 1 << 18
const POSES := {&"throw": Vector2(-0.65, -0.65), &"dodge": Vector2(-0.75, 0.36)}
const WALL := "res://game/v2/reliquary/modules/V2RWallBrick.tscn"

var _lens: Camera3D
var _view: Vector2
var _canvas: int
var _circles: Array[Button] = []
var _pictures: bool


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run with a display. The seal check requires actual engine draws.")
		quit(2)
		return
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	game.settings.can_save = false
	_pictures = OS.get_cmdline_user_args().has("images")
	var quiet: bool = OS.get_cmdline_user_args().has("quiet")
	game.settings.set_value(&"camera_strength", 0.0 if quiet else 1.0)
	game.settings.set_value(&"flash_strength", 0.0 if quiet else 1.0)
	game.settings.set_value(&"impact_detail", not quiet)
	game.graphics.apply(StringName(_arg("tier", "high")))
	if OS.get_cmdline_user_args().has("asymmetric"):
		pad.safe_insets_override = Vector4(104, 12, 68, 24)
		pad.refresh_layout()
	await u.frames(5)
	_view = root.get_visible_rect().size
	_canvas = root.canvas_cull_mask
	_lens = player.camera
	var mask: int = _lens.cull_mask
	var air: Environment = _lens.environment
	var clear := Environment.new()
	clear.background_mode = Environment.BG_COLOR
	clear.background_color = Color("101721")
	_lens.environment = clear
	_lens.cull_mask = TEST_LAYER
	player.set_physics_process(false)
	_lens.set_process(false)
	# An empty test bay above the level keeps unrelated world surfaces out
	# of the ray. Both subjects still belong to the actual encounter root.
	player.global_position += Vector3.UP * 60.0
	_face(player.eye_position() + Vector3.FORWARD)
	await u.frames(4)
	for action: StringName in pad.SLOTS:
		var button: Button = pad.button(action)
		if button.is_visible_in_tree():
			_circles.append(button)
	_circles.append(pad.pause_button())
	u.data["quiet"] = quiet
	u.data["tier"] = game.graphics.tier
	u.data["insets"] = str(pad.safe_insets_override)
	u.data["logical_view"] = str(_view)
	u.data["scale"] = root.scaling_3d_scale
	var pose: Transform3D = _lens.get_camera_transform()
	var subject: Node3D = _offer(4.0)
	var marker: MeshInstance3D = subject.get_node("TelegraphGlow/Marker")
	for action: StringName in POSES:
		var control: Button = pad.button(action)
		var rect: Rect2 = control.get_global_rect()
		var raw: Vector2 = rect.get_center() + POSES[action] * control.circle_radius()
		u.check(control.is_visible_in_tree(), String(action) + " active")
		_position(subject, marker, raw, 4.0)
		# The same crown with no touch pad is the old world position.
		# Count how many pixels would fall in the original button discs.
		pad.hide()
		var plain: Dictionary = await _pair(marker, raw, 0, String(action) + "_plain")
		u.data[String(action) + "_plain"] = plain
		u.check(_shift(marker).is_zero_approx() and plain.overlap > 0, String(action) + " reproduces")
		pad.show()
		await _compare(marker, raw, String(action))
		u.check(control.get_global_rect() == rect, String(action) + " unmoved")
		u.check(
				player.weapons.fire_execution_target() == null
				and pad.button(&"fire")._field_status != &"execute",
				String(action) + " peripheral only"
		)
	await _cover(marker)
	var other: Node3D = _offer(1.9)
	var second: MeshInstance3D = other.get_node("TelegraphGlow/Marker")
	await u.frames(4)
	var mid: Vector2 = _lens.unproject_position(second.global_position)
	await _compare(second, mid, "clear")
	u.check(
			second.mesh == marker.mesh and marker.visible and _shift(marker).length() > 0.0,
			"both share the quad, only the peripheral cue moves"
	)
	u.check(
			player.weapons.fire_execution_target() == other and pad.button(&"fire")._field_status == &"execute",
			"Fire belongs to the centred offer"
	)
	other._update_defence_timers(30.0)
	await _under_title(subject, marker)
	_position(subject, marker, _view * Vector2(1.20, 0.50), 4.0)
	await u.frames(4)
	var hidden: Dictionary = await _pair(marker, Vector2.INF, 0, "outside")
	u.check(hidden.pixels == 0 and _shift(marker).is_zero_approx(), "outside stays outside")
	subject._update_defence_timers(30.0)
	await u.frames(4)
	u.check(not second.visible and not marker.visible, "inherited windows close")
	u.check(not level.get_node("FieldWarning").is_processing(), "idle pool sleeps")
	u.check(_lens.get_camera_transform().is_equal_approx(pose), "unchanged lens")
	u.check(_canvas == root.canvas_cull_mask, "restored canvas")
	_lens.cull_mask = mask
	_lens.environment = air
	_lens.set_process(true)
	player.set_physics_process(true)
	game.open_main_menu()
	await u.frames(4)
	u.finish("SHIFT_SIGIL_RESULT")


func _offer(depth: float) -> Node3D:
	var at: Vector3 = player.global_position + Vector3.FORWARD * depth
	var actor: Node3D = mission._spawn_enemy(at, &"xeno", &"test", false)
	actor.set_physics_process(false)
	actor.open_finisher_window(20.0)
	var marker: MeshInstance3D = actor.get_node("TelegraphGlow/Marker")
	marker.layers = TEST_LAYER
	u.check(marker.visible and actor.is_executable(), "real finisher window")
	return actor


func _position(actor: Node3D, marker: MeshInstance3D, point: Vector2, depth: float) -> void:
	actor.global_position += _lens.project_position(point, depth) - marker.global_position
	actor.reset_physics_interpolation()


func _shift(marker: MeshInstance3D) -> Vector2:
	var value: Variant = marker.get_instance_shader_parameter(&"seal_shift")
	return value if value is Vector2 else Vector2.ZERO


func _compare(marker: MeshInstance3D, raw: Vector2, tag: String) -> void:
	await RenderingServer.frame_post_draw
	var projected: Vector2 = _lens.unproject_position(marker.global_position)
	u.check(projected.distance_to(raw) < 0.5, tag + " raw anchor")
	var shift: Vector2 = _shift(marker)
	u.check(pad.is_visible_in_tree() and marker.is_visible_in_tree(), tag + " both layers active")
	var bare: Dictionary = await _pair(marker, raw, 0, tag + "_world")
	var live: Dictionary = await _pair(marker, raw, _canvas, tag + "_hud")
	var retained: float = float(live.pixels) / maxi(1, bare.pixels)
	u.data[tag] = {
		"raw": str(raw), "shift": str(shift), "world": bare, "hud": live, "retained": retained,
	}
	u.check(bare.pixels >= 12 and bare.span > 0.045 and bare.span < 0.119, tag + " real width")
	u.check(retained >= 0.90 and live.left > 0 and live.right > 0, tag + " both wings retained")
	u.check(live.overlap == 0 and bare.overlap == 0, tag + " no ink in any circle")
	u.check(shift.length() <= 0.1001 and bare.move <= 0.106, tag + " stays near crown")
	u.check(shift.is_zero_approx() == (tag == "clear"), tag + " only a covered seal moves")
	u.check(_shift(marker) == shift and marker.layers == TEST_LAYER, tag + " stable masks")


func _cover(marker: MeshInstance3D) -> void:
	var raw: Vector2 = _lens.unproject_position(marker.global_position)
	var wall: Node3D = (load(WALL) as PackedScene).instantiate()
	level.add_child(wall)
	var mesh: MeshInstance3D = wall.get_node("Mesh")
	mesh.layers = TEST_LAYER
	wall.global_basis = _lens.global_basis
	wall.global_position = _lens.project_position(raw, 2.0) - wall.global_basis * mesh.position
	await u.frames(4)
	var blocked: Dictionary = await _pair(marker, raw, 0, "wall")
	u.check(_shift(marker).is_zero_approx() and blocked.pixels == 0, "opaque wall covers crown")
	# The same opaque geometry without the physics body still has to win
	# the depth test, even when the placement solver can see through it.
	wall.get_node("Collision").collision_layer = 0
	await u.frames(4)
	var depth: Dictionary = await _pair(marker, raw, 0, "depth")
	u.check(not _shift(marker).is_zero_approx() and depth.pixels == 0, "shifted ink respects depth")
	wall.queue_free()
	await u.frames(3)


func _under_title(actor: Node3D, marker: MeshInstance3D) -> void:
	var title: Control = game.v2_hud.get_node("ObjectiveZone")
	var band: Rect2 = title.get_global_rect()
	var raw := Vector2(band.get_center().x, band.end.y - 0.04 * _view.y)
	_position(actor, marker, raw, 1.82)
	game.v2_hud.set_process(false)
	title.hide()
	await u.frames(3)
	var before: Dictionary = await _pair(marker, raw, 0, "title_plain")
	u.check(_shift(marker).is_zero_approx() and before.top < band.end.y, "wrap used to clip the wings")
	title.show()
	game.v2_hud.set_process(true)
	await u.frames(3)
	var after: Dictionary = await _pair(marker, raw, _canvas, "title_hud")
	var shift: Vector2 = _shift(marker)
	u.check(shift.y > 0.0 and is_zero_approx(shift.x) and after.move <= 0.106, "slide straight down")
	u.check(after.top >= band.end.y and after.pixels > 12 and after.overlap == 0, "both wings below heading")
	u.check(after.left > 0 and after.right > 0 and title.get_global_rect() == band, "heading unmoved")
	u.data["title"] = {"bottom": band.end.y, "before": before, "after": after, "shift": str(shift)}


func _pair(marker: MeshInstance3D, raw: Vector2, canvas: int, tag: String) -> Dictionary:
	var mask: int = marker.layers
	root.canvas_cull_mask = canvas
	marker.layers = 0
	await RenderingServer.frame_post_draw
	var before: Image = root.get_texture().get_image()
	marker.layers = mask
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	root.canvas_cull_mask = _canvas
	var scale: Vector2 = Vector2(frame.get_size()) / _view
	var area := Rect2i(Vector2i.ZERO, frame.get_size())
	if raw.is_finite():
		var radius: int = ceili(frame.get_height() * 0.16)
		area = area.intersection(Rect2i(Vector2i(raw * scale), Vector2i.ONE).grow(radius))
	if _pictures:
		for key: String in ["on", "off"]:
			var picture: Image = frame if key == "on" else before
			var path: String = u.out_dir.path_join(tag + "_" + key + ".png")
			u.check(picture.get_region(area).save_png(path) == OK, tag + " " + key)
	var points: Array[Vector2i] = []
	var bounds: Rect2i
	var overlap: int = 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var color: Color = frame.get_pixel(x, y)
			if color.r <= 0.64 or color.g <= 0.33 or color.r - before.get_pixel(x, y).r <= 0.24:
				continue
			var pixel := Vector2i(x, y)
			bounds = Rect2i(pixel, Vector2i.ONE) if points.is_empty() else bounds.expand(pixel)
			points.append(pixel)
			var logical: Vector2 = (Vector2(pixel) + Vector2.ONE * 0.5) / scale
			for control: Button in _circles:
				if logical.distance_to(control.get_global_rect().get_center()) < control.circle_radius():
					overlap += 1
					break
	var left: int = 0
	var right: int = 0
	for point: Vector2i in points:
		var dx: float = point.x - bounds.get_center().x
		if absf(dx) >= bounds.size.x * 0.32:
			if dx < 0:
				left += 1
			else:
				right += 1
	var center: Vector2 = Vector2(bounds.get_center()) / scale
	return {
		"pixels": points.size(), "bounds": str(bounds), "overlap": overlap,
		"top": bounds.position.y / scale.y,
		"left": left, "right": right, "span": float(bounds.size.x) / frame.get_height(),
		"move": center.distance_to(raw) / _view.y if raw.is_finite() else 0.0,
	}

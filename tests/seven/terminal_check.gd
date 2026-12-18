extends RefCounted
## Shared assertions for the two production scenes. No runtime mount fallback.

enum State {
	STANDBY,
	AVAILABLE,
	STARTED,
}

const Jig = preload("res://tests/seven/terminal_cast.gd")


static func configure(game: Node, u: Object, tier: StringName) -> void:
	game.graphics.apply(tier)
	game.settings.vibration = false
	game.settings.flash_strength = 0.0
	game.feedback.camera_strength = 0.0
	AudioServer.set_bus_mute(0, true)
	var post: Node = game._v2_post_fx
	if post != null and post._env != null:
		post._env.glow_enabled = false
		u.check(not post._env.glow_enabled, "glow off")
	u.check(not game.settings.vibration and AudioServer.is_bus_mute(0), "silent study")
	u.check(game.settings.flash_strength == 0.0, "flashes off")
	u.check(game.get_node("EffectsDirector").quality_level == tier, "effects tier " + tier)
	u.data["tier"] = tier
	u.data["vibration"] = game.settings.vibration
	u.data["flash"] = game.settings.flash_strength
	u.data["mute"] = AudioServer.is_bus_mute(0)
	u.data["glow"] = post != null and post._env != null and post._env.glow_enabled
	u.data["scale"] = game.get_viewport().scaling_3d_scale
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()


static func acquire(machine: Node3D, u: Object) -> MeshInstance3D:
	var reader: MeshInstance3D = machine.get_node_or_null("PressureReader")
	u.check(reader != null, "reader on %s" % machine.name)
	if reader == null:
		u.finish("TERMINAL_MOUNT_FAILED")
		return null
	u.check(reader.get_node(reader.mission_path).name == &"Mission", "bound to live mission")
	u.check(reader.visible, "reader enabled")
	for path: NodePath in reader.replaced_parts:
		var original: Node3D = reader.get_node_or_null(path)
		u.check(original != null and not original.visible, "replaced %s" % path)
	return reader


static func state(reader: MeshInstance3D, expected: State, u: Object, label: String) -> void:
	var face: ShaderMaterial = reader.material_override
	var machine: Node = reader.get_parent()
	var indicator: int = face.get_shader_parameter(&"indicator")
	var reading: float = face.get_shader_parameter(&"progress")
	u.check(indicator == expected, "%s state %d, expected %d" % [label, indicator, expected])
	u.check(is_equal_approx(reading, machine.progress), label + " raw progress follows machine")
	u.check(face.get_shader_parameter(&"alloy_preview") == 0, label + " no debug view")
	if expected != State.AVAILABLE:
		u.check(is_zero_approx(face.get_shader_parameter(&"convergence")), label + " stable")
	u.data[label] = { "state": indicator, "progress": reading }


static func clean_photo(game: Node, u: Object, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var hidden: Dictionary[CanvasItem, Color] = {}
	for layer: Node in [
		game.get_node("HudLayer"),
		game.get_node("TutorialLayer"),
		game.level.get_node("Orders/HudLayer"),
	]:
		for child: Node in layer.get_children():
			var item := child as CanvasItem
			if item != null and item.visible:
				hidden[item] = item.modulate
				item.modulate.a = 0.0
	await u.screenshot(label)
	for child: CanvasItem in hidden:
		if is_instance_valid(child):
			child.modulate = hidden[child]


static func verify_slot(reader: MeshInstance3D, u: Object, mode: int, q: float) -> void:
	var image: Image = reader.get_viewport().get_texture().get_image()
	var values: Array[float] = []
	for fraction: float in [0.05, q - 0.07, q + 0.07, 0.95]:
		var x: float = Jig.TRACK.x + (fraction * 2.0 - 1.0) * Jig.HALF_LENGTH
		values.append(_gray(reader, image, Vector3(x, Jig.TRACK.y, 0.099)))
	u.data["slot_%d" % mode] = values
	u.check(values.min() >= 0.0, "track stays on screen")
	if mode == 2:
		u.check(values.min() > 0.62, "both ends of slot clear the foreground")
	else:
		u.check(values[0] > 0.62 and values[1] > 0.62, "lit up to the live boundary")
		u.check(values[2] < 0.25 and values[3] < 0.25, "unfilled region stays dark")


static func verify_latch(reader: MeshInstance3D, u: Object, id: StringName) -> void:
	var image: Image = reader.get_viewport().get_texture().get_image()
	var cap: float = _gray(reader, image, Vector3(0.0, 0.383, 0.122))
	u.data["latch_" + id] = cap
	u.check(cap > 0.52, id + " mark visible from the wheel interaction view")


static func verify_shape(reader: MeshInstance3D, u: Object, expected: State) -> void:
	var image: Image = reader.get_viewport().get_texture().get_image()
	var mid: float = _gray(reader, image, Vector3(0.0, 0.067, 0.122))
	var top: float = _gray(reader, image, Vector3(0.0, 0.383, 0.122))
	var left: float = _gray(reader, image, Vector3(-0.55, 0.067, 0.122))
	var right: float = _gray(reader, image, Vector3(0.55, 0.067, 0.122))
	u.data["luminance_%d" % expected] = [mid, left, right, top]
	u.check(minf(minf(mid, top), minf(left, right)) >= 0.0, "all marks in the view")
	match expected:
		State.STANDBY:
			u.check(mid > maxf(top, maxf(left, right)) + 0.2, "single groove in game")
		State.AVAILABLE:
			u.check(minf(left, right) > maxf(top, mid) + 0.2, "both vanes in game")
		State.STARTED:
			u.check(top > maxf(mid, maxf(left, right)) + 0.2, "top latch in game")


static func _gray(reader: MeshInstance3D, image: Image, spot: Vector3) -> float:
	var view: Viewport = reader.get_viewport()
	var camera: Camera3D = view.get_camera_3d()
	var screen: Vector2 = camera.unproject_position(reader.to_global(spot))
	var point := Vector2i(screen * Vector2(image.get_size()) / view.get_visible_rect().size)
	if not Rect2i(Vector2i.ZERO, image.get_size()).grow(-1).has_point(point):
		return -1.0
	var sum: float = 0.0
	for y: int in range(point.y - 1, point.y + 2):
		for x: int in range(point.x - 1, point.x + 2):
			sum += image.get_pixel(x, y).get_luminance()
	return sum / 9.0

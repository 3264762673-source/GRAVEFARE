extends "res://tests/seven/field_castings.gd"
## Keep the exact player camera, projection phase and lamp energy across the
## inherited shape, new shape and local finish. The masks run after the pair.

const SOURCE: String = "res://tmp/seven/day24/relicBase/"
const EYES: Dictionary = {
	"left": [Vector3(26.20, 0, 42.5), Vector3(25.5, 0.27, 40.5)],
	"side": [Vector3(27.04, 0, 40.43), Vector3(25.5, 0.20, 40.5)],
	"right": [Vector3(33.1, 0, 41.55), Vector3(34.5, 0.23, 40.5)],
	"bridge": [Vector3(27.36, 0, 30.14), Vector3(26.0, 0.55, 29.0)],
	"hall": [Vector3(4.73, 0, 14.72), Vector3(3.5, 0.55, 13.5)],
}
const FOCUS: Dictionary = {
	"left": "Pickup_glock17",
	"side": "Pickup_glock17",
	"right": "Pickup_axe",
	"bridge": "HealthBridge",
	"hall": "HealthGallery",
}
var _mask: ShaderMaterial
var _black: StandardMaterial3D
var _names: Array[String] = []
var _counts: Dictionary = {}


func _run() -> void:
	for name: String in ["BeforeMeridian.mesh", "BeforeVotive.mesh", "BeforeEnamel.gdshader"]:
		if not FileAccess.file_exists(SOURCE + name):
			push_error("Prepare the local references from day_relic.md first.")
			quit(2)
			return
	if not OS.get_cmdline_user_args().has("images"):
		await process_frame
		var first: float = root.get_process_delta_time()
		var varied: bool = false
		for check in 12:
			await process_frame
			if root.get_process_delta_time() != first:
				varied = true
				break
		if not varied:
			push_error("Measure geometry with the live clock.")
			quit(2)
			return
	await _run_castings(EYES, "DAY_RELIC_RESULT")


func _bind() -> void:
	var former: Shader = load(SOURCE + "BeforeEnamel.gdshader")
	for group: String in ["Arsenal", "Supplies"]:
		var stem: String = "Meridian" if group == "Arsenal" else "Votive"
		var mount: String = "Pad/" if group == "Arsenal" else "Model/"
		var reference: Mesh = load(SOURCE + "Before" + stem + ".mesh")
		var old_count: int = reference.surface_get_array_index_len(0) / 3
		u.check(old_count == (1252 if stem == "Meridian" else 560), "original " + stem)
		for pickup: Area3D in level.get_node(group).get_children():
			var part: MeshInstance3D = pickup.get_node(mount + stem)
			var mesh: Mesh = part.mesh
			var coat: ShaderMaterial = part.material_override
			var source: ShaderMaterial = coat.duplicate()
			source.shader = former
			for key: StringName in [&"enamel", &"glint"]:
				source.set_shader_parameter(key, coat.get_shader_parameter(key))
			var faces: int = mesh.surface_get_array_index_len(0) / 3
			_counts[stem] = [old_count, faces]
			u.check(
					part.is_visible_in_tree() and mesh.get_surface_count() == 1,
					pickup.name + " mounted"
			)
			u.check(faces == (1636 if stem == "Meridian" else 720), pickup.name + " cast faces")
			u.check(
					coat.shader != former
					and bool(coat.get_shader_parameter(&"vessel")) == (stem == "Votive"),
					pickup.name + " correct glass"
			)
			u.check(mesh.get_aabb().is_equal_approx(reference.get_aabb()), pickup.name + " bounds")
			u.check(
					pickup.monitoring and not pickup.get_node("Shape").disabled,
					pickup.name + " live trigger"
			)
			u.check(
					part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
					pickup.name + " original shadow mode"
			)
			_parts.append(part)
			_before.append(reference)
			_after.append(mesh)
			_coats.append(coat)
			_inherited.append(source)
			_names.append(pickup.name)
	u.check(_names.size() == 15, "ten display bases and five vessels")
	var batcher := level.get_node("FieldQuality/DisplayBatches")
	var count: int = batcher.batches.size() + batcher.baked_displays
	u.check(count == (13 if game.graphics.tier == &"low" else 0), "original batching")
	u.data["batches"] = count
	u.data["counts"] = _counts
	_black = StandardMaterial3D.new()
	_black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_black.albedo_color = Color.BLACK
	_mask = ShaderMaterial.new()
	_mask.shader = Shader.new()
	_mask.shader.code = """shader_type spatial;
render_mode unshaded;
void fragment() {
	vec3 tone = UV.x < 0.45 ? vec3(1.,0.,0.) : vec3(0.,1.,0.);
	if (UV.x > 0.78) tone = vec3(step(0.90,UV.x),0.,1.);
	ALBEDO = tone;
}"""


func _place(style: int, focus: int) -> void:
	for i in _parts.size():
		# Isolate one asset for images. Time the complete bank in clock mode.
		if _pictures and i != focus:
			continue
		var item: MeshInstance3D = _parts[i]
		item.mesh = _before[i] if style == 0 else _after[i]
		item.material_override = _inherited[i] if style < 2 else _coats[i]
		if i == focus and style >= 3:
			item.material_override = _black if style == 3 else _mask


func _pair(label: String, position: Vector3, target: Vector3) -> void:
	await _teleport(position, target)
	await u.frames(12)
	paused = true
	var camera: Transform3D = _lens.global_transform
	var focus: int = _names.find(FOCUS[label])
	u.check(_lens.is_position_in_frustum(target), label + " framed")
	u.check(player.global_position.distance_to(position) < 0.13, label + " grounded")
	u.check(
			focus >= 0 and is_instance_valid(_parts[focus]) and _parts[focus].is_visible_in_tree(),
			label + " attached"
	)
	var readings: Array[Dictionary] = []
	if _pictures:
		var speed: float = Engine.time_scale
		Engine.time_scale = 0.0
		for style in 5:
			_place(style, focus)
			var suffix: String = ["_old", "_cut", "_new", "_dark", "_areas"][style]
			await _picture(label + suffix)
		_place(2, focus)
		await _picture(label + "_repeat")
		Engine.time_scale = speed
		if label in ["left", "hall", "bridge"]:
			# The scene stays paused. Only the shader clock advances at 60 Hz.
			for phase in 8:
				for tick in 10:
					await RenderingServer.frame_post_draw
				await _picture(label + "_phase_" + str(phase))
	else:
		for active: bool in [false, true, true, false]:
			_place(2 if active else 0, focus)
			readings.append(await _batch(active))
		for block: Dictionary in readings:
			var first: Dictionary = readings[1] if block.active else readings[0]
			u.check(
					block.wall_ms.median > 0
					and block.calls > 0
					and block.calls == first.calls
					and block.faces == first.faces,
					label + " matching blocks"
			)
		u.check(readings[1].calls == readings[0].calls, label + " draw budget")
		u.check(readings[1].faces > readings[0].faces, label + " new surfaces submitted")
	_place(2, focus)
	u.check(_lens.global_transform.is_equal_approx(camera), label + " stable camera")
	u.check(
			_lens.current
			and root.size == Vector2i(844, 390)
			and game.graphics.tier == StringName(_arg("tier", "low")),
			label + " camera and tier"
	)
	for i in _parts.size():
		u.check(
				_parts[i].mesh == _after[i] and _parts[i].material_override == _coats[i],
				label + " restored"
		)
	_budget[label] = { "eye": _xyz(camera.origin), "target": _xyz(target), "blocks": readings }
	paused = false

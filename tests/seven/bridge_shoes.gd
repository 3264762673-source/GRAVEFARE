extends "res://tests/seven/bell_fittings.gd"
## Extend the actual chain and lift checks. The parent produces the final
## BELL_FITTINGS_RESULT marker. Capture both banks before and after travel.

const POST_NAMES: Array[String] = ["South_282", "South_318", "North_282", "North_318"]
const APPROACHES: Dictionary = {
	"south": [Vector3(28.75, 1.669, 29.3), Vector3(28.61, 0.868, 27.38), 0],
	"north": [Vector3(31.25, 1.669, 18.7), Vector3(31.39, 0.868, 20.62), 3],
}


func _exercise_lift(orders: Node) -> void:
	var trim: Node3D = level.get_node_or_null("GlassHall/BridgeShoes")
	u.check(is_instance_valid(trim) and trim.is_visible_in_tree(), "bridge casting staged")
	if not is_instance_valid(trim):
		return
	var shoes: MultiMeshInstance3D = trim.get_node("Saddles")
	_check_shoes(trim, shoes)
	var banks: MeshInstance3D = level.get_node("Sanctum/Banks")
	var state: ShaderMaterial = banks.material_override as ShaderMaterial
	u.check(state.get_shader_parameter(&"charge") == 0.0, "bridge indicators off")
	await _approach(trim, shoes, false)
	await super._exercise_lift(orders)
	u.check(state.get_shader_parameter(&"charge") == 1.0, "bridge indicators powered")
	for frame in 300:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
		if not orders.active and not paused and player.camera.is_current():
			break
	u.check(not paused and player.camera.is_current(), "bridge camera released")
	if mission.bridge_down:
		await _approach(trim, shoes, true)


func _check_shoes(trim: Node3D, shoes: MultiMeshInstance3D) -> void:
	u.check(trim.get_child_count() == 1 and trim.get_script() == null, "one static batch")
	u.check(shoes.get_child_count() == 0 and shoes.get_script() == null, "no processing")
	u.check(shoes.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
	u.check(shoes.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(shoes.visibility_range_fade_mode == 0, "opaque in both tiers")
	u.check(shoes.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "enamel")
	var parts: MultiMesh = shoes.multimesh
	u.check(parts.instance_count == 4 and parts.mesh.get_surface_count() == 1, "shared mould")
	for index in parts.instance_count:
		var nameplate: String = POST_NAMES[index]
		var path: String = "Generated/Navigation/Props/Rims/Abutment" + nameplate
		var post: StaticBody3D = level.get_node(path)
		var shape: CollisionShape3D = post.get_node("Shape")
		var box: BoxShape3D = shape.shape as BoxShape3D
		var mount: Transform3D = shoes.global_transform * parts.get_instance_transform(index)
		u.check(box.size.is_equal_approx(Vector3(0.6, 1.6, 0.6)), "old abutment collider")
		u.check(mount.origin.is_equal_approx(post.global_position - Vector3.UP * 0.8), "foot")
		var direction: Vector3 = Vector3.BACK if index < 2 else Vector3.FORWARD
		u.check(mount.basis.z.is_equal_approx(direction), "toward the carpet")
		var bounds: AABB = mount * parts.mesh.get_aabb()
		u.check(bounds.end.x < 28.5 or bounds.position.x > 31.5, "three metre span clear")
	var data: Array = parts.mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var triangles: int = parts.instance_count * roundi(indices.size() / 3.0)
	u.check(triangles > 0 and triangles <= 7000, "bridge triangle budget")
	var finishes: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var valid: bool = finishes.size() > 0
	for uv: Vector2 in finishes:
		valid = valid and uv.x >= 0 and uv.x <= 10 and uv.y > 0 and uv.y <= 1.201
	u.check(valid, "no extra signal colours")
	u.data["BridgeShoes"] = { "triangles": triangles, "batches": 1 }


func _approach(trim: Node3D, shoes: MultiMeshInstance3D, lit: bool) -> void:
	var camera: Camera3D = player.camera
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	_last = null
	var checkpoint: Node3D = level.get_node("Checkpoints/CP_bridge")
	var origin: Vector3 = checkpoint.global_position + Vector3.UP * 1.644
	camera.look_at_from_position(origin, origin + Vector3.FORWARD)
	await _pair(trim, camera, "restored" if lit else "shut")
	for label: String in APPROACHES:
		var view: Array = APPROACHES[label]
		var tag: String = label + ("_lit" if lit else "_unlit")
		camera.look_at_from_position(view[0], view[1])
		await _pair(trim, camera, tag)
		var local: Transform3D = shoes.multimesh.get_instance_transform(view[2])
		_compare_band(trim, camera, shoes.global_transform * local, tag, lit)
	if lit:
		camera.look_at_from_position(Vector3(30, 1.67, 24.2), Vector3(28.83, 0.89, 27.176))
		await _pair(trim, camera, "span")
		camera.look_at_from_position(Vector3(28.18, 1.668, 28.631), Vector3(28.49, 0.89, 27.451))
		await _pair(trim, camera, "spindle")
		await _check_distance(trim, shoes, camera)
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(trim.is_visible_in_tree() and camera.is_current(), "bridge view restored")


func _compare_band(
		trim: Node3D,
		camera: Camera3D,
		post: Transform3D,
		tag: String,
		lit: bool
) -> void:
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	trim.hide()
	RenderingServer.force_draw(false)
	var off: Image = root.get_texture().get_image()
	trim.show()
	RenderingServer.force_draw(false)
	var on: Image = root.get_texture().get_image()
	var bright: int = 0
	var clear: int = 0
	for x: float in [-0.24, -0.16, -0.08, 0, 0.08, 0.16, 0.24]:
		for y: float in [1.267, 1.29, 1.313]:
			var uv: Vector2 = camera.unproject_position(post * Vector3(x, y, 0.3195)) / size
			var col: int = roundi(uv.x * on.get_width())
			var row: int = roundi(uv.y * on.get_height())
			if not Rect2i(Vector2i.ZERO, on.get_size()).has_point(Vector2i(col, row)):
				continue
			var c: Color = off.get_pixel(col, row)
			if c.r > 0.64 and c.r > c.g + 0.08 and c.g > c.b + 0.07:
				bright += 1
			var d: Color = on.get_pixel(col, row) - c
			if absf(d.r) + absf(d.g) + absf(d.b) <= 0.048:
				clear += 1
	u.check(clear == 21, tag + " original signal unobstructed")
	u.check(bright >= 15 if lit else bright < 5, tag + " reads bridge state")
	u.data[tag]["signal"] = { "clear": clear, "bright": bright }


func _check_distance(trim: Node3D, shoes: MultiMeshInstance3D, camera: Camera3D) -> void:
	var pivot: Vector3 = shoes.to_global(shoes.get_aabb().get_center())
	var readings: Array[Vector2i] = []
	var approach: Array[float] = [21.0, 16.5, 10.0, 16.5, 21.0]
	for index in approach.size():
		var distance: float = approach[index]
		camera.look_at_from_position(pivot + Vector3.BACK * distance, pivot)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		RenderingServer.force_draw(false)
		# Other hall fittings have overlapping ranges. Isolate this batch
		# within each view after approaching the threshold from either side.
		if index == 0 or index == 2:
			continue
		var shown: Vector2i = _counts()
		trim.hide()
		RenderingServer.force_draw(false)
		readings.append(shown - _counts())
		trim.show()
	var batch := Vector2i(1, u.data["BridgeShoes"]["triangles"])
	u.data["range"] = str(readings)
	u.check(readings[0] == Vector2i.ZERO and readings[1] == batch, "approach hysteresis")
	u.check(readings[2] == Vector2i.ZERO, "no distant draw")

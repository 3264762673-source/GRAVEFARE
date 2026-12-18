extends "res://tests/seven/archive_nave.gd"
## Inspect the Registry's rotating selector in the game viewport. Render
## both grades with images. The parent emits ARCHIVE_NAVE_RESULT.

const CHANNELS: int = 47
const LAMP_VIEWS: Dictionary = {
	"tram": [Vector3(0.1182, 0.9939, 11.5219), Vector3(-0.2614, 1.0015, 10.5968)],
	"dial": [Vector3(0.107, 1.655, 6.356), Vector3(0.614, 2.816, 3.491)],
	"hangers": [Vector3(4.572, 1.642, 4.686), Vector3(2.31, 3.78, 2.55)],
	"carillon": [Vector3(0.761, -3.325, 3.71), Vector3(1.322, 2.5, 0.116)],
	"bridle": [Vector3(5.58, 6.654, 8.215), Vector3(1.513, 3.0, 2.17)],
}
const COUNTER_LAMPS: Array[StringName] = [&"Wire", &"Needles", &"Contacts"]


func _inspect_nave() -> void:
	await super._inspect_nave()
	if not u.failures.is_empty():
		return
	var marks: Node3D = level.get_node(^"ArchiveMarks")
	var wheel: Node3D = marks.get_node(^"Selector")
	var contacts: MultiMesh = wheel.get_node(^"Contacts").multimesh
	var ring: ShaderMaterial = marks.get_node(^"HoldRing").mesh.material
	_check_mount(marks, wheel)
	var camera: Camera3D = game.player.camera
	var pose: Transform3D = camera.global_transform
	var old_fov: float = camera.fov
	var angle: float = wheel.rotation.y
	var playing: bool = marks.is_processing()
	var old_count: int = contacts.visible_instance_count
	var held: bool = ring.get_shader_parameter(&"paused") > 0.5
	paused = true
	marks.set_process(false)
	wheel.rotation.y = 0.0
	camera.fov = 63.0
	for count in [0, 1, 22, 46, 47, 0]:
		var stalled: bool = count == 22
		marks._set_progress(count, stalled)
		var progress: float = ring.get_shader_parameter(&"copied")
		u.check(contacts.visible_instance_count == count, "physical channel %d" % count)
		u.check(is_equal_approx(progress, float(count) / CHANNELS), "floor sync %d" % count)
		u.check((ring.get_shader_parameter(&"paused") > 0.5) == stalled, "paused channel")
	for label: String in LAMP_VIEWS:
		var view: Array = LAMP_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		_lamp_pair(marks, camera, label)
	marks._set_progress(old_count, held)
	wheel.rotation.y = angle
	marks.set_process(playing)
	camera.global_transform = pose
	camera.fov = old_fov
	camera.reset_physics_interpolation()
	paused = false
	u.check(camera.is_current() and contacts.visible_instance_count == old_count, "restored")


func _check_mount(marks: Node3D, wheel: Node3D) -> void:
	var parts: Array[Node] = wheel.get_children()
	parts.append(marks.get_node(^"Cables"))
	parts.append(marks.get_node(^"Stops"))
	u.check(parts.size() == 14, "unchanged selector hierarchy")
	var costs := Vector3i.ZERO
	for part: GeometryInstance3D in parts:
		var name_tag := String(part.name)
		var mesh: Mesh
		var copies: int = 1
		if part is MultiMeshInstance3D:
			var seats: MultiMesh = part.multimesh
			copies = seats.instance_count
			mesh = seats.mesh
		else:
			mesh = (part as MeshInstance3D).mesh
		var lamp: bool = part.name in COUNTER_LAMPS
		var skin: String = "RegisterGlass.tres" if lamp else "Livery.tres"
		u.check(part.material_override.resource_path == FITTINGS_ROOT + skin, name_tag + " skin")
		u.check(mesh is ArrayMesh and mesh.get_surface_count() == 1, name_tag + " one surface")
		u.check(mesh.resource_path.begins_with(FITTINGS_ROOT + "Register"), name_tag + " cast")
		u.check(part.get_child_count() == 0 and part.get_script() == null, name_tag + " leaf")
		u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, name_tag)
		var cost: int = roundi(mesh.surface_get_array_index_len(0) / 3.0) * copies
		if part.name == &"Relief":
			costs += Vector3i(0, cost, cost)
			u.check(part.visible == (_grade != &"low"), "middle grade collars")
		elif part.name == &"Studs":
			costs.z += cost
			u.check(part.visible == (_grade == &"high"), "high grade studs")
		else:
			costs += Vector3i.ONE * cost
			u.check(part.is_visible_in_tree(), name_tag + " active")
	var added := costs - Vector3i(11568, 13448, 14576)
	u.check(costs.x > 0 and added[added.max_axis_index()] <= 9000, "cost")
	u.data["RegisterLamp"] = { "batches": parts.size(), "costs": str(costs), "added": str(added) }
	var drums: MultiMesh = wheel.get_node(^"Reeds").multimesh
	var bulbs: MultiMesh = wheel.get_node(^"Needles").multimesh
	var frames: MultiMesh = wheel.get_node(^"Sockets").multimesh
	var marks_on: MultiMesh = wheel.get_node(^"Contacts").multimesh
	for bank: MultiMesh in [drums, bulbs, frames, marks_on]:
		u.check(bank.instance_count == CHANNELS, "all channels")
	for index in CHANNELS:
		var foot: Vector3 = drums.get_instance_transform(index) * (Vector3.DOWN * 0.5)
		var drop: Transform3D = bulbs.get_instance_transform(index)
		var frame: Transform3D = frames.get_instance_transform(index)
		var face: Transform3D = marks_on.get_instance_transform(index)
		var seat: Vector3 = frame.affine_inverse() * face.origin
		var cap: Vector3 = drop.affine_inverse() * foot
		u.check(seat.distance_to(Vector3.BACK * 0.013) < 0.0001, "socket alignment")
		u.check(cap.distance_to(Vector3.UP * 0.046) < 0.0001, "lamp seat")


func _lamp_pair(marks: Node3D, camera: Camera3D, label: String) -> void:
	marks._set_progress(0, false)
	RenderingServer.force_draw(false)
	var idle: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	marks._set_progress(CHANNELS, false)
	RenderingServer.force_draw(false)
	var lit: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	var lights: Array = _lights_in_view(camera)
	u.check(lights[0] <= 32, label + " light budget")
	var blue: int = 0
	for y in after.get_height():
		for x in after.get_width():
			var p: Color = after.get_pixel(x, y)
			if p.b > p.r + 0.12 and p.b > 0.55 and p.g > 0.51:
				var change: Color = p - before.get_pixel(x, y)
				if change.g > 0.12 and change.b > 0.12:
					blue += 1
	if label in ["tram", "dial", "hangers"]:
		u.check(blue > 55, label + " blue progress legible")
		u.check(lit.x - idle.x <= 1 and lit.y - idle.y <= 1700, label + " one progress draw")
	if label == "dial":
		_sample_band(camera, after)
	u.data[label] = {
		"calls": [idle.x, lit.x],
		"primitives": [idle.y, lit.y],
		"blue": blue,
		"lights": lights,
	}
	if _record:
		var path: String = u.out_dir.path_join(label)
		u.check(before.save_jpg(path + "_off.jpg", 0.94) == OK, "idle saved")
		u.check(after.save_jpg(path + "_on.jpg", 0.94) == OK, "copy saved")


func _sample_band(camera: Camera3D, image: Image) -> void:
	var colours: Array[Color] = []
	var area: Vector2 = camera.get_viewport().get_visible_rect().size
	for height: float in [3.307, 3.43, 3.553]:
		var point: Vector2 = camera.unproject_position(Vector3(0, height, 4.024))
		var pixel := Vector2i(point / area * Vector2(image.get_size()))
		u.check(Rect2i(Vector2i.ZERO, image.get_size()).has_point(pixel), "band in view")
		colours.append(image.get_pixelv(pixel))
	var core: Color = colours[1]
	u.check(core.r > 0.69 and core.g > core.b + 0.076, "amber heart")
	u.check(core.r > colours[0].r + 0.1 and core.r > colours[2].r + 0.1, "brass returns")
	u.data["band"] = str(colours)

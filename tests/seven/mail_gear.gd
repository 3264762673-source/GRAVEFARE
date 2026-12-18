extends "res://tests/seven/mail_satchel.gd"
## Exercise both sliding contact covers and the eight wheels on the moving cart.

const GEAR_VIEWS: Dictionary = {
	"hitch": LENSES["hitch"],
	"mail": LENSES["mail"],
	"dies": [Vector3(-0.31, 1.18, 2.46), Vector3(0, 0.57, 0.98), 44.5],
	"guide": [Vector3(1.34, 1.62, 0.08), Vector3(0.34, 0.54, 0.13), 56.2],
	"wheel": [Vector3(-2.79, -0.71, 1.43), Vector3(-1.30, -1.14, 0.39), 65.0],
	"rear": [Vector3(2.95, -0.43, 2.59), Vector3(1.21, -1.04, 1.12), 60.0],
	"vent": [Vector3(-3.68, 0.44, -1.24), Vector3(-1.34, 0.09, -3.22), 56.0],
}


func _run() -> void:
	await _run_mail("MAIL_GEAR_RESULT")


func _check_case() -> void:
	var camera: Camera3D = game.player.camera
	var cart: Node3D = level.get_node("Track/Cart")
	var press: Node3D = cart.get_node("LetterBox")
	var west: MeshInstance3D = press.get_node("West/Ferrule")
	var east: MeshInstance3D = press.get_node("East/Ferrule")
	var frame: MeshInstance3D = press.get_node("Coach/Gear/Frame")
	var wheels: MultiMeshInstance3D = press.get_node("Coach/Gear/Wheelsets")
	var parts: Array[GeometryInstance3D] = [west, east, frame, wheels]
	var batch: MultiMesh = wheels.multimesh
	u.check(batch.instance_count == 8 and batch.resource_local_to_scene, "eight local wheel faces")
	u.check(batch.mesh.resource_path == FITTINGS_ROOT + "MailWheel.tres", "authored wheel")
	u.check(west.mesh == east.mesh, "one shared ferrule mesh")
	var total: int = 0
	for part: GeometryInstance3D in parts:
		u.check(part.is_visible_in_tree() and part.get_child_count() == 0, "only visible trim")
		u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "livery")
		u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
		u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
		u.check(part.visibility_range_end == 11.5, "near trim")
		var mesh: Mesh = batch.mesh if part == wheels else (part as MeshInstance3D).mesh
		u.check(mesh.get_surface_count() == 1, "single surface")
		var arrays: Array = mesh.surface_get_arrays(0)
		var triangles: int = roundi(float(arrays[Mesh.ARRAY_INDEX].size()) / 3.0)
		total += triangles * (batch.instance_count if part == wheels else 1)
	u.data["triangles"] = total
	u.check(total > 0 and total <= 24000, "mobile detail budget")
	var saved_pose: Transform3D = camera.global_transform
	var saved_fov: float = camera.fov
	paused = true
	for key: String in GEAR_VIEWS:
		press.set_points(key in ["dies", "guide"], key == "dies", true)
		u.check(
				west.global_transform.is_equal_approx(press.get_node("West").global_transform),
				key + " west die"
		)
		u.check(
				east.global_transform.is_equal_approx(press.get_node("East").global_transform),
				key + " east die"
		)
		var view: Array = GEAR_VIEWS[key]
		camera.fov = view[2]
		camera.look_at_from_position(press.to_global(view[0]), press.to_global(view[1]))
		var selected: Array[GeometryInstance3D] = []
		match key:
			"dies", "guide":
				selected.assign([west, east])
			"wheel", "rear":
				selected.append(wheels)
			"vent":
				selected.append(frame)
			_:
				selected.assign(parts)
		await _compare(selected, camera, key, total)
	press.set_points(false, false, true)
	press.set_points(true, true, false)
	camera.global_transform = saved_pose
	camera.fov = saved_fov
	camera.reset_physics_interpolation()
	paused = false
	var start: float = cart.progress_m
	var start_angle: Basis = batch.get_instance_transform(0).basis
	var closure: bool = false
	var pivots: bool = true
	for tick in 240:
		await physics_frame
		if press.sealed.x > 0.0 and press.sealed.x < 1.0:
			closure = true
		(
				pivots
		) = (
				pivots
				and west.global_transform.is_equal_approx(press.get_node("West").global_transform)
		)
		(
				pivots
		) = (
				pivots
				and east.global_transform.is_equal_approx(press.get_node("East").global_transform)
		)
		if cart.progress_m - start > 0.58 and press.sealed == Vector2.ONE:
			break
	u.check(closure and pivots and press.sealed == Vector2.ONE, "ferrules follow full closure")
	var travel: float = cart.progress_m - start
	var turn := Basis(Vector3.RIGHT, -travel / 0.42)
	u.data["travel"] = travel
	u.check(travel > 0.50, "cart moved")
	u.check(
			(turn * start_angle).is_equal_approx(batch.get_instance_transform(0).basis),
			"turn follows travel"
	)
	var spin := Basis(Vector3.RIGHT, -cart.progress_m / 0.42)
	for i in batch.instance_count:
		var pivot: Transform3D = batch.get_instance_transform(i)
		var original: Node3D = cart.get_node("Wheels/W%d" % i)
		var error: float = wheels.to_global(pivot.origin).distance_to(original.global_position)
		u.check(error < 0.0002, "axle centre %d" % i)
		var initial := Basis(Vector3.UP, -PI * 0.5 if i < 4 else PI * 0.5)
		u.check((spin * initial).is_equal_approx(pivot.basis), "absolute spin %d" % i)
	press.set_points(false, false, true)
	u.check(camera.is_current() and not paused, "play restored")


func _compare(parts: Array[GeometryInstance3D], camera: Camera3D, key: String, total: int) -> void:
	var pose: Transform3D = camera.global_transform
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	for part: GeometryInstance3D in parts:
		part.hide()
	RenderingServer.force_draw(false)
	var before: Image = root.get_texture().get_image()
	var off: Vector2i = _counts()
	for part: GeometryInstance3D in parts:
		part.show()
	RenderingServer.force_draw(false)
	var after: Image = root.get_texture().get_image()
	var cost: Vector2i = _counts() - off
	u.check(pose.is_equal_approx(camera.global_transform), key + " fixed lens")
	u.check(cost.x > 0 and cost.x <= parts.size(), key + " draw calls")
	u.check(cost.y > 0 and cost.y <= total, key + " primitives")
	var lights: Array = _lights_in_view(camera)
	u.check(lights[0] <= 32, key + " local lamps")
	var changed: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var delta: Color = after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(delta.r) + absf(delta.g) + absf(delta.b) > 0.048:
				changed += 1
	u.check(changed > 40, key + " visible detail")
	u.data[key] = { "calls": cost.x, "primitives": cost.y, "changed": changed, "lights": lights }
	if _record:
		var dest: String = u.out_dir.path_join(key)
		u.check(before.save_jpg(dest + "_off.jpg", 0.94) == OK, key + " baseline saved")
		u.check(after.save_jpg(dest + "_on.jpg", 0.94) == OK, key + " result saved")

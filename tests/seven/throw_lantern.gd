extends "res://tests/seven/line_fittings.gd"
## Rendered, in-level acceptance for the six switch handles in the night yard,
## lower registry and first-light gallery. Pass images for matched old/new pairs.

const ROUTES: Dictionary = {
	3: ["Switches/LeverS1", "Switches/LeverS2"],
	4: ["Machines/GateLever", "Machines/ShutterBrake"],
	5: ["Interact/BridgeLever", "Interact/WingBrake"],
}
const PARTS: Dictionary[String, String] = {
	"Hub": "ThrowHub",
	"Arm/Rod": "ThrowRod",
	"Arm/Grip": "ThrowGrip",
	"Lamp": "ThrowGlass",
}
const ORIGINAL: String = "res://game/d54/common/LeverSwitch.tscn"


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		var low: bool = _grade == &"low"
		var width: int = _arg("width", "640" if low else "844").to_int()
		var height: int = _arg("height", "360" if low else "390").to_int()
		root.size = Vector2i(width, height)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		var fixture: Node3D = load(ORIGINAL).instantiate()
		for chapter: int in ROUTES:
			await game.start_induction(chapter)
			level = game.level
			var live: bool = is_instance_valid(level) and game.field_chapter() == chapter
			u.check(live, "level %d loaded" % chapter)
			if live:
				await _inspect_switches(chapter, fixture)
			game.open_main_menu()
			await u.frames(6)
		fixture.free()
	u.finish("THROW_LANTERN_RESULT")


func _inspect_switches(chapter: int, fixture: Node3D) -> void:
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	var camera: Camera3D = game.player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, "gameplay camera active")
	u.check(stager.is_done(), "staging complete")
	if not released:
		return
	var paths: Array = ROUTES[chapter]
	var left: Node3D = level.get_node(paths[0])
	var right: Node3D = level.get_node(paths[1])
	for path: String in PARTS:
		u.check(left.get_node(path).mesh == right.get_node(path).mesh, path + " shared geometry")
	u.check(
			left.get_node("Lamp").material_override != right.get_node("Lamp").material_override,
			"independent lenses"
	)
	var pose: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	await _inspect_throw(left, right, fixture, camera)
	await _inspect_throw(right, left, fixture, camera)
	camera.global_transform = pose
	camera.fov = fov
	camera.reset_physics_interpolation()
	paused = false
	u.check(
			camera.is_current() and left.is_visible_in_tree() and right.is_visible_in_tree(),
			"restored handover"
	)


func _inspect_throw(lever: Node3D, other: Node3D, fixture: Node3D, camera: Camera3D) -> void:
	var label := String(lever.name)
	var enabled: bool = lever.enabled
	var used: bool = lever.used
	var sibling: StandardMaterial3D = other.get_node("Lamp").material_override
	var original: Color = sibling.emission
	_check_switch(lever, fixture)
	lever.reset_lever()
	lever.set_enabled(true)
	_check_lens(lever, lever.ready_color, 0.9)
	await _sight(camera, lever, Vector3(-0.267, 1.647, 1.662), Vector3(0.375, 1.424, 0.122))
	# Compare the stock nodes with the replacement meshes in the same paused frame.
	_exchange_parts(lever, fixture)
	await process_frame
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	_exchange_parts(lever, fixture)
	await process_frame
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	_keep(before, label + "_old")
	_keep(after, label + "_ready")
	var lamp: Node3D = lever.get_node("Lamp")
	var ready: Color = _glass_color(camera, after, lamp)
	var cyan: bool = lever.ready_color.b > lever.ready_color.r
	var tint: float = ready.b - ready.r if cyan else ready.r - ready.b
	u.check(tint > 0.1 and ready.g > 0.35, label + " ready tint visible")
	u.check(on.x <= off.x and on.y - off.y <= 4400, label + " visible draw budget")
	var amount: int = _grip_change(camera, lever, before, after)
	u.check(amount > 22, label + " raised grip visible")
	lever.set_enabled(false)
	_check_lens(lever, lever.locked_color, 0.15)
	RenderingServer.force_draw(false)
	var closed: Image = root.get_texture().get_image()
	var locked: Color = _glass_color(camera, closed, lamp)
	_keep(closed, label + "_locked")
	u.check(ready.v > locked.v + 0.08, label + " locked dimmer")
	lever.set_enabled(true)
	await _stand_at_switch(lever, camera)
	await _sight(camera, lever, Vector3(-0.267, 1.647, 1.662), Vector3(0.375, 1.424, 0.122))
	lever.mark_used()
	_check_lens(lever, lever.used_color, 0.9)
	RenderingServer.force_draw(false)
	var spent: Color = _glass_color(camera, root.get_texture().get_image(), lamp)
	u.check(
			absf(ready.r - spent.r) + absf(ready.g - spent.g) + absf(ready.b - spent.b) > 0.12,
			label + " distinct state"
	)
	# Use a side angle to see the full arc below the first-person arms.
	if lever.name == &"GateLever":
		await _sight(camera, lever, Vector3(0.68, 1.65, 1.86), Vector3(0.45, 1.216, 0.34))
	else:
		await _sight(camera, lever, Vector3(1.17, 1.557, 1.88), Vector3(0.558, 1.01, 0.34))
	await _check_stroke(lever, camera)
	u.check(lever.used and lever.interact_prompt().is_empty(), label + " spent")
	u.check(sibling.emission.is_equal_approx(original), label + " neighbour unchanged")
	lever.set_enabled(enabled)
	if not used:
		lever.reset_lever()
	u.check(lever.used == used and lever.enabled == enabled, label + " restored")
	u.data[label] = {
		"calls": [off.x, on.x],
		"primitives": [off.y, on.y],
		"grip_samples": amount,
		"lamp_locked_ready_used": [
			locked.to_html(false),
			ready.to_html(false),
			spent.to_html(false),
		],
	}


func _check_switch(lever: Node3D, fixture: Node3D) -> void:
	u.check(
			lever.is_in_group("interactable") and lever.is_in_group("proximity_interactable"),
			"live target"
	)
	for path: String in ["Arm", "Lamp", "Clunk", "Shape", "LampLight"]:
		var node: Node3D = lever.get_node(path)
		u.check(node.position.is_equal_approx(fixture.get_node(path).position), path + " unchanged")
	var shape: CollisionShape3D = lever.get_node("Shape")
	u.check(
			shape.shape == fixture.get_node("Shape").shape and not shape.disabled,
			"original collision"
	)
	var sound: AudioStreamPlayer3D = lever.get_node("Clunk")
	u.check(
			sound.stream == fixture.get_node("Clunk").stream and sound.bus == &"SFX",
			"original clunk"
	)
	var light: OmniLight3D = lever.get_node("LampLight")
	# FieldQuality caps the lamp range in the registry at ten metres.
	var begin: float = 7.0 if game.field_chapter() == 4 else 12.0
	u.check(
			light.distance_fade_enabled
			and light.distance_fade_begin == begin
			and light.distance_fade_length == 3.0,
			"original fade"
	)
	var gate: bool = lever.name == &"GateLever"
	var start: float = -74.0 if gate else -50.0
	var end: float = -45.0 if gate else 50.0
	u.check(
			lever.pull_seconds == fixture.pull_seconds
			and lever.up_angle == start
			and lever.down_angle == end,
			"timing and stops"
	)
	var triangles: int = 0
	for key: String in PARTS:
		var part: MeshInstance3D = lever.get_node(key)
		u.check(
				part.is_visible_in_tree()
				and part.mesh.resource_path == FITTINGS_ROOT + PARTS[key] + ".tres",
				key + " live"
		)
		u.check(
				part.mesh.get_surface_count() == 1 and part.get_child_count() == 0,
				key + " one surface"
		)
		if key != "Lamp":
			u.check(
					part.get_active_material(0).resource_path == FITTINGS_ROOT + "Livery.tres",
					key + " livery"
			)
		var arrays: Array = part.mesh.surface_get_arrays(0)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += roundi(indices.size() / 3.0)
	u.check(triangles > 0 and triangles <= 4400, "per switch triangle budget")


func _check_lens(lever: Node3D, tint: Color, energy: float) -> void:
	var glass: StandardMaterial3D = lever.get_node("Lamp").material_override
	var light: OmniLight3D = lever.get_node("LampLight")
	u.check(glass.resource_local_to_scene and glass.emission_enabled, "local glass")
	u.check(
			glass.emission.is_equal_approx(tint) and glass.albedo_color.is_equal_approx(tint),
			"signal color"
	)
	u.check(
			light.light_color.is_equal_approx(tint) and is_equal_approx(light.light_energy, energy),
			"point light"
	)


func _exchange_parts(lever: Node3D, fixture: Node3D) -> void:
	for path: String in PARTS:
		var a: MeshInstance3D = lever.get_node(path)
		var b: MeshInstance3D = fixture.get_node(path)
		var pose: Transform3D = a.transform
		var mesh: Mesh = a.mesh
		var material: Material = a.material_override
		var paint: Material = a.get_surface_override_material(0)
		a.transform = b.transform
		a.mesh = b.mesh
		a.material_override = b.material_override
		a.set_surface_override_material(0, b.get_surface_override_material(0))
		b.transform = pose
		b.mesh = mesh
		b.material_override = material
		b.set_surface_override_material(0, paint)
		a.force_update_transform()
		a.reset_physics_interpolation()
	lever.set_enabled(lever.enabled)


func _stand_at_switch(lever: Node3D, camera: Camera3D) -> void:
	var eye := Vector3(0, 1.65, 1.64 if game.field_chapter() == 5 else 1.78)
	await _sight(camera, lever, eye, lever.to_local(lever.aim_point()))
	RenderingServer.force_draw(false)
	var frame: Image = root.get_texture().get_image()
	var grip: Node3D = lever.get_node("Arm/Grip")
	var p: Vector2i = _pixel(camera, frame, grip.global_position)
	var height: float = float(p.y) / frame.get_height()
	u.check(height > 0.50 and height < 0.59, "grip above the interaction strip")
	_keep(frame, String(lever.name) + "_reach")
	grip.hide()
	RenderingServer.force_draw(false)
	var empty: Image = root.get_texture().get_image()
	grip.show()
	u.check(_grip_change(camera, lever, empty, frame) > 25, "handle visible from the actual stand")


func _check_stroke(lever: Node3D, camera: Camera3D) -> void:
	var gate: bool = lever.name == &"GateLever"
	var radius: float = 0.485 if gate else 0.54
	var bias: float = 0.0 if gate else -12.0
	var arm: Node3D = lever.get_node("Arm")
	var grip: Node3D = arm.get_node("Grip")
	var rod: Node3D = arm.get_node("Rod")
	var lamp: Node3D = lever.get_node("Lamp")
	var last: float = INF
	var clean: bool = true
	var samples: int = 0
	for i in 201:
		var t: float = i / 200.0
		lever._apply_arm(t)
		var end: Vector3 = lever.to_local(grip.global_position)
		var expected: float = deg_to_rad(lerpf(lever.up_angle, lever.down_angle, t) + bias)
		var axis := Vector3(0.0, -sin(expected), cos(expected))
		var tip: Vector3 = Vector3(0.0, 1.0, 0.32) + axis * radius
		clean = clean and tip.distance_to(end) < 0.0001 and end.y < last
		clean = clean and absf(lever.arm_progress() - t) < 0.0001
		var midpoint: Vector3 = tip - axis * (radius * 0.5)
		clean = clean and lever.to_local(rod.global_position).distance_to(midpoint) < 0.0001
		if gate:
			# The lift's original rail starts 180 mm beyond the axle.
			# Its rolled top lip starts at 235 mm and extends to 1.164 m.
			var slope: float = axis.y / axis.z
			var shell: float = 0.045 / axis.z
			clean = clean and 1.0 + 0.18 * slope - shell > 1.1
			clean = clean and 1.0 + 0.235 * slope - shell > 1.164
			clean = clean and end.y - 0.066 > 1.164
		var closest := Geometry3D.get_closest_point_to_segment(
				lamp.global_position,
				arm.global_position,
				grip.global_position
		)
		clean = clean and closest.distance_to(lamp.global_position) > 0.25
		last = end.y
		if i == 100 or i == 200:
			# The pause defers transform notifications. Submit both meshes
			# before comparing pixels with the projected grip centre.
			arm.force_update_transform()
			rod.force_update_transform()
			grip.force_update_transform()
			arm.reset_physics_interpolation()
			await process_frame
			RenderingServer.force_draw(false)
			var shown: Image = root.get_texture().get_image()
			_keep(shown, String(lever.name) + ("_throw" if i == 100 else "_down"))
			grip.hide()
			RenderingServer.force_draw(false)
			var empty: Image = root.get_texture().get_image()
			grip.show()
			samples = _grip_change(camera, lever, empty, shown)
			u.check(samples > 15, "%s %d moving grip visible (%d)" % [lever.name, i, samples])
	u.check(clean and is_equal_approx(lever.arm_progress(), 1.0), "clear full stroke")


func _sight(camera: Camera3D, lever: Node3D, eye: Vector3, aim: Vector3) -> void:
	camera.look_at_from_position(lever.to_global(eye), lever.to_global(aim))
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame


func _pixel(camera: Camera3D, frame: Image, point: Vector3) -> Vector2i:
	var uv: Vector2 = (
			camera.unproject_position(point)
			/ camera.get_viewport().get_visible_rect().size
	)
	return Vector2i((uv * Vector2(frame.get_size())).round())


func _glass_color(camera: Camera3D, frame: Image, lamp: Node3D) -> Color:
	var p: Vector2i = _pixel(camera, frame, lamp.global_position)
	var inside: bool = Rect2i(Vector2i.ZERO, frame.get_size()).grow(-2).has_point(p)
	u.check(inside, "lens in frame")
	var mean := Color(0, 0, 0, 0)
	if inside:
		for x in range(p.x - 1, p.x + 2):
			for y in range(p.y - 1, p.y + 2):
				mean += frame.get_pixel(x, y)
	return mean / 9.0


func _grip_change(camera: Camera3D, lever: Node3D, before: Image, after: Image) -> int:
	var grip: Node3D = lever.get_node("Arm/Grip")
	var p: Vector2i = _pixel(camera, after, grip.global_position)
	var size: int = roundi(after.get_height() * 0.043)
	var rect := Rect2i(p - Vector2i.ONE * size, Vector2i.ONE * size * 2)
	rect = rect.intersection(Rect2i(Vector2i.ZERO, after.get_size()))
	var amount: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var d: Color = before.get_pixel(x, y) - after.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.06:
				amount += 1
	return amount


func _keep(frame: Image, label: String) -> void:
	if _record:
		u.check(frame.save_jpg(u.out_dir.path_join(label + ".jpg"), 0.94) == OK, label + " saved")

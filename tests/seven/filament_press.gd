extends "res://tests/seven/keeper.gd"
## Exercise the two spring contacts in the running belfry. Optional stock= points
## to the prior mesh and shader for same-frame comparisons on the phone.

const STEP_SECONDS: float = 1.0 / 60.0

var _entry: MeshInstance3D
var _gap: MeshInstance3D
var _old_mesh: Mesh
var _old_finish: ShaderMaterial
var _record: bool


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a rendered viewport")
		quit(2)
		return
	_record = OS.get_cmdline_user_args().has("images")
	await _enter_phone()
	game.settings.can_save = false
	var tier := StringName(_arg("tier", "medium"))
	game.graphics.apply(tier)
	u.data["tier"] = tier
	if await _arrive(1):
		await _inspect_braids(tier)
	game.open_main_menu()
	for i in 5:
		await RenderingServer.frame_post_draw
		await process_frame
	u.finish("FILAMENT_PRESS_RESULT")


func _inspect_braids(tier: StringName) -> void:
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(7)
	var yard: Node = level.get_node("ReactiveYard")
	_entry = yard.get_node("EntryBraid")
	_gap = yard.get_node("GapBraid")
	var camera: Camera3D = player.camera
	u.check(stager.is_done() and camera.is_current(), "staged belfry")
	u.check(game.graphics.tier == tier, "requested quality")
	var path: String = _arg("stock", "")
	if not path.is_empty():
		_old_mesh = load(path.path_join("entry-stock.res"))
		_old_finish = ShaderMaterial.new()
		var original := Shader.new()
		original.code = FileAccess.get_file_as_string(path.path_join("braid-orig.gdshader"))
		_old_finish.shader = original
		u.check(_old_mesh != null and not original.code.is_empty(), "comparison assets")
	_geometry()
	var pose: Transform3D = camera.global_transform
	paused = true
	_expose(_entry, "Spawn")
	await _view(camera, _gap, Vector3(1.13, 1.19, 0.42), 0.37)
	_expose(_gap, "Gap")
	await _view(camera, _entry, Vector3(0.4, 0.52, 0.78), 0.161)
	_expose(_entry, "Collar")
	await _view(camera, _entry, Vector3(0.485, 1.21, 1.5), 0.30)
	_flex()
	await _range_test(camera)
	camera.global_transform = pose
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	paused = false
	u.check(camera.global_transform.is_equal_approx(pose), "view restored")
	game.graphics.apply(&"medium" if tier == &"low" else &"low")
	await u.frames(3)
	u.check(_entry.is_visible_in_tree() and _gap.is_visible_in_tree(), "quality switch")
	game.graphics.apply(tier)
	await u.frames(3)
	_strike(yard)
	var fresh: Node = load("res://game/induction/yard/ReactiveYard.tscn").instantiate()
	var wire: MeshInstance3D = fresh.get_node("EntryBraid")
	u.check(
			wire.mesh == _entry.mesh and wire.material_override != _entry.material_override,
			"new finish"
	)
	u.check(wire.entries == 0 and wire.strikes == 0 and wire.drive == 0.0, "reset on re-entry")
	fresh.free()


func _geometry() -> void:
	u.check(_entry.mesh == _gap.mesh and _entry.mesh.get_surface_count() == 1, "one shared surface")
	u.check(_entry.material_override != _gap.material_override, "independent motion")
	for item: MeshInstance3D in [_entry, _gap]:
		var cue: AudioStreamPlayer3D = item.get_node("Cue")
		u.check(cue.bus == &"SFX" and cue.stream != null, "retained contact sound")
		u.check(item.visibility_range_end == 17.0 and item.cast_shadow == 0, "range and shadow")
		u.check(item.kind == 0 and is_equal_approx(item.radius, 1.4), "brush radius")
		u.check(not item.is_in_group(&"damageable") and item.get_child_count() == 1, "decor only")
	var arrays: Array = _entry.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var marks: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var leaves: Dictionary = {}
	var tips: Dictionary = {}
	var foot: float = 0.0
	var valid: bool = true
	for i in points.size():
		var p: Vector3 = points[i]
		valid = valid and p.is_finite() and normals[i].is_normalized()
		if marks[i].x == 0:
			foot = maxf(foot, Vector2(p.x, p.z).length())
			valid = valid and p.y >= 0.0 and p.y <= 0.15
		else:
			leaves[roundi(marks[i].x)] = true
			if marks[i].y == 1:
				tips[roundi(marks[i].x)] = true
	u.check(valid and is_equal_approx(foot, 0.325), "grounded original footprint and unit normals")
	u.check(leaves.size() == 26 and tips.keys() == [1, 5, 9, 13, 17, 21, 25], "seven live tips")
	u.check(is_equal_approx(_entry.mesh.get_aabb().end.y, 0.8351117), "original crown height")


func _view(camera: Camera3D, item: Node3D, eye: Vector3, height: float) -> void:
	camera.look_at_from_position(item.to_global(eye), item.global_position + Vector3.UP * height)
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame


func _draw_cost() -> Vector2i:
	RenderingServer.force_draw(false)
	var visible: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
			root.get_render_info(visible, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			root.get_render_info(visible, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)


func _range_test(camera: Camera3D) -> void:
	var costs: Array[int] = []
	for distance: float in [2.6, 11.6, 19.4]:
		await _view(camera, _entry, Vector3(-0.12, 0.08, 1).normalized() * distance, 0.35)
		_draw_cost()
		_entry.hide()
		var base: Vector2i = _draw_cost()
		_entry.show()
		var cost: Vector2i = _draw_cost() - base
		costs.append(cost.y)
		u.check(cost.x == (1 if distance < 17.0 else 0), "draws at %s m" % distance)
	u.data["lod"] = costs
	u.check(costs[0] == 2874 and costs[0] >= costs[1] and costs[2] == 0, "near and culling")
	if root.size.y <= 420:
		u.check(costs[1] == 798, "phone far mesh")


func _expose(item: MeshInstance3D, label: String) -> Image:
	var mesh: Mesh = item.mesh
	var material: ShaderMaterial = item.material_override
	if _old_mesh:
		for key: StringName in [&"kind", &"wear", &"motion", &"force"]:
			_old_finish.set_shader_parameter(key, material.get_shader_parameter(key))
		item.mesh = _old_mesh
		item.material_override = _old_finish
	else:
		item.hide()
	_draw_cost()
	var before: Image = root.get_texture().get_image()
	item.mesh = mesh
	item.material_override = material
	item.show()
	_draw_cost()
	var now: Image = root.get_texture().get_image()
	u.data[label] = _difference(before, now)
	if label != "Spawn":
		u.check(u.data[label] > 45, label + " visible on device")
	if _record:
		var target: String = u.out_dir.path_join(label)
		if _old_mesh:
			u.check(before.save_jpg(target + "_old.jpg", 0.96) == OK, label + " comparison")
		u.check(now.save_jpg(target + ".jpg", 0.96) == OK, label + " saved")
	return now


func _difference(a: Image, b: Image) -> int:
	var samples: int = 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var d: Color = a.get_pixel(x, y) - b.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.06:
				samples += 1
	return samples


func _flex() -> void:
	var still: Image = _expose(_entry, "Entry")
	var observer: Vector3 = _entry.to_global(Vector3(0.85, 0.02, 0.0))
	for i in 16:
		_entry.advance(observer, STEP_SECONDS)
	u.check(_entry.inside and _entry.drive == 1.0 and _entry.entries == 1, "sustained contact")
	var folded: Image = _expose(_entry, "Fold")
	u.check(_difference(still, folded) > 40, "visible flex")
	var opposite: Vector3 = _entry.to_global(Vector3(-0.85, 0.02, 0.0))
	var aim: Vector3 = _entry.global_basis.x
	u.check(not _entry.swipe(opposite, -aim, 2.8, 0.9), "behind swing")
	u.check(_entry.swipe(opposite, aim, 2.8, 0.9), "opposite impulse")
	var struck: Image = _expose(_entry, "Strike")
	u.check(_difference(folded, struck) > 40, "swing reverses the bend")
	u.check(_gap.entries == 0 and _gap.drive == 0.0 and _gap.strikes == 0, "gap remains still")
	for i in 220:
		_entry.advance(observer + Vector3.BACK * 3.0, STEP_SECONDS)
	var motion: Vector4 = _entry.material_override.get_shader_parameter(&"motion")
	u.check(_entry.drive == 0.0 and motion.w < 0.001 and not _entry.inside, "settled")
	var quiet: Image = _expose(_entry, "Quiet")
	u.check(
			_difference(quiet, still) < _difference(quiet, struck),
			"returns to original silhouette"
	)


func _strike(yard: Node) -> void:
	player.global_position = _entry.global_position + Vector3(0, 0.02, 1.9)
	_face(_entry.global_position + Vector3.UP * 1.35)
	var inventory: Node = player.weapons
	var blade: Resource = load("res://game/v2/weapons/chainsword.tres")
	var hits: int = _entry.strikes
	inventory._melee_cooldown = 0
	inventory.start_swing(blade)
	yard._physics_process(STEP_SECONDS)
	u.check(_entry.strikes == hits and yard._pending, "no early impact")
	inventory._update_swing(blade.hit_time + STEP_SECONDS)
	yard._physics_process(STEP_SECONDS)
	u.check(_entry.strikes == hits + 1 and not _entry.broken, "swing at authored contact time")
	inventory._update_swing(blade.swing_time)
	yard._physics_process(STEP_SECONDS)
	u.check(_entry.strikes == hits + 1 and _gap.strikes == 0, "one local response")

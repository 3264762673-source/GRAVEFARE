extends "res://tests/d54/m1_check.gd"
## Validate the real view rig, its teaching-only attachment and a frozen A/B render.

const ORIGINAL := "res://assets/models/WPN-RAIL/WPN-RAIL.tscn"
const DIAL := "res://game/induction/optic/StarDial.tscn"
const MARKER := "FIELD_ASTRAL_RESULT"
const SAMPLE_COUNT: int = 31
var dial: Node3D
var shell: ShaderMaterial
var ring: MeshInstance3D


func _run() -> void:
	u = Util.new(self)
	var suffix: String = _arg("suffix", "").validate_filename()
	if DisplayServer.get_name() == "headless":
		suffix += "_static"
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/astral" + suffix)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var model: PackedScene = load(DIAL)
	var prototype: Node3D = model.instantiate()
	var old: Node3D = load(ORIGINAL).instantiate()
	for key: String in ["Grip", "Support", "Muzzle", "ShellEject", "Slide", "Magazine"]:
		u.check(prototype.get_node(key).transform.is_equal_approx(old.get_node(key).transform), "socket " + key)
	u.data["old_meshes"] = old.find_children("*", "MeshInstance3D", true, false).size()
	u.data["new_meshes"] = prototype.find_children("*", "MeshInstance3D", true, false).size()
	u.check(u.data["new_meshes"] == 4 and u.data["old_meshes"] > 4, "four opaque draws")
	var material: ShaderMaterial = prototype.get_node("Reliquary").material_override
	u.check(material.shader.get_shader_uniform_list().size() >= 7, "shader parameters")
	for part: MeshInstance3D in prototype.find_children("*", "MeshInstance3D", true, false):
		u.check(part.layers == 2 and part.cast_shadow == 0 and part.mesh.get_surface_count() == 1, part.name)
		u.check(part.material_override == material, "shared palette " + part.name)
	prototype.free()
	old.free()
	if DisplayServer.get_name() == "headless":
		u.finish("FIELD_ASTRAL_STATIC_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for frame in 800:
		if not game.boot_loading():
			break
		await process_frame
	game.touch.force_visible = true
	game.start_induction()
	player = game.player
	level = game.level
	mission = level.get_node("Mission")
	intent = player.intent
	await u.frames(22)
	level.get_node("Orders").skip()
	player.call(&"set_input_owner", &"script")
	await u.frames(7)
	intent.weapon_cycle = 1
	await u.frames(30)
	dial = player.view_model.weapon_model
	u.check(dial.scene_file_path == DIAL, "held in field loadout")
	if dial.scene_file_path != DIAL:
		u.finish(MARKER)
		return
	ring = dial.get_node("Slide/Orrery")
	shell = ring.material_override
	u.check(shell != material, "per-instance pulse")
	u.check(ring.is_visible_in_tree() and dial.get_node("Slide/Core").is_visible_in_tree(), "orb and ring visible")
	var angle: float = ring.rotation.z
	await u.frames(14)
	u.check(absf(angle_difference(angle, ring.rotation.z)) > 0.005, "idle rotation")
	var screen: Vector2 = player.camera.unproject_position(ring.global_position) / root.get_visible_rect().size
	u.data["ring_center"] = str(screen)
	u.data["resolution"] = str(root.size)
	u.check(screen.x > 0.56 and screen.x < 0.88 and screen.y > 0.26 and screen.y < 0.95, "clear of reticle")
	var swap: Rect2 = game.touch.button(&"swap").get_global_rect()
	var clearance: float = INF
	for i in 24:
		var edge: Vector3 = ring.to_global(Vector3.RIGHT.rotated(Vector3.BACK, i * TAU / 24.0) * 0.06)
		var pixel: Vector2 = player.camera.unproject_position(edge)
		clearance = minf(clearance, pixel.distance_to(swap.get_center()) - swap.size.x * 0.5)
	u.data["swap_clearance"] = clearance
	u.check(clearance > 0.0, "swap does not cover the ring")
	await _compare()
	intent.aim = true
	await u.frames(7)
	await u.screenshot("fold")
	await u.frames(13)
	await u.screenshot("scoped")
	u.check(player.can_use_scope() and player.camera.aim_amount() > 0.97, "real focus")
	u.check(not ring.is_visible_in_tree() and not dial.get_node("Slide/Core").is_visible_in_tree(), "optics take over")
	intent.aim = false
	await u.frames(27)
	u.check(ring.is_visible_in_tree() and dial.get_node("Slide/Core").is_visible_in_tree(), "ring returns")
	intent.fire_pressed = true
	intent.fire = true
	await u.frames(3)
	intent.fire = false
	await u.screenshot("flash")
	u.check(float(shell.get_shader_parameter(&"pulse")) > 0.1, "pulse on actual shot")
	await u.frames(86)
	u.check(float(shell.get_shader_parameter(&"pulse")) < 0.01, "pulse recovers")
	intent.reload = true
	var min_charge: float = 1.0
	for frame in 184:
		await physics_frame
		var charge: float = shell.get_shader_parameter(&"charge")
		if min_charge > 0.1 and charge <= 0.1:
			await u.screenshot("eclipse")
		min_charge = minf(min_charge, charge)
	u.check(min_charge < 0.1, "light follows moving cell")
	u.check(float(shell.get_shader_parameter(&"charge")) > 0.99 and not player.weapons.reloading, "light recovers")
	await u.screenshot("recovered")
	intent.weapon_cycle = 1
	await u.frames(25)
	u.check(not is_instance_valid(dial), "swapped out")
	game.open_main_menu()
	await u.frames(6)
	u.finish(MARKER)


func _compare() -> void:
	var old: Node3D = load(ORIGINAL).instantiate()
	paused = true
	dial.get_parent().add_child(old)
	player.view_model._apply_view_materials(old)
	old.transform = dial.transform
	var view: RID = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var angle: float = ring.rotation.z
	for label: String in ["before", "after"]:
		dial.visible = label == "after"
		old.visible = not dial.visible
		var calls: Array[int] = []
		var cpu: Array[float] = []
		var gpu: Array[float] = []
		for frame in 7:
			await RenderingServer.frame_post_draw
		for frame in SAMPLE_COUNT:
			await RenderingServer.frame_post_draw
			calls.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view))
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
		calls.sort()
		cpu.sort()
		gpu.sort()
		var mid: int = SAMPLE_COUNT >> 1
		u.data[label] = {"draws": calls[mid], "cpu_ms": cpu[mid], "gpu_ms": gpu[mid]}
		print("FIELD_ASTRAL ", label, " ", u.data[label])
		await u.screenshot(label)
	RenderingServer.viewport_set_measure_render_time(view, false)
	u.check(u.data.after.draws < u.data.before.draws, "draw call reduction")
	u.check(is_equal_approx(angle, ring.rotation.z), "animation pauses")
	old.queue_free()
	paused = false

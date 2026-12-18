extends "res://tests/seven/line_fittings.gd"
## Compare the fixed castings with the same live machines in place. Run
## rendered with CHECK_OUT and tier=medium or tier=low. Pass images for A/Bs.

const WORKS_VIEWS: Dictionary = {
	"pier": [Vector3(15.22, 3.68, 46.81), Vector3(12.0, 3.2, 41.0)],
	"approach": [Vector3(7.52, 1.68, 39.75), Vector3(-2.21, 1.58, 39.69)],
	"strainer": [Vector3(3.69, 1.68, 42.31), Vector3(0.06, 1.93, 43.3)],
	"tunnel": [Vector3(-2.24, 1.67, 37.28), Vector3(-2.23, 1.81, 17.91)],
	"collar": [Vector3(-2.77, 1.67, 31.62), Vector3(-1.36, 2.37, 29.67)],
	"return": [Vector3(-4.74, 1.67, 14.897), Vector3(-3.71, 2.33, 20.61)],
	"low": [Vector3(4.5, 1.68, 5.14), Vector3(4.5, 1.43, 1.85)],
	"ramp": [Vector3(23.81, 3.68, 46.48), Vector3(31.7, 5.63, 45.91)],
	"cheek": [Vector3(28.7, 5.03, 46.93), Vector3(27.16, 4.46, 43.14)],
	"landing": [Vector3(34.03, 6.71, 13.51), Vector3(27.1, 6.3, 11.12)],
	"high": [Vector3(27, 6.69, 13.5), Vector3(27, 6.51, 10.15)],
	"flange": [Vector3(28.32, 6.68, 11.48), Vector3(27.69, 6.19, 9.77)],
}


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
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(2)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 2
		u.check(live, "foundry loaded")
		if live:
			await _inspect_works()
		game.open_main_menu()
		await u.frames(6)
	u.finish("WORKS_FITTINGS_RESULT")


func _inspect_works() -> void:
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
	u.check(released and game.graphics.tier == _grade, "live foundry handover")
	u.check(stager.is_done(), "foundry staging complete")
	var iron: Node3D = level.get_node_or_null("WorksIron")
	u.check(is_instance_valid(iron) and iron.is_visible_in_tree(), "foundry castings present")
	if not released or not is_instance_valid(iron):
		return
	u.check(iron.get_child_count() == 4 and iron.get_script() == null, "four fixed batches")
	var triangles: int = 0
	for part: Node in iron.get_children():
		triangles += _check_batch(part)
	u.check(triangles > 0 and triangles <= 12000, "foundry triangle budget")
	u.data["WorksIron"] = { "batches": iron.get_child_count(), "triangles": triangles }
	_check_anchors(iron)
	var original: Transform3D = camera.global_transform
	paused = true
	for label: String in WORKS_VIEWS:
		var view: Array = WORKS_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		await _pair(iron, camera, label)
	camera.global_transform = original
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(iron.is_visible_in_tree() and camera.is_current(), "foundry view restored")


func _check_anchors(iron: Node3D) -> void:
	var cradles: MultiMeshInstance3D = iron.get_node("ValveCradles")
	var ribs: MultiMeshInstance3D = iron.get_node("TunnelRibs")
	u.check(cradles.multimesh.instance_count == 2, "both saddles share a single casting")
	u.check(ribs.multimesh.instance_count == 7, "all tunnel supports share a single casting")
	for index in 2:
		var nameplate: String = "high" if index == 0 else "low"
		var valve: Node3D = level.get_node("Machines/Valve_" + nameplate)
		var anchor: Transform3D = (
				cradles.global_transform
				* cradles.multimesh.get_instance_transform(index)
		)
		u.check(anchor.is_equal_approx(valve.global_transform), nameplate + " seated on plinth")
		u.check(valve.has_node("PressureReader") and valve.has_node("Wheel"), nameplate + " live")
	var model: ArrayMesh = ribs.multimesh.mesh as ArrayMesh
	for index in ribs.multimesh.instance_count:
		var support: Transform3D = (
				ribs.global_transform
				* ribs.multimesh.get_instance_transform(index)
		)
		var volume: AABB = support * model.get_aabb()
		u.check(volume.position.z >= 10.0 and volume.end.z < 38.0, "clear of both tunnel mouths")

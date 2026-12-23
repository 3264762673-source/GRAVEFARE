extends "res://tests/seven/derelict.gd"
## Fixed first-person material survey, run with a private CHECK_OUT and profile.
## Optional -- chapter=1 or chapter=4, tier=high, input=touch, hud=on.
## Entry uses the live spawn. Other poses are stationary inspections, not a run.

const STATIONS := {
	1: {
		"pipes": [Vector3(29.1, 0, 57.9), 1.18, -0.19],
		"hatch": [Vector3(30.9, 0, 57.45), -1.28, -0.12],
		"ceiling": [Vector3(30, 0, 58.2), -0.29, 0.69],
		"floor": [Vector3(29.2, 0, 56.3), 0.44, -0.8],
		"joint": [Vector3(30.3, 0, 53.6), 0.14, 0.01],
		"arch": [Vector3(30, 0, 48.9), 0.0, 0.19],
	},
	4: {
		"index": [Vector3(1.8, 0, 19), 1.7, 0.07],
		"files": [Vector3(-3.6, 0, 20.1), 1.57, 0.05],
		"ramp": [Vector3(2.9, 0, 24.8), -0.35, 0.14],
		"top": [Vector3(5.2, 5, 11), 0.45, -0.32],
		"gate": [Vector3(0, 0, 8.4), PI, -0.05],
		"lift": [Vector3(-0.5, 0, 11.2), -1.83, -0.55],
		"rail": [Vector3(0.7, 0, 11.6), 1.43, -0.25],
		"bottom": [Vector3(-4.7, -5, 2.0), -1.12, 0.28],
		"cylinder": [Vector3(0, -5, 1.91), 0.0, -0.16],
		"shutter": [Vector3(-7.52, -5, -2.68), 2.26, -0.09],
		"landing": [Vector3(0, -5, 6.4), PI, 0.12],
		"exit": [Vector3(0, 0, 16.3), 0.0, 0.04],
	},
}


func _views_to_capture() -> Dictionary:
	var selection: String = _arg("chapter", "14")
	var views: Dictionary = {}
	for chapter: int in STATIONS:
		if str(chapter) in selection:
			views[chapter] = STATIONS[chapter]
	u.check(not views.is_empty(), "chapter 1 or 4 selected")
	return views


func _result_marker() -> String:
	return "FIELD_WEAR_RESULT"


func _check_scenery(ruin: Node3D, chapter: int) -> void:
	super._check_scenery(ruin, chapter)
	if chapter == 1:
		_check_batch_wear("Generated/Navigation/SouthPassage", 37)
		_check_finish("Generated/Navigation/Walls/Wall_8_15_2_1/Mesh")
		_check_finish("Generated/Ceilings/Ceil_9_15/Mesh")
	else:
		_check_batch_wear("Generated/Navigation/Structure", 84)
		for path: String in [
				"ArchiveMarks/WallFiles/Cases", "ArchiveMarks/WallFiles/Trays",
				"ArchiveMarks/WallFiles/Handles", "ArchiveVault/Ironwork/Landing",
				"ArchiveVault/Ironwork/Ledger", "ArchiveVault/DryWall",
				"Machines/LiftCar/Deck", "Machines/LiftCar/ArchiveCage/Rails",
				"Machines/LastRamp/Plate", "Machines/Grate/Bar_0",
				"Machines/RelicCore/Plinth", "LandingGate/Grille"]:
			_check_finish(path)
	if _arg("hud", "off") == "off":
		game._set_gameplay_hud_visible(false)


# Inspect the live material, including inherited mesh surfaces and batched
# fittings. Resource declarations alone will miss a stale scene override.
func _check_batch_wear(path: String, minimum: int) -> void:
	var count := 0
	for part: GeometryInstance3D in level.get_node(path).find_children("*", "GeometryInstance3D", true, false):
		if part.is_visible_in_tree() and (part is MeshInstance3D or part is MultiMeshInstance3D):
			count += _check_finish(str(level.get_path_to(part)))
	u.check(count >= minimum, "%s surveyed %d surfaces" % [path, count])


func _check_finish(path: String) -> int:
	var part := level.get_node(path) as GeometryInstance3D
	var mesh: Mesh = part.mesh if part is MeshInstance3D else part.multimesh.mesh
	for i in mesh.get_surface_count():
		var surface := part.material_override
		if not surface:
			surface = part.get_active_material(i) if part is MeshInstance3D else mesh.surface_get_material(i)
		var paint := surface as ShaderMaterial
		var active := paint != null and paint.get_shader_parameter(&"scale_map") is Texture2D
		if active and paint.shader.resource_path.ends_with("/livery.gdshader"):
			active = paint.get_shader_parameter(&"field_wear") > 0.0
		if active and paint.shader.resource_path.ends_with("/fittings.gdshader"):
			active = paint.get_shader_parameter(&"archive_wear") == true
		u.check(active, "wear on %s surface %d" % [path, i])
	return mesh.get_surface_count()


func _record(tag: String) -> void:
	player.reset_physics_interpolation()
	await super._record(tag)
	if DisplayServer.get_name() != "headless":
		u.check(FileAccess.file_exists(u.out_dir.path_join(tag + ".png")), "saved " + tag)

extends "res://tests/d54/m1_check.gd"
## Sample the same sightlines before and after each lighting pass.

const SIGHTS := {
	"entry": [Vector3(28.5, 1.61, 43.5), Vector3(29.78, 2.18, 11.8), 74.0],
	"aisle": [Vector3(27, 1.6, 36), Vector3(30, 5.61, 10), 62.0],
	"bell": [Vector3(30, 1.6, 23), Vector3(30, 5.64, 8), 53.0],
	"east": [Vector3(21.14, 1.63, 31), Vector3(38, 6.4, 22), 65.0],
	"arch": [Vector3(28.5, 1.6, 43), Vector3(30.6, 9.4, 19), 78.0],
	"bridge": [Vector3(32.5, 1.6, 29), Vector3(30.0, 0.8, 19), 58.0],
	"relay": [Vector3(30, 1.6, 15), Vector3(30, 6.05, 8), 46.0],
	"back": [Vector3(30, 1.66, 12), Vector3(29, 3, 38), 72.0],
	"flood": [Vector3(26.6, 1.68, 27.48), Vector3(25.0, -2.6, 23.06), 69.0],
	"gauge": [Vector3(34.8, 1.62, 39.866), Vector3(37.68, 2.3, 36.0), 53.0],
	"turn": [Vector3(13.0, 1.63, 39.5), Vector3(10.4, 2.0, 26), 67.0],
}


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/atrium")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "requires a renderer")
		u.finish("FIELD_ATRIUM_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for i in 900:
		if not game.boot_loading():
			break
		await process_frame
	game.start_induction()
	level = game.level
	var film: Node = level.get_node("Orders")
	var cutoff: int = Time.get_ticks_msec() + 12000
	while film.active and Time.get_ticks_msec() < cutoff:
		await process_frame
		film.skip()
	u.check(not film.blocks_play(), "unobstructed gameplay")
	await u.frames(4)
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	var rig: Node3D = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate()
	level.add_child(rig)
	var lens: Camera3D = rig.get_node("Camera") as Camera3D
	lens.make_current()
	paused = true
	var bell: Node3D = level.get_node("Belfry/Bell")
	var display: Array[Dictionary] = []
	var batch: Node = level.get_node("FieldQuality/StaticBatches")
	print("ATRIUM_GEOMETRY ", batch.sources.size(), " sources, ", batch.batches.size(), " batches")
	u.data["batches"] = batch.batches.size()
	for label: String in SIGHTS:
		var shot: Array = SIGHTS[label]
		lens.fov = shot[2]
		lens.look_at_from_position(shot[0], shot[1], Vector3.UP)
		await u.frames(8)
		await RenderingServer.frame_post_draw
		var pin: Vector3 = bell.aim_point()
		var point: Vector2 = (
				lens.unproject_position(pin)
				/ lens.get_viewport().get_visible_rect().size
		)
		var calls: int = root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
		)
		var tris: int = root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE,
				Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
		)
		display.append({ "name": label, "calls": calls, "prim": tris, "pin": str(point) })
		if label in ["entry", "aisle", "bell", "relay"]:
			u.check(
					not lens.is_position_behind(pin)
					and point.x > 0.34
					and point.x < 0.71
					and point.y > 0.10
					and point.y < 0.8,
					"bell in frame " + label
			)
		await u.screenshot(label)
	u.data["display"] = display
	paused = false
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_ATRIUM_RESULT")

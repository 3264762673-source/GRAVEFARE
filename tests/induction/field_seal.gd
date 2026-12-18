extends "res://tests/d54/m1_check.gd"
## Verify that an interrupted rehearsal cannot leave a hidden actor or a
## shortened film lens. Also capture the chest-to-title match in both directions.


func _run() -> void:
	u = Util.new(self)
	u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/seal").path_join(str(root.size.x))
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "seal requires a renderer")
		u.finish("FIELD_SEAL_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	game.touch.force_visible = true
	game.start_induction()
	var veil: CanvasLayer = game.get_node_or_null("BootVeil")
	u.check(veil == null or not veil.visible, "no overlapping boot title")
	level = game.level
	player = game.player
	var shot: Node = level.get_node("Orders")
	var seal: Control = shot.get_node("HudLayer/Film/Seal")
	var lens: Camera3D = shot.get_node("Camera")
	var far_plane: float = lens.far
	var last: float = 0.0
	for i in 60:
		await process_frame
		if not shot.preparing:
			break
		if shot._lead_frame == 0:
			continue
		u.check(seal.visible and seal._progress >= last, "real preparation progress %d" % i)
		last = seal._progress
		if shot._lead_frame in [2, 7, 12]:
			u.screenshot("title_%d" % shot._lead_frame)
	u.check(last > 0.99 and shot.active and not shot.preparing, "fully wound")
	shot.set_process(false)
	for t: float in [0.0, 0.043, 0.08, 0.25]:
		shot._sample(t)
		await u.frames(2)
		u.check(seal.visible == (t < 0.115), "opens onto the actor")
		await u.screenshot("entry_%03d" % roundi(t * 1000.0))
	shot.play_order(12, player)
	for t: float in [0.74, 0.91, 0.98]:
		shot._sample(t)
		await u.frames(2)
		u.check(seal.visible == (t > 0.85), "outro seal")
		await u.screenshot("exit_%03d" % roundi(t * 1000.0))
	shot.play_order(5, player)
	shot._sample(0.78)
	await u.frames(2)
	u.check(not seal.visible, "no seal on inserts")
	u.check(shot._shade.texture == shot.bridge_shade, "capstan above caption is exposed")
	await u.screenshot("bridge")
	# A new first frame must not depend on the previous rehearsal finishing.
	shot._first_cut = true
	shot.play_order(0, player)
	u.check(shot._shade.texture == shot._normal_shade, "normal title backdrop restored")
	for i in 5:
		shot._prepare_opening()
	u.check(lens.far < far_plane and not shot._rig.visible, "interrupted depth pass")
	shot.play_order(1, player)
	u.check(is_equal_approx(lens.far, far_plane) and shot._reveal_at.is_empty(), "full lens restored")
	u.check(shot._rig.is_visible_in_tree() and shot._badge.is_visible_in_tree(), "full actor restored")
	u.check(not seal.visible and not shot.preparing, "no stale overlay")
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_SEAL_RESULT")

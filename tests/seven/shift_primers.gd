extends "res://tests/d54/m1_check.gd"
## Rendered only. Verify a chapter title uses its own hidden stage and
## reaches the player without issuing a live effect or an additional light.


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/primers")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	u.check(DisplayServer.get_name() != "headless", "rendered stage required")
	if DisplayServer.get_name() != "headless":
		await _inspect_titles()
	u.finish("SHIFT_PRIMERS_RESULT")


func _inspect_titles() -> void:
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.can_save = false
	game.graphics.apply(StringName(_arg("tier", "low")))
	await load("res://tests/seven/night_ticket.gd").open(game)
	var selection: int = _arg("chapter", "0").to_int()
	u.check(selection >= 0 and selection <= 5, "known chapter")
	for index: int in [1, 2, 3, 4, 5]:
		if selection != 0 and selection != index:
			continue
		await game.start_induction(index)
		level = game.level
		u.check(is_instance_valid(level) and game.is_field_level(), "chapter %d" % index)
		if is_instance_valid(level) and game.is_field_level():
			await _inspect_stage(index)
		game.open_main_menu()
		await u.frames(6)


func _inspect_stage(index: int) -> void:
	var stage: Node3D = load("res://effects/field_prewarm/stage.gd").find(level)
	var expected: String = "RuntimeMonsterPrewarm" if index == 5 else "MonsterPrewarm"
	var label: String = str(index) + " "
	u.check(stage == level.get_node_or_null(expected) and stage != null, label + "offstage camera")
	if stage == null:
		return
	var rack: Node3D = game.get_node("StrikeRack")
	var edge: Node3D = game.get_node("FieldEdge")
	var pressure: Node3D = level.get_node("GreyBlast")
	var warning: Node3D = level.get_node("FieldWarning")
	var start: int = rack.placements
	for tick in 420:
		await process_frame
		if stage.done:
			break
	u.check(stage.done and not stage.is_processing(), label + "stage complete")
	u.check(warning._stage == stage and warning._spark_variant != null, label + "warning")
	u.check(rack.primed == 3 and not rack._sample.visible, label + "three strike surfaces")
	u.check(rack.placements == start, label + "no impact receipt")
	u.check(edge.primed == (2 if index == 1 else 3), label + "local flash")
	u.check(edge.surface_draws == 4 and not edge._dust.emitting, label + "particles and rim")
	u.check(pressure._primed and pressure._glint_ready and pressure._trace_ready, label + "blast")
	u.check(pressure._thin_ready and pressure._deep_ready, label + "both relay variants")
	# The shared root may draw one ordinary 2 m release under the hall as
	# part of D50. Field prewarm must not issue another or start a scan.
	var offstage: int = 0
	for jet: Node3D in pressure.slots:
		u.check(not jet.has_pulse(), label + "silent relay")
		if jet.is_active():
			offstage += 1
			var intended: Vector3 = level.global_position + Vector3.DOWN * 40.0
			u.check(jet.global_position.is_equal_approx(intended), label + "below floor")
			u.check(jet._radius == 2.0, label + "known root sample")
		else:
			u.check(not jet._pulse.visible, label + "dormant light")
	u.check(offstage <= 1, label + "no additional samples")
	u.data[str(index)] = {
		"stage": stage.name, "frames": stage.drawn.size(), "strikes": rack.primed,
		"flash": edge.primed, "surfaces": edge.surface_draws, "thin": pressure._thin_ready,
		"deep": pressure._deep_ready, "under_hall": offstage,
	}
	var orders: Node = level.get_node("Orders")
	for frame in 300:
		await process_frame
		orders.skip()
		if not orders.active:
			break
	u.check(not orders.active and not paused, label + "player released")

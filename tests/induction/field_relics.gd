extends "res://tests/d54/m1_check.gd"
## Inspect loaded triggers, single-surface display meshes, use and teardown.


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/relics")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "requires drawing")
		u.finish("FIELD_RELIC_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	while game.boot_loading():
		await process_frame
	var prior: int = AudioServer.get_bus_effect_count(0)
	var volume: float = AudioServer.get_bus_volume_db(0)
	game.touch.force_visible = true
	game.start_induction()
	level = game.level
	player = game.player
	mission = level.get_node("Mission")
	await u.frames(25)
	level.get_node("Orders").skip()
	await u.frames(12)
	await u.screenshot("opening")
	var ceiling: AudioEffect = level.get_node("FieldSound").get("ceiling")
	u.check(AudioServer.get_bus_effect_count(0) == prior + 1 and AudioServer.get_bus_effect(0, prior) == ceiling, "one field limiter")
	u.check(ceiling != null and is_equal_approx(float(ceiling.get("ceiling_db")), -2.5), "mix headroom")
	u.check(is_equal_approx(AudioServer.get_bus_volume_db(0), volume), "player master volume unchanged")
	_check_set("Arsenal", "Pad", "Meridian", 10)
	_check_set("Supplies", "Model", "Votive", 5)
	var base: Area3D = level.get_node("Arsenal/Pickup_glock17")
	var bottle: Area3D = level.get_node("Supplies/HealthGallery")
	var rig: Node3D = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate() as Node3D
	level.add_child(rig)
	var lens: Camera3D = rig.get_node("Camera")
	lens.make_current()
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	for item: Area3D in [base, bottle]:
		lens.global_position = item.global_position + Vector3(1.14, 1.15, 1.24)
		lens.look_at(item.global_position + Vector3.UP * 0.32)
		await u.frames(10)
		await u.screenshot(String(item.name))
	u.check(base.try_collect(player) and player.weapons.has_weapon(&"glock17"), "original grant")
	var health: float = player.health
	u.check(bottle.try_collect(player) and player.health > health, "original healing")
	await u.frames(5)
	u.check(not is_instance_valid(base) and not is_instance_valid(bottle), "no abandoned display")
	await _enter(false)
	await u.frames(10)
	u.check(level.get_node("Arsenal/Pickup_glock17/Pad/Model").visible, "original pickup restored")
	u.check(level.get_node("Supplies/HealthGallery/Model/Model").visible, "original bottle restored")
	u.check(not level.has_node("FieldRelics"), "no fittings on campaign")
	u.check(AudioServer.get_bus_effect_count(0) == prior, "campaign mix restored")
	u.finish("FIELD_RELIC_RESULT")


func _check_set(path: String, parent: String, key: String, count: int) -> void:
	var seen: int = 0
	for item: Area3D in level.get_node(path).get_children():
		var mount: Node3D = item.get_node(parent)
		var piece: MeshInstance3D = mount.get_node_or_null(key) as MeshInstance3D
		if piece == null:
			continue
		seen += 1
		u.check(piece.is_visible_in_tree() and not mount.get_node("Model").visible, key + " visible")
		u.check(piece.mesh.get_surface_count() == 1 and piece.get_active_material(0) != null, key + " single surface")
		u.check(item.monitoring and not item.get_node("Shape").disabled, key + " trigger active")
		u.check(mount.get_node("Glow").distance_fade_enabled, key + " light budget")
	u.check(seen == count, key + " mounted %d/%d" % [seen, count])

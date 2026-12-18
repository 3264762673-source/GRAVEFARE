extends "res://tests/d54/m1_check.gd"
## Exercise the shared kill effects through a real lesson and campaign handoff.

var _punch: CanvasLayer
var _gore: Node3D
var _lens: ShaderMaterial
var _skin: Node
var _views: Array[MeshInstance3D] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/shards/review")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	game.touch.force_visible = true
	_punch = game.get_node("EffectsDirector/ShotPunch")
	_gore = game.get_node("EffectsDirector/Gore")
	_lens = _punch.get_node("Effect").material
	var old_profile: Array = _profile()
	var old_set: Resource = _gore.gib_set
	game.start_induction()
	level = game.level
	player = game.player
	mission = level.get_node("Mission")
	intent = player.get("intent")
	await u.frames(26)
	level.get_node("Orders").skip()
	player.set_input_owner(&"script")
	await u.frames(20)
	u.check(_punch.big_flash == 0.0, "no full-frame white flash")
	u.check(_punch.big_blur > 0.0 and _punch.big_blur < 0.6, "short radial pulse retained")
	u.check(_lens.get_shader_parameter(&"samples") == 6, "mobile lens sample budget")
	u.check(_lens.get_shader_parameter(&"clear_radius") > 0.15, "wider clear target")
	u.check(_gore.gib_set == old_set, "original breakage profile stays untouched")
	_skin = level.get_node("FieldShards")
	var director: Node = game.get_node("EffectsDirector")
	u.check(director.has_provider(&"fragment_skin"), "physical shell profile available")
	u.check(director.has_provider(&"glitch_shards"), "campaign glyph provider preserved")
	_check_shapes()
	var previous: StringName = game.graphics.setting
	await _execute()
	for tier: StringName in [&"low", &"medium", &"high"]:
		game.graphics.apply(tier)
		await u.frames(4)
		await _burst(&"xeno", _skin.hunter, tier)
	await _burst(&"spitter", _skin.spitter, &"high")
	await _burst(&"bloater", _skin.bloater, &"high")
	await _burst(&"elite", _skin.elite, &"high")
	game.graphics.apply(previous)
	_views.assign(_skin._original_mesh.keys())
	var original_mesh: Dictionary = _skin._original_mesh.duplicate()
	var original_material: Dictionary = _skin._original_material.duplicate()
	game.open_main_menu()
	await u.frames(8)
	u.check(paused and menus.main_menu_visible(), "paused under the menu")
	await _enter(false)
	await u.frames(8)
	u.check(not player.field_mode, "original D54 campaign resumed")
	u.check(_profile() == old_profile, "all shared lens parameters restored")
	u.check(_gore.gib_set == old_set and _gore._d54(), "original D54 materials retained")
	u.check(not is_instance_valid(_skin), "lesson skin released")
	u.check(not director.has_provider(&"fragment_skin"), "lesson skin unregistered")
	u.check(director.has_provider(&"glitch_shards"), "campaign glyph provider restored")
	u.check(_gore.stats().gibs_in_use == 0, "old fragments recycled")
	var restored: bool = not _views.is_empty()
	for view: MeshInstance3D in _views:
		restored = restored and view.mesh == original_mesh[view]
		restored = restored and view.material_override == original_material[view]
	u.check(restored, "parked views release all lesson pieces and materials")
	await _burst(&"xeno", null, &"campaign")
	_gore.clear()
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_SHARDS_RESULT")


func _profile() -> Array:
	return [
		_punch.big_flash,
		_punch.big_time,
		_punch.big_blur,
		_punch.big_aberration_px,
		_lens.get_shader_parameter(&"clear_radius"),
		_lens.get_shader_parameter(&"samples"),
	]


func _check_shapes() -> void:
	u.check(_skin._skins.size() == 9, "complete shell library")
	var triangles: int = 0
	for source: Mesh in _skin._skins:
		var piece: Mesh = _skin._skins[source]
		var faces: int = piece.get_faces().size() / 3
		triangles += faces
		u.check(piece.get_surface_count() == 1, "single surface " + piece.resource_path)
		u.check(faces >= 24 and faces <= 112, "triangle cap " + piece.resource_path)
		var margin: Vector3 = source.get_aabb().size - piece.get_aabb().size
		u.check(margin[margin.min_axis_index()] >= -0.0001, "reduced span " + piece.resource_path)
	u.data["unique_triangles"] = triangles


func _execute() -> void:
	var victim: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 1.8,
			&"xeno",
			&"test",
			false
	)
	_face(victim.aim_point())
	victim.stagger_for(5.0)
	await u.frames(6)
	u.check(player.weapons.fire_execution_target() == victim, "real execution offered")
	var first_draw: int = -1
	var lens_flash: float = 0.0
	var peak: float = 0.0
	var rounds: int = player.weapons.rounds()
	intent.fire_pressed = true
	for i in 128:
		await process_frame
		var flash: float = _lens.get_shader_parameter(&"flash")
		lens_flash = maxf(lens_flash, flash)
		peak = maxf(peak, game._v2_post_fx.flash_level())
		if first_draw < 0 and not _skin._original_mesh.is_empty():
			first_draw = i
		if first_draw >= 0 and i - first_draw in [0, 2, 6, 12, 22]:
			u.screenshot("strike_%02d" % (i - first_draw))
		if first_draw >= 0 and i > first_draw + 24 and not player.locked:
			break
	u.check(first_draw > 0 and not player.locked, "confirmed burst and release")
	u.check(lens_flash == 0.0 and peak == 0.0, "no white sheet on execution")
	u.check(player.weapons.rounds() == rounds, "execution spent no ammunition")
	u.data["strike_frame"] = first_draw
	u.data["strike_peak"] = [lens_flash, peak]


func _burst(kind: StringName, paint: Material, tier: StringName) -> void:
	var tag: String = "%s_%s" % [kind, tier]
	_gore.clear()
	var enemy: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 2.3,
			kind,
			&"test",
			false
	)
	_face(enemy.aim_point())
	enemy.set_physics_process(false)
	enemy.hide()
	await u.frames(3)
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = player
	info.target = enemy
	info.position = enemy.aim_point()
	info.direction = Vector3.FORWARD
	info.killed = true
	info.tier = 4
	info.distance = 2.3
	_gore.play_kill(enemy, info)
	await u.frames(2)
	var views: int = 0
	var correct: bool = true
	var proxies: bool = true
	var original: Resource = _gore.gib_set
	var shapes: Array = [original.torso_shape, original.arm_shape, original.leg_shape]
	shapes.append_array(original.chunk_shapes)
	for body: RigidBody3D in _gore.get_node("Gibs").get_children():
		if not body.is_in_use():
			continue
		views += 1
		var view: MeshInstance3D = body.mesh_instance
		proxies = proxies and shapes.has(body.collision.shape)
		proxies = proxies and body.collision_layer == 32 and body.collision_mask == 1
		proxies = proxies and body.linear_velocity.is_finite()
		if paint != null:
			(
					correct
			) = correct and _skin._skins.values().has(view.mesh) and view.material_override == paint
		else:
			correct = correct and view.mesh.resource_path.begins_with("res://effects/gore/meshes/")
			(
					correct
			) = (
					correct
					and view
					.material_override
					.shader
					.resource_path
					.ends_with("gore_faceted.gdshader")
			)
	u.check(correct, "matching pieces and pigment " + tag)
	u.check(proxies, "shared body proxies " + tag)
	var expected: int = 5 + maxi(1, roundi(_gore.burst_chunk_count * _gore._budget_scale))
	u.check(views == expected and views <= _gore.stats().gib_limit, "exact pool budget " + tag)
	u.data[tag] = views
	await u.frames(5)
	await u.screenshot(tag)
	enemy.queue_free()
	await u.frames(2)

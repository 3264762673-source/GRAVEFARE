extends "res://tests/induction/field_visual.gd"
## Controlled windups on real materials, with the player camera and touch HUD.
## No damage or pathfinding fixtures: field_threats checks real attack clocks.

const MARKER: String = "FIELD_PRESSURE_SIGNS_RESULT"

var _pool: Node3D
var _actors: Array[Node3D] = []
var _chapter: int
var _samples: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "rendered viewport and CHECK_OUT required")
		u.finish(MARKER)
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	game.graphics.apply(StringName(_arg("tier", "medium")))
	game.touch.force_visible = true
	game.touch.easy_fire = false
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		_chapter = chapter
		await _inspect()
		game.open_main_menu()
		await u.frames(6)
	u.data["samples"] = _samples
	u.data["viewport"] = str(root.size)
	u.finish(MARKER)


func _inspect() -> void:
	game.start_induction(_chapter)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	lens = player.camera
	_pool = level.get_node("FieldWarning")
	var enemies: Node = level.get_node("Enemies" if _chapter == 1 else "Encounters")
	u.check(_pool._enemies == enemies, "encounter root")
	var orders: Node = level.get_node("Orders")
	for i in 140:
		await process_frame
		orders.skip()
		if not orders.active:
			break
	mission.set_physics_process(false)
	mission._debuts = { &"spitter": true, &"bloater": true, &"elite": true }
	player.set_input_owner(&"script")
	var at: Vector3 = Vector3(30, 0, 39) if _chapter == 1 else Vector3(10, 0, 40)
	await _teleport(at, at + Vector3(0, 1.5, -3))
	u.check(not paused and lens.is_current() and game.touch.is_visible_in_tree(), "player view")
	u.check(not _pool.is_processing(), "pool idle")
	await _single("sweep", 2.12, 0.0)
	await _single("sweep", 2.64, 0.46)
	await _single("charge_windup", 6.6, 0.0)
	await _single("swell", 2.1, 0.0)
	await _single("pounce", 1.82, 0.0)
	await _single("spit", 8.1, 0.0)
	await _crowd()
	await _stack()
	await _cover()
	u.check(not _pool.is_processing(), "pool idle after release")


func _summon(action: String, offset: Vector3, yaw: float = 0.0) -> Node3D:
	var kind: StringName = &"elite"
	if action == "swell":
		kind = &"bloater"
	elif action == "pounce":
		kind = &"xeno"
	elif action == "spit":
		kind = &"spitter"
	var pos: Vector3 = player.global_position + offset
	pos.y = 0.0
	var actor: Node3D = mission._spawn_enemy(pos, kind, &"inspection", false)
	actor.set_physics_process(false)
	actor.rotation.y += yaw
	_actors.append(actor)
	match action:
		"swell":
			actor.start_swell()
		"pounce":
			actor.set_charger(true)
			actor._set_state(&"windup")
		"spit":
			actor._set_state(&"windup")
		_:
			actor._set_state(StringName(action))
	return actor


func _pose(actor: Node3D, phase: float) -> void:
	var span: float = actor.windup_time if actor.windup_time > 0.0 else actor.data.attack_windup
	actor._state_time = phase * span
	var anim: AnimationPlayer = actor.get_node("Model/AnimationPlayer")
	anim.seek(
			minf(anim.current_animation_length, actor._state_time * anim.get_playing_speed()),
			true
	)
	anim.pause()
	var ground: Node3D = actor.get_node_or_null("Warning") as Node3D
	if actor.has_method("warning"):
		ground = actor.warning()
	if ground != null and ground.visible:
		ground.set_process(false)
		ground._t = 0.0
		ground._process(span * phase)
	if actor.has_method("start_swell"):
		actor._show_swell(phase)


func _single(action: String, distance: float, yaw: float) -> void:
	var actor: Node3D = _summon(action, Vector3.FORWARD * distance, yaw)
	var aim: Vector3 = actor.global_position + Vector3.UP * actor.glow_height
	_face(aim)
	var tag: String = "%d_%s_%d" % [_chapter, action, roundi(yaw * 100)]
	for t: float in [0.19, 0.82]:
		_pose(actor, t)
		for i in 3:
			await RenderingServer.frame_post_draw
		if action == "sweep" and is_zero_approx(yaw) and t < 0.5:
			_check_flare(actor)
		var at: float = actor._state_time
		await _measure(tag + ("_early" if t < 0.5 else "_late"), actor)
		u.check(is_equal_approx(actor._state_time, at), tag + " held clock")
	if action in ["sweep", "swell", "charge_windup"] and is_zero_approx(yaw):
		await _ground(action, tag, actor)
	if action == "sweep":
		var fan: Node3D = actor.warning()
		u.check(fan.shape == &"fan", tag + " fan shape")
		u.check(
				fan.warning_state().size == Vector2.ONE * actor.sweep_radius,
				tag + " radius"
		)
		var basis: Basis = fan.global_basis
		paused = true
		await RenderingServer.frame_post_draw
		u.check(not _pool.visible, tag + " pause hides fins")
		paused = false
		await RenderingServer.frame_post_draw
		u.check(fan.global_basis.is_equal_approx(basis), tag + " pause stable")
	if action == "charge_windup":
		var strip: Node3D = actor.warning()
		var expected := Vector2(actor.charge_width, actor.charge_distance)
		u.check(strip.shape == &"line" and strip.warning_state().size == expected, "lane footprint")
		var previous: Array[Node3D] = _flares(actor)
		actor._set_state(&"charge")
		await RenderingServer.frame_post_draw
		u.check(strip.visible and strip.locked, "lane locked at launch")
		u.check(_active_pairs() == 0, "no repeated anticipation at launch")
		for glint: Node3D in _flares(actor):
			if glint not in previous:
				u.check(not glint.is_visible_in_tree(), "no launch flare")
	actor.end_telegraph()
	if action == "spit":
		actor._set_state(&"attack")
	await RenderingServer.frame_post_draw
	u.check(_active_pairs() == 0, tag + " no surplus contact")
	await _clear_subjects()


func _flares(actor: Node3D) -> Array[Node3D]:
	var found: Array[Node3D] = []
	var world: Node3D = game.get_node("EffectsDirector").world_root
	for effect: Node in world.get_children():
		if effect.scene_file_path == _pool.FLARE_SCENE and effect._follow == actor:
			found.append(effect)
	return found


func _check_flare(actor: Node3D) -> void:
	var glints: Array[Node3D] = _flares(actor)
	u.check(glints.size() == 1, "single sweep flare")
	if glints.is_empty():
		return
	var burst: Node3D = glints[0]
	var source: PackedScene = load(burst.scene_file_path)
	var legacy: Node3D = source.instantiate()
	u.check(burst.scale.is_equal_approx(Vector3.ONE * _pool.spark_scale), "local burst scale")
	u.check(burst.core_time < legacy.core_time, "short burst")
	for ray: MeshInstance3D in burst.get_children():
		var ink: StandardMaterial3D = ray.get_surface_override_material(0)
		var original: StandardMaterial3D = legacy.get_node(
				NodePath(ray.name)
		).get_surface_override_material(0)
		u.check(ink.billboard_keep_scale and not ink.no_depth_test, "narrow depth-tested streak")
		u.check(
				ink != original and original.no_depth_test and not original.billboard_keep_scale,
				"legacy burst intact"
		)
	legacy.free()


func _ground(action: String, tag: String, actor: Node3D) -> void:
	var floor_fx: Node3D
	var shape: int = 0
	if action == "swell":
		for node: Node in actor.get_parent().get_children():
			if node.scene_file_path.ends_with("/XenoBruteWarning.tscn") and node.follow == actor:
				floor_fx = node
				break
		shape = 2
	else:
		floor_fx = actor.warning()
		shape = 1 if action == "charge_windup" else 0
	u.check(is_instance_valid(floor_fx), tag + " owns a painted floor")
	if floor_fx == null:
		return
	var floor_mesh: MeshInstance3D = floor_fx.get_node("Mesh")
	var ink: ShaderMaterial = floor_mesh.material_override
	u.check(
			ink.shader.resource_path.ends_with("/field_warning/footprint.gdshader"),
			tag + " local ink"
	)
	u.check(ink.resource_local_to_scene, tag + " isolated footprint")
	u.check(ink.get_shader_parameter(&"shape_id") == shape, tag + " shape retained")
	var clock: float = actor.windup_time
	var aim: Vector3 = player.global_position + Vector3.FORWARD * 2.6
	_face(aim)
	floor_fx.set_process(false)
	var pose: Transform3D = floor_mesh.global_transform
	for t: float in [0.22, 0.82]:
		_pose(actor, t)
		floor_fx._t = 0.0
		floor_fx._process(t * clock)
		await RenderingServer.frame_post_draw
		var progress: float = ink.get_shader_parameter(&"progress")
		u.check(is_equal_approx(progress, t), tag + " painted progress")
		u.check(floor_mesh.global_transform.is_equal_approx(pose), tag + " fixed bounds")
		var path: String = tag + ("_floor22" if t < 0.5 else "_floor82")
		var shot: Image = root.get_texture().get_image()
		u.check(shot.save_png(u.out_dir.path_join(path + ".png")) == OK, tag + " ground evidence")
	_face(actor.global_position + Vector3.UP * actor.glow_height)


func _pair_for(actor: Node3D) -> Node3D:
	for pair: Node3D in _pool.get_children():
		if pair.actor == actor and pair.is_visible_in_tree():
			return pair
	return null


func _active_pairs() -> int:
	var n: int = 0
	for pair: Node3D in _pool.get_children():
		n += int(pair.is_visible_in_tree())
	return n


func _measure(tag: String, actor: Node3D) -> void:
	var pair: Node3D = _pair_for(actor)
	var row: Dictionary = { "tag": tag, "active": pair != null }
	_samples.append(row)
	var shot: Image = root.get_texture().get_image()
	u.check(shot.save_png(u.out_dir.path_join(tag + ".png")) == OK, "save " + tag)
	u.check(pair != null, tag + " finite presentation")
	if pair == null:
		return
	var ribbons: Array[MeshInstance3D] = [pair.get_node("Left"), pair.get_node("Right")]
	var layers: int = ribbons[0].layers
	var calls: int = _calls()
	for ribbon: MeshInstance3D in ribbons:
		ribbon.layers = 0
	await RenderingServer.frame_post_draw
	var off: Image = root.get_texture().get_image()
	row["extra_calls"] = calls - _calls()
	for ribbon: MeshInstance3D in ribbons:
		ribbon.layers = layers
	var count: Array[int] = []
	var contrast: Array[int] = []
	var separation: Array[float] = []
	for ribbon: MeshInstance3D in ribbons:
		var point: Vector2 = lens.unproject_position(ribbon.global_position)
		var view: Vector2 = root.get_visible_rect().size
		var uv: Vector2 = point / view
		var centre: Vector2 = uv * Vector2(shot.get_size())
		var tip: Vector2 = lens.unproject_position(ribbon.to_global(Vector3.UP * 0.5))
		var radius: float = point.distance_to(tip) * shot.get_height() / view.y
		var change: Vector2i = _ink(shot, off, centre, radius)
		count.append(change.x)
		contrast.append(change.y)
		separation.append(centre.distance_to(Vector2(shot.get_size()) * 0.5) / shot.get_height())
	row["lit"] = count
	row["contrast"] = contrast
	row["gap"] = separation
	var area: float = shot.get_height() * shot.get_height()
	u.check(count.min() >= maxf(6.0, area * 0.00012), tag + " visible contrast on both sides")
	# Light pixels alone miss the dark outline against steam. Balance uses
	# both signs of the same colour delta. Each wing still needs lit pixels.
	u.check(contrast.min() >= float(contrast.max()) * 0.65, tag + " balanced silhouette")
	u.check(separation.min() > 0.064, tag + " no reticle obstruction")
	u.check(ribbons[0].material_override == ribbons[1].material_override, tag + " shared ink")
	u.check(ribbons[0].material_override.resource_local_to_scene, tag + " independent clock")
	print("PRESSURE ", JSON.stringify(row))


func _ink(on: Image, off: Image, at: Vector2, radius: float) -> Vector2i:
	var total: Vector2i
	var dx: int = ceili(radius * 0.7)
	var dy: int = ceili(radius * 1.05)
	for y in range(maxi(0, int(at.y) - dy), mini(on.get_height(), int(at.y) + dy + 1)):
		for x in range(maxi(0, int(at.x) - dx), mini(on.get_width(), int(at.x) + dx + 1)):
			var now: Color = on.get_pixel(x, y)
			var old: Color = off.get_pixel(x, y)
			var change: float = maxf(now.r - old.r, maxf(now.g - old.g, now.b - old.b))
			if maxf(now.r, maxf(now.g, now.b)) > 0.62 and change > 0.25:
				total.x += 1
			var loss: float = maxf(old.r - now.r, maxf(old.g - now.g, old.b - now.b))
			if maxf(change, loss) > 0.25:
				total.y += 1
	return total


func _calls() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _crowd() -> void:
	_face(player.global_position + Vector3(0, 1.45, -4))
	var rear: Node3D = _summon("pounce", Vector3(0, 0, 2))
	_summon("swell", Vector3(2.4, 0, -3.3))
	_summon("pounce", Vector3(-2.2, 0, -3.7))
	var centre: Node3D = _summon("charge_windup", Vector3(0, 0, -5))
	for actor: Node3D in _actors:
		_pose(actor, 0.66)
	for i in 4:
		await RenderingServer.frame_post_draw
	var tag: String = "%d_crowd" % _chapter
	var row: Dictionary = {
		"tag": tag,
		"front": _pair_for(centre) != null,
		"back": _pair_for(rear) != null,
		"active": _active_pairs(),
	}
	_samples.append(row)
	print("PRESSURE ", JSON.stringify(row))
	var shot: Image = root.get_texture().get_image()
	shot.save_png(u.out_dir.path_join(tag + ".png"))
	u.check(_active_pairs() == 3, "bounded pool")
	var instances: Array[Material] = []
	for pair: Node3D in _pool.get_children():
		var left: MeshInstance3D = pair.get_node("Left")
		var right: MeshInstance3D = pair.get_node("Right")
		u.check(left.material_override not in instances, "independent group clocks")
		instances.append(left.material_override)
		for ribbon: MeshInstance3D in [left, right]:
			var point: Vector2 = lens.unproject_position(ribbon.global_position)
			for action: StringName in [&"melee", &"swap", &"fire", &"dodge", &"aim", &"reload"]:
				var button: Button = game.touch.button(action)
				u.check(
						not button.visible or not button.get_global_rect().has_point(point),
						tag + " clear of " + String(action)
				)
	u.check(row.front and not row.back, "front receives a visible pair")
	_face(rear.global_position + Vector3.UP)
	await RenderingServer.frame_post_draw
	u.check(_pair_for(rear) != null, "turn back without new event")
	if _pair_for(rear) != null:
		var ink: ShaderMaterial = _pair_for(rear).get_node("Left").material_override
		u.check(
				is_equal_approx(ink.get_shader_parameter(&"progress"), 0.66),
				"retained original windup"
		)
	await _clear_subjects()


func _stack() -> void:
	# In a doorway the farther attack may be completely behind a shoulder.
	# Only test its contrast after uncovering it. Also check that reassigning
	# its two strips does not reset the clock or inherit the closer profile.
	var near: Node3D = _summon("sweep", Vector3.FORWARD * 2.12)
	var far: Node3D = _summon("charge_windup", Vector3.FORWARD * 6.6)
	_face(near.global_position + Vector3.UP * near.glow_height)
	_pose(near, 0.62)
	_pose(far, 0.31)
	var tag: String = "%d_overlap" % _chapter
	for i in 3:
		await RenderingServer.frame_post_draw
	u.check(_active_pairs() == 2, tag + " two pressure clocks")
	await _measure(tag + "_near", near)
	near.hide()
	for i in 2:
		await RenderingServer.frame_post_draw
	u.check(_active_pairs() == 1 and _pair_for(near) == null, tag + " free hidden slot")
	await _measure(tag + "_far", far)
	var pair: Node3D = _pair_for(far)
	if pair != null:
		var ink: ShaderMaterial = pair.get_node("Left").material_override
		u.check(ink.get_shader_parameter(&"profile") == 2, tag + " charge rail restored")
		u.check(
				is_equal_approx(ink.get_shader_parameter(&"progress"), 0.31),
				tag + " continuous phase"
		)
	await _clear_subjects()


func _cover() -> void:
	var at: Vector3 = Vector3(22.5, 0.0, 39.5) if _chapter == 1 else Vector3(8.0, 0.0, 36.5)
	await _teleport(at, at + Vector3(0, 1.5, -3))
	var distance: float = 7.9 if _chapter == 1 else 5.6
	var actor: Node3D = _summon("charge_windup", Vector3.FORWARD * distance)
	_pose(actor, 0.74)
	for i in 4:
		await RenderingServer.frame_post_draw
	var tag: String = "%d_pillar" % _chapter
	var shot: Image = root.get_texture().get_image()
	shot.save_png(u.out_dir.path_join(tag + ".png"))
	var pair: Node3D = _pair_for(actor)
	u.check(pair != null, tag + " candidate behind pillar")
	if pair != null:
		for ribbon: MeshInstance3D in pair.get_children():
			ribbon.layers = 0
		await RenderingServer.frame_post_draw
		var off: Image = root.get_texture().get_image()
		for ribbon: MeshInstance3D in pair.get_children():
			var view: Vector2 = root.get_visible_rect().size
			var uv: Vector2 = lens.unproject_position(ribbon.global_position) / view
			var change: Vector2i = _ink(
					shot,
					off,
					uv * Vector2(shot.get_size()),
					shot.get_height() * 0.05
			)
			u.check(change.y < 5, tag + " no ink through pillar " + str(change))
	await _clear_subjects()


func _clear_subjects() -> void:
	# These samples deliberately stop before impact. Clear the sibling ring
	# that would normally end with the corresponding blast event.
	for node: Node in _pool._enemies.get_children():
		if node.scene_file_path.ends_with("/XenoBruteWarning.tscn") and node.follow in _actors:
			node.queue_free()
	for actor: Node3D in _actors:
		actor.queue_free()
	_actors.clear()
	for i in 3:
		await RenderingServer.frame_post_draw

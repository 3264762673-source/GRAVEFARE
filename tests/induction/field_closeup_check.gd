extends "res://tests/induction/field_phone.gd"
## The same elite action can choose different animation clips. Use the real
## touch and camera path, with the encounter director suspended for framing.


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(5)
	var before: Transform3D = player.global_transform
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.execution_started.connect(func(_foe: Node3D) -> void: _executions += 1)
	var seen: Array[StringName] = []
	var bars: Array = []
	var takes: Array[Dictionary] = []
	var count: int = _arg("n", "4").to_int()
	for attempt: int in count:
		player.global_transform = before
		player.velocity = Vector3.ZERO
		await u.frames(6)
		var victim: Node3D = mission._spawn_enemy(
				player.global_position + Vector3.FORWARD * 1.92,
				&"elite",
				&"gallery",
				false
		)
		_face(victim.aim_point())
		victim.on_perfect_dodged(player)
		await u.frames(5)
		u.check(pad._execute, "melee offers finisher")
		var first_frame: int = Engine.get_frames_drawn()
		var fire: Vector2 = _point(&"melee")
		_tap(1, fire, true)
		await u.frames(2)
		_tap(1, fire, false)
		var stage: Node3D = player._execution_stage
		u.check(is_instance_valid(stage) and stage.active, "elite camera active")
		if not is_instance_valid(stage):
			break
		u.check(stage.scene_file_path == "res://game/induction/FieldCloseup.tscn", "chapter stage")
		u.check(stage._actor_clip_ok, "authored animation is present")
		for fixture: Light3D in [stage._key_light, stage._rim_light]:
			u.check(fixture is OmniLight3D and fixture.visible, "close lights match the hall")
			u.check(fixture.light_cull_mask == stage.LIGHT_LAYER, "performers only")
		var actor: Skeleton3D = stage.get_node("Actor/Marine/Model/Armature/Skeleton3D")
		var body: MeshInstance3D = actor.get_node("char1")
		u.check(body.mesh == preload("res://assets/models/FieldRegalia/performer.res"), "field performer")
		u.check(_bound_to_actor(body, actor), "all performer joints resolve on the active skeleton")
		u.check(
				actor.has_node("Plate/Belltower") and actor.has_node("Helm/Lantern"),
				"coat of arms"
		)
		seen.append(stage._chosen_clip)
		var crop: float = 0.0
		var held: bool = false
		var captures: int = 0
		var steps: Array[float] = [0.21, 0.54, 0.81, 1.06, 1.29]
		var last: float = -1.0
		var hits: int = 0
		for i: int in 480:
			await process_frame
			if not is_instance_valid(stage) or not stage.active:
				break
			crop = maxf(crop, stage.top_bar.anchor_bottom)
			hits = stage.contacts
			if stage._freeze_left > 0.0:
				held = true
			if stage.elapsed >= 0.2:
				u.check(stage.camera.current, "stage owns camera")
			if stage.elapsed >= stage.pull_time and stage.elapsed < stage.push_start:
				u.check(stage.actor.visible, "actor visible before returning to helmet")
			if captures < steps.size() and stage.elapsed >= steps[captures]:
				if DisplayServer.get_name() != "headless" and _arg("shots", "on") == "on":
					await RenderingServer.frame_post_draw
					var path: String = u.out_dir.path_join("take%d_%d.png" % [attempt, captures])
					u.check(root.get_texture().get_image().save_png(path) == OK, "save frame")
				captures += 1
			if is_instance_valid(stage):
				u.check(stage.clip_time >= last, "presentation clock monotonic")
				last = stage.clip_time
		bars.append([hits, captures, held, crop])
		takes.append(
				{
					"clip": seen.back(),
					"in": first_frame,
					"out": Engine.get_frames_drawn(),
				}
		)
		u.check(crop <= 0.041, "tablet crop bound")
		u.check(hits == 2 and held, "pose held on two contacts")
		u.check(not player.locked and player.camera.current, "first-person restored")
		u.check(captures == steps.size(), "all camera phases")
		await u.frames(15)
	u.data["clips"] = seen
	u.data["contacts"] = bars
	u.data["takes"] = takes
	u.check(_executions == count and _shots == 0, "no extra actions")
	u.check(count < 2 or (seen.size() > 1 and seen[0] != seen[1]), "different second clip")
	if count == 7:
		var unique: Dictionary = {}
		for clip: StringName in seen:
			unique[clip] = true
		u.check(unique.size() == 7, "one complete shuffle bag")
	game.open_main_menu()
	await u.frames(5)
	await _enter(false)
	u.check(not player.field_mode, "classic player restored")
	u.check(
			player._finisher_stage_scene().resource_path == player.FINISHER_STAGE_PATH,
			"classic stage restored"
	)
	u.finish("FIELD_CLOSEUP_RESULT")


func _bound_to_actor(body: MeshInstance3D, actor: Skeleton3D) -> bool:
	if body.get_node_or_null(body.skeleton) != actor or body.skin == null or body.skin.get_bind_count() == 0:
		return false
	for i in body.skin.get_bind_count():
		var joint := body.skin.get_bind_name(i)
		var bone := actor.find_bone(joint) if not joint.is_empty() else body.skin.get_bind_bone(i)
		if bone < 0 or bone >= actor.get_bone_count():
			return false
	return true

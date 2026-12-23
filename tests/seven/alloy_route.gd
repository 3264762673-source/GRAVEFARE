extends "res://tests/d54/m1_check.gd"
## Keep the real body, hand rig, level entry and player camera. Only hold
## mission progression to reproduce a walk, a turn and a row of actors.
## Photograph the same pose with the receiver, masks and original materials.

const REPORT: String = "ALLOY_ROUTE_RESULT"
const FRONT := Vector3(28.5, 0.0, 34.89)
const KINDS: Array[StringName] = [&"xeno", &"elite", &"bloater", &"spitter"]

var _hands: Node
var _relay: Node
var _lens: Camera3D
var _hand_plate: MeshInstance3D
var _draw: bool
var _short: bool
var _walk: Array[Dictionary] = []
var _samples: Dictionary = {}


func _run() -> void:
	u = Util.new(self)
	var scratch: String = ProjectSettings.globalize_path("res://tmp/seven/alloy/")
	var home: String = OS.get_environment("HOME")
	if (
			not home.begins_with(scratch)
			or not OS.get_user_data_dir().begins_with(home + "/")
			or not u.out_dir.begins_with(scratch)
	):
		push_error("Set an isolated HOME and CHECK_OUT under " + scratch)
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_draw = DisplayServer.get_name() != "headless"
	_short = "compact" in OS.get_cmdline_user_args()
	var tier := StringName(_arg("tier", "medium"))
	await u.enter_main(false)
	game = u.game_root()
	if not _draw:
		game.open_main_menu()
	else:
		for frame in 1500:
			if not game.boot_loading():
				break
			await process_frame
		u.check(not game.boot_loading(), "boot finished")
	var canvas: int = root.canvas_cull_mask
	var quality: StringName = game.graphics.setting
	var camera_amount: float = game.settings.camera_strength
	game.graphics.apply(tier)
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	u.check(game.graphics.tier == tier, "field tier applied")
	for chapter in [1, 2]:
		if not await _enter_field(chapter):
			break
		if chapter == 1:
			await _nave()
		else:
			await _mill()
		_lens.environment = null
		root.canvas_cull_mask = canvas
		game.open_main_menu()
		await u.frames(6)
		if not u.failures.is_empty():
			break
	u.data["walk"] = _walk
	u.data["samples"] = _samples
	u.data["rendered"] = _draw
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["size"] = [root.size.x, root.size.y]
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()
	game.graphics.apply(quality)
	game.settings.camera_strength = camera_amount
	game.settings.changed.emit(&"camera_strength")
	u.finish(REPORT)


func _enter_field(chapter: int) -> bool:
	game.start_induction(chapter)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.get("intent")
	var film: Node = level.get_node("Orders")
	for i in 360:
		await process_frame
		film.skip()
		if not film.active:
			break
	_lens = player.camera
	u.check(not film.active and _lens.current, "field gameplay within 360 frames")
	if film.active or not _lens.current:
		return false
	player.set_input_owner(&"script")
	player.invulnerable = true
	mission.set_process(false)
	mission.set_physics_process(false)
	game._set_gameplay_hud_visible(false)
	root.canvas_cull_mask = 0
	var post: Node = game._v2_post_fx
	post.intensity = 0.0
	post.grade_enabled = false
	post._apply_grade()
	var air: Environment = level.get_node("WorldEnvironment").environment.duplicate()
	air.glow_enabled = false
	air.adjustment_enabled = false
	_lens.environment = air
	await u.frames(28)
	u.check(
			not post._grade_rect.visible
			and not air.glow_enabled
			and game.feedback.camera_strength == 0.0,
			"neutral player view"
	)
	_hands = player.view_model.hands.get_node_or_null("RoomLight")
	_relay = game.get_node_or_null("RelayCast/HandOff/RoomLight")
	u.check(_hands != null and _relay != null, "two receivers mounted")
	if _hands == null or _relay == null:
		return false
	_hand_plate = player.view_model.hands.get_node("Model/Skeleton3D/Cuff/Sleeve")
	_verify(_hands, chapter)
	_verify(_relay, chapter)
	u.data["chapter_%d" % chapter] = {
		"eye": _xyz(_lens.global_position),
		"exposure": air.tonemap_exposure,
		"mapper": air.tonemap_mode,
		"msaa": root.msaa_3d,
		"scale": root.scaling_3d_scale,
		"hdr_2d": root.use_hdr_2d,
	}
	return u.failures.is_empty()


func _verify(binder: Node, chapter: int) -> void:
	var name: String = binder.get_parent().name
	u.check(binder.enabled and binder.region == chapter, name + " correct level")
	for path: NodePath in binder.recipients:
		var part: MeshInstance3D = binder.get_node(path)
		var finish: ShaderMaterial = part.material_override as ShaderMaterial
		u.check(finish != null and finish.resource_local_to_scene, name + " owns " + part.name)
		if finish == null:
			continue
		u.check(
				finish.get_shader_parameter(&"alloy_region") == chapter,
				name + " spatial lighting on " + part.name
		)
		u.check(
				finish.get_shader_parameter(&"alloy_preview") == 0,
				name + " starts clean on " + part.name
		)


func _nave() -> void:
	var hall: Node = level.get_node("GlassHall")
	hall.set_window_enabled(false)
	u.check(
			not _hands.window_active and not _relay.window_active,
			"both hands follow the room switch"
	)
	hall.set_window_enabled(true)
	u.check(_hands.window_active and _relay.window_active, "both apertures reopened")
	var start: Vector3 = player.global_position
	u.check(start.distance_to(Vector3(30, 0, 60)) < 0.15, "field spawn")
	# Reach the same comparison station from the new rear passage on foot.
	await _walk_to(Vector3(28.5, 0, 43.5), 0.25)
	await u.frames(12)
	u.check(player.global_position.distance_to(Vector3(28.5, 0, 43.5)) < 0.65, "hall entrance")
	_face(Vector3(28.5, 1.6, 18.0))
	await _record("door", [_hands])
	await _advance()
	await _turn_back()
	await _pose(FRONT, 0.0)
	await _record("centre", [_hands], true)
	await _pose(FRONT, -68.0)
	await _record("turn", [_hands])
	# Still inside the projected glass. Only the first pier blocks this
	# part of the beam. The far wall stop below is a separate control.
	await _pose(Vector3(28.5, 0, 33.0), 0.0)
	await _record("pier", [_hands])
	if not _short:
		await _pose(FRONT, 68.0)
		await _record("return", [_hands])
		await _pose(Vector3(39.85, 0, 28.53), 0.0)
		await _record("pillar", [_hands])
		await _pose(FRONT, 0.0)
		# The delivery hand cancels on a pause notification. Keep the pose
		# running and capture the actual lift before cancelling it normally.
		var hand: Node3D = _relay.get_parent()
		hand.grip(player, false)
		await u.frames(14)
		u.check(hand.visible and hand.lifted > 0.95, "raised relay hand")
		await _save("lift")
		hand.clear()
		await u.frames(7)
	await _actors()


func _advance() -> void:
	# Follow the same ordinary movement and camera stations as sun_route.
	var next: float = 41.7
	var keys: Array[float] = [40.4, 37.6, 35.4, 33.45, 31.5]
	var marks: Array[Dictionary] = []
	var key: int = 0
	var previous: Vector3 = player.global_position
	var jump: float = 0.0
	var elapsed: int = 0
	for step in 290:
		var x: float = player.global_position.x
		intent.move = Vector2(clampf((30.14 - x) * 2.4, -1.0, 1.0), 0.4 if x < 29.68 else 1.0)
		await u.frames(1)
		var current: Vector3 = player.global_position
		jump = maxf(jump, current.distance_to(previous))
		previous = current
		elapsed += 1
		if current.z <= next:
			_walk.append(
					{
						"feet": _xyz(current),
						"cuff": _xyz(_hand_plate.global_position),
						"tick": elapsed,
					}
			)
			next -= 0.25
		if key < keys.size() and current.z <= keys[key]:
			marks.append(
					{
						"eye": _xyz(_lens.global_position),
						"cuff": _xyz(_hand_plate.global_position),
					}
			)
			if not _short:
				await _save("step_%d" % key)
			key += 1
		if key == keys.size():
			break
	intent.clear()
	u.data["marks"] = marks
	u.data["steps"] = elapsed
	u.data["max_interval"] = jump
	u.check(key == keys.size() and _walk.size() > 36, "continuous stride through the window")
	u.check(jump < 0.48, "no teleport during the stride")


func _turn_back() -> void:
	# Return to the original door by walking back through the window.
	# The first person camera stays on the player throughout both passes.
	var crossed: bool = false
	var previous: float = player.global_position.z
	var distance: float = 0.0
	for step in 40:
		player.rotation.y = PI * smoothstep(0.0, 39.0, float(step))
		await u.frames(1)
	for step in 180:
		intent.move = Vector2(0, 1)
		await u.frames(1)
		var z: float = player.global_position.z
		distance = maxf(distance, absf(z - previous))
		previous = z
		if z > 33.12 and not crossed:
			crossed = true
			u.data["return_cuff"] = _xyz(_hand_plate.global_position)
			if not _short:
				await _save("return_step")
		if z >= 43.25:
			break
	intent.clear()
	await u.frames(15)
	u.check(crossed and player.global_position.z > 42.9, "turned and walked back to the door")
	u.check(distance < 0.48 and _lens.current, "uninterrupted return")
	if not _short:
		await _record("back", [_hands])


func _pose(at: Vector3, degrees: float) -> void:
	var forward: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(degrees))
	await _teleport(at, at + Vector3.UP * 1.60 + forward * 6.0)
	await u.frames(20)


func _actors() -> void:
	await _teleport(Vector3(30.3, 0.0, 38.8), Vector3(31.54, 0.47, 33.5))
	var hosts: Array[Node] = []
	var binders: Array[Node] = []
	for i in KINDS.size():
		var x: float = 27.45 + 1.91 * i
		var position := Vector3(x, 0.0, 40.16 - 0.52 * (x - 18.0))
		var actor: Node3D = mission._spawn_enemy(position, KINDS[i], &"test", false)
		actor.set_physics_process(false)
		hosts.append(actor)
		var receiver: Node = actor.get_node_or_null("RoomLight")
		u.check(receiver != null, String(KINDS[i]) + " carries shell receiver")
		if receiver != null:
			_verify(receiver, 1)
			binders.append(receiver)
	await u.frames(15)
	if binders.size() == 4:
		await _record("row", binders)
		_twins(binders[1])
		for binder in binders:
			var shell: MeshInstance3D = binder.get_node(binder.recipients[0])
			var mat: ShaderMaterial = shell.material_override
			var hinge: Variant = mat.get_shader_parameter(&"hinge")
			binder.set_enabled(false)
			binder.set_enabled(true)
			u.check(
					shell.material_override == mat and mat.get_shader_parameter(&"hinge") == hinge,
					"shell state survives relighting"
			)
	for actor in hosts:
		actor.queue_free()
	await u.frames(5)


func _twins(first: Node) -> void:
	var copy: Node3D = mission._spawn_enemy(Vector3(28.5, 0, 34.3), &"elite", &"test", false)
	copy.set_physics_process(false)
	var second: Node = copy.get_node("RoomLight")
	first.show_mask(8)
	first.set_window_enabled(false)
	for path: NodePath in first.recipients:
		var left: ShaderMaterial = first.get_node(path).material_override
		var right: ShaderMaterial = second.get_node(path).material_override
		u.check(left != right and left.shader == right.shader, "independent shell, shared shader")
		u.check(
				not left.get_shader_parameter(&"relay_window")
				and right.get_shader_parameter(&"relay_window"),
				"independent room switch"
		)
		u.check(
				left.get_shader_parameter(&"alloy_preview") == 8
				and right.get_shader_parameter(&"alloy_preview") == 0,
				"preview confined to the first shell"
		)
	first.set_window_enabled(true)
	first.show_mask(0)
	copy.queue_free()


func _mill() -> void:
	await _record("mill_entry", [_hands])
	await _pose(Vector3(23.18, 0.0, 30.24), 0)
	await _record("strip", [_hands])
	if not _short:
		await _pose(Vector3(-3.5, 0.0, 23.5), 0)
		await _record("tunnel", [_hands])


func _record(label: String, binders: Array[Node], detailed: bool = false) -> void:
	paused = true
	var original: Transform3D = _hand_plate.global_transform
	var info: Dictionary = {
		"eye": _xyz(_lens.global_position),
		"cuff": _xyz(original.origin),
		"yaw": _lens.global_rotation.y,
	}
	_samples[label] = info
	for binder in binders:
		binder.set_enabled(false)
	await _save(label + "_stock")
	for binder in binders:
		binder.set_enabled(true)
		binder.set_window_enabled(false)
	await _save(label + "_shade")
	for binder in binders:
		binder.show_mask(8)
	await _save(label + "_black")
	if label == "row":
		# Verify each shell independently so the broad shoulders of the
		# nearest actor cannot disguise an occluded second silhouette.
		for i in binders.size():
			binders[i].show_mask(9)
			await _save(label + "_" + KINDS[i])
			binders[i].show_mask(8)
	for binder in binders:
		binder.set_window_enabled(true)
	await _save(label + "_band")
	for binder in binders:
		binder.show_mask(9)
	await _save(label + "_surface")
	if detailed:
		for id in [1, 4, 5, 6, 7]:
			for binder in binders:
				binder.show_mask(id)
			await _save(label + "_mask_%d" % id)
	for binder in binders:
		binder.show_mask(0)
	await _save(label)
	u.check(original.is_equal_approx(_hand_plate.global_transform), label + " fixed pose")
	paused = false


func _save(label: String) -> void:
	if _draw:
		var path: String = await u.screenshot(label)
		u.check(FileAccess.file_exists(path), "saved " + label)


func _xyz(point: Vector3) -> Array[float]:
	return [point.x, point.y, point.z]

extends "res://tests/induction/field_phone.gd"
## Use chapter=1 or chapter=2 with a fresh profile. Stage incoming damage
## and enemy poses, then use real touch shots, executions and pickup notices.

const Ticket = preload("res://game/greyline/wayfinding/route_tag.gd")
const Ring = preload("res://game/induction/field_bearing.gd")

var _hud: Control
var _keeper: Control


func _run() -> void:
	await _enter_phone()
	_hud = game.hud
	_keeper = game.v2_hud.get_node("KeeperBar")
	root.size = Vector2i(_arg("width", "640").to_int(), _arg("height", "360").to_int())
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(3)
	u.data["viewport"] = str(root.size)
	var kiln: bool = game.field_chapter() == 2
	if kiln:
		# The opening fork deliberately has no marker. Take the west passage
		# and let the real mission choose its next turn.
		await _teleport(Vector3(-2.25, 0, 29), Vector3(-2.25, 1.6, 8))
	var mark: Vector3 = player.global_position + Vector3.FORWARD * 4.7
	var stage: StringName = &"second_guard_low" if kiln else &"hold"
	var guard: Node3D = mission._spawn_enemy(mark, &"elite", stage, false)
	guard.set_physics_process(false)
	_face(guard.get_node("TorsoHitbox").global_position)
	await u.frames(4)
	_press(&"fire")
	await u.frames(7)
	u.check(_keeper.is_visible_in_tree() and guard.health < guard.data.max_health, "keeper hit")
	var expected: StringName = &"TunnelNorth" if kiln else &"GalleryMouth"
	var ready: bool = _hud.objective.has_target() and _hud.objective.target.name == expected
	u.check(ready, "live route to " + String(expected))
	if ready:
		for side: String in ["left", "right"]:
			await _cutout(side)
			await _contact(side, false)
			await _contact(side, true)
			await _offer(side)
		await u.frames(48)
		await _steady_pin(false)
		await _steady_pin(true)
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_COMPASS_RESULT")


func _cutout(side: String) -> void:
	pad.safe_insets_override = Vector4(68, 0, 0, 24) if side == "left" else Vector4(0, 0, 68, 24)
	pad.refresh_layout()
	await u.frames(5)


func _line_up(rear: bool) -> Vector3:
	var axis: Vector3 = player.eye_position().direction_to(_hud.objective.target_position())
	player.add_armor(player.max_armor)
	for frame in 12:
		_face(player.eye_position() + axis * (-1.0 if rear else 1.0))
		await process_frame
	return axis


func _pin(rear: bool) -> Vector2:
	var state: Dictionary = _hud.objective_screen_state()
	if not state.has_target or state.on_screen == rear:
		return Vector2.INF
	if rear:
		var arrow: Control = _hud.edge_arrow
		if not arrow.get_meta(&"shown", false):
			return Vector2.INF
		return arrow.get_meta(&"position", Vector2.INF)
	var goal: Node = _hud.objective
	return Ticket.anchor(_hud, state, state.point, Ticket.symbol(goal.target, goal.step_id))


func _contact(side: String, rear: bool) -> void:
	await _line_up(rear)
	var move: Vector2 = pad._resting_stick_center()
	var fire: Vector2 = _point(&"fire")
	_tap(4, move, true)
	_tap(9, fire, true)
	var amount: float = player.armor + 6.0 if rear else 18.0
	player.take_damage(amount, _hud.objective.target_position(), &"probe")
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	var at: Vector2 = _pin(rear)
	var tag: String = side + (" rear" if rear else " front")
	var live: bool = at.is_finite() and not _hud._arcs.is_empty() and pad._contacts.size() == 2
	u.check(live, tag + " two touches with damage and waypoint")
	if live:
		var arc: Dictionary = _hud._arcs.back()
		var angle: float = Ring.bearing(player.camera.global_basis.z, arc.dir)
		var reach: float = Ring.radius_for(
				_hud.size,
				angle,
				_hud._bearing_clearance,
				_hud._stick_clearance
		)
		var life: float = arc.left / arc.duration
		var kick: float = 13.0 * smoothstep(0.73, 1.0, life) if arc.plated else 18.0 * (1.0 - life)
		var radius: float = minf(reach - kick * _hud._motion_scale, arc.thumb_limit)
		var axis := Vector2.from_angle(angle)
		var tip: Vector2 = _hud.size * 0.5 + axis * radius
		# Both the ticket diamond and its number plate must clear the tooth.
		var clear: bool = true
		for step in range(4 if rear else 3):
			var d: Vector2 = tip + axis * step * 8.0 - at
			if absf(d.x) + absf(d.y + 15.0) < 23.0 or (absf(d.x) < 31.0 and d.y > 5 and d.y < 35):
				clear = false
		u.check(clear and arc.plated != rear and (axis.y > 0.0) == rear, tag + " bearing readable")
	_tap(9, fire, false)
	_tap(4, move, false)
	await u.frames(16)


func _offer(side: String) -> void:
	var fire: Button = pad.button(&"fire")
	var melee: Button = pad.button(&"melee")
	var firing: String = fire.label_text
	var idle: String = melee.label_text
	var mark: Vector3 = player.global_position + Vector3.FORWARD * 1.9
	var actor: Node3D = mission._spawn_enemy(mark, &"xeno", &"gallery", false)
	_face(actor.aim_point())
	actor.stagger_for(6.0)
	var move: Vector2 = pad._resting_stick_center()
	_tap(4, move, true)
	await u.frames(5)
	var live: bool = player.find_execution_target() == actor and melee._field_status == &"execute"
	var finish: String = GameText.text("field.execute_button", "Finish", {})
	u.check(live and melee.label_text == finish and _keeper.is_visible_in_tree(), side + " offer")
	u.check(fire.label_text == firing and fire._field_status != &"execute", side + " Fire stays available")
	if DisplayServer.get_name() != "headless" and live:
		await RenderingServer.frame_post_draw
		_check_wings(actor.get_node("TelegraphGlow/Marker"), side)
	var rounds: int = player.weapons.rounds()
	var health: float = player.health
	_press(&"melee")
	await u.frames(3)
	u.check(
			player.execution_target == actor and player.weapons.rounds() == rounds,
			side + " execute"
	)
	_tap(4, move, false)
	for tick in 180:
		await process_frame
		if not player.locked and player.execution_target == null:
			break
	await u.frames(6)
	u.check(not player.locked and fire.label_text == firing and melee.label_text == idle and not intent.fire, side + " restored")
	u.check(player.health > health, side + " close execution heals damage")
	if side == "left":
		await _notice()


## Project the actual instance shift with the depth clamp in wing_seal.
func _check_wings(marker: MeshInstance3D, side: String) -> void:
	var cam: Camera3D = player.camera
	var eye: Transform3D = cam.get_camera_transform()
	var depth: float = (eye.origin - marker.global_position).dot(eye.basis.z)
	var reach: float = depth / absf(cam.get_camera_projection().y.y)
	var h: float = _hud.size.y
	var raw: Vector2 = cam.unproject_position(marker.global_position)
	var shift: Variant = marker.get_instance_shader_parameter(&"seal_shift")
	var center: Vector2 = raw + (shift if shift is Vector2 else Vector2.ZERO) * h
	center.y += minf(0.13 / reach, 0.095) * h * 0.5 * smoothstep(0.58, 0.78, 1.0 - 2.0 * raw.y / h)
	var half := Vector2(1.32, 0.85) * clampf(0.125 / reach, 0.054, 0.078) * h * 0.5
	var wings := Rect2(center - half, 2.0 * half)
	u.check(
			marker.is_visible_in_tree()
			and center.y > _keeper.get_global_rect().end.y
			and not _keeper.get_global_rect().intersects(wings)
			and pad._grip.safe.encloses(wings),
			side + " execution wings below keeper"
	)


## Field orders suppress the generic close-kill hint. Exercise a permitted
## pickup notice in that space on both sides of the camera cutout.
func _notice() -> void:
	var card: Control = _hud.notice_card
	u.check(card.current_key() != &"hint.close_kill", "no duplicate healing prompt")
	var state: Node = root.get_node("GameState")
	state.notify(&"secret.found", "Secret found!", {})
	for tick in 120:
		await process_frame
		if card.current_key() == &"secret.found" and card._phase == 2:
			break
	var ink: Label = card.get_node("Body/Text")
	var expected: String = GameText.text("secret.found", "Secret found!", {})
	var buttons: Array[Button] = [pad.pause_button()]
	for key: StringName in pad.SLOTS:
		buttons.append(pad.button(key))
	for side: String in ["left", "right"]:
		await _cutout(side)
		var box: Rect2 = card.get_global_rect()
		await u.frames(2)
		var stable: bool = (
				card._phase == 2
				and card.modulate.a >= 0.99
				and box == card.get_global_rect()
		)
		u.check(
				stable
				and ink.is_visible_in_tree()
				and ink.text == expected
				and ink.get_visible_line_count() == ink.get_line_count()
				and box.grow(1).encloses(ink.get_global_rect())
				and pad._grip.safe.encloses(box),
				side + " complete pickup notice"
		)
		var hits: Array[StringName] = []
		for button: Button in buttons:
			var p: Vector2 = button.get_global_rect().get_center()
			var distance: float = p.distance_to(p.clamp(box.position, box.end))
			if button.is_visible_in_tree() and distance < button.circle_radius():
				hits.append(button.name)
		for band: Control in [_keeper, game.v2_hud._objective_zone, game.v2_hud._streak_label]:
			if band.is_visible_in_tree() and band.get_global_rect().intersects(box):
				hits.append(band.name)
		u.check(hits.is_empty(), side + " notice clear of " + str(hits))


## A four-metre source moves 2.4 cm each side of the route. Keep the same
## marker between consecutive hits, even with a second line in the header.
func _steady_pin(rear: bool) -> void:
	var axis: Vector3 = await _line_up(rear)
	var last: Vector2 = _pin(rear)
	var moves: float = 0.0
	var seen: int = 0
	for index in 8:
		var drift: float = 0.006 if index % 2 == 0 else -0.006
		var source: Vector3 = player.global_position + axis.rotated(Vector3.UP, drift) * 4.0
		player.take_damage(2.0, source, &"probe")
		await process_frame
		var at: Vector2 = _pin(rear)
		if at.is_finite() and last.is_finite() and not _hud._arcs.is_empty():
			seen += 1
			moves = maxf(moves, at.distance_to(last))
		last = at
		await u.frames(2)
	var name: String = "rear" if rear else "front"
	u.data[name] = { "readings": seen, "max_shift": moves }
	u.check(seen == 8 and moves < 72.0, name + " continuous marker during repeated hits")
	await u.frames(20)

extends "res://tests/induction/field_phone.gd"
## Verify chapter-local folding through real touches, a confirmed return,
## a crowded second offer, and a held finger that still needs both hints.

const Ticket = preload("res://game/greyline/wayfinding/route_tag.gd")

var _hud: Control
var _action: Button
var _finished: int
var _pictures: bool


func _run() -> void:
	await _enter_phone()
	_pictures = "images" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	_hud = game.hud
	_action = pad.button(&"fire")
	game.settings.can_save = false
	var previous: StringName = game.graphics.setting
	game.graphics.apply(StringName(_arg("tier", "medium")))
	if "asymmetric" in OS.get_cmdline_user_args():
		pad.safe_insets_override = Vector4(104, 12, 68, 24)
		pad.refresh_layout()
	if "quiet" in OS.get_cmdline_user_args():
		game.settings.set_value(&"flash_strength", 0.0)
		game.settings.set_value(&"camera_strength", 0.0)
		game.settings.set_value(&"impact_detail", false)
	var events: Node = root.get_node("CombatEvents")
	events.execution_started.connect(func(_actor: Node3D) -> void: _executions += 1)
	events.execution_finished.connect(func(_actor: Node3D) -> void: _finished += 1)
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	await u.frames(10)
	_tap(2, _free, true)
	_tap(2, _free, false)
	await u.frames(4)
	var normal: Rect2 = _action.get_global_rect()
	await _read("default", false, false, false)
	var subject: Node3D = _offer()
	await _read("first", true, true, false)
	u.check(player.weapons.fire_execution_target() == subject, "actual first opportunity")
	await _take(1)
	u.check(_shots == 0 and _hud._field_execute_seen, "first touch action taught")
	var second: Node3D = _offer()
	await _read("folded", true, false, true)
	var alpha: float = _action.modulate.a
	_action.modulate.a = 0.42
	await _read("faded", true, true, false)
	_action.modulate.a = alpha
	var top: Label = game.v2_hud._objective_label
	top.hide()
	await _read("no_top", true, false, false)
	top.show()
	var crowd: Array[Node3D] = []
	for i in 4:
		var x: float = [-2.0, -1.25, 1.25, 2.0][i]
		var at: Vector3 = player.global_position + Vector3(x, 0.0, -3.4 - absf(x))
		var actor: Node3D = mission._spawn_enemy(at, &"elite" if i == 2 else &"xeno", &"inspection", false)
		actor.set_physics_process(false)
		actor.look_at(player.global_position)
		actor.open_finisher_window(6.0)
		crowd.append(actor)
	await _read("crowded", true, false, true)
	u.check(player.weapons.fire_execution_target() == second, "near actor wins")
	u.check(_action.get_global_rect() == normal, "unchanged target")
	second.queue_free()
	for actor: Node3D in crowd:
		actor.queue_free()
	await _read("gone", false, false, false)
	var point: Vector2 = _point(&"fire")
	_tap(1, point, true)
	await u.frames(3)
	var last: Node3D = _offer()
	await _read("held", true, true, false)
	u.check(_shots == 1 and _executions == 1 and pad.execution_needs_lift(), "no extra shot or acceptance")
	var held: String = _hud.prompt_label.text
	_tap(1, point, false)
	await _read("lifted", true, true, false)
	u.check(
			_hud.prompt_label.text != held and player.weapons.fire_execution_target() == last,
			"lift keeps the second instruction for this actor"
	)
	await _take(2)
	u.check(_shots == 1, "new touch accepts instead of firing")
	game.open_main_menu()
	await u.frames(4)
	await _enter(false)
	u.check(not _hud.field_mode and not _hud._field_execute_seen and not _hud.field_execute_folded(), "campaign reset")
	game.open_main_menu()
	game.graphics.apply(previous)
	await u.frames(5)
	u.finish("SHIFT_FOCUS_RESULT")


func _offer() -> Node3D:
	var at: Vector3 = player.global_position + Vector3.FORWARD * 1.82
	var actor: Node3D = mission._spawn_enemy(at, &"xeno", &"inspection", false)
	actor.set_physics_process(false)
	actor.look_at(player.global_position)
	actor.stagger_for(8.0)
	actor.open_finisher_window(8.0)
	_face(actor.aim_point())
	return actor


func _take(total: int) -> void:
	_press(&"fire")
	for i in 260:
		await process_frame
		if _finished >= total:
			break
	await u.frames(10)
	u.check(_executions == total and _finished == total and not player.locked, "one return %d" % total)


func _read(tag: String, offer: bool, prompt: bool, compact: bool) -> void:
	await u.frames(5)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	var label: Label = _hud.prompt_label
	u.check(_action.is_visible_in_tree() and (_action._field_status == &"execute") == offer, tag + " face")
	u.check(label.is_visible_in_tree() == prompt, tag + " instruction")
	u.check(_hud.field_execute_folded() == (offer and not prompt), tag + " single owner")
	u.check(Ticket.compact_offer(_hud) == compact, tag + " destination")
	if prompt:
		var rect: Rect2 = label.get_global_rect()
		u.check(label.get_visible_line_count() == 1 and not label.text.is_empty(), tag + " readable")
		u.check(rect.position.y > _hud.reload_ring.get_global_rect().end.y, tag + " sight")
		for action: StringName in pad.SLOTS:
			var face: Button = pad.button(action)
			if face.visible:
				u.check(not face.get_global_rect().intersects(rect.grow(6.0)), tag + " clear " + action)
	u.data[tag] = {
		"prompt": label.text if label.visible else "", "action": _action.label_text,
		"owner": player.input_owner, "alpha": _action.modulate.a, "compact": Ticket.compact_offer(_hud),
		"destination": _hud.objective.text, "progress": _hud.objective.progress,
	}
	if _pictures and tag in ["default", "first", "folded", "crowded", "held"]:
		var image: Image = root.get_texture().get_image()
		u.check(image.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.90) == OK, tag + " saved")

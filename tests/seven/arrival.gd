extends SceneTree
## No session dependencies. Verify that each portrait is a real live
## skeleton and stops rendering promptly when the result sheet goes away.

const Util = preload("res://tests/doom/check_util.gd")
var u: RefCounted


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "requires a renderer and CHECK_OUT")
		u.finish("SEVEN_ARRIVAL_RESULT")
		return
	var report: Control = load("res://game/induction/epilogue/FieldEpilogue.tscn").instantiate()
	report.process_mode = Node.PROCESS_MODE_ALWAYS
	report.hide()
	root.add_child(report)
	paused = true
	var guest: Control = report.get_node("Passenger")
	var sheet: Control = report.get_node("Safe/Report")
	var lens: SubViewport = guest.get_node("Print")
	var rig: Skeleton3D = guest.get_node("Print/Shift/Marine/Model/Armature/Skeleton3D")
	var head: Node3D = rig.get_node("Helm")
	for id: StringName in [&"field_belfry", &"field_foundry"]:
		var stats: Dictionary = {
			"mission_id": id,
			"seed": 54,
			"kills": 41,
			"melee_kills": 10,
			"armor_gained": 44,
			"damage_taken": 115,
			"peak_alive": 6,
		}
		report.show()
		report.present(stats, "01:08", PackedStringArray())
		report.apply_layout(Vector4(54, 6, 54, 24))
		await u.frames(8)
		u.check(guest.is_processing() and report.visible, "live portrait " + String(id))
		u.check(
				guest.mouse_filter == Control.MOUSE_FILTER_IGNORE,
				"only the portrait control handles input"
		)
		u.check(lens.own_world_3d and lens.transparent_bg, "isolated portrait")
		u.check(rig.get_node("HandAct").visible, "articulated glove")
		var beginning: Transform3D = head.global_transform
		var offset: float = 0.0
		for moment: float in [0.36, 1.41, 2.90, 4.99, 6.38]:
			guest.set_process(false)
			guest._pose(moment)
			await process_frame
			await RenderingServer.frame_post_draw
			var view: Image = lens.get_texture().get_image()
			var pixels: int = 0
			for y: int in range(0, view.get_height(), 8):
				for x: int in range(0, view.get_width(), 8):
					if view.get_pixel(x, y).a > 0.65:
						pixels += 1
			var relative: float = pixels * 64.0 / (view.get_width() * view.get_height())
			u.check(relative > 0.21 and relative < 0.91, "portrait alpha %.2f" % relative)
			offset = maxf(offset, beginning.origin.distance_to(head.global_position))
			if moment < 5.0:
				await u.screenshot("%s_%03d" % [id, roundi(moment * 100)])
		u.check(offset > 0.012, "head and shoulders in motion")
		var text_box: Rect2 = sheet.get_global_rect()
		var actor_box: Rect2 = guest.get_global_rect()
		if root.get_visible_rect().size.aspect() < 1.0:
			u.check(actor_box.end.y <= text_box.position.y, "stacked clearance")
		else:
			u.check(text_box.end.x <= actor_box.position.x + 0.12 * guest.size.x, "side clearance")
		await _inspect(guest, String(id))
		report.hide()
		await u.frames(3)
		u.check(
				not guest.get_node("Turn").closer and is_zero_approx(guest.get_node("Turn").yaw),
				"restore framing"
		)
		u.check(not guest.is_processing(), "stop idle work")
		u.check(lens.render_target_update_mode == SubViewport.UPDATE_DISABLED, "stop render pass")
		u.check(not rig.get_node("HandAct").visible, "restore body mesh")
	report.queue_free()
	paused = false
	await process_frame
	u.finish("SEVEN_ARRIVAL_RESULT")


func _inspect(guest: Control, name: String) -> void:
	var turn: Control = guest.get_node("Turn")
	var viewport: SubViewport = guest.get_node("Print")
	var lens: Camera3D = viewport.get_node("Lens")
	var body: Node3D = viewport.get_node("Shift")
	var start: Vector2 = turn.get_global_rect().get_center()
	var normal: float = lens.fov
	_touch(1, start, true)
	_touch(1, start, false, true)
	u.check(not turn.closer, "cancel zoom")
	_touch(1, start, true)
	_touch(1, start, false)
	u.check(turn.closer, "touch the actor to inspect")
	turn.integrate(0.48)
	guest._pose(5.84)
	await u.frames(2)
	await u.screenshot(name + "_close")
	u.check(lens.fov < normal - 10.0, "physical zoom")
	var facing: float = body.rotation.y
	var move: Vector2 = Vector2.LEFT * guest.size.x * 0.32
	_touch(2, start, true)
	_touch(5, start, true)
	_drag(5, start + move, move)
	_touch(5, start + move, false)
	u.check(is_zero_approx(turn.yaw) and turn.closer, "keep first finger")
	_drag(2, start + move, move)
	_touch(2, start + move, false)
	turn.integrate(0.08)
	guest._pose(5.84)
	await u.frames(2)
	u.check(absf(body.rotation.y - facing) > 0.65 and turn.closer, "drag to turn")
	await u.screenshot(name + "_turn")
	for down: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = start
		root.push_input(event, true)
	turn.integrate(0.52)
	guest._pose(5.84)
	u.check(not turn.closer and is_equal_approx(lens.fov, normal), "mouse restores lens")
	_touch(2, start, true)
	turn.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_touch(2, start, false)
	u.check(not turn.closer, "no tap when focusing")
	_touch(3, start, true)
	_touch(3, start, false)
	u.check(turn.closer, "touch after return")


func _touch(id: int, point: Vector2, down: bool, cancel: bool = false) -> void:
	var event: InputEventScreenTouch = InputEventScreenTouch.new()
	event.index = id
	event.position = point
	event.pressed = down
	event.canceled = cancel
	root.push_input(event, true)


func _drag(id: int, point: Vector2, delta: Vector2) -> void:
	var event: InputEventScreenDrag = InputEventScreenDrag.new()
	event.index = id
	event.position = point
	event.relative = delta
	root.push_input(event, true)

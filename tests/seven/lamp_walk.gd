extends "res://tests/induction/field_phone.gd"
## A repeatable approach from the field spawn. Move and look are viewport
## touches. Only the fixture holds mission progression and places the actors.

var _clean: bool
var _still_frames: bool
var _start_frame: int
var _mark_list: Array[Dictionary] = []
var _touch_origin: Vector2
var _pan: Vector2 = Vector2.ZERO
var _marks: Dictionary[int, String] = {
	1: "entry",
	40: "threshold",
	78: "lead",
	110: "glass",
	145: "return",
	180: "window",
	206: "wrist",
	245: "forward",
	272: "contact",
	320: "break",
	340: "ring",
	393: "pass",
	438: "end",
}


func _run() -> void:
	await _enter_phone()
	_clean = _arg("clean", "on") == "on"
	_still_frames = _arg("shots", "on") == "on"
	mission.set_physics_process(false)
	mission.set_process(false)
	var tier := StringName(_arg("tier", "low"))
	game.graphics.apply(tier)
	pad.safe_insets_override = Vector4.ZERO
	pad.force_visible = true
	pad.refresh_layout()
	game.settings.vibration = false
	game.feedback.camera_strength = 0.0 if _clean else 1.0
	var post: Node = game._v2_post_fx
	var air: Environment = post._env
	if _clean:
		post.intensity = 0.0
		post.grade_enabled = false
		post._apply_grade()
		air.glow_enabled = false
		for layer: Node in [
			game.get_node("HudLayer"),
			game.get_node("TutorialLayer"),
			film.get_node("HudLayer"),
		]:
			for panel: Node in layer.get_children():
				if panel is CanvasItem:
					panel.modulate.a = 0.0
		u.check(not post._grade_rect.visible, "colour overlay disabled")
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	await u.frames(6)
	_teleport_start()
	await u.frames(12)
	var original_exposure: float = air.tonemap_exposure
	u.data["setup"] = {
		"camera": game.feedback.camera_strength,
		"clean": _clean,
		"tier": tier,
		"scene_scale": root.scaling_3d_scale,
		"hdr_2d": root.use_hdr_2d,
		"anti_alias": root.msaa_3d,
		"method": RenderingServer.get_current_rendering_method(),
		"view": root.size,
		"exposure": original_exposure,
		"glow": air.glow_enabled,
		"tone": air.tonemap_mode,
	}
	_start_frame = Engine.get_frames_drawn()
	_touch_origin = pad.size * Vector2(0.56, 0.37)
	var stick: Vector2 = pad._resting_stick_center()
	var pull: Vector2 = Vector2.UP * pad.stick_radius * 0.80
	var lamp: Vector2 = _point(&"throw")
	var blade: Vector2 = _point(&"melee")
	var before: Vector3 = player.global_position
	for tick: int in 448:
		match tick:
			25:
				_tap(0, stick, true)
				_drag(0, stick + pull, pull)
			78:
				_tap(0, stick + pull, false)
				_tap(1, _touch_origin, true)
			138:
				_tap(1, _touch_origin + _pan, false)
				_tap(2, stick, true)
				_drag(2, stick + pull, pull)
			158:
				_tap(3, lamp, true)
			197:
				_tap(2, stick + pull, false)
			216:
				_tap(3, lamp, false)
			218:
				_lineup()
			257:
				_tap(4, blade, true)
			264:
				_tap(4, blade, false)
			314:
				player.take_damage(
						player.armor + 4.0,
						player.global_position + Vector3(-2, 0, 2),
						&"left"
				)
				_tap(5, _touch_origin, true)
			369:
				_tap(5, _touch_origin + _pan, false)
			382:
				_tap(6, stick, true)
				_drag(6, stick + pull, pull)
			432:
				_tap(6, stick + pull, false)
		if tick >= 79 and tick < 109:
			_look_packet(1, Vector2(-9, -2.4))
		elif tick >= 112 and tick < 137:
			_look_packet(1, Vector2(10.8, 2.88))
		elif tick >= 316 and tick < 337:
			_look_packet(5, Vector2(-6, 0))
		elif tick >= 348 and tick < 369:
			_look_packet(5, Vector2(6, 0))
		await physics_frame
		if _marks.has(tick):
			var label: String = _marks[tick]
			_mark_list.append(
					{
						"label": label,
						"tick": tick,
						"frame": Engine.get_frames_drawn() - _start_frame,
						"position": player.global_position,
						"yaw": player.rotation.y,
						"pitch": player.pitch,
					}
			)
			u.check(
					is_equal_approx(air.tonemap_exposure, original_exposure),
					"locked exposure " + label
			)
			if _still_frames and DisplayServer.get_name() != "headless":
				_capture.call_deferred(label)
	u.data["first"] = _start_frame
	u.data["last"] = Engine.get_frames_drawn()
	u.data["marks"] = _mark_list
	u.data["contacts"] = game.get_node("RelayCast").ledger.snapshot()
	u.check(player.alive and not paused, "can continue walking")
	u.check(before.z - player.global_position.z > 7.0, "valid approach")
	game.open_main_menu()
	await u.frames(5)
	u.finish("SPANWATCH_WALK_RESULT")


func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var snap: Image = root.get_texture().get_image()
	u.check(snap.save_png(u.out_dir.path_join(label + ".png")) == OK, "saved " + label)


func _teleport_start() -> void:
	player.respawn(Transform3D(Basis.IDENTITY, Vector3(28.5, 0.05, 43.5)))
	player.set_input_owner(&"touch")
	_face(Vector3(29.78, 1.2, 11.8))
	game.feedback.reset()


func _look_packet(id: int, amount: Vector2) -> void:
	var movement: Vector2 = amount * (pad.size.x / 1280.0)
	_pan += movement
	_drag(id, _touch_origin + _pan, movement)


func _lineup() -> void:
	for offset: Vector3 in [
		Vector3(-1.25, 0, -3.9),
		Vector3(1.66, 0, -4.5),
		Vector3(-0.75, 0, -6.25),
		Vector3(0.86, 0, -6.6),
	]:
		var at: Vector3 = player.global_position + offset
		mission._spawn_enemy(at, &"xeno", &"test", true)

extends "res://tests/induction/field_phone.gd"
## Exercise the held signal, release, floor contact and intensity control
## through one continuous touch in each real station. No synthetic hit.

var _cast: Node
var _sled: CharacterBody3D
var _hand_mat: ShaderMaterial
var _lamp_mat: ShaderMaterial
var _count: int = 0
var _before: bool


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	if "runner" in OS.get_cmdline_user_args():
		u.check(u.data.chapter == 1, "Belfry runner")
		player.global_position = Vector3(31.02, 0.0, 42.83)
		player.velocity = Vector3.ZERO
		_face(player.global_position + Vector3.FORWARD * 3.0)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	_before = "baseline" in OS.get_cmdline_user_args()
	_cast = game.get_node("RelayCast")
	_sled = _cast.lamp
	_hand_mat = _cast.hand.lamp.material_override
	_lamp_mat = _sled.shell.material_override
	_cast.scanned.connect(func(_at: Vector3, _actors: Array[Node3D]) -> void: _count += 1)
	game.graphics.apply(StringName(_arg("tier", "low")))
	game.settings.impact_detail = true
	_set_flash(0.0)
	await u.frames(5)
	var hot: Vector2 = _point(&"throw")
	var abort: Vector2 = pad._grip.cancel_center
	_tap(11, hot, true)
	await u.frames(18)
	var held: Array[float] = []
	for i in 20:
		held.append(_hand_mat.get_shader_parameter(&"signal_energy"))
		await physics_frame
	u.data["hold_delta"] = held.max() - held.min()
	if not _before:
		u.check(u.data.hold_delta < 0.0001, "steady signal when flash is off")
	await u.screenshot("ready")
	_drag(11, abort, abort - hot)
	await u.frames(2)
	var cancelled: float = _hand_mat.get_shader_parameter(&"signal_energy")
	u.check(cancelled < held.min() * 0.45, "cancel region is visibly dimmer")
	_tap(11, abort, false)
	u.check(_count == 0 and _cast.cooldown == 0.0, "cancel leaves the signal ready")
	var ahead: Vector3 = player.global_position - player.global_basis.z * 1.45
	_face(ahead)
	_tap(12, hot, true)
	await u.frames(13)
	_tap(12, hot, false)
	u.check(_sled.airborne and not _cast.hand.lamp.visible, "handoff")
	var flight: Array[float] = []
	for i in 14:
		await physics_frame
		flight.append(_lamp_mat.get_shader_parameter(&"signal_energy"))
	u.data["flight_delta"] = flight.max() - flight.min()
	if not _before:
		u.check(u.data.flight_delta < 0.0001, "flight obeys zero flash")
	await _settle()
	if not _before:
		u.check(not _sled.get_node("Spill").visible, "no spill for the silent setting")
	await u.screenshot("steady")
	await _finish_signal()
	if not _before:
		await _lit_signal(hot)
		await _off_and_exit(hot)
	print("LAMP_PROBE ", JSON.stringify(u.data))
	game.open_main_menu()
	await u.frames(4)
	u.finish("DAY_LAMP_RESULT")


func _set_flash(amount: float) -> void:
	game.settings.flash_strength = amount
	game.settings.changed.emit(&"flash_strength")


func _settle() -> void:
	for i in 81:
		if _sled.landed or not _sled.airborne:
			break
		await physics_frame
	u.check(_sled.airborne and _sled.landed, "came to rest before pulse")
	u.data["where"] = str(_sled.global_position)
	u.data["settled"] = _sled._since_release
	_face(_sled.global_position)
	await u.frames(2)


func _finish_signal() -> void:
	var n: int = _count
	for i in 90:
		if not _sled.airborne:
			break
		await physics_frame
	u.check(_count == n + 1 and not _sled.visible, "one scan and one retirement")


func _lit_signal(hot: Vector2) -> void:
	_set_flash(1.0)
	for i in 360:
		if _cast._available:
			break
		await physics_frame
	u.check(_cast._available, "recharged")
	_face(player.global_position - player.global_basis.z * 1.45)
	_tap(14, hot, true)
	await u.frames(15)
	_tap(14, hot, false)
	await _settle()
	var spot: MeshInstance3D = _sled.get_node("Spill")
	var light: ShaderMaterial = spot.material_override
	u.check(spot.visible and spot.is_visible_in_tree(), "located on the floor")
	u.check(spot.get_child_count() == 0, "single receipt surface")
	var initial: float = light.get_shader_parameter(&"gain")
	u.check(initial > 0.0 and initial < 0.4, "bounded return")
	u.data["gain"] = initial
	u.data["screen"] = str(player.camera.unproject_position(spot.global_position))
	paused = true
	if "runner" in OS.get_cmdline_user_args():
		_runner_pair(spot)
	await u.screenshot("pool")
	_set_flash(0.25)
	var reduced: float = light.get_shader_parameter(&"gain")
	u.check(is_equal_approx(reduced, 0.25 * initial), "live reduction during pause")
	_set_flash(1.0)
	u.check(is_equal_approx(light.get_shader_parameter(&"gain"), reduced), "no flare on restore")
	_set_flash(0.0)
	u.check(not spot.visible and is_zero_approx(light.get_shader_parameter(&"gain")), "dark")
	await u.screenshot("quiet")
	paused = false
	await _finish_signal()
	u.check(_count == 2 and not spot.visible, "no carry over")


func _runner_pair(spot: MeshInstance3D) -> void:
	var anchor: Vector3 = spot.global_position
	u.check(absf(anchor.y - 0.026) < 0.001, "return above the weave")
	u.data["lamp_floor"] = str(anchor)
	var actual: Image = _sample_floor("live")
	spot.hide()
	var blank: Image = _sample_floor("blank")
	spot.show()
	spot.global_position.y = 0.011
	spot.force_update_transform()
	var prior: Image = _sample_floor("prior")
	spot.global_position = anchor
	spot.force_update_transform()
	var restored: Image = _sample_floor("restored")
	u.check(actual.get_data() == restored.get_data(), "same presentation before and after")
	u.check(prior.get_data() == blank.get_data(), "original return entirely below the runner")
	var lit: int = 0
	for y: int in actual.get_height():
		for x: int in actual.get_width():
			var base: float = blank.get_pixel(x, y).get_luminance()
			if actual.get_pixel(x, y).get_luminance() - base >= 0.045:
				lit += 1
	u.check(lit > 100 and lit < 0.02 * actual.get_width() * actual.get_height(), "local reflection")
	u.data["runner_pixels"] = lit


func _sample_floor(label: String) -> Image:
	RenderingServer.force_draw(false)
	var sample: Image = root.get_texture().get_image()
	u.check(sample.save_png(u.out_dir.path_join(label + ".png")) == OK, label)
	return sample


func _off_and_exit(hot: Vector2) -> void:
	_set_flash(1.0)
	for i in 360:
		if _cast._available:
			break
		await physics_frame
	u.check(_cast._available, "next signal available")
	_face(player.global_position - player.global_basis.z * 1.45)
	_tap(16, hot, true)
	await u.frames(14)
	game.settings.impact_detail = false
	game.settings.changed.emit(&"impact_detail")
	u.check(is_equal_approx(_hand_mat.get_shader_parameter(&"signal_energy"), 0.48), "quiet hold")
	game.settings.impact_detail = true
	game.settings.changed.emit(&"impact_detail")
	u.check(is_equal_approx(_hand_mat.get_shader_parameter(&"signal_energy"), 0.48), "no relight")
	_tap(16, hot, false, true)
	u.check(not _cast.hand.visible and _cast.cooldown == 0.0, "cancelled without charge")
	_tap(17, hot, true)
	await u.frames(12)
	_tap(17, hot, false)
	await _settle()
	var spot: MeshInstance3D = _sled.get_node("Spill")
	u.check(spot.visible, "restored for the next throw")
	game.get_node("EffectsDirector").clear()
	u.check(not spot.visible and _sled.airborne, "director clears only the visual")
	await u.frames(2)
	u.check(not spot.visible and _sled.airborne, "no stale light one frame later")
	await _finish_signal()
	u.check(_count == 3, "one scan even after a visual reset")

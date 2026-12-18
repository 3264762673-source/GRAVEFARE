extends "res://tests/seven/day_strike.gd"
## Present two glancing contacts on a real field rig. Inspect the ordinary
## (untagged) blast with a measured deck, an empty void and a time-scale edge.
## No gameplay events or damage are generated. Pass record to save frames.


func _run() -> void:
	await _enter_phone()
	var tier := StringName(_arg("tier", "medium"))
	var record: bool = OS.get_cmdline_user_args().has("record") and DisplayServer.get_name() != "headless"
	game.settings.can_save = false
	var old: StringName = game.graphics.setting
	game.graphics.apply(tier)
	game.settings.flash_strength = 1.0
	game.settings.impact_detail = true
	mission.set_physics_process(false)
	mission.set_process(false)
	_rack = game.get_node("StrikeRack")
	_plate = _place(&"elite", -0.72)
	_face(player.global_position + Vector3(0.0, 1.16, -3.1))
	await u.frames(16)
	_plate.process_mode = Node.PROCESS_MODE_DISABLED
	await _glancing_contacts(record)
	_plate.hide()
	var fx: Node3D = game.get_node("EffectsDirector/ExplosionFX")
	var bank: Node3D = level.get_node("GreyBlast")
	fx.clear()
	_measure_deck(fx, bank)
	fx.clear()
	_time_edges(bank.slots[0], tier)
	if record:
		await _replay_sheet(bank.slots[0])
	fx.clear()
	u.data["tier"] = tier
	game.open_main_menu()
	game.graphics.apply(old)
	await u.frames(8)
	u.finish("SHIFT_FLIGHT_RESULT")


func _glancing_contacts(record: bool) -> void:
	var peaks: Array[float] = []
	var stamp: Vector3 = _plate.global_position + Vector3(0.385, 1.69, 0.93)
	for side: float in [-1.0, 1.0]:
		var hit: RefCounted = load("res://game/core/hit_info.gd").new()
		hit.attacker = player
		hit.target = _plate
		hit.damage = 1.0
		hit.region = &"torso"
		hit.position = stamp
		hit.normal = Vector3.BACK
		hit.direction = Vector3(side * 0.63, 0.0, -0.78).normalized()
		hit.killed = side > 0.0
		var count: int = _rack.placements
		_rack._strike(hit)
		_rack._strike(hit)
		_rack.set_process(false)
		var slot: MeshInstance3D = _rack._pool.back()
		u.check(_active(_plate) and _rack.placements == count + 1, "one metal contact")
		u.check(slot._frame.basis.x.dot(Vector3.RIGHT * side) > 0.97, "tangent follows travel")
		u.check(slot._frame.basis.z.dot(hit.normal) > 0.999, "same face")
		_check_filings(slot.mesh as ArrayMesh)
		var timing: Vector3 = slot.chips.get_shader_parameter(&"timing")
		u.check(timing.x == 0.0 and timing.y > 1.0 and timing.z == 1.0, "fresh pin")
		var flash_image: Image
		if record:
			await u.screenshot("contact_%d" % int(side))
			flash_image = root.get_texture().get_image()
		slot.advance(0.031)
		if record:
			await u.screenshot("trail_%d" % int(side))
			_measure_pin(flash_image, root.get_texture().get_image(), stamp, int(side))
		game.settings.flash_strength = 0.25
		_rack._process(0.0)
		var reduced: Vector4 = slot.temper.get_shader_parameter(&"pulse")
		u.check(reduced.z > 0.0 and reduced.z <= 0.341, "live reduction")
		peaks.append(reduced.z)
		game.settings.flash_strength = 1.0
		_rack._process(0.0)
		u.check(slot.temper.get_shader_parameter(&"pulse") == reduced, "held gain cannot relight")
		slot.advance(0.13)
		u.check(slot.event == 0 and not slot.visible, "no residual glow")
		_rack.clear()
	u.data["quarter_peaks"] = peaks
	_strike(_plate)
	_rack._physics_process(0.0)
	u.check(_gain() > 0.3 and _rack._floor.visible, "deck accent present")
	game.settings.flash_strength = 0.25
	_rack._process(0.0)
	u.check(_gain() > 0.0 and _gain() <= 0.078, "deck accent follows setting")
	game.settings.flash_strength = 0.0
	_rack._process(0.0)
	u.check(_clear_floor(), "no deck accent at zero")
	_rack.clear()
	game.settings.flash_strength = 1.0


func _check_filings(batch: ArrayMesh) -> void:
	var valid: bool = (
			batch != null and batch.get_surface_count() == 1
			and batch.surface_get_primitive_type(0) == Mesh.PRIMITIVE_TRIANGLES
			and batch.surface_get_array_len(0) == 34 and batch.surface_get_array_index_len(0) == 60
			and (batch.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV) != 0
	)
	u.check(valid, "one surface for the pin, three trails and three folded chips")
	if not valid:
		return
	# filings.gdshader selects each piece by floor(U / 2). No triangle
	# may interpolate between different flight paths.
	var arrays: Array = batch.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces: Array[int] = [0, 0, 0, 0, 0, 0, 0]
	for start: int in range(0, indices.size(), 3):
		var piece: int = floori(uv[indices[start]].x * 0.5)
		if piece < 0 or piece >= faces.size():
			u.check(false, "filing outside the seven shader slots")
			return
		for corner: int in [1, 2]:
			if floori(uv[indices[start + corner]].x * 0.5) != piece:
				u.check(false, "triangle spans independent filings")
				return
		faces[piece] += 1
	u.data["filing_faces"] = faces
	u.check(faces == [2, 2, 2, 2, 4, 4, 4], "two facets on each rolled chip")


## Compare the first glint with its own fading tail over 31 ms. The depth
## test can correctly hide a buried stamp even when all uniforms are valid.
func _measure_pin(first: Image, later: Image, stamp: Vector3, side: int) -> void:
	var size := Vector2(first.get_size())
	var lens: Camera3D = player.camera
	var centre: Vector2 = lens.unproject_position(stamp) * size / root.get_visible_rect().size
	var radius: int = maxi(9, ceili(size.y * 0.031))
	var count: int = 0
	var peak: float = 0.0
	for y in range(maxi(0, int(centre.y) - radius), mini(int(size.y), int(centre.y) + radius)):
		for x in range(maxi(0, int(centre.x) - radius), mini(int(size.x), int(centre.x) + radius)):
			var diff: float = first.get_pixel(x, y).get_luminance() - later.get_pixel(x, y).get_luminance()
			count += int(diff > 0.05)
			peak = maxf(peak, diff)
	u.data["pin_%d" % side] = {"centre": str(centre), "changed": count, "peak": peak}
	u.check(count >= 3 and peak > 0.09, "presented contact brightens above its own tail")


func _measure_deck(fx: Node3D, bank: Node3D) -> void:
	var ground: Vector3 = player.global_position
	var heights: Array[float] = []
	for rise: float in [0.26, 0.91, 2.1, -80.0]:
		var at: Vector3 = ground + Vector3.UP * rise
		var slot: Node3D = bank.slots[fx._next]
		fx.play(at, 3.5)
		u.check(slot.is_active() and not slot.has_pulse(), "ordinary release")
		var drop: float = slot._material.get_shader_parameter(&"deck_drop")
		heights.append(drop)
		if rise > 1.34 or rise < 0.0:
			u.check(drop == -1.0, "no midair reflection")
		else:
			u.check(absf(drop - rise) < 0.04, "registered deck")
	u.check(is_equal_approx(heights[1] - heights[0], 0.65), "elevation follows source")
	u.check(fx.stats().scorches == 3, "residue independent of rebound range")
	u.data["deck"] = heights


func _time_edges(jet: Node3D, tier: StringName) -> void:
	var saved: float = Engine.time_scale
	var at: Vector3 = player.global_position + Vector3(0.0, 0.6, -3.4)
	for hz: int in [15, 30, 60, 120]:
		Engine.time_scale = 1.0
		var dt: float = 1.0 / hz
		jet.play(at, 3.5, 0.74, 0.34, 211)
		jet.set_process(false)
		jet.set_speed(1.0)
		var deck: float = jet._material.get_shader_parameter(&"deck_drop")
		u.check(is_equal_approx(deck, 0.66), "slot reuse resets the floor")
		jet.set_deck(-1.0)
		Engine.time_scale = 0.05
		jet._process(dt)
		u.check(jet.is_active() and is_equal_approx(jet._age, dt), "slow entry " + str(hz))
		var burst: Vector4 = jet._material.get_shader_parameter(&"burst")
		u.check(burst.x > 0.0 and burst.x <= 0.0181, "first glint")
		u.check(jet._pulse.visible == (tier != &"low"), "quality controls light")
		Engine.time_scale = 1.0
		jet._process(dt * 0.05)
		u.check(is_equal_approx(jet._age, 2.0 * dt), "slow exit " + str(hz))
		jet.set_speed(0.0)
		jet._process(0.07)
		u.check(is_equal_approx(jet._age, 2.0 * dt), "explicit hold")
		jet.set_speed(1.0)
		jet._process(0.739 - 2.0 * dt)
		u.check(jet.is_active(), "last millisecond")
		jet._process(0.002)
		u.check(not jet.is_active() and not jet._pulse.visible, "clear at 740 ms")
	Engine.time_scale = saved


func _replay_sheet(jet: Node3D) -> void:
	var at: Vector3 = player.global_position + Vector3(-1.27, 0.6, -4.1)
	_face(at + Vector3(1.27, -0.11, 0.0))
	await u.frames(5)
	jet.play(at, 3.5, 0.74, 0.34, 211)
	jet.set_process(false)
	jet.set_deck(0.6)
	for ms: int in [18, 84, 163, 340]:
		jet._draw_at(float(ms) * 0.001)
		await u.screenshot("release_%03d" % ms)
	jet.stop()

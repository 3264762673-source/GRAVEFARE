extends "res://tests/d54/m1_check.gd"
## Launch either actual field chapter. Give the optional heavy profile only
## inside this fixture, through the ordinary catalog and equip path. For a
## before/after pair, use the same tier, fixed FPS, chapter and canvas size.

const REPORT: String = "FIELD_EDGE_ROUTE_RESULT"

var _edge_fx: Node3D
var _legacy: Node3D
var _events: Node
var _rig: Skeleton3D
var _draw: bool
var _compact: bool
var _phase: String
var _shots: int
var _sweeps: int
var _hits: int
var _fired: int
var _watch: int = -1
var _sequence: Array[Dictionary] = []
var _saved: Dictionary = {}
var _peak: float
var _muzzle_error: float
var _edge_error: float
var _fresh: int
var _active: int
var _max_lights: int
var _tip_power: float
var _first_event_us: int
var _first_draw_ms: float
var _timing: bool
var _warm: Array[Dictionary] = []
var _previous_draw: int


func _run() -> void:
	u = Util.new(self)
	var scratch: String = ProjectSettings.globalize_path("res://tmp/seven/edge/")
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
	_compact = "compact" in OS.get_cmdline_user_args()
	_timing = "timing" in OS.get_cmdline_user_args()
	var tier := StringName(_arg("tier", "medium"))
	var chapter: int = _arg("chapter", "1").to_int()
	await u.enter_main(false)
	game = u.game_root()
	if not _draw:
		game.open_main_menu()
		root.size = Vector2i(844, 390)
	else:
		for frame in 1500:
			if not game.boot_loading():
				break
			await process_frame
		u.check(not game.boot_loading(), "boot within budget")
	var quality: StringName = game.graphics.setting
	game.graphics.apply(tier)
	u.check(game.graphics.tier == tier, "quality tier")
	var strength: float = game.settings.flash_strength
	var camera_amount: float = game.settings.camera_strength
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	_strength(1.0)
	game.touch.force_visible = true
	if await _open(chapter):
		await _exercise()
	if _draw and RenderingServer.frame_post_draw.is_connected(_observe):
		RenderingServer.frame_post_draw.disconnect(_observe)
	_phase = ""
	game.open_main_menu()
	await u.frames(6)
	if is_instance_valid(_edge_fx):
		u.check(
				not _edge_fx.is_processing()
				and not _edge_fx._lamp.visible
				and not _edge_fx._ink.visible,
				"return clears local effects"
		)
	_strength(strength)
	game.settings.camera_strength = camera_amount
	game.settings.changed.emit(&"camera_strength")
	game.graphics.apply(quality)
	u.data["chapter"] = chapter
	u.data["draw"] = _draw
	u.data["tier"] = tier
	u.data["size"] = [root.size.x, root.size.y]
	u.data["saved"] = _saved.keys()
	u.finish(_report_name())


func _report_name() -> String:
	return REPORT


func _open(chapter: int) -> bool:
	game.start_induction(chapter)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	var film: Node = level.get_node("Orders")
	_edge_fx = game.get_node_or_null("FieldEdge")
	var slow_cover: bool = OS.get_cmdline_user_args().has("slow_cover")
	var previous_speed: float = 1.0
	if _draw and _edge_fx != null:
		previous_speed = _edge_fx._dust.speed_scale
		# At fixed 60 Hz this ages only the hidden particle by 133 ms per draw.
		if slow_cover:
			_edge_fx._dust.speed_scale = 8.0
		_previous_draw = Time.get_ticks_usec()
		RenderingServer.frame_post_draw.connect(_warm_frame)
	for i in 360:
		await process_frame
		film.skip()
		if not film.active:
			break
	if RenderingServer.frame_post_draw.is_connected(_warm_frame):
		RenderingServer.frame_post_draw.disconnect(_warm_frame)
		_edge_fx._dust.speed_scale = previous_speed
	u.check(not film.active and player.camera.current, "field gameplay within 360 frames")
	if film.active or not player.camera.current:
		return false
	player.set_input_owner(&"script")
	player.invulnerable = true
	mission.set_process(false)
	mission.set_physics_process(false)
	await u.frames(32)
	_legacy = game.get_node("EffectsDirector/WeaponFX")
	_events = root.get_node("CombatEvents")
	_rig = player.view_model.hands.get_node("Model/Skeleton3D")
	u.check(_edge_fx != null, "production scene installed")
	if _draw and _edge_fx != null:
		var expected: int = 3 if chapter == 2 else 2
		u.check(
				_edge_fx.primed == expected and not _edge_fx._primer.visible,
				"offstage shader draws complete"
		)
		u.check(
				_edge_fx.surface_draws == 4
				and not _edge_fx._sample.visible
				and not _edge_fx._dust.visible
				and not _edge_fx._dust.emitting
				and _edge_fx._dust.material_override == null,
				"surface samples complete"
		)
		u.check(_warm.size() == expected + 4, "surface samples inside existing opening")
		u.data["warm"] = _warm
	if not u.failures.is_empty():
		return false
	_events.weapon_fired.connect(_released)
	_events.hit_landed.connect(_contact)
	_events.melee_swung.connect(_swing)
	if _draw:
		RenderingServer.frame_post_draw.connect(_observe)
	else:
		_rig.skeleton_updated.connect(_observe, CONNECT_DEFERRED)
	return true


func _warm_frame() -> void:
	var now: int = Time.get_ticks_usec()
	var dt: float = float(now - _previous_draw) * 0.001
	_previous_draw = now
	for sample: Node3D in [_edge_fx._primer, _edge_fx._dust, _edge_fx._sample]:
		if not sample.visible:
			continue
		var film: Node = level.get_node("Orders")
		var shutter: ColorRect = film.get_node("HudLayer/Film/Shutter")
		var lens: Camera3D = level.get_node("MonsterPrewarm/View/Camera")
		var active: Camera3D = root.get_camera_3d()
		var covered: bool = shutter.is_visible_in_tree() and shutter.color.a == 1.0
		var excluded: bool = (
				active == null
				or not active.is_position_in_frustum(sample.global_position)
		)
		u.check(
				lens.is_current() and lens.is_position_in_frustum(sample.global_position),
				"in proof frustum"
		)
		u.check(covered or excluded, "no sample in player view")
		var receipt: Dictionary = {
			"name": sample.name, "covered": covered, "outside": excluded, "frame_ms": dt,
		}
		if sample == _edge_fx._dust:
			var carrier: CPUParticles3D = _edge_fx._dust
			receipt["material"] = carrier.material_override.resource_path
			receipt["emitting"] = carrier.emitting
			receipt["lifetime"] = carrier.lifetime
			receipt["speed"] = carrier.speed_scale
			u.check(
					carrier.emitting and carrier.amount == 1,
					"one live offstage particle for " + carrier.material_override.resource_path
			)
		u.check(
				not _edge_fx._core.visible
				and not _edge_fx._lamp.visible
				and not _edge_fx._ink.visible,
				"silent prewarm"
		)
		_warm.append(receipt)


func _strength(amount: float) -> void:
	game.settings.flash_strength = amount
	game.settings.changed.emit(&"flash_strength")


func _exercise() -> void:
	var gun: Node = player.weapons
	var witness: Node3D = mission._spawn_enemy(
			player.global_position + Vector3(-1.28, 0.0, -5.15),
			&"elite",
			&"test",
			false
	)
	witness.set_physics_process(false)
	witness.look_at(player.global_position)
	_face(player.global_position + Vector3(0.0, 1.27, -5.15))
	await u.frames(12)
	await _burst(&"bolter", 1.0, 120)
	await _burst(&"bolter", 0.25, 4)
	await _burst(&"bolter", 0.0, 4)
	var heavy: Resource = load("res://game/v2/weapons/heavy_minigun.tres")
	if not gun.catalog.has(heavy):
		gun.catalog.append(heavy)
	gun.give_weapon(&"heavy_minigun", true)
	await u.frames(40)
	u.check(gun.current.id == &"heavy_minigun", "optional heavy fixture")
	_strength(1.0)
	_begin("spin")
	intent.fire = true
	await u.frames(10)
	intent.clear()
	await u.frames(36)
	u.check(_shots == 0 and _peak == 0.0, "interrupted preparation stays dark")
	_phase = ""
	await _burst(&"heavy_minigun", 1.0, 120)
	await _burst(&"heavy_minigun", 0.0, 41)
	gun.select_weapon_id(&"rail")
	await u.frames(40)
	await _burst(&"rail", 1.0, 3)
	await u.frames(69)
	await _burst(&"rail", 0.0, 3)
	if _draw:
		await _mute_glint()
	if is_instance_valid(witness):
		witness.queue_free()
	_strength(1.0)
	gun.select_weapon_id(&"chainsword")
	await u.frames(40)
	_face(player.global_position + Vector3(0, 1, -1.9))
	await _slash(false)
	await _slash(true)


func _mute_glint() -> void:
	await u.frames(73)
	_strength(1.0)
	var flash: Node3D = _legacy._flashes[_legacy._flash_next]
	var arsenal: Node = game.get_node("EffectsDirector/ArsenalFX")
	var trace: Node3D = arsenal._beams[arsenal._beam_next]
	var actor: Node3D = player.view_model.weapon_model
	var material: ShaderMaterial = actor.get_node("Slide/Core").material_override
	intent.fire_pressed = true
	for tick in 24:
		await RenderingServer.frame_post_draw
		if flash.visible:
			break
	u.check(flash.visible and trace.visible, "actual local stamp and trace active")
	u.check(material.get_shader_parameter(&"pulse") > 0.0, "dial receives impulse")
	var charge: float = material.get_shader_parameter(&"charge")
	var angle: float = actor._angle
	_strength(0.0)
	u.check(
			not flash.visible and not trace.visible and flash._light.light_energy == 0.0,
			"immediate optical mute"
	)
	u.check(is_zero_approx(material.get_shader_parameter(&"pulse")), "immediate crystal mute")
	u.check(
			angle == actor._angle and material.get_shader_parameter(&"charge") == charge,
			"mechanical state retained"
	)
	await u.frames(12)


func _begin(label: String) -> void:
	_phase = label
	_sequence = []
	_shots = 0
	_hits = 0
	_sweeps = 0
	_fired = -1
	_peak = 0.0
	_active = 0
	_fresh = 0
	_muzzle_error = 0.0
	_edge_error = 0.0
	_max_lights = 0
	_tip_power = 0.0
	_first_event_us = 0
	_first_draw_ms = -1.0


func _burst(id: StringName, strength: float, frames: int) -> void:
	_strength(strength)
	_begin("%s_%d" % [id, roundi(strength * 100.0)])
	var gun: Node = player.weapons
	u.check(gun.current.id == id, "held " + _phase)
	var before: int = gun.rounds()
	var reports: int = _legacy.stats().fired
	intent.fire = true
	intent.fire_pressed = true
	await u.frames(frames)
	intent.clear()
	await u.frames(18)
	var rounds: int = before - gun.rounds()
	u.check(_shots > 0 and rounds == _shots, "one consumed per report " + _phase)
	u.check(_legacy.stats().fired - reports == _shots, "director report count " + _phase)
	if id != &"rail":
		u.check(_max_lights <= 1, "one view light " + _phase)
		if strength == 0.0:
			u.check(_peak == 0.0 and _active == 0, "dark releases " + _phase)
		else:
			var max_gain: float = (
					_edge_fx.heavy_warmth if id == &"heavy_minigun"
					else _edge_fx.warmth
			)
			u.check(_peak > 0.0 and _peak <= max_gain * strength + 0.0001, "bounded peak " + _phase)
			u.check(_active > 0 and _muzzle_error < 0.0002, "warm core tracks final hand " + _phase)
			if frames == 120:
				_rhythm()
		u.check(not _edge_fx._lamp.visible and not _edge_fx._core.visible, "no residual glow")
	if id == &"rail" and strength == 0.0 and _draw:
		var material: ShaderMaterial = (
				player
				.view_model
				.weapon_model
				.get_node("Slide/Core")
				.material_override
		)
		u.check(is_zero_approx(material.get_shader_parameter(&"pulse")), "muted dial impulse")
	(
			u.data[_phase]
	) = {
		"reports": _shots,
		"event_to_draw_ms": _first_draw_ms,
		"rounds": rounds,
		"peak": _peak,
		"lights": _max_lights,
		"active": _active,
		"error": _muzzle_error,
		"curve": _sequence,
	}
	_phase = ""


func _rhythm() -> void:
	# Require genuine valleys during sustained fire. Ignore the darkness
	# after release and the slower initial wind-up of the heavy variant.
	var last: int = 0
	for i in _sequence.size():
		if _sequence[i].after == 0:
			last = i
	var low: int = 0
	var high: int = 0
	for i in range(floori(float(last) / 3.0), last):
		var energy: float = _sequence[i].light
		if energy < 0.37 * _peak:
			low += 1
		if energy > 0.78 * _peak:
			high += 1
	u.check(low >= 2 and high >= 2, "visible pulse rhythm under held fire " + _phase)


func _slash(hit: bool) -> void:
	var victim: Node3D
	if hit:
		(
				victim
		) = mission._spawn_enemy(
				player.global_position + Vector3(0, 0, -1.9),
				&"elite",
				&"test",
				false
		)
		victim.set_physics_process(false)
		victim.look_at(player.global_position)
		await u.frames(8)
	var marks: int = game.get_node("StrikeRack").placements
	_begin("strike" if hit else "air")
	intent.fire_pressed = true
	await u.frames(49)
	u.check(_hits == int(hit) and _sweeps == 1, "real sweep outcomes " + _phase)
	u.check(game.get_node("StrikeRack").placements - marks == int(hit), "one receiver per contact")
	var ink: MeshInstance3D = _edge_fx._ink
	u.check(_active >= 2 and _fresh >= 2 and _edge_error < 0.0002, "blade attachment " + _phase)
	u.check(
			is_equal_approx(_tip_power, ink.contact_gain if hit else ink.drift_gain),
			"honest stroke gain"
	)
	u.check(not ink.visible and ink.count == 0, "no return trail")
	(
			u.data[_phase]
	) = {
		"hits": _hits,
		"fresh": _fresh,
		"active": _active,
		"error": _edge_error,
		"peak": _tip_power,
		"samples": _sequence,
	}
	_phase = ""
	if is_instance_valid(victim):
		victim.queue_free()
	await u.frames(4)


func _released(id: StringName, pose: Transform3D) -> void:
	if _phase.is_empty():
		return
	_shots += 1
	_fired = Engine.get_process_frames()
	if _shots == 1:
		_first_event_us = Time.get_ticks_usec()
	var marker: Node3D = player.view_model.weapon_model.get_node("Muzzle")
	u.check(id == player.weapons.current.id, "active model")
	u.check(pose.origin.distance_to(marker.global_position) < 0.0002, "original emission marker")


func _contact(hit: RefCounted) -> void:
	if hit.weapon_id == &"chainsword" and hit.attacker == player:
		_hits += 1


func _swing(id: StringName) -> void:
	if id == &"chainsword":
		_sweeps += 1


func _observe() -> void:
	var frame: int = Engine.get_process_frames()
	if _phase.is_empty() or frame == _watch:
		return
	_watch = frame
	if _phase in ["air", "strike"]:
		_check_edge()
		return
	var count: int = 0
	var light: float = 0.0
	var on: bool = false
	for slot: Node3D in _legacy._d54_flashes:
		if slot.visible:
			count += int(slot._light.light_energy > 0.0)
			light += slot._light.light_energy
			on = on or slot._side.visible
	if _edge_fx._core.visible:
		var marker: Node3D = player.view_model.weapon_model.get_node("Muzzle")
		(
				_muzzle_error
		) = maxf(
				_muzzle_error,
				_edge_fx._core.global_position.distance_to(marker.global_position)
		)
		on = true
	light += _edge_fx._lamp.light_energy
	count += int(_edge_fx._lamp.visible)
	_peak = maxf(_peak, light)
	_max_lights = maxi(_max_lights, count)
	_active += int(on)
	if _shots > 0:
		_sequence.append({ "after": frame - _fired, "light": light, "core": on })
		if _shots == 1:
			if _draw and _first_draw_ms < 0.0:
				_first_draw_ms = float(Time.get_ticks_usec() - _first_event_us) * 0.001
			_capture("initial")
			if not _compact and frame - _fired >= 1:
				_capture("fall")
		elif _shots >= 7:
			_capture("held")


func _check_edge() -> void:
	var gun: Node = player.weapons
	if not gun.swinging:
		return
	var t: float = gun.current.swing_time - gun.swing_left
	var ink: MeshInstance3D = _edge_fx._ink
	_active += int(ink.visible)
	if ink.count > 0:
		var from: Vector4 = ink.knots[ink.newest * 2]
		var to: Vector4 = ink.knots[ink.newest * 2 + 1]
		if absf(ink.elapsed - from.w) < 0.0001:
			var tip: Node3D = player.view_model.weapon_model.get_node("Muzzle")
			var point: Vector3 = player.camera.to_local(tip.global_position)
			_edge_error = maxf(_edge_error, point.distance_to(Vector3(to.x, to.y, to.z)))
			_tip_power = maxf(_tip_power, to.w)
			_fresh += 1
			_sequence.append({ "at": t, "power": to.w, "contacts": _hits })
			if _hits == 0:
				u.check(is_equal_approx(to.w, ink.drift_gain), "no premature hit gain")
	if t >= 0.11:
		_capture("approach")
	if t >= 0.15 and not _compact:
		_capture("crossing")
	if t >= 0.21:
		_capture("sweep")
	if t >= 0.29 and not _compact:
		_capture("release")


func _capture(suffix: String) -> void:
	if not _draw or _timing:
		return
	var key: String = _phase + "_" + suffix
	if _saved.has(key):
		return
	_saved[key] = Engine.get_process_frames()
	var picture: Image = root.get_texture().get_image()
	u.check(picture.save_png(u.out_dir.path_join(key + ".png")) == OK, "saved " + key)

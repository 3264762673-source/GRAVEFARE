extends "res://tests/seven/day_strike.gd"
## Presentation-only interruption probes. Use shift_exposure for actual
## touch and damage. This one changes the slider within a single draw.

var _post: Node
var _fan: Node2D
var _edge: Node3D
var _world: Node3D


func _run() -> void:
	await _enter_phone()
	mission.set_process(false)
	mission.set_physics_process(false)
	game.settings.can_save = false
	var previous: StringName = game.graphics.setting
	game.graphics.apply(&"medium")
	game.settings.set_value(&"flash_strength", 1.0)
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"camera_strength", 1.0)
	_fan = level.get_node("FieldHit")
	_edge = game.get_node("FieldEdge")
	_world = game.get_node("EffectsDirector/WeaponFX")
	_post = game._v2_post_fx
	_rack = game.get_node("StrikeRack")
	_plate = _place(&"elite", 0.0)
	_face(_plate.aim_point())
	await u.frames(14)
	u.check(_post._field_grade and _world._chapter >= _world.d54_min_chapter, "field profile")
	_overlaps()
	_trim()
	_simple()
	_incoming()
	# All slots have been dark at least once. Reuse them in a real campaign
	# level to catch colour or visibility surviving the scene transition.
	for i in _world._d54_impacts.size():
		_material(_surface(), 0.0)
	game.open_main_menu()
	await u.frames(4)
	await _enter(false)
	u.check(not game.is_field_level() and not game._v2_post_fx._field_grade, "campaign")
	for i in _world._d54_impacts.size():
		_material(_surface(), 1.0)
	game.settings.set_value(&"flash_strength", 0.5)
	var ordinary: Node3D = _surface()
	game.settings.set_value(&"flash_strength", 0.0)
	_material(ordinary, 1.0)
	game.open_main_menu()
	game.graphics.apply(previous)
	await u.frames(5)
	u.finish("SHIFT_QUENCH_RESULT")


func _surface() -> Node3D:
	var slot: Node3D = _world._d54_impacts[_world._d54_impact_next]
	var count: int = _world.stats().surface_hits
	_world.play_surface_hit(player.eye_position() + Vector3.FORWARD * 2.7, Vector3.BACK, &"bolter", level)
	u.check(_world.stats().surface_hits == count + 1 and slot.visible, "existing world impact")
	return slot


func _material(slot: Node3D, value: float) -> void:
	u.check(
			is_equal_approx(slot.flash.color.a, value)
			and is_equal_approx(slot.sparks.color.a, value)
			and slot.flash.visible == (value > 0.0)
			and slot.sparks.visible == (value > 0.0)
			and slot.dust.visible and slot.dust.emitting, "two additive layers and one dust cue"
	)


func _overlaps() -> void:
	_post._trigger_flash(Color.WHITE, 0.32, 0.12)
	var flash: float = _post.flash_level()
	game.settings.set_value(&"flash_strength", 0.5)
	_post._trigger_glitch(0.4, 0.14, &"kill")
	var edge: float = _post.glitch_level()
	game.settings.set_value(&"flash_strength", 0.25)
	_post._trigger_grain(0.16, 0.4)
	var dust: float = _post.grain_level()
	game.settings.set_value(&"flash_strength", 0.125)
	var limited := Vector3(_post.flash_level(), _post.glitch_level(), _post.grain_level())
	u.data["post"] = str(limited)
	u.check(flash > 0.0 and edge > 0.0 and dust > 0.0, "three decorative pulses")
	u.check(
			limited.is_equal_approx(Vector3(flash * 0.125, edge * 0.25, dust * 0.5)),
			"independent peak ratios"
	)
	game.settings.set_value(&"flash_strength", 1.0)
	u.check(
			limited.is_equal_approx(Vector3(_post.flash_level(), _post.glitch_level(), _post.grain_level())),
			"no post relight"
	)


func _trim() -> void:
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = player
	info.target = _plate
	info.is_melee = true
	info.damage = 2.0
	info.tier = 2
	info.region = &"torso"
	info.position = _plate.aim_point()
	info.direction = player.eye_position().direction_to(info.position)
	info.normal = -info.direction
	var impact: Node3D = _surface()
	_material(impact, 1.0)
	_fan._on_hit(info)
	_rack._strike(info)
	_rack._physics_process(0.0)
	var slot: Node3D = _rack._pool.back()
	var marker: Node3D = player.view_model.weapon_model.get_node("Muzzle")
	_edge.discharge(&"bolter", marker)
	var flare: ShaderMaterial = _edge._core.material_override
	u.check(
			_edge._core.visible and is_equal_approx(flare.get_shader_parameter(&"strength"), 1.0),
			"muzzle shader starts at full strength"
	)
	u.check(slot.visible and _fan.visible and _edge._lamp.visible and _gain() > 0.0, "initial optical cues")
	game.settings.set_value(&"flash_strength", 0.25)
	u.check(
			_edge._core.visible and is_equal_approx(flare.get_shader_parameter(&"strength"), 0.25),
			"muzzle shader dims with the lamp in the same draw"
	)
	_material(impact, 0.25)
	var pulse: Vector4 = slot.temper.get_shader_parameter(&"pulse")
	var power: float = _edge._lamp.light_energy
	u.check(
			_fan._gain <= 0.25 and _gain() <= 0.078 and pulse.z <= 0.341
			and is_equal_approx(power, _edge.warmth * 0.25), "all receivers dim immediately"
	)
	game.settings.set_value(&"flash_strength", 1.0)
	_material(impact, 0.25)
	u.check(
			_edge._core.visible and is_equal_approx(flare.get_shader_parameter(&"strength"), 0.25),
			"raising the slider cannot brighten the current muzzle flash"
	)
	u.check(
			slot.temper.get_shader_parameter(&"pulse") == pulse and power == _edge._lamp.light_energy
			and _fan._gain <= 0.25, "no contact relight"
	)
	game.settings.set_value(&"flash_strength", 0.0)
	_material(impact, 0.0)
	u.check(not _edge._core.visible and not _edge.is_processing(), "zero cancels the muzzle flash")
	u.check(
			not slot.visible and not _fan.visible and not _edge._lamp.visible
			and _clear_floor() and _post.flash_level() == 0.0 and _post.glitch_level() == 0.0
			and _post.grain_level() == 0.0, "no additive light"
	)
	game.settings.set_value(&"flash_strength", 1.0)
	u.check(not _edge._core.visible and not _edge._lamp.visible, "cancelled flash stays dark")
	_edge.discharge(&"bolter", marker)
	u.check(
			_edge._core.visible and _edge._core.material_override == flare
			and is_equal_approx(flare.get_shader_parameter(&"strength"), 1.0),
			"new shot restores full strength on the same material"
	)
	game.settings.set_value(&"flash_strength", 0.0)


func _simple() -> void:
	game.settings.set_value(&"flash_strength", 1.0)
	_strike(_plate)
	var impact: Node3D = _surface()
	game.settings.set_value(&"impact_detail", false)
	_material(impact, 0.0)
	u.check(not _rack.is_processing() and _clear_floor(), "detail off clears pending light")
	game.settings.set_value(&"impact_detail", true)
	_material(impact, 0.0)
	game.settings.set_value(&"flash_strength", 0.0)


func _incoming() -> void:
	# DamageScreen owns the red edge. The colour grade sits on a
	# different clock, with its own steady value under the brief lift.
	player.invulnerable = false
	game.settings.set_value(&"flash_strength", 1.0)
	var source: Vector3 = player.global_position + Vector3.LEFT
	var edge: CanvasLayer = _post.damage
	var steady: float = _post.grade_amount_now
	player.take_damage(player.armor + 6.0, source, &"left")
	_post._update_grade(0.0)
	edge._process(0.0)
	var peak := Vector2(edge.hit, _post.grade_amount_now - steady)
	u.check(is_equal_approx(peak.x, 0.186) and peak.y > 0.0, "edge and local grade active")
	var hud: Control = game.get_node("HudLayer/ImpactReadout")
	for value: float in [0.25, 1.0, 0.125, 0.0]:
		game.settings.set_value(&"flash_strength", value)
		var expected: Vector2 = peak * minf(value, 0.25)
		var actual := Vector2(edge.hit, _post.grade_amount_now - steady)
		u.data["incoming_%s" % value] = str(actual)
		u.check(actual.is_equal_approx(expected), "same draw at %s" % value)
		u.check(is_equal_approx(edge._mat.get_shader_parameter(&"hit"), expected.x), "visible edge at %s" % value)
		_post._update_grade(0.0)
		u.check(is_equal_approx(_post.grade_amount_now, steady + expected.y), "grade held at %s" % value)
		u.check(hud._hp_loss == 6.0 and player.health_loss == 6.0, "unchanged loss at %s" % value)
	# Even at zero, a fresh hit can start a grade clock. Turning the
	# slider back up must wait for fresh damage before raising the grade.
	player.take_damage(2.0, source, &"left")
	game.settings.set_value(&"flash_strength", 1.0)
	_post._update_grade(0.0)
	u.check(edge.hit == 0.0 and is_equal_approx(_post.grade_amount_now, steady), "silent contact stays dark")
	player.take_damage(6.0, source, &"left")
	_post._update_grade(0.0)
	u.check(Vector2(edge.hit, _post.grade_amount_now - steady).is_equal_approx(peak), "fresh contact restores peak")
	game.settings.set_value(&"flash_strength", 0.0)

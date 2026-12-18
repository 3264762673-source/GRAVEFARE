extends "res://tests/seven/day_climb.gd"
## Observe the real cue, including the intervals immediately before and after it.

const BODY: NodePath = ^"Model/Model/Armature/Skeleton3D/char1"

var _outline: Material
var _flash: Material
var _sampled: Array[int] = []
var _offers: Array[int] = []
var _control: bool
var _live_outline: bool
var _during_title: int
var _filings_off: bool
var _distances: Array[float] = []
var _rack: Node
var _sample: MeshInstance3D
var _prior_position: Vector3
var _live_chips: bool
var _cleared: bool


func _result_marker() -> String:
	return "DAY_OUTLINE_RESULT"


func _journey() -> void:
	var heat: Node = level.get_node("MonsterPrewarm")
	_control = _arg("outline", "on") == "off"
	_filings_off = _arg("filings", "on") == "off"
	_rack = game.get_node("StrikeRack")
	_sample = _rack.get_node("Primer")
	_prior_position = _sample.position
	_outline = heat.scout_outline
	u.check(_outline != null and heat.prime_distant_scout, "Foundry scout materials assigned")
	u.check(heat.distant_strike_sample.length() > 13.0, "Foundry has a distant strike position")
	u.check(orders.preparing and heat.drawn.size() < 3, "before covered samples")
	if _control:
		heat.scout_outline = null
	if _filings_off:
		heat.distant_strike_sample = Vector3.ZERO
	var bus: Node = root.get_node("CombatEvents")
	bus.enemy_cue.connect(_offer)
	bus.hit_landed.connect(_contact)
	await super()
	bus.enemy_cue.disconnect(_offer)
	bus.hit_landed.disconnect(_contact)
	u.check(_sampled == [7, 8, 9], "three adjacent preparation draws")
	u.check(_during_title == 0 and u.data["title"].size() == 18, "silent title with 18 draws")
	u.check(_offers.has(3) and _offers.has(8), "both distant finisher offers recorded")
	u.check(_live_outline, "third scout wears the live outline and marker")
	u.check(_distances.size() == (1 if _filings_off else 2), "expected near and far chip samples")
	u.check(_cleared and _live_chips, "preparation cleared and gallery strike still visible")
	u.data["control"] = _control
	u.data["filings_off"] = _filings_off
	u.data["distances"] = _distances
	u.data["offers"] = _offers
	u.data["samples"] = _sampled


func _inspect_staging() -> void:
	super()
	var heat: Node = level.get_node("MonsterPrewarm")
	var step: int = heat.drawn.size()
	if _sample.visible and _sample.material_override == _rack._pool[0].chips:
		var distance: float = heat._camera.global_position.distance_to(_sample.global_position)
		_distances.append(distance)
		u.check((step == 3 and distance < 2.0) or (step == 9 and distance > 13.0), "chip range")
		u.check(heat._camera.is_position_in_frustum(_sample.global_position), "chip inside lens")
		u.check(paused and orders.get_node("HudLayer/Film/Shutter").color.a >= 0.999, "under cover")
		u.check(_rack._pool[0].event == 0 and _rack.placements == 0, "no contact issued")
	if step == 10:
		_cleared = (
				not _sample.visible
				and _sample.material_override == null
				and _sample.position == _prior_position
				and _rack.primed == 3
		)
	if step < 7 or step > 9:
		return
	_sampled.append(step)
	var scout: Node3D = heat._spawned[0]
	var body: MeshInstance3D = scout.get_node(BODY)
	match step:
		7:
			_flash = body.material_overlay
			u.check(_flash != null and _flash != _outline, "prior hit flash present")
		8:
			u.check(body.material_overlay == (_flash if _control else _outline), "covered torso")
			u.check(body.is_visible_in_tree() and not scout.can_process(), "frozen visible model")
			var eye: MeshInstance3D = scout.find_child("EyeL", true, false)
			u.check(eye.material_overlay == _flash, "eye still samples the original hit flash")
		9:
			u.check(body.material_overlay == _flash, "exact hit material restored")


func _offer(actor: Node3D, cue: StringName) -> void:
	if orders.active:
		_during_title += 1
	var index: int = _climb_actors.find(actor) + 1
	_mark_climb("cue_%s_%s" % [index, cue])
	if cue != &"finisher_ready":
		return
	_offers.append(index)
	if index == 8:
		for seat: MeshInstance3D in _rack._pool:
			if seat.actor_id == actor.get_instance_id() and seat.event != 0:
				_live_chips = seat.is_visible_in_tree() and seat.layers != 0
	if index == 3:
		var marker: MeshInstance3D = actor.get_node("TelegraphGlow/Marker")
		var body: MeshInstance3D = actor.get_node(BODY)
		_live_outline = (
				body.material_overlay == _outline
				and marker.is_visible_in_tree()
				and marker.layers != 0
		)


func _contact(info: RefCounted) -> void:
	if orders.active:
		_during_title += 1
	_mark_climb(
			"out_%s_%s_%s_%s_%s"
			% [
				_climb_actors.find(info.target) + 1,
				info.weapon_id,
				info.tier,
				info.region,
				snappedf(info.distance, 0.1),
			]
	)

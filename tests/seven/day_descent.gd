extends "res://tests/seven/day_climb.gd"
## Follow the low valve route past the first turn back across the ramp.
## Compare off and live only in separate fresh desktop clients.

var _mode: String
var _heat: Node
var _edge: Node
var _fx: Node
var _finish: Material
var _covered: Array[int] = []
var _targets: Array[int] = []
var _late_wall: bool
var _facing_count: int
var _fired_count: int
var _wall_count: int
var _offers: Array[int] = []


func _result_marker() -> String:
	return "DAY_DESCENT_RESULT"


func _journey() -> void:
	_first_valve = &"low"
	_opening_seconds = 3.7
	_mode = _arg("variant", "live")
	_heat = level.get_node("MonsterPrewarm")
	_edge = game.get_node("FieldEdge")
	_fx = game.get_node("EffectsDirector/WeaponFX")
	_finish = _heat.distant_brass
	u.check(_mode in ["live", "off"], "known comparison")
	u.check(_finish != null and _finish == _fx._profiles[&"bolter"].shell_material, "same finish")
	u.check(orders.preparing and _heat.drawn.size() < 8, "before the distant sample")
	if _mode == "off":
		_heat.distant_brass = null
	var bus: Node = root.get_node("CombatEvents")
	bus.hit_landed.connect(_actor_hit)
	bus.enemy_cue.connect(_offer)
	await super()
	bus.hit_landed.disconnect(_actor_hit)
	bus.enemy_cue.disconnect(_offer)
	u.check(
			_covered.is_empty() if _mode == "off" else _covered == [8],
			"one requested covered draw"
	)
	u.check(u.data.title.size() == 18, "normal title length")
	u.check(_targets == [3, 4, 3, 1, 1, 4, 5], "same seven contacts")
	u.check(_late_wall and _wall_count == 3 and _fired_count == 10, "right wall and shot counts")
	u.check(_facing_count >= 5, "turn brings scattered brass into view")
	u.check(_offers.has(5), "last target still offers finisher")
	u.data["mode"] = _mode
	u.data["sample"] = _covered
	u.data["targets"] = _targets
	u.data["offers"] = _offers
	u.data["in_view"] = _facing_count
	u.data["shots_and_walls"] = [_fired_count, _wall_count]


func _actor_hit(info: RefCounted) -> void:
	var arrival: int = _climb_actors.find(info.target) + 1
	_targets.append(arrival)
	_mark_climb("impact_%d_%s_%s_%.2f" % [arrival, info.region, info.tier, info.distance])


func _offer(actor: Node3D, cue: StringName) -> void:
	if cue == &"finisher_ready":
		var arrival: int = _climb_actors.find(actor) + 1
		_offers.append(arrival)
		_mark_climb("offer_%d" % arrival)


func _inspect_staging() -> void:
	super()
	var sample: MeshInstance3D = _edge._primer
	if not sample.visible or sample.material_override != _finish:
		return
	_covered.append(_heat.drawn.size())
	var lens: Camera3D = _heat._camera
	var point: Vector3 = sample.global_position
	u.check(lens.is_current() and lens.is_position_in_frustum(point), "sample in the staging lens")
	u.check(lens.global_position.distance_to(point) > 13.0, "outside the key")
	u.check(paused and orders.get_node("HudLayer/Film/Shutter").color.a >= 0.999, "covered")
	u.check(
			mission.stats.time == 0.0 and _targets.is_empty() and _fx.stats().shells_visible == 0,
			"no action on title"
	)


func _display() -> void:
	var playing: bool = _climb_started and not orders.active
	super()
	if not playing:
		return
	var row: Dictionary = _climb_rows.back()
	if row.n == 0:
		u.check(
				not _edge._primer.visible
				and _edge._primer.material_override == null
				and _edge._primer.mesh == null,
				"cleared before play"
		)
	for event: Dictionary in row.events:
		if event.name == "weapon_fired":
			_fired_count += 1
		elif event.name == "surface_hit":
			_wall_count += 1
			if absf(row.at - 3.0) < 0.07:
				_late_wall = true
	if row.at < 2.75 or row.at > 3.55:
		return
	var count: int = 0
	for piece: RigidBody3D in _fx._shells:
		if not piece.visible:
			continue
		var mesh: MeshInstance3D = piece.get_node("Mesh")
		if (
				mesh.is_visible_in_tree()
				and mesh.layers & player.camera.cull_mask
				and mesh.material_override == _finish
				and player.camera.is_position_in_frustum(mesh.global_position)
		):
			count += 1
	row["brass_centres"] = count
	_facing_count = maxi(count, _facing_count)

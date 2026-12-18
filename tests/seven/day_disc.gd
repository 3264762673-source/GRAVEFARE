extends SceneTree
## Probe cardinal directions and both sides of the thumb at three field aspect ratios.

const Bearing = preload("res://game/induction/field_bearing.gd")
var _checks: int
var _failures: int
var _moved: int
var _widened: int


func _expect(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		if _failures < 5:
			push_error(label)
		_failures += 1


func _initialize() -> void:
	for center: Vector2 in [Vector2(779, 360), Vector2(640, 360), Vector2(640, 480)]:
		for degrees: int in range(-180, 180, 15):
			var d := Vector2.from_angle(deg_to_rad(degrees))
			for reach: float in [64.0, 78.0, 96.0, 127.23, 205.0]:
				_trace(center, d, reach)
	_expect(_moved > 0 and _widened > 0, "active protections")
	print("DAY_DISC_RESULT checks=%d failures=%d moved=%d wider=%d" % [
		_checks, _failures, _moved, _widened,
	])
	quit(int(_failures != 0))


func _trace(center: Vector2, d: Vector2, reach: float) -> void:
	var arcs: Array[Dictionary] = []
	var contacts: Dictionary[int, Vector2] = {}
	var floor_r: float = minf(center.x, center.y) * 0.18 + 12.0
	var invariant: bool = true
	var untouched: bool = true
	var stable: bool = true
	for along: float in [-280.0, -20.0, 10.0, 77.0, 86.0, 108.0, 145.0, 166.0, 205.0, 258.0, 350.0]:
		for across: float in [-152.0, -121.0, -98.0, -52.0, 0.0, 61.0, 98.0, 121.0, 152.0]:
			Bearing.register(arcs, Vector3.BACK, 0.3, false, true)
			var arc: Dictionary = arcs.front()
			var hand: Vector2 = d * along + d.orthogonal() * across
			contacts[4] = center + hand
			Bearing._clear_thumb(arc, center, d, reach, contacts)
			var r: float = minf(reach, arc.thumb_limit)
			var expansion: float = arc.spread
			_moved += int(r < reach)
			_widened += int(expansion > 0.0)
			invariant = (
					invariant and r >= minf(floor_r, reach)
					and hand.distance_to(d * r) + 0.001 >= hand.distance_to(d * reach)
					and expansion >= 0.0 and expansion <= 1.0
			)
			if along <= 0.0 or absf(across) > 122.0 or along > reach + 110.0 or reach <= floor_r:
				untouched = untouched and r == reach and expansion == 0.0
			contacts.clear()
			Bearing._clear_thumb(arc, center, d, reach, contacts)
			stable = stable and minf(reach, arc.thumb_limit) == r and arc.spread == expansion
			Bearing.register(arcs, Vector3.BACK, 0.22, true)
			stable = stable and arcs.size() == 1 and is_inf(arcs[0].thumb_limit) and arcs[0].spread == 0.0
	_expect(invariant, "preserve sight and increase distance")
	_expect(untouched, "unchanged far and opposing contacts")
	_expect(stable, "lift stays put and fresh stroke resets")

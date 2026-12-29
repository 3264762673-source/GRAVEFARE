extends SceneTree
## Stress the fitting model in isolation. This probe uses no renderer,
## gameplay autoloads, player settings, project import, or simulated shots.

const Grip := preload("res://game/induction/touch/grip.gd")
const SIZES: Array[Vector2] = [
	Vector2(1280, 720),
	Vector2(1558, 720),
	Vector2(1600, 720),
	Vector2(1728, 720),
	Vector2(1280, 960),
	Vector2(1280, 800),
	Vector2(2560, 720),
	Vector2(3600, 720),
	Vector2(1280, 1280),
	Vector2(1280, 1066),
]
const CUTOUTS: Array[Vector4] = [
	Vector4.ZERO,
	Vector4(68, 0, 68, 24),
	Vector4(0, 0, 93, 34),
	Vector4(93, 0, 0, 34),
	Vector4(98, 12, 98, 40),
	Vector4(116, 45, 80, 42),
]
var _checks: int = 0
var _failures: int = 0
var _presets: int = 0


func _initialize() -> void:
	_check_edges()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1082
	for size: Vector2 in SIZES:
		for inset: Vector4 in CUTOUTS:
			var grip := Grip.new()
			grip.configure(size, inset, {})
			_check(grip, size, true)
			_check_preset(grip, size)
			var edited: Dictionary = {}
			for action: StringName in grip.centers:
				edited[String(action)] = Vector4(
						rng.randf_range(0.55, 0.93),
						rng.randf_range(0.24, 0.82),
						rng.randf_range(0.84, 1.3),
						rng.randf_range(0.1, 1.1)
				)
			var raw: Dictionary = {
				"stick": Vector4(NAN, INF, 0.1, 0.0),
				"melee": "n/a",
				"trace": "false",
				"fire": Vector4(7.0, 1.0, -9.0, 0.0),
			}
			for profile: Dictionary in [edited, raw]:
				grip.configure(size, inset, profile)
				_check(grip, size, false)
				for action: StringName in grip.centers:
					var step: Vector2 = grip.centers[action] + Vector2(-16.0, 5.0)
					grip.configure_action(action, step, 0.90, 0.75)
				_check(grip, size, false)
				grip.configure(size, inset, grip.normalized_layout())
				_check(grip, size, false)
	print("GRIP_PROFILES total=%d" % _presets)
	print("SPANWATCH_GRIP_SIZES_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_preset(grip: Grip, view: Vector2) -> void:
	var trigger := grip.centers[&"fire"]
	var stick := grip.centers[Grip.STICK]
	var left := grip.centers[&"fire_left"]
	_expect(left.y < stick.y and is_equal_approx(left.x, stick.x), "left trigger above stick")
	_expect(grip.centers[&"aim"].y < trigger.y and grip.centers[&"melee"].x > trigger.x,
			"aim above fire and melee outside")
	_expect(grip.centers[&"reload"].y > trigger.y and grip.centers[&"dodge"].x > trigger.x
			and grip.centers[&"dodge"].y > trigger.y, "lower reload and dash")
	_expect(grip.rect(&"swap").end.x <= view.x * 0.5 - 140.0
			and grip.rect(&"throw").position.x >= view.x * 0.5 + 140.0, "magazine clear")
	for key: StringName in [&"swap", &"throw"]:
		_expect(grip.rect(key).position.y >= grip.safe.end.y - Grip.LESSON_CLEARANCE + 8.0,
				"equipment below teaching strip " + key)
	for key: StringName in Grip.SLOTS:
		for other: StringName in Grip.SLOTS:
			if key < other:
				var distance := grip.centers[key].distance_to(grip.centers[other])
				_expect(distance + 0.01 >= grip.radii[key] + grip.radii[other] + Grip.GAP,
						"default gap %s %s" % [key, other])


func _check_edges() -> void:
	var grip := Grip.new()
	grip.configure(Vector2(1280, 720), Vector4.ZERO, {})
	var side := grip.centers[&"fire_left"]
	var pair := [&"fire_left", &"fire"]
	_expect(grip.pick(side + Vector2(51, 51), pair) == &"", "square corner is not fire")
	_expect(grip.pick(side + Vector2(70, 0), pair) == &"fire_left", "exact rim")
	_expect(grip.pick(side + Vector2(71, 0), pair) == &"", "outside rim")
	var diagonal := side + Vector2(101, 101)
	_expect(grip._fits(&"fire", diagonal, 72.0), "overlapping boxes with clear circles")
	var edge := side + Vector2(130, 0)
	_expect(grip._fits(&"fire", edge, 72.0), "ten units of overlap")
	_expect(not grip._fits(&"fire", edge - Vector2.RIGHT, 72.0), "reject deep overlap")
	grip.configure_action(&"fire", edge, 1.0, 1.0)
	_expect(grip.pick(edge - Vector2(62, 0), pair) == &"fire", "nearer trigger owns overlap")
	var corner := grip.rect(&"quest").end
	_expect(grip.separation(&"fire", corner + Vector2(42, 56), 72, &"quest") == 0, "round contact at panel corner")


func _expect(passed: bool, context: String) -> void:
	_checks += 1
	if passed:
		return
	_failures += 1
	if _failures <= 10:
		push_error("GRIP spacing preset %d %s" % [_presets, context])


func _check(grip: Grip, view: Vector2, defaults: bool) -> void:
	_presets += 1
	var p: Vector2 = grip.cancel_center
	var pause_marker := Vector2(grip.safe.end.x - 52.0, grip.safe.position.y + 112.0)
	_expect(grip.safe.grow(-grip.cancel_radius).grow(0.01).has_point(p), "cancel target inside")
	var relay: Vector2 = grip.centers[&"throw"]
	_expect(
			p.distance_to(relay) >= grip.cancel_radius + grip.radii[&"throw"],
			"cancel target separate"
	)
	for action: StringName in grip.centers:
		var at: Vector2 = grip.centers[action]
		var r: float = grip.radii[action]
		var box := grip.rect(action)
		var panel := action in Grip.PANELS
		var low := box.position if panel else at
		var high := box.end if panel else at
		var radius := 0.0 if panel else r
		_expect(pause_marker.distance_to(pause_marker.clamp(low, high)) >= radius + 32.0 + Grip.GAP - 0.01, "pause " + action)
		_expect(p.distance_to(p.clamp(low, high)) >= radius + grip.cancel_radius + Grip.GAP - 0.01, "cancel " + action)
		_expect(grip.safe.grow(0.01).encloses(box), "cutout " + action)
		var focus := view * 0.5
		_expect(focus.distance_to(focus.clamp(low, high)) >= radius + 0.09 * view.y - 0.01, "reticle " + action)
		_expect(grip.alphas[action] >= 0.349 and grip.alphas[action] <= 1.0, "opacity " + action)
		if defaults and not panel:
			_expect(r >= 48.0, "minimum radius " + action)
		for other: StringName in grip.centers:
			if other <= action:
				continue
			var minimum := 0.0 if defaults else -Grip.OVERLAP
			_expect(grip.separation(action, at, r, other) >= minimum - 0.01, "%s vs %s" % [action, other])

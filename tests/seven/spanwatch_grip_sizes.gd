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
]
const CUTOUTS: Array[Vector4] = [
	Vector4.ZERO,
	Vector4(68, 0, 68, 24),
	Vector4(0, 0, 93, 34),
	Vector4(93, 0, 0, 34),
	Vector4(98, 12, 98, 40),
]
var _checks: int = 0
var _failures: int = 0
var _presets: int = 0


func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1082
	for size: Vector2 in SIZES:
		for inset: Vector4 in CUTOUTS:
			var grip := Grip.new()
			grip.configure(size, inset, {})
			_check(grip, size, true)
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
		_expect(at.distance_to(pause_marker) >= r + 32.0 + Grip.GAP - 0.01, "pause " + action)
		_expect(at.distance_to(p) >= r + grip.cancel_radius + Grip.GAP - 0.01, "cancel " + action)
		_expect(grip.safe.grow(-r).grow(0.01).has_point(at), "cutout " + action)
		_expect(at.distance_to(view * 0.5) >= r + 0.09 * view.y, "reticle " + action)
		_expect(grip.alphas[action] >= 0.349 and grip.alphas[action] <= 1.0, "opacity " + action)
		if defaults:
			_expect(r >= 48.0, "minimum radius " + action)
		for other: StringName in grip.centers:
			if other <= action:
				continue
			var min_distance: float = grip.radii[other] + r + Grip.GAP
			_expect(
					at.distance_to(grip.centers[other]) >= min_distance - 0.01,
					"%s vs %s" % [action, other]
			)

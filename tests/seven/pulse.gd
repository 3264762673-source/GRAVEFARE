extends SceneTree
## Same volley sampled at six rates including the first slow frame.

const Pulse = preload("res://game/seven/impact/camera_pulse.gd")
var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	for rate: int in [24, 30, 60, 90, 120, 144]:
		var lens: Pulse = Pulse.new()
		var step: float = 1.0 / rate
		for contact: int in 6:
			lens.request(Vector2.RIGHT, 0.34, 0.14)
		_expect(lens.bursts == 1 and lens.merged == 5)
		_expect(is_equal_approx(rad_to_deg(lens.step(step, 1.0).length()), 0.34))
		lens.request(Vector2.LEFT, 0.8, 0.17)
		lens.request(Vector2.RIGHT, 0.18, 0.15)
		_expect(lens.bursts == 1 and lens.merged == 7)
		var peak: float = 0.0
		for i: int in rate:
			var sample: Vector2 = lens.step(step, 1.0)
			if i == 0:
				_expect(sample.x < 0.0)
			peak = maxf(peak, rad_to_deg(sample.length()))
		_expect(peak > 0.40 and peak <= 0.600001)
		_expect(lens.step(step, 1.0).is_zero_approx())
		for weight: float in [0.15, 0.45]:
			lens.request(Vector2.DOWN, weight, 0.09 if weight < 0.2 else 0.22)
			_expect(is_equal_approx(rad_to_deg(lens.step(step, 0.5).length()), weight * 0.5))
			for i: int in ceili((0.09 if weight < 0.2 else 0.22) / step):
				lens.step(step, 0.5)
			_expect(lens.step(step, 0.5).is_zero_approx())
		lens.request(Vector2.ONE, 0.5, 0.21)
		_expect(lens.step(step, 0.0).is_zero_approx())
		_expect(lens.step(step, 1.0).is_zero_approx())
		lens.clear()
		lens.request(Vector2.DOWN, 0.28, 0.15)
		_expect(lens.step(0.38, 1.0).y > 0.0)
		_expect(lens.step(step, 1.0).is_zero_approx())
		_late_contact(step)
	print("SPANWATCH_PULSE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)


func _late_contact(dt: float) -> void:
	var lens: Pulse = Pulse.new()
	var frames: int = ceili(Pulse.MERGE_SECONDS / dt) - 1
	lens.request(Vector2.DOWN, 0.28, 0.17)
	for i: int in frames:
		lens.step(dt, 1.0)
	lens.request(Vector2.UP, 0.60, 0.17)
	lens.request(Vector2.LEFT, 0.60, 0.21)
	_expect(lens.bursts == 1 and lens.merged == 2)
	var peak: float = rad_to_deg(-lens.step(dt, 1.0).y)
	print("PULSE_LATE gap_ms=%.2f peak_degrees=%.4f" % [frames * dt * 1000.0, peak])
	_expect(is_equal_approx(peak, 0.60))
	# A stronger contact must not extend the original group past 80 ms.
	lens.request(Vector2.RIGHT, 0.15, 0.09)
	_expect(lens.bursts == 2 and lens.merged == 2)
	_expect(is_equal_approx(rad_to_deg(lens.step(dt, 1.0).x), 0.15))
	lens.request(Vector2.UP, 0.45, 0.22)
	_expect(lens.step(dt, 0.0).is_zero_approx())
	_expect(lens.step(dt, 1.0).is_zero_approx())
	lens.clear()
	lens.request(Vector2.RIGHT, 0.15, 0.09)
	for i: int in frames:
		lens.step(dt, 1.0)
	lens.request(Vector2.UP, 0.45, 0.22)
	var reference: Pulse = Pulse.new()
	reference.request(Vector2.UP, 0.45, 0.22)
	for i: int in ceili(0.22 / dt) + 1:
		if i == 0:
			lens.request(Vector2.LEFT, 0.19, 0.12)
		_expect(lens.step(dt, 0.5).is_equal_approx(reference.step(dt, 0.5)))


func _expect(value: bool) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Test %d" % checks)

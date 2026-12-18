extends "res://tests/seven/day_way.gd"
## Cross a live objective on the right in both directions. The initial
## facing changes once per take. All subsequent turning comes from touch.

var _turning: float
var _front_seen: bool
var _rear_seen: bool


func _track(tag: String, first: bool, side: float) -> void:
	_turning = side
	_front_seen = false
	_rear_seen = false
	await super(tag, first, side)
	_turning = 0.0
	u.check(_front_seen and _rear_seen, "passed the right lateral boundary " + tag)


func _stand(rear: bool) -> void:
	await super(rear)
	if not is_zero_approx(_turning):
		var eye: Vector3 = player.eye_position()
		var axis: Vector3 = _hud.objective.target_position() - eye
		axis.y = 0.0
		_face(eye + axis.rotated(Vector3.UP, PI * 0.5 + _turning * 0.18))
		await u.frames(4)


func _directions(
		hit: Vector3, second: Vector3, grip: Vector2, finger: Vector2
) -> Array[Dictionary]:
	var world: Vector3 = _hud.objective.target_position()
	var local: Vector3 = player.camera.to_local(world)
	_front_seen = _front_seen or local.z < 0.0
	_rear_seen = _rear_seen or local.z > 0.0
	var cues: Array[Dictionary] = super(hit, second, grip, finger)
	var at: Vector2 = _hud.edge_arrow.get_meta(&"position", Vector2.INF)
	u.check(local.x > 0.0 and at.is_finite() and at.x > _hud.size.x * 0.5, "right side")
	return cues

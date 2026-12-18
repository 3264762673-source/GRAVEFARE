extends Node3D
## A shared material for two small depth-tested strips on the same actor.
## Profile and travel use the attack clock, including combo delays and hit-stop.

enum Profile { CLAW, SWEEP, CHARGE, SWELL, ACID }


class Cue:
	var actor: Enemy
	var kind: StringName
	var profile: Profile = Profile.CLAW
	var start: float
	var span: float
	var heavy: bool
	var screen: Vector2

	func _init(source: Enemy, acid: bool) -> void:
		actor = source
		kind = &"acid" if acid else source.telegraph_kind()
		start = source._state_time
		span = maxf(0.01, source.data.attack_windup if acid else source.windup_time)
		heavy = source.get_meta(&"kind", &"") == &"elite"
		if acid:
			profile = Profile.ACID
		elif source.state == &"sweep":
			profile = Profile.SWEEP
		elif source.state == &"charge_windup":
			profile = Profile.CHARGE
		elif kind == &"unblockable":
			profile = Profile.SWELL

	func active(root: Node3D) -> bool:
		if (
			not is_instance_valid(actor) or not actor.is_inside_tree()
			or actor.is_queued_for_deletion() or actor.get_parent() != root or not actor.is_alive()
		):
			return false
		if profile == Profile.ACID:
			return actor.state == &"windup"
		return actor.telegraph_kind() == kind

	func remaining() -> float:
		# An attack state may reset the timer before the damage event arrives.
		if actor.state in [&"attack", &"lunge"]:
			return 0.0
		return maxf(0.0, span - (actor._state_time - start))

	func anchor() -> Vector3:
		return actor.global_position + Vector3.UP * (actor.glow_height + (0.48 if heavy else 0.36))


@export_range(0.18, 0.48) var height: float = 0.34
@export_range(0.16, 0.40) var max_gap: float = 0.285
@export_range(0.35, 1.4) var shoulder_depth: float = 1.04
@onready var _left: MeshInstance3D = $Left
@onready var _right: MeshInstance3D = $Right
@onready var _ink: ShaderMaterial = _left.material_override as ShaderMaterial
var actor: Enemy


func clear() -> void:
	actor = null
	hide()


func sample(cue: Cue, camera: Camera3D, field: float, controls: Rect2) -> void:
	if actor != cue.actor:
		actor = cue.actor
		_ink.set_shader_parameter(&"profile", cue.profile)
	var t: float = clampf(1.0 - cue.remaining() / cue.span, 0.0, 1.0)
	_ink.set_shader_parameter(&"progress", t)
	var eye: Vector3 = camera.global_position
	var anchor: Vector3 = cue.anchor()
	var ray: Vector3 = anchor - eye
	var depth: float = -ray.dot(camera.global_basis.z)
	# Project at the leading shoulder plane. Advance both position and scale
	# along the view ray, so the cue clears armour without drifting in screen space.
	var shift: float = shoulder_depth if cue.heavy else (0.85 if cue.profile == Profile.SWELL else 0.47)
	var scale_at_face: float = 1.0 - minf(shift / ray.length(), 0.62)
	var view_height: float = field * depth
	var extend: float = smoothstep(0.0, 1.0, t)
	var reach: float = lerpf(0.55, 0.77, extend)
	if cue.heavy:
		reach = lerpf(1.02, 1.28, extend)
	elif cue.profile == Profile.SWELL:
		reach = lerpf(0.69, 0.92, extend)
	var size_m: float = clampf(height, 0.066 * view_height, 0.134 * view_height)
	var gap: float = clampf(reach, 0.081 * view_height, max_gap * view_height)
	if controls.has_area():
		# Raise both marks as a unit where the touch buttons obscure one
		# side. Bound the lift in metres to stay attached to distant bodies.
		var edge: float = cue.screen.x + (gap + 0.26 * size_m) / view_height
		var mask: float = smoothstep(controls.position.x - 0.035, controls.position.x + 0.024, edge)
		mask *= 1.0 - smoothstep(controls.end.y, controls.end.y + 0.086, cue.screen.y)
		var rise: float = (cue.screen.y - controls.position.y + 0.02) * view_height
		rise = maxf(rise + 0.46 * size_m, 0.0)
		var limit: float = minf(1.20, maxf(0.0, cue.screen.y - 0.16) * view_height)
		ray += camera.global_basis.y * minf(rise, limit) * mask
	global_transform = Transform3D(
		camera.global_basis.scaled(Vector3.ONE * size_m * scale_at_face),
		eye + ray * scale_at_face
	)
	_left.position.x = -gap / size_m
	_right.position.x = gap / size_m
	show()

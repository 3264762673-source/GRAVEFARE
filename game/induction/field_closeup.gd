extends "res://game/v2/finisher/finisher_stage.gd"
## Keep the actor's silhouette consistent across the platform inserts and
## the existing combat cameras. Cloth follows the contact hold, too.

signal steel_passed(at: Vector3)

@export_range(0.2, 1.0) var contact_span: float = 0.79
## Source clip seconds at the two established contact beats, followed by the
## reaction pose on the return stroke. The stage clock and input lock stay
## with FinisherStage. Only the two visual performers use this time remap.
@export var pose_marks: Dictionary[StringName, Vector3] = {
	&"finisher_cinematic": Vector3(0.322, 0.895, 0.505),
	&"finisher_hook": Vector3(0.532, 0.982, 0.62),
	&"finisher_combo": Vector3(1.283, 1.626, 0.556),
	&"finisher_hammer": Vector3(1.33, 1.60, 0.555),
	&"finisher_sweep": Vector3(0.73, 0.944, 0.577),
	&"finisher_stomp": Vector3(0.75, 1.032, 0.518),
	&"finisher_leap": Vector3(0.53, 0.71, 0.496),
}
@export_range(0.05, 0.23) var anticipation: float = 0.155
@export_range(1.0, 2.6) var shoulder_room: float = 1.48
@export_range(58.0, 88.0) var fov_limit: float = 78.0

## Turn the visual actor about the same line as the opponent. Neither
## participant's gameplay body follows this lunge. X is heading in degrees,
## Y and Z are lateral and longitudinal offsets in stage metres.
@export var gather: Dictionary[StringName, Vector3] = {
	&"finisher_sweep": Vector3(62.0, -0.36, -0.26),
	&"finisher_hammer": Vector3(50.0, -0.36, -0.50),
	&"finisher_stomp": Vector3(42.0, 0.04, -0.50),
	&"finisher_leap": Vector3(54.0, -0.04, -0.55),
}
@export var follow: Dictionary[StringName, Vector3] = {
	&"finisher_sweep": Vector3(94.0, -0.12, -0.14),
	&"finisher_hammer": Vector3(78.0, -0.12, -0.65),
	&"finisher_stomp": Vector3(106.0, 0.12, -0.50),
	&"finisher_leap": Vector3(86.0, -0.36, -0.87),
}

@export_range(0.0, 0.32) var follow_limit: float = 0.21

## The lens and actors need different clearances on the line of platforms.
@export_range(0.0, 0.65, 0.01) var sight_margin: float = 0.32
@export_range(0.0, 1.0, 0.01) var landing_span: float = 0.96

@export_range(0.0, 0.08) var maximum_bar: float = 0.04

## Metres at the helmet. The old random shake stays disabled on this set.
@export_range(0.0, 0.08, 0.001) var impact_shift: float = 0.044
@export_range(0.04, 0.32, 0.005) var light_return: float = 0.185

var _reaction: Node3D
var _at_rest: Vector3
var _clearance: Vector3
var _foreground: Array[AABB] = []
var _aprons: Array[AABB] = []
var _roll_away: Vector3
var _landing: Vector3
var _heel_share: float
var _transferred: bool
var _line: Basis
var _return_begin: float
var _ground: Vector3
var _sole_ids: PackedInt32Array
var _last_ground := Vector3.INF
var _floor_valid: bool
var _marks: Vector3
var _pair: bool
var _held_pose: float = -1.0
var _return_pose: float = -1.0
var _foe_rig: Skeleton3D
var _visor: Node3D
var _wide: float = 0.0
var last_spark := Vector3.INF
var spark_gap: float = INF
var _last_contact: float = -1.0
var _peak: float
var _face_energy: float
var _edge_energy: float
var displacement: Vector3
var _lift_angle: float = 0.0
var _mantle: Node3D

@onready var _sole: MeshInstance3D = $Contact
@onready var _shade: ShaderMaterial = _sole.material_override
@onready var _rig: Skeleton3D = $Actor/Marine/Model/Armature/Skeleton3D
@onready var _plate: Node3D = $Actor/Marine/Model/Armature/Skeleton3D/Plate
@onready var _helm: Node3D = $Actor/Marine/Model/Armature/Skeleton3D/Helm
@onready var standard: Node3D = $Actor/Marine/Model/Armature/Skeleton3D/Plate/Pennant


func _ready() -> void:
	super._ready()
	_face_energy = _key_light.light_energy
	_edge_energy = _rim_light.light_energy
	for tag: StringName in [&"LeftToeBase", &"LeftFoot", &"RightToeBase", &"RightFoot"]:
		var id: int = _rig.find_bone(tag)
		if id < 0:
			_sole_ids.clear()
			break
		_sole_ids.append(id)


func play(p: Node3D, t: Node3D, clip_override: StringName = &"") -> void:
	super.play(p, t, clip_override)
	_line = actor.global_basis
	_return_begin = push_start
	if _contact_times.size() == 2:
		_return_begin = clampf(_contact_times[1] + hitstop + 0.084, push_start, duration - 0.214)
	if not is_instance_valid(t):
		return
	_mantle = t.get_node_or_null(^"Model/MantleAnchor")
	_visor = t.get_node_or_null(^"Model/PressureMask")
	_foe_rig = t.get_node_or_null(^"Model/Model/Armature/Skeleton3D") as Skeleton3D
	_pair = _foe_rig != null and _sole_ids.size() == 4 and _actor_clip_ok and pose_marks.has(_chosen_clip)
	_pair = _pair and _contact_times.size() == 2 and _target_anim != null
	if not _pair:
		return
	_marks = pose_marks[_chosen_clip]
	_reaction = t.get_node(^"Model")
	_at_rest = _reaction.position
	_clearance = _launch_room()
	_transferred = false
	_actor_anim.speed_scale = 0.0
	_held_pose = -1.0
	_return_pose = -1.0


## Merged fittings can span both sides of a passage. The room can mark an
## individual post or lintel without filling the opening or adding physics.
func _framing_bounds(part: Node3D) -> AABB:
	if part is MeshInstance3D:
		return part.global_transform * part.get_aabb()
	if part is Marker3D:
		var size: Vector3 = part.get_meta(&"framing_size", Vector3.ZERO)
		if size.is_finite() and size.x > 0.0 and size.y > 0.0 and size.z > 0.0:
			return part.global_transform * AABB(-size * 0.5, size)
	return AABB()


## A low rail can stop the roll from the front or brush a shoulder along
## the side. Read the rail at its current height, including a moving lift.
func _reserve_apron(part: MeshInstance3D, bounds: AABB, hip: Vector3) -> void:
	var margin: float = part.get_meta(&"landing_margin", 0.0)
	_aprons.append(bounds.grow(clampf(margin, 0.0, 0.65)))
	var width: float = part.get_meta(&"roll_margin", 0.0)
	if width <= 0.0 or hip.y < bounds.position.y or hip.y > bounds.end.y:
		return
	var away: Vector3 = hip - hip.clamp(bounds.position, bounds.end)
	var shift: Vector3 = away.normalized() * clampf(width - away.length(), 0.0, 0.20)
	if shift.length_squared() > _roll_away.length_squared():
		_roll_away = shift


## The cab and lamp posts are narrower than the solid room shell. Sample
## their current poses at the cut, while the train is stopped. A clear
## original shot costs no extra physics queries. A blocked one also checks
## the approach from the player's eye and the return past the set.
func _pick_shot(from: Vector3, to: Vector3, dir: Vector3) -> void:
	super._pick_shot(from, to, dir)
	_foreground.clear()
	_aprons.clear()
	_roll_away = Vector3.ZERO
	if not is_inside_tree():
		return
	var span: float = camera_distance + from.distance_to(to) + 2.0
	for part: Node in get_tree().get_nodes_in_group(&"field_foreground"):
		if not part is Node3D or not part.is_visible_in_tree():
			continue
		var bounds: AABB = _framing_bounds(part)
		if bounds.has_volume() and bounds.grow(span).has_point(_tp_look):
			_foreground.append(bounds)
			# Framing markers affect only the camera, never the landing.
			if part is MeshInstance3D:
				_reserve_apron(part, bounds, to + dir * 0.52 + Vector3.UP)
	if _foreground.is_empty():
		return
	var original: Vector3 = _tp_transform.origin
	var cost: float = _sight_cost(original, from, to, dir)
	if cost == 0.0:
		return
	var best: float = cost - minf(original.distance_to(_tp_look), camera_distance)
	for offset: float in [0.0, 20.0, -19.0, 35.0]:
		for side: float in [-1.0, 1.0]:
			var angle: float = deg_to_rad(camera_side_degrees + offset) * side
			var back: Vector3 = (-dir).rotated(Vector3.UP, angle)
			var desired: Vector3 = from + back * camera_distance + Vector3.UP * camera_height
			var eye: Vector3 = _clear_point(_tp_look, desired)
			if eye.is_equal_approx(original):
				continue
			var reach: float = eye.distance_to(_tp_look)
			if reach < 1.8:
				continue
			var trial: float = _sight_cost(eye, from, to, dir)
			trial += absf(offset) * 0.015 - minf(reach, camera_distance)
			if trial < best:
				if is_instance_valid(_fp_camera):
					var origin: Vector3 = _fp_camera.global_position
					if not _clear_point(origin, eye).is_equal_approx(eye):
						continue
				best = trial
				_tp_transform = Transform3D(Basis.IDENTITY, eye).looking_at(_tp_look, Vector3.UP)


func _sight_cost(eye: Vector3, from: Vector3, to: Vector3, dir: Vector3) -> float:
	var start: Vector3 = from + Vector3.UP * camera_height
	if is_instance_valid(_fp_camera):
		start = _fp_camera.global_position
	var close: Vector3 = eye.lerp(_tp_look, hold_dolly)
	var points: Array[Vector3] = [
		_tp_look, from + Vector3.UP * 1.54, to + Vector3.UP * 1.48,
		to + dir * 0.42 + Vector3.UP * 2.40,
		# The body lands beyond its standing position, below bridge curbs.
		to + dir * 0.52 + Vector3.UP * 0.24,
	]
	var score: float = 0.0
	for box: AABB in _foreground:
		var travel: AABB = box.grow(0.11)
		if travel.intersects_segment(start, eye) != null or travel.intersects_segment(start, close) != null:
			return 400.0
		var frame: AABB = box.grow(sight_margin)
		for focus: Vector3 in points:
			# A shoulder may legitimately be right against the wall.
			# Don't reject every side just because the endpoint grazes it.
			var stop: Vector3 = focus.move_toward(eye, sight_margin)
			if frame.intersects_segment(eye, stop) == null:
				continue
			score += 20.0 if box.intersects_segment(eye, focus) != null else 5.0
	return score


func _set_frozen(frozen: bool) -> void:
	super._set_frozen(frozen)
	if not _pair:
		return
	# Sample once per changed pose. The hit pause never advances a model.
	_actor_anim.speed_scale = 0.0
	if is_instance_valid(_target_anim) and _target_anim.current_animation == "executed":
		_target_anim.speed_scale = 0.0
		if contacts == 1 and frozen:
			_target_anim.seek(0.0, true, true)
			_return_pose = 0.0


func _update_actor() -> void:
	if _pair and is_instance_valid(_target_anim) and not is_equal_approx(_held_pose, clip_time):
		_sync_pair()
	super._update_actor()
	if _pair:
		_stance()
		if not _landing.is_zero_approx():
			# The second blow follows the shorter landing. Plant the
			# leading foot back as the first swing recoils.
			var recoil: float = smoothstep(_contact_times[0], _contact_times[1], clip_time)
			actor.global_position += _line.z * maxf(0.0, _heel_share * _landing.length() - 0.16) * recoil


func _stance() -> void:
	if not gather.has(_chosen_clip) or not follow.has(_chosen_clip):
		return
	var first: float = _contact_times[0]
	var second: float = _contact_times[1]
	var swing: float = smoothstep(first, second, clip_time)
	var start: Vector3 = gather[_chosen_clip]
	var finish: Vector3 = follow[_chosen_clip]
	var strike: Vector3 = start.lerp(finish, swing)
	var drive: float = smoothstep(0.0, first, clip_time)
	var turn: float = lerpf(start.x * 0.64, strike.x, drive)
	var body := _line * Basis(Vector3.UP, deg_to_rad(turn))
	var step := Vector3(strike.y, 0.0, strike.z) * lerpf(0.28, 1.0, drive)
	var point: Vector3 = actor.global_position + _line * step
	if _root_comp_active:
		# The jump clip starts forward of its own origin. Center the chest
		# on the launch path instead of subtracting travel from frame zero.
		var chest := _local_joint(_plate.bone_idx)
		var baked: Vector3 = body * chest
		point = _actor_start.lerp(_actor_end, drive) + _line * Vector3(
				strike.y, 0.0, lerpf(-0.14, strike.z, drive)
		)
		point -= Vector3(baked.x, 0.0, baked.z)
		var y: float = minf(_local_joint(_sole_ids[0]).y, _local_joint(_sole_ids[2]).y)
		point.y -= clampf(y - 0.025, 0.0, 0.42)
	actor.global_transform = Transform3D(body, point)


func _local_joint(index: int) -> Vector3:
	var point: Vector3 = _rig.get_bone_global_pose(index).origin
	return actor.to_local(_rig.to_global(point))


func _foot_contact() -> void:
	if not actor.visible or not _pair or _sole_ids.size() != 4:
		_sole.visible = false
		return
	var left: Vector3 = _heel(0)
	var right: Vector3 = _heel(2)
	var center := left.lerp(right, 0.5)
	center.y = _actor_start.y
	if not _last_ground.is_finite() or _last_ground.distance_squared_to(center) > 0.04:
		_last_ground = center
		var query := PhysicsRayQueryParameters3D.create(
				center + Vector3.UP * 0.55, center - Vector3.UP * 0.65, 1
		)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		_floor_valid = not hit.is_empty() and hit.normal.y > 0.999
		if _floor_valid:
			_ground = hit.position
	_sole.visible = _floor_valid
	if not _floor_valid:
		return
	_sole.global_transform = Transform3D(_line, Vector3(center.x, _ground.y + 0.02, center.z))
	_shade.set_shader_parameter(&"left_sole", _sole.to_local(left))
	_shade.set_shader_parameter(&"right_sole", _sole.to_local(right))
	var lift: float = minf(left.y, right.y) - _ground.y
	_shade.set_shader_parameter(&"body_strength", lerpf(0.48, 0.10, smoothstep(0.15, 1.05, lift)))


func _heel(at: int) -> Vector3:
	var toe := _rig.to_global(_rig.get_bone_global_pose(_sole_ids[at]).origin)
	var heel := _rig.to_global(_rig.get_bone_global_pose(_sole_ids[at + 1]).origin)
	var sole := heel.lerp(toe, 0.38)
	sole.y = minf(toe.y - 0.014, heel.y - 0.224)
	return sole


func _sync_pair() -> void:
	_held_pose = clip_time
	var first: float = _contact_times[0]
	var second: float = _contact_times[1]
	var shot: float = clip_time
	# Quantize only the crossing frame to the actual point of contact. In
	# particular, 24 and 30 Hz must not skip the narrow sweep of the tip.
	if contacts < 2:
		shot = minf(shot, _contact_times[contacts])
	var tail: float = maxf(0.075, duration - second - 2.0 * hitstop)
	var pose: float
	if shot <= first:
		pose = _marks.x * (shot / first)
	elif shot <= second:
		pose = lerpf(_marks.x, _marks.y, (shot - first) / (second - first))
	else:
		var finish: float = _actor_anim.current_animation_length
		pose = lerpf(_marks.y, finish, clampf((shot - second) / tail, 0.0, 1.0))
	_actor_anim.seek(pose, true, true)
	if contacts == 0 or _target_anim.current_animation != "executed":
		return
	# The rising body needs a little hang time. Compress the descent to
	# meet the second pass rather than landing after the blade has gone.
	var t: float = clampf((shot - first) / (second - first), 0.0, 1.0)
	var drop: float = _marks.z * t * (0.80 + 0.20 * t)
	drop += maxf(0.0, shot - second) * 1.08
	if not is_equal_approx(drop, _return_pose):
		_target_anim.seek(drop, true, true)
		_return_pose = drop
		if (
			not _clearance.is_zero_approx()
			or not _landing.is_zero_approx()
			or not _roll_away.is_zero_approx()
		):
			# The crest trails behind the visor. Let the feet start falling
			# first, then release the wall clearance as the shoulders roll.
			var rise: float = smoothstep(0.0, 0.073, drop)
			var arc: float = rise * (1.0 - smoothstep(0.27, 0.47, drop))
			var roll: float = 0.135 * (1.0 - smoothstep(0.79, 1.01, drop))
			var side: float = rise * maxf(roll, 1.0 - smoothstep(0.27, 0.635, drop))
			var offset: Vector3 = _clearance * side
			offset.y = _clearance.y * arc
			if not _landing.is_zero_approx():
				# The apron is wider at knee height. Keep the descending
				# face this side of it through the second contact.
				var down := smoothstep(_marks.z - 0.025, _marks.z + 0.045, drop)
				var low: Vector3 = _landing * rise * lerpf(_heel_share, 1.0, down)
				if low.length_squared() > Vector2(offset.x, offset.z).length_squared():
					offset.x = low.x
					offset.z = low.z
			# Roll off the side rail only once the second contact has landed.
			offset += _roll_away * smoothstep(_marks.z, _marks.z + 0.16, drop)
			_reaction.position = _at_rest + offset


## Reserve the reach of the flying visor and crown once per shot. The roof
## is a visual skin, so use its underside even when it has no physics body.
## Bend only the presentation path, leaving both actors' roots in place.
func _launch_room() -> Vector3:
	var floor_point: Vector3 = target.global_position
	var forward: Vector3 = -_line.z
	var start := floor_point + Vector3.UP * 2.30
	var query := PhysicsRayQueryParameters3D.create(start, start + forward * 1.64, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var offset := Vector3.ZERO
	if not hit.is_empty():
		var surface: Vector3 = hit.position
		offset -= forward * clampf(1.63 - start.distance_to(surface), 0.0, 0.87)
	# A low apron in front of the cab has no collision body. Measure
	# its near face separately from the wall above it, once at launch.
	var chin := floor_point + Vector3.UP * 1.18
	var room: float = landing_span
	for box: AABB in _aprons:
		var edge: Variant = box.intersects_segment(chin, chin + forward * room)
		if edge != null:
			room = minf(room, chin.distance_to(edge))
	_landing = target.global_basis.inverse() * -forward * (landing_span - room)
	_roll_away = target.global_basis.inverse() * _roll_away
	# Late strikes meet a lower head, closer to the sloping metal.
	_heel_share = lerpf(0.57, 0.76, smoothstep(0.53, 0.62, _marks.z))
	for node: Node in get_tree().get_nodes_in_group(&"field_ceiling"):
		if not node is Node3D or not node.is_visible_in_tree():
			continue
		var bounds: AABB = _framing_bounds(node)
		if not bounds.has_volume():
			continue
		var plan := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)
		var above: float = bounds.position.y - floor_point.y
		if above > 2.4 and above < 4.50 and plan.grow(0.65).has_point(Vector2(start.x, start.z)):
			offset.y = minf(offset.y, clampf(above - 4.50, -1.50, 0.0))
	return target.global_basis.inverse() * offset


func _release_reaction() -> void:
	if is_instance_valid(_reaction):
		_reaction.position = _at_rest
		_reaction = null
		if is_instance_valid(_target_anim):
			_target_anim.speed_scale = 1.0


func _finish() -> void:
	_release_reaction()
	super._finish()


func _on_contact(index: int) -> void:
	super._on_contact(index)
	_last_contact = elapsed
	_peak = _comfort()


func _comfort() -> float:
	if is_instance_valid(player) and player.has_method(&"_camera_strength"):
		return clampf(float(player.call(&"_camera_strength")), 0.0, 1.0)
	return 1.0


func _process(delta: float) -> void:
	super._process(delta)
	if active:
		standard.call(&"seek", clip_time)
		_foot_contact()


## Restart and return to the quay can detach this camera mid-shot. The
## player outlives the set. Release only the rig and clock we borrowed.
func _exit_tree() -> void:
	_release_reaction()
	if active:
		active = false
		if _slowmo_left > 0.0:
			_end_slowmo()
		if is_instance_valid(_view_model):
			_view_model.visible = view_model_was_visible
	super._exit_tree()


## On a tablet, fixed 2:1 bars covered the top sixth of the shot, including
## the victim's upper body. Keep the full timing curve and limit the crop.
func _set_bars(k: float) -> void:
	var view: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = view.x / maxf(1.0, view.y)
	var crop: float = 0.5 * maxf(0.0, 1.0 - aspect / maxf(0.1, letterbox_aspect))
	super._set_bars(k * minf(1.0, maximum_bar / maxf(crop, 0.001)))


## Both animation players have reached this frame. Bone attachments will
## update again before drawing. Resolve the blade against the new pose now
## so the effect and metal share the same frame even on the short holds.
func _spawn_spark() -> void:
	last_spark = Vector3.INF
	spark_gap = INF
	if not _pair or not is_instance_valid(_foe_rig):
		super._spawn_spark()
		return
	var mount := grip.get_parent() as BoneAttachment3D
	var palm: Transform3D = _rig.global_transform * _rig.get_bone_global_pose(mount.bone_idx)
	var base: Vector3 = palm * mount.to_local(grip.get_node(^"Chainsword/BladeEdge").global_position)
	var tip: Vector3 = palm * mount.to_local(grip.get_node(^"Chainsword/Muzzle").global_position)
	var face: Vector3
	var bite: Vector3
	var gap: float = INF
	var torso: Transform3D = _foe_rig.global_transform
	for index: int in _foe_rig.get_bone_count():
		var joint: Vector3 = torso * _foe_rig.get_bone_global_pose(index).origin
		var blade := Geometry3D.get_closest_point_to_segment(joint, base, tip)
		var square := blade.distance_squared_to(joint)
		if square < gap:
			gap = square
			face = joint
			bite = blade
	spark_gap = sqrt(gap)
	if spark_gap > contact_span:
		# A distant follow-through has a sound, without a plume hanging in air.
		steel_passed.emit(tip)
		return
	last_spark = bite.lerp(face, 0.40)
	var spark := (load(SPARK_PATH) as PackedScene).instantiate() as Node3D
	add_child(spark)
	spark.global_position = last_spark
	spark.call(&"burst", &"parried")


## Keep the handoff travelling on the clear path in the original stage.
## In a short room the player can start inside the performer's backpack.
## Delay showing it until the lens is behind the plate and the helmet
## projects into the shot. The same distance bound governs the return.
func _update_camera(delta: float) -> void:
	super._update_camera(delta)
	if _pair and _return_begin > push_start and elapsed >= push_start and is_instance_valid(_fp_camera):
		# A short return follows the second contact. Ease acceleration as well
		# as velocity to zero before the player inherits the first-person eye.
		var phase: float = clampf(inverse_lerp(_return_begin, duration, elapsed), 0.0, 1.0)
		var retreat: float = phase * phase * phase * (phase * (6.0 * phase - 15.0) + 10.0)
		var held: Transform3D = _tp_transform
		held.origin = held.origin.lerp(_tp_look, hold_dolly)
		camera.global_transform = held.interpolate_with(_fp_camera.global_transform, retreat)
		camera.fov = lerpf(camera_fov, _fp_camera.fov, retreat)
		actor.visible = retreat <= 0.55
	_transfer()
	if not is_instance_valid(target) or not is_instance_valid(_mantle):
		return
	var enter: float = smoothstep(0.0, pull_time, elapsed)
	var leave: float = 1.0 - smoothstep(_return_begin, duration, elapsed)
	var weight: float = enter * leave
	if weight < 0.001:
		return
	_frame_pair(delta, weight)
	if elapsed < pull_time or elapsed >= _return_begin:
		var room: float = camera.global_position.distance_squared_to(_plate.global_position)
		var threshold: float = minf(shoulder_room, 0.73 * _tp_transform.origin.distance_to(_plate.global_position))
		var head: Vector3 = camera.to_local(actor.to_global(_local_joint(_helm.bone_idx)))
		var size: Vector2 = get_viewport().get_visible_rect().size
		var half: float = -head.z * tan(deg_to_rad(camera.fov * 0.5))
		var fits: bool = absf(head.y) < half * 0.90
		fits = fits and absf(head.x) < half * size.x / maxf(1.0, size.y) * 0.96
		var safe: bool = room >= threshold * threshold and -head.z > 0.74
		if elapsed >= _return_begin and (not actor.visible or not safe or not fits):
			_transferred = true
		actor.visible = actor.visible and safe and fits and not _transferred


## Pitch about the collision-safe camera pivot. Read the higher of the
## shoulder and the visor, then guard both it and the actor's stance. The
## launch is fast enough to cross a third of a mobile screen in one frame.
## Reserve room as the blade lifts, before the victim changes animation.
func _frame_pair(delta: float, weight: float) -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	var narrow: float = 1.0 - smoothstep(1.30, 1.83, size.x / maxf(1.0, size.y))
	var upper: Vector3 = _mantle.global_position + Vector3.UP * 1.04
	var ceiling: float = _elevation(upper)
	if is_instance_valid(_visor):
		ceiling = maxf(ceiling, _elevation(_visor.global_position + Vector3.UP * 0.52))
	var helmet: Vector3 = actor.to_global(_local_joint(_helm.bone_idx))
	ceiling = maxf(ceiling, _elevation(helmet + Vector3.UP * 0.365))
	var floor_angle: float = _elevation(_actor_start.lerp(_actor_end, 0.7) + Vector3.UP * 0.07)
	var lead: float = _contact_times[0]
	var reserve: float = smoothstep(lead - anticipation, lead + 0.03, clip_time)
	reserve *= 1.0 - smoothstep(lead + 0.11, lead + 0.29, clip_time)
	var arc: float = _elevation(target.global_position + Vector3.UP * (4.36 + _clearance.y))
	ceiling = lerpf(ceiling, maxf(ceiling, arc), reserve)
	var top: float = clampf(ceiling, 0.0, 1.13)
	var half: float = deg_to_rad(camera.fov * 0.5)
	var wanted := minf(follow_limit, maxf(0.0, (top + floor_angle) * 0.5))
	var recovery: float = 34.0 if wanted > _lift_angle else 12.5
	_lift_angle = lerpf(_lift_angle, wanted, 1.0 - exp(-recovery * delta))
	# Keep clearance for the front edge of a crest as it rotates toward
	# the lens, especially in a narrow cross passage.
	var near: float = 1.0 - smoothstep(2.9, 4.4, camera.global_position.distance_to(target.global_position))
	var reserve_angle: float = reserve * near * 0.15
	if _root_comp_active:
		var rising: float = smoothstep(0.15, 0.66, _root_rise)
		reserve_angle = maxf(reserve_angle, near * rising * 0.18)
	var aim: float = minf(follow_limit, _lift_angle + reserve_angle) * weight
	var limit: float = deg_to_rad(fov_limit * 0.5)
	var space: float = 0.88 - 0.013 * narrow
	var required: float = maxf(top - _lift_angle, _lift_angle - floor_angle)
	var spread: float = clampf(atan(tan(minf(1.30, required)) / space) - half, 0.0, limit - half)
	if elapsed >= pull_time * 0.72 and elapsed <= _return_begin:
		var factor: float = 30.0 if spread >= _wide else 10.0
		_wide = lerpf(_wide, spread, 1.0 - exp(-factor * delta))
	var pad: float = maxf(_wide, deg_to_rad(narrow * 2.40))
	camera.fov = lerpf(camera.fov, minf(fov_limit, rad_to_deg(2.0 * (half + pad))), weight)
	camera.rotate_object_local(Vector3.RIGHT, aim)


func _elevation(at: Vector3) -> float:
	var here: Vector3 = camera.to_local(at)
	return atan2(here.y, maxf(0.36, -here.z))


## A rising catch, then a shorter downward blow. Sample from the authored
## contact times, including their holds. Neither frame count nor RNG affects
## recoil. Decay the borrowed lights before we remove the performer layer.
func _transfer() -> void:
	var out: float = 1.0 - smoothstep(duration - light_return, duration, elapsed)
	var inn: float = smoothstep(0.0, minf(0.095, pull_time), elapsed)
	var beam: float = inn * out
	_key_light.light_energy = _face_energy * beam
	_rim_light.light_energy = _edge_energy * sqrt(beam)
	displacement = Vector3.ZERO
	var age: float = elapsed - _last_contact
	if age < 0.0 or age >= 0.203 or contacts <= 0:
		return
	_peak = minf(_peak, _comfort())
	# The hammer lands late. Dampen its rebound before the view model
	# fills the image so the player never inherits a shaking horizon.
	var settle: float = 1.0 - smoothstep(duration - 0.149, duration - 0.101, elapsed)
	var amount: float = _peak * settle * (1.0 - smoothstep(0.14, 0.203, age))
	if amount <= 0.0:
		return
	var rise: bool = contacts == 1
	var phase: float = age * (37.0 if rise else 43.0)
	var decay: float = exp(-15.6 * age)
	var impact: float = amount * decay * (0.81 * cos(phase) + 0.75 * sin(phase))
	var follow: float = amount * decay * sin(phase - 0.14)
	var cut: Vector3 = Vector3(-0.45, 0.37, 0.61) if rise else Vector3(0.33, -0.62, 0.81)
	displacement = impact_shift * (cut * impact + Vector3.UP * (follow * 0.19))
	camera.translate_object_local(displacement)
	var turn: float = (1.0 if rise else -1.0) * impact_shift
	camera.rotate_object_local(Vector3.RIGHT, turn * (0.089 * impact + 0.037 * follow))
	camera.rotate_object_local(Vector3.BACK, -turn * (0.12 * impact + 0.067 * follow))

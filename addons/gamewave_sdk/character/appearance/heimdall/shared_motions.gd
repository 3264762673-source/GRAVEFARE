extends RefCounted
## Calibrates SDK animation keys to a platform Mixamo rest skeleton.

const LIBRARY := "res://addons/gamewave_sdk/character/appearance/heimdall/default_actions.res"
const REQUIRED := ["hips", "neck", "head", "leftarm", "leftforearm", "lefthand", "rightarm", "rightforearm", "righthand",
	"leftupleg", "leftleg", "leftfoot", "rightupleg", "rightleg", "rightfoot"]

class Joint extends RefCounted:
	var name: StringName
	var before: Quaternion
	var after: Quaternion
	var rest: Quaternion

var _source: AnimationLibrary
var _joints: Dictionary[StringName, Joint] = {}
var _align: Quaternion
var _ratio: float
var _hips: Vector3
var _standing: Vector3
var _hip_name: StringName

static func stock() -> AnimationLibrary:
	# The lightweight wardrobe export intentionally omits gameplay actions.
	return load(LIBRARY) as AnimationLibrary if ResourceLoader.exists(LIBRARY) else null

static func topological_order(parents: PackedInt32Array) -> PackedInt32Array:
	var count := parents.size()
	var order := PackedInt32Array()
	var state := PackedInt32Array()
	state.resize(count)
	for start in count:
		if state[start] != 0:
			continue
		var chain := PackedInt32Array()
		var current := start
		while current >= 0 and current < count and state[current] == 0:
			state[current] = 1
			chain.append(current)
			current = parents[current]
		if current >= 0 and current < count and state[current] == 1:
			return PackedInt32Array()
		for k in range(chain.size() - 1, -1, -1):
			var bone := chain[k]
			state[bone] = 2
			order.append(bone)
	return order

## Mix embedded and fitted clips in the same standing coordinate system. Both
## sets of clips passed here are private to this visual, never cached originals.
static func align_hip_origins(rig: Skeleton3D, fitted: AnimationLibrary, fitted_rig_path: NodePath, native_players: Array, native_idle: Animation) -> void:
	if not fitted.has_animation(&"idle") or native_players.is_empty():
		return
	var hip := -1
	for candidate: StringName in [&"mixamorig_Hips", &"mixamorig:Hips", &"Hips"]:
		hip = rig.find_bone(candidate)
		if hip >= 0:
			break
	if hip < 0:
		return
	var bone := String(rig.get_bone_name(hip))
	var fitted_path := NodePath(String(fitted_rig_path) + ":" + bone)
	var idle := fitted.get_animation(&"idle")
	var track := idle.find_track(fitted_path, Animation.TYPE_POSITION_3D)
	if track < 0 or idle.track_get_key_count(track) == 0:
		return
	var origin := idle.position_track_interpolate(track, 0.0)
	for player: AnimationPlayer in native_players:
		var native_root := player.get_node(player.root_node)
		var native_path := NodePath(String(native_root.get_path_to(rig)) + ":" + bone)
		for name in player.get_animation_list():
			if name == &"RESET":
				continue
			var clip := player.get_animation(name)
			var pos := clip.find_track(native_path, Animation.TYPE_POSITION_3D)
			if native_idle != null:
				if clip == native_idle:
					var anchor := rig.get_bone_rest(hip).origin
					if pos >= 0 and clip.track_get_key_count(pos) > 0:
						anchor = clip.position_track_interpolate(pos, 0.0)
					for key in fitted.get_animation_list():
						var action := fitted.get_animation(key)
						_shift_position_keys(action, action.find_track(fitted_path, Animation.TYPE_POSITION_3D), anchor - origin)
					return
			elif pos >= 0 and clip.track_get_key_count(pos) > 0:
				_shift_position_keys(clip, pos, origin - clip.position_track_interpolate(pos, 0.0))

static func _shift_position_keys(clip: Animation, track: int, offset: Vector3) -> void:
	if track < 0 or offset.is_zero_approx():
		return
	for key in clip.track_get_key_count(track):
		var value: Vector3 = clip.track_get_key_value(track, key)
		clip.track_set_key_value(track, key, value + offset)

static func _semantic(name: StringName) -> String:
	# Godot imports glTF's mixamorig: namespace as mixamorig_.
	# Also accept unprefixed standard humanoid bone names (e.g. Hips, LeftUpLeg).
	var bone := String(name)
	if bone.begins_with("mixamorig_"):
		return bone.substr("mixamorig_".length()).to_lower()
	if bone.begins_with("mixamorig:"):
		return bone.substr("mixamorig:".length()).to_lower()
	return bone.to_lower()

static func _body_frame(points: Dictionary[String, Vector3]) -> Basis:
	var feet := (points.leftfoot + points.rightfoot) * 0.5 as Vector3
	var up := (points.head - feet).normalized() as Vector3
	var across := (points.leftarm - points.rightarm).normalized() as Vector3
	var forward := across.cross(up).normalized()
	return Basis(across, forward.cross(across), forward)

func capture(rig: Skeleton3D, library: AnimationLibrary) -> bool:
	if library == null or rig.get_bone_count() > 96:
		return false
	var rest: Dictionary = library.get_meta(&"heimdall_bone_rest", {})
	var parents: Dictionary = library.get_meta(&"heimdall_bone_parents", {})
	var names: Dictionary[String, StringName] = {}
	for name: StringName in parents:
		names[_semantic(name)] = name
	var bone_count := rig.get_bone_count()
	var bone_parents := PackedInt32Array()
	bone_parents.resize(bone_count)
	for i in bone_count:
		bone_parents[i] = rig.get_bone_parent(i)
	var order := topological_order(bone_parents)
	if order.size() != bone_count:
		return false
	var refs: Dictionary[int, StringName] = {}
	var globals: Dictionary[StringName, Transform3D] = {}
	var source_points: Dictionary[String, Vector3] = {}
	var target_points: Dictionary[String, Vector3] = {}
	for i: int in order:
		var name: StringName = names.get(_semantic(rig.get_bone_name(i)), &"")
		if name == &"":
			continue
		var p := bone_parents[i]
		if globals.has(name) or not rest.has(name) or (p >= 0 and not refs.has(p)) or parents[name] != refs.get(p, &""):
			return false
		var global_rest: Transform3D = rest[name] if p < 0 else globals[refs[p]] * rest[name]
		var target := rig.get_bone_global_rest(i)
		# Imported float transforms accumulate rounding along long joint chains.
		var scales := target.basis.get_scale()
		if not target.is_finite() or target.basis.determinant() <= 0.0:
			return false
		if scales[scales.max_axis_index()] > scales[scales.min_axis_index()] * 1.001:
			return false
		refs[i] = name
		globals[name] = global_rest
		source_points[_semantic(name)] = global_rest.origin
		target_points[_semantic(name)] = target.origin
	for joint: String in REQUIRED:
		if not target_points.has(joint):
			return false
	var sf := _body_frame(source_points)
	var tf := _body_frame(target_points)
	var span := target_points.head.distance_to((target_points.leftfoot + target_points.rightfoot) * 0.5) as float
	if not is_equal_approx(sf.determinant(), 1.0) or not is_equal_approx(tf.determinant(), 1.0) or span < 0.0001:
		return false
	_align = (tf * sf.inverse()).get_rotation_quaternion()
	_ratio = span / source_points.head.distance_to((source_points.leftfoot + source_points.rightfoot) * 0.5)
	for i: int in order:
		if not refs.has(i):
			continue
		var name := refs[i]
		var joint := Joint.new()
		joint.name = rig.get_bone_name(i)
		joint.rest = rig.get_bone_rest(i).basis.orthonormalized().get_rotation_quaternion()
		var dst := rig.get_bone_global_rest(i).basis.orthonormalized().get_rotation_quaternion()
		var src := globals[name].basis.orthonormalized().get_rotation_quaternion()
		# Local animated rotation = parent rest-space conversion * source key *
		# inverse child conversion. Both factors are constant for the whole clip.
		joint.after = src.inverse() * _align.inverse() * dst
		var p := bone_parents[i]
		joint.before = _align if p < 0 else _joints[refs[p]].after.inverse()
		_joints[name] = joint
	_hip_name = _joints[names.hips].name
	_hips = rig.get_bone_rest(rig.find_bone(_hip_name)).origin
	var idle := library.get_animation(&"idle")
	var track := idle.find_track(NodePath(".:" + String(names.hips)), Animation.TYPE_POSITION_3D)
	_standing = idle.position_track_interpolate(track, 0.0)
	_source = library
	return true

func fit_into(library: AnimationLibrary) -> void:
	var origin := _hips
	var stance: Dictionary[StringName, Quaternion] = {}
	if library.has_animation(&"idle"):
		# The gameplay gait solver already placed this character's soles on the ground.
		var idle := library.get_animation(&"idle")
		var track := idle.find_track(NodePath(".:" + String(_hip_name)), Animation.TYPE_POSITION_3D)
		if track >= 0:
			origin = idle.position_track_interpolate(track, 0.0)
		for joint: Joint in _joints.values():
			var label := _semantic(joint.name)
			if label not in ["neck", "hips", "leftupleg", "leftleg", "leftfoot", "rightupleg", "rightleg", "rightfoot"]:
				continue
			var rotation_track := idle.find_track(NodePath(".:" + String(joint.name)), Animation.TYPE_ROTATION_3D)
			if rotation_track >= 0:
				stance[joint.name] = idle.rotation_track_interpolate(rotation_track, 0.0)
	for name in _source.get_animation_list():
		if not library.has_animation(name):
			library.add_animation(name, _convert(_source.get_animation(name), origin, stance))

func _convert(original: Animation, origin: Vector3, stance: Dictionary[StringName, Quaternion]) -> Animation:
	var clip := original.duplicate() as Animation
	var rotated: Dictionary[StringName, bool] = {}
	var hip_position := false
	for track in range(clip.get_track_count() - 1, -1, -1):
		var path := clip.track_get_path(track)
		var joint: Joint = _joints.get(path.get_subname(0))
		var kind := clip.track_get_type(track)
		if joint == null or (kind != Animation.TYPE_ROTATION_3D and not (kind == Animation.TYPE_POSITION_3D and joint.name == _hip_name)):
			clip.remove_track(track)
			continue
		clip.track_set_path(track, NodePath(".:" + String(joint.name)))
		if kind == Animation.TYPE_ROTATION_3D:
			rotated[joint.name] = true
		else:
			hip_position = true
		var rotation_offset := Quaternion.IDENTITY
		var standing := _standing
		if not stance.is_empty() and clip.track_get_key_count(track) > 0:
			# Start the authored full-body movement at the fitted standing pose.
			# Preserve every subsequent rotation and hip displacement in the clip.
			if kind == Animation.TYPE_ROTATION_3D and stance.has(joint.name):
				var first := joint.before * clip.rotation_track_interpolate(track, 0.0) * joint.after
				rotation_offset = stance[joint.name] * first.inverse()
			elif kind == Animation.TYPE_POSITION_3D:
				standing = clip.position_track_interpolate(track, 0.0)
		for key in clip.track_get_key_count(track):
			var value: Variant = clip.track_get_key_value(track, key)
			if kind == Animation.TYPE_ROTATION_3D:
				var rotation := joint.before * (value as Quaternion) * joint.after
				clip.track_set_key_value(track, key, (rotation_offset * rotation).normalized())
			else:
				clip.track_set_key_value(track, key, origin + _align * ((value as Vector3) - standing) * _ratio)
	# Sparse emotes must also release joints left bent by the preceding action.
	for joint in _joints.values():
		if not rotated.has(joint.name):
			var track := clip.add_track(Animation.TYPE_ROTATION_3D)
			clip.track_set_path(track, NodePath(".:" + String(joint.name)))
			clip.rotation_track_insert_key(track, 0.0, stance.get(joint.name, joint.rest))
	if not hip_position:
		var track := clip.add_track(Animation.TYPE_POSITION_3D)
		clip.track_set_path(track, NodePath(".:" + String(_hip_name)))
		clip.position_track_insert_key(track, 0.0, origin)
	return clip

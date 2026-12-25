## Adapter for installed visual scenes. Configure runs before entering the tree.
## Scene roots may implement configure(Dictionary) -> Error and set_movement_speed.
class_name CharacterSceneProvider
extends CharacterProvider
const LOOP_ACTIONS := ["idle", "walk", "run", "fall"]
var _scene_root: Node3D
var _player: AnimationPlayer
var _animations: Dictionary[String, String] = {}
var _sockets: Dictionary[String, NodePath] = {}

## Instantiates [member CharacterRegistration.scene] from [param entry] and validates animations and sockets. Returns [constant ERR_INVALID_DATA] if the root is not a Node3D, [constant ERR_INVALID_PARAMETER] if the scene rejects [param parameters], [constant ERR_DOES_NOT_EXIST] if a mapped animation, player or socket is missing; otherwise [constant OK].
func setup(entry: CharacterRegistration, parameters: Dictionary) -> Error:
	var instance := entry.scene.instantiate()
	if not instance is Node3D:
		instance.free()
		return ERR_INVALID_DATA
	_scene_root = instance
	add_child(_scene_root)
	if _scene_root.has_method("configure"):
		var result: Variant = _scene_root.call("configure", parameters.duplicate(true))
		if not result is int or result != OK: return ERR_INVALID_PARAMETER
	elif not parameters.is_empty():
		return ERR_INVALID_PARAMETER
	if not entry.animation_player.is_empty():
		_player = _scene_root.get_node_or_null(entry.animation_player) as AnimationPlayer
	else:
		_player = _find_player(_scene_root)
	if not entry.animations.is_empty() and _player == null: return ERR_DOES_NOT_EXIST
	for action: String in entry.animations:
		if not _player.has_animation(entry.animations[action]): return ERR_DOES_NOT_EXIST
		_animations[action.trim_prefix("gw:")] = entry.animations[action]
	for slot: String in entry.sockets:
		if not _scene_root.get_node_or_null(entry.sockets[slot]) is Node3D: return ERR_DOES_NOT_EXIST
	_sockets = entry.sockets.duplicate()
	# Avoid changing shared PackedScene animation resources across players.
	if _player != null:
		for library_name: StringName in _player.get_animation_library_list():
			var library := _player.get_animation_library(library_name).duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as AnimationLibrary
			_player.remove_animation_library(library_name)
			_player.add_animation_library(library_name, library)
	return OK

func _find_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer: return node
	for child: Node in node.get_children():
		var found := _find_player(child)
		if found != null: return found
	return null

## Returns whether [param action] is mapped to an animation.
func supports_motion(action: String) -> bool:
	return _animations.has(action.trim_prefix("gw:"))

## Plays the mapped animation; loops idle, walk, run and fall, others play once.
func play_motion(action: String) -> void:
	action = action.trim_prefix("gw:")
	if not supports_motion(action): return
	var clip := _animations[action]
	var animation := _player.get_animation(clip)
	animation.loop_mode = Animation.LOOP_LINEAR if action in LOOP_ACTIONS else Animation.LOOP_NONE
	_player.play(clip)

## Seeks the playing animation to [param seconds], wrapping for looping clips.
func seek_motion(seconds: float) -> void:
	if _player == null or _player.current_animation.is_empty(): return
	var animation := _player.get_animation(_player.current_animation)
	var position := maxf(0.0, seconds)
	if animation.loop_mode == Animation.LOOP_LINEAR and animation.length > 0.0:
		position = fmod(position, animation.length)
	else:
		position = minf(position, animation.length)
	_player.seek(position, true)

## Forwards [param speed] to the scene root if it defines [code]set_movement_speed[/code].
func set_movement_speed(speed: float) -> void:
	if is_instance_valid(_scene_root) and _scene_root.has_method("set_movement_speed"):
		_scene_root.call("set_movement_speed", speed)

## Returns the mapped node for [param slot], or null.
func get_socket(slot: String) -> Node3D:
	return _scene_root.get_node_or_null(_sockets[slot]) as Node3D if _sockets.has(slot) else null

## One map change of the local player, handed to the game by `transfer_started`
## (session/README.md, "Client").
##
## When `scene_required` is true the game loads `map_name` and answers once,
## with `ready(scene)` or `fail(reason)`. The SDK mounts the scene at
## /root/Maps/<map_name>. For the default map and for a teleport inside the
## current map there is nothing to load: `scene_required` is false and the SDK
## has already answered.
##
## A handle answers its own transfer only. Once a newer transfer has started, or
## the session has stopped, both calls do nothing, and a scene passed to `ready`
## is freed.
class_name MapTransfer
extends RefCounted

## Name of the map the local player is entering.
var map_name: String:
	get:
		return _map_name
## True when the game must load the map and answer with [method ready] or [method fail]; false when the SDK already answered (default map, teleport inside the current map).
var scene_required: bool:
	get:
		return _scene_required

var _map_name: String
var _scene_required: bool
var _epoch: int
var _endpoint: WeakRef
var _answered := false


func _init(map: String, required: bool, epoch: int, endpoint: Object) -> void:
	_map_name = map
	_scene_required = required
	_epoch = epoch
	_endpoint = weakref(endpoint)
	_answered = not required


## The map is loaded; `scene` becomes the content of /root/Maps/<map_name> and is
## owned by the SDK from now on.
func ready(scene: Node) -> void:
	var endpoint: Object = _endpoint.get_ref()
	if _answered or endpoint == null or not endpoint.call(&"local_ready", _epoch, scene):
		_answered = true
		if scene != null and is_instance_valid(scene) and scene.get_parent() == null:
			scene.free()
		return
	_answered = true


## The map cannot be loaded. The player re-enters the map it came from, or leaves
## the session when there is none.
func fail(reason: String) -> void:
	var endpoint: Object = _endpoint.get_ref()
	if _answered or endpoint == null:
		_answered = true
		return
	_answered = true
	endpoint.call(&"local_fail", _epoch, reason)

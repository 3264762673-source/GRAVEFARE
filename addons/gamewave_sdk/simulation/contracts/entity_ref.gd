class_name EntityRef
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Immutable scoped identity. References identify entities; they grant no access.
## Use equals(), since GDScript == compares RefCounted object instances.
var id: int:
	get:
		return _id
var generation: int:
	get:
		return _generation

var _key_cache: String = ""
var _session_scope: String = "":
	set(value):
		_session_scope = value
		_key_cache = ""
var _runtime_scope: String = "":
	set(value):
		_runtime_scope = value
		_key_cache = ""
var _map_scope: String = "":
	set(value):
		_map_scope = value
		_key_cache = ""
var _id: int = 0:
	set(value):
		_id = value
		_key_cache = ""
var _generation: int = 0:
	set(value):
		_generation = value
		_key_cache = ""


static func _create(session_scope: String, runtime_scope: String, map_scope: String,
		entity_id: int, incarnation: int) -> EntityRef:
	if session_scope.is_empty() or runtime_scope.is_empty() or map_scope.is_empty() \
			or session_scope.length() > 1024 or runtime_scope.length() > 1024 \
			or map_scope.length() > 1024 or entity_id <= 0 or incarnation <= 0:
		return null
	var reference := EntityRef.new()
	reference._session_scope = session_scope
	reference._runtime_scope = runtime_scope
	reference._map_scope = map_scope
	reference._id = entity_id
	reference._generation = incarnation
	return reference


func equals(other: EntityRef) -> bool:
	return other != null and _valid() and other._valid() \
		and _session_scope == other._session_scope \
		and _runtime_scope == other._runtime_scope and _map_scope == other._map_scope \
		and _id == other._id and _generation == other._generation


func copy() -> EntityRef:
	return _create(_session_scope, _runtime_scope, _map_scope, _id, _generation)


func _valid() -> bool:
	return not _session_scope.is_empty() and not _runtime_scope.is_empty() \
		and not _map_scope.is_empty() and _session_scope.length() <= 1024 \
		and _runtime_scope.length() <= 1024 and _map_scope.length() <= 1024 \
		and _id > 0 and _generation > 0


func _key() -> String:
	# Length-delimited scope values cannot collide when they contain separators.
	if _key_cache.is_empty():
		_key_cache = "%d:%s%d:%s%d:%s:%d:%d" % [_session_scope.length(), _session_scope,
			_runtime_scope.length(), _runtime_scope, _map_scope.length(), _map_scope,
			_id, _generation]
	return _key_cache


func _to_wire() -> Dictionary:
	return {"session": _session_scope, "runtime": _runtime_scope, "map": _map_scope,
		"id": _id, "generation": _generation}


static func _from_wire(value: Variant) -> EntityRef:
	if not value is Dictionary or value.size() != 5:
		return null
	for name: String in ["session", "runtime", "map"]:
		if not value.has(name) or not value[name] is String or value[name].is_empty() \
				or value[name].length() > 1024:
			return null
	for name: String in ["id", "generation"]:
		if not value.has(name) or not value[name] is int or value[name] <= 0:
			return null
	return _create(value.session, value.runtime, value.map, value.id, value.generation)

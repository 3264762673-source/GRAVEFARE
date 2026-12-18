## Read-only view of the game's published parameters, used on client or server.
## Create it with [method watch]; the host node's lifetime owns the subscription.
## Platform readers, backend Watch and owner credentials remain SDK implementation.
##
## The server opts in with [code]SessionServer.start(..., {"parameters": true})[/code] and connects [signal changed] before or at start so the initial revision is not missed; apply received values at a safe simulation boundary (for example [code]_physics_process[/code]) and then call [method SessionServer.parameters_applied]. Parameters are declared in the release [code]manifest.json[/code] under [code]game_config[/code]; omit the whole field (not [code]null[/code], not an empty [code]fields[/code] list) when the game has none. A definition has [code]contract_version[/code] and 1 to 32 fields with unique keys. Types are [code]number[/code], [code]integer[/code], [code]boolean[/code], [code]string[/code] and [code]enum[/code]; every field needs [code]key[/code], [code]label[/code], [code]type[/code] and a [code]default[/code] satisfying its own constraints. [code]min[/code]/[code]max[/code] constrain numbers, [code]step[/code] is a UI increment (an integer for integer fields), [code]enum[/code] declares [code]options[/code], strings are limited to 1024 UTF-8 bytes. Fields contain data, never scripts. Change a definition (fields, types, labels, bounds or defaults) only with a new [code]contract_version[/code], and add a key only together with the code that applies it. Never put secrets in parameters: clients can read them. Parameters that change predicted movement need deterministic, versioned application on every peer.
##
## At startup the server performs one authorized initial read. The explicit [code]404 GAME_CONFIG_DISABLED[/code] response lets a release without [code]game_config[/code] continue with its built-in rules, without Watch or applied receipts; any other initial read failure fails startup (a missing runtime configuration returns [code]GAME_CONFIG_UNAVAILABLE[/code]). Transient Watch errors keep the last valid snapshot. Local direct mode (the template's debug server) uses the manifest defaults at revision [code]0[/code] with no backend Watch and no owner authority; it is not evidence that backend editing works.
## [codeblock]
## var parameters := GameParameters.watch(self)
## parameters.changed.connect(func(snapshot: GameConfigSnapshot) -> void: pass)
## var title := str(parameters.get_value("session_title", "My session"))
## [/codeblock]
class_name GameParameters
extends RefCounted

## Emitted with a detached [GameConfigSnapshot] when the published parameters
## change, and once (deferred) after binding to report the current snapshot.
signal changed(snapshot: GameConfigSnapshot)
var _source: Object
var _host: WeakRef
var _tree: SceneTree

## Create a parameter view bound to [param host]. It binds automatically once [param host]
## is in the tree and the SDK parameter source is initialized; until then
## [method get_value] returns the fallback. Closes automatically when [param host]
## exits the tree. If [param host] is invalid or queued for deletion, the returned
## view is inert.
static func watch(host: Node) -> GameParameters:
	var view := GameParameters.new()
	if not is_instance_valid(host) or host.is_queued_for_deletion(): return view
	view._host = weakref(host)
	host.tree_exiting.connect(view.close, CONNECT_ONE_SHOT)
	if host.is_inside_tree(): view._start_binding()
	else: host.tree_entered.connect(view._start_binding, CONNECT_ONE_SHOT)
	return view

func _start_binding() -> void:
	var host: Node = _host.get_ref() if _host != null else null
	if not is_instance_valid(host) or not host.is_inside_tree(): return
	_tree = host.get_tree()
	if not _tree.process_frame.is_connected(_try_bind):
		_tree.process_frame.connect(_try_bind)
	_try_bind()

## Retry only while initialization is pending; no per-frame work after binding.
func _try_bind() -> void:
	var host: Node = _host.get_ref() if _host != null else null
	if not is_instance_valid(host) or not host.is_inside_tree() or host.is_queued_for_deletion():
		close()
		return
	var platform := host.get_node_or_null(^"/root/Platform")
	var source: Variant = platform.get("game_config") if platform != null else null
	if not source is Object or not is_instance_valid(source) or not source.has_method("get_value") or not source.has_signal("values_changed"):
		return
	_source = source
	_source.connect("values_changed", _changed)
	_tree.process_frame.disconnect(_try_bind)
	_tree = null
	# Let callers subscribe after watch(), even when the source is already ready.
	_publish_initial.call_deferred()

func _publish_initial() -> void:
	# Read the current snapshot now, not one captured before a newer update/close.
	if not is_instance_valid(_source): return
	if _source.has_method("snapshot"):
		var current: Variant = _source.call("snapshot")
		if current is GameConfigSnapshot: _changed(current)

## Value of parameter [param key], or [param fallback] when the source is not bound
## yet or the key is absent. Dictionaries and arrays are returned as deep copies.
## Reads the latest complete snapshot, never the editor's draft or save response. [method watch] may be called before the host enters the tree or before the SDK source is ready; no game-side retry is needed.
func get_value(key: String, fallback: Variant = null) -> Variant:
	var value: Variant = _source.call("get_value", key, fallback) if is_instance_valid(_source) else fallback
	return value.duplicate(true) if value is Dictionary or value is Array else value

func _changed(snapshot: GameConfigSnapshot) -> void:
	var host: Node = _host.get_ref() if _host != null else null
	if not is_instance_valid(host) or not host.is_inside_tree() or host.is_queued_for_deletion(): return
	changed.emit(snapshot.copy() if snapshot != null else null)

## Stop watching and release the source. Idempotent; after this [method get_value]
## returns its fallback and [signal changed] no longer fires.
func close() -> void:
	if is_instance_valid(_tree) and _tree.process_frame.is_connected(_try_bind):
		_tree.process_frame.disconnect(_try_bind)
	_tree = null
	var host: Node = _host.get_ref() if _host != null else null
	if is_instance_valid(host):
		if host.tree_entered.is_connected(_start_binding): host.tree_entered.disconnect(_start_binding)
		if host.tree_exiting.is_connected(close): host.tree_exiting.disconnect(close)
	if is_instance_valid(_source) and _source.is_connected("values_changed", _changed):
		_source.disconnect("values_changed", _changed)
	_source = null
	_host = null

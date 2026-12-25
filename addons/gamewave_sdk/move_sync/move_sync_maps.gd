extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## Map hosts at /root/Maps/<name> (session/README.md, "Client").
##
## Godot replicates spawns by node path, so both ends mount a map at the same
## path. This node owns the hosts: their nodes, the server-assigned map epoch,
## name validation and the closing flag. It does not own entities or membership;
## the MoveSync runtime binds each host's spawner to its own callbacks.
##
## On the server, the default map `main` is a plain node in the main scene tree's
## World3D/World2D, so single-map games keep their level collision and host
## rendering. A map opened by the game is a SubViewport with its own worlds, so
## its collision is isolated from every other map. Clients mount every map as a
## plain node: they render one map at a time and simulate nothing.

const NODE_NAME := "Maps"
const MAIN := "main"
const RelationScript := preload("./move_sync_aoi_relation.gd")
const _NAME_PATTERN := "^[a-z0-9_]{1,32}$"

## Process-wide rather than per registry: a registry is recreated after a stop,
## and a map reopened at the same path must never reuse an epoch while packets
## for its previous opening may still be in flight.
static var _next_epoch := 0
static var _name_regex: RegEx

class MapHost extends RefCounted:
	var name: String
	## Server-assigned; 0 on a client, which learns epochs from the server.
	var epoch: int
	var node: Node
	var characters: Node
	var entity_spawner: MultiplayerSpawner
	var spawner: MultiplayerSpawner
	var closing := false
	## Server: the map's AOI relation (move_sync/README.md, "Area of interest"). Its radius is INF, i.e.
	## AOI off, unless the game opened the map with a view_radius.
	var relation: RefCounted

var _hosts: Dictionary[String, MapHost] = {}
var _make: Callable
var _spawned: Callable
var _despawned: Callable


## The registry for `host`'s tree, created on first use.
static func ensure(host: Node) -> Node:
	var root := host.get_tree().root
	var existing := root.get_node_or_null(NodePath(NODE_NAME))
	if existing != null:
		if existing.get_script() != load("res://addons/gamewave_sdk/move_sync/move_sync_maps.gd") \
				or existing.is_queued_for_deletion():
			SdkLog.error("sync", "[move_sync] /root/%s is occupied by another node" % NODE_NAME)
			return null
		return existing
	var registry: Node = load("res://addons/gamewave_sdk/move_sync/move_sync_maps.gd").new()
	registry.name = NODE_NAME
	root.add_child(registry)
	return registry


static func find(host: Node) -> Node:
	if host == null or not host.is_inside_tree():
		return null
	var existing := host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))
	if existing == null or existing.is_queued_for_deletion():
		return null
	return existing


static func declares_position(scene: PackedScene) -> bool:
	if scene == null:
		return false
	var probe := scene.instantiate()
	if EntitySync.find_on(probe) != null:
		probe.free()
		# Use the same validated declaration as MoveSync; no game callback or
		# presented Node position can stand in for canonical typed State.
		var catalog := SimulationCatalog.load_packaged()
		if catalog == null or not catalog.valid:
			return false
		var kind := catalog.for_scene(scene)
		if kind == null or kind.state_schema == null:
			return false
		for field: SimulationField in kind.state_schema.fields:
			if field.field_name == "position":
				return field.variant_type in [TYPE_VECTOR2, TYPE_VECTOR3]
		return false
	var declared: bool = (probe is Node2D or probe is Node3D) and probe.has_method(&"_move_state") and "position" in probe.call(&"_move_state")
	probe.free()
	return declared


static func valid_name(map_name: String) -> bool:
	if _name_regex == null:
		_name_regex = RegEx.create_from_string(_NAME_PATTERN)
	return _name_regex.search(map_name) != null


## Open a map on the server. `content` is the game's map scene; `main` takes
## none. `view_radius` enables AOI (INF: off). Returns null if the name is
## invalid or already open, or the radius is invalid.
func open(map_name: String, content: Node = null, view_radius: float = INF, margin: float = 0.0) -> MapHost:
	if not valid_name(map_name) or _hosts.has(map_name) or not RelationScript.valid_view(view_radius, margin):
		return null
	var node: Node
	if map_name == MAIN:
		node = Node.new()
	else:
		var viewport := SubViewport.new()
		viewport.own_world_3d = true
		viewport.world_2d = World2D.new()
		# Server maps exist for simulation; nothing views them.
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		node = viewport
	_next_epoch += 1
	var entry := _add(map_name, node, _next_epoch, content)
	entry.relation = RelationScript.new(view_radius, margin)
	return entry


## Mount a map on a client. The epoch is learned from the server later.
func mount(map_name: String, content: Node = null) -> MapHost:
	if not valid_name(map_name) or _hosts.has(map_name):
		return null
	return _add(map_name, Node.new(), 0, content)


func host(map_name: String) -> MapHost:
	return _hosts.get(map_name)


func hosts() -> Array[MapHost]:
	var out: Array[MapHost] = []
	out.assign(_hosts.values())
	return out


## Free a host. It is renamed first, so its name is free for a remount in the
## same frame, and it stays in the tree until deleted. Detaching it instead would
## break process quit: a detached node is deleted after the autoloads, and netfox
## nodes need NetworkRollback when they are deleted.
func remove(map_name: String) -> void:
	var entry: MapHost = _hosts.get(map_name)
	if entry == null:
		return
	_hosts.erase(map_name)
	if is_instance_valid(entry.node):
		entry.node.name = "%s_retired_%d" % [map_name, entry.node.get_instance_id()]
		entry.node.queue_free()


func reset() -> void:
	for map_name: String in _hosts.keys():
		remove(map_name)
	unbind()


## Route every host's spawner, present and future, to the MoveSync runtime.
func bind(make: Callable, spawned: Callable, despawned: Callable) -> void:
	unbind()
	_make = make
	_spawned = spawned
	_despawned = despawned
	for entry: MapHost in _hosts.values():
		_bind_spawner(entry)


func unbind() -> void:
	for entry: MapHost in _hosts.values():
		if not is_instance_valid(entry.spawner):
			continue
		entry.entity_spawner.spawn_function = Callable()
		if _spawned.is_valid() and entry.entity_spawner.spawned.is_connected(_spawned): entry.entity_spawner.spawned.disconnect(_spawned)
		if _despawned.is_valid() and entry.entity_spawner.despawned.is_connected(_despawned): entry.entity_spawner.despawned.disconnect(_despawned)
		if _spawned.is_valid() and entry.spawner.spawned.is_connected(_spawned):
			entry.spawner.spawned.disconnect(_spawned)
		if _despawned.is_valid() and entry.spawner.despawned.is_connected(_despawned):
			entry.spawner.despawned.disconnect(_despawned)
		entry.spawner.spawn_function = Callable()
	_make = Callable()
	_spawned = Callable()
	_despawned = Callable()


func _add(map_name: String, node: Node, epoch: int, content: Node) -> MapHost:
	node.name = map_name
	add_child(node)
	if content != null:
		node.add_child(content)
	var entry := MapHost.new()
	entry.name = map_name
	entry.epoch = epoch
	entry.node = node
	entry.characters = Node.new()
	entry.characters.name = "Characters"
	node.add_child(entry.characters)
	entry.spawner = MultiplayerSpawner.new()
	entry.spawner.name = "Spawner"
	node.add_child(entry.spawner)
	entry.spawner.spawn_path = entry.spawner.get_path_to(entry.characters)
	var entities := Node.new()
	entities.name = "Entities"
	node.add_child(entities)
	entry.entity_spawner = MultiplayerSpawner.new()
	entry.entity_spawner.name = "EntitySpawner"
	node.add_child(entry.entity_spawner)
	entry.entity_spawner.spawn_path = entry.entity_spawner.get_path_to(entities)
	_hosts[map_name] = entry
	if _make.is_valid():
		_bind_spawner(entry)
	return entry


func _bind_spawner(entry: MapHost) -> void:
	entry.entity_spawner.spawn_function = _make
	entry.entity_spawner.spawned.connect(_spawned)
	entry.entity_spawner.despawned.connect(_despawned)
	entry.spawner.spawn_function = _make
	if not entry.spawner.spawned.is_connected(_spawned):
		entry.spawner.spawned.connect(_spawned)
	if not entry.spawner.despawned.is_connected(_despawned):
		entry.spawner.despawned.connect(_despawned)

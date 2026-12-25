## Server view of one map's area of interest (session/README.md, "Area of interest"). Obtained from
## SessionServer.map_aoi(); the relation itself is owned by the SDK and changes
## only at tick boundaries.
##
## AOI is on when the map was opened with a finite `view_radius`; otherwise every
## member sees every entity of the map, and this object still reports that
## relation, takes overrides and publishes entity events.
##
## Choose the radius from the camera range and the largest interaction distance: an
## entity outside the view does not exist on the client, so the client cannot predict
## a collision with it and a too-small radius shows up as a correction. The observation
## centre is the observer's own entity (horizontal distance: XZ in 3D, XY in 2D), so use
## AOI only when the camera follows the player (ARPG, MMO, third-person action), never
## with a camera that pans away (RTS, spectating). The server still simulates every
## entity. AOI reduces downlink traffic and client work. Configure [code]main[/code]
## with [code]main_view_radius[/code] at server startup. On clients, [signal GameSession.player_added] and
## [signal GameSession.player_removed] follow what the player sees: leaving the range
## frees another player's node on this client ([signal GameSession.player_removed]);
## coming back into range spawns a new node, which stays hidden, applies nothing and
## does not emit [code]character_added[/code] until it receives its current position.
## Drop references to the old node in player_removed.
## One-off events arrive through [signal GameSession.entity_event], once per event,
## while the client sees the player.
class_name MapAoi
extends RefCounted

## Interest mode: the pair follows the distance rule (the default; see [method clear_interest]).
const DISTANCE := 0
## Interest mode for [method set_interest]: the observer always sees the entity.
const ALWAYS := 1
## Interest mode for [method set_interest]: the observer never sees the entity.
const NEVER := 2

## Emitted when [param entity] entered the view of [param observer] (peer ids) at a tick boundary. Own pairs
## (a player and its own entity) are not reported.
signal entity_entered_view(observer: int, entity: int)
## Emitted when [param entity] left the view of [param observer] (peer ids) at a tick boundary. Own pairs are not reported.
signal entity_left_view(observer: int, entity: int)

const _MAPS_PATH := "res://addons/gamewave_sdk/move_sync/move_sync_maps.gd"
const _MOVE_SYNC_PATH := "res://addons/gamewave_sdk/move_sync/move_sync.gd"
static var _maps_script: GDScript
static var _move_sync_script: GDScript
## Internal lazy accessor for [code]move_sync_maps.gd[/code].
static var MapsScript: GDScript:
	get: return _maps()

static func _maps() -> GDScript:
	if _maps_script == null:
		_maps_script = load(_MAPS_PATH) as GDScript
	return _maps_script

static func _move_sync() -> GDScript:
	if _move_sync_script == null:
		_move_sync_script = load(_MOVE_SYNC_PATH) as GDScript
	return _move_sync_script

## Name of the map this view belongs to.
var map_name: String
var _anchor: WeakRef


func _init(p_map_name: String, anchor: Node) -> void:
	map_name = p_map_name
	_anchor = weakref(anchor)


## The map's radius; INF when AOI is off.
func view_radius() -> float:
	var relation := _relation()
	return relation.radius if relation != null else INF


## Force `observer` to always or never see `entity`, both members of this map.
## Takes effect at the next tick boundary. No override hides the own entity.
## [param mode] is [constant ALWAYS] or [constant NEVER]. Returns [constant OK], [constant ERR_INVALID_PARAMETER] for another mode or when the pair is not valid for this map, or [constant ERR_UNAVAILABLE] when the map's relation is not available (map closed or not in the tree).
func set_interest(observer: int, entity: int, mode: int) -> Error:
	if mode not in [ALWAYS, NEVER]:
		return ERR_INVALID_PARAMETER
	var relation := _relation()
	if relation == null:
		return ERR_UNAVAILABLE
	return OK if relation.set_interest(observer, entity, mode) else ERR_INVALID_PARAMETER


## Return the pair to the distance rule. Returns [constant OK], [constant ERR_INVALID_PARAMETER] when the pair is not valid for this map, or [constant ERR_UNAVAILABLE] when the map's relation is not available.
func clear_interest(observer: int, entity: int) -> Error:
	var relation := _relation()
	if relation == null:
		return ERR_UNAVAILABLE
	return OK if relation.set_interest(observer, entity, DISTANCE) else ERR_INVALID_PARAMETER


## Send a one-off event about `entity` to the peers that see it, at the next tick
## boundary (session/README.md, "Area of interest"). Not allowed inside a rollback loop;
## publish from logic that reads confirmed state (in rollback mode, for example
## handlers of `NetworkTime.on_tick` or `after_tick_loop`; `_move_tick` stays movement
## only; in snapshot mode it is allowed anywhere). `payload` must hold plain
## values only and is copied; a payload that is not plain values returns
## [constant ERR_INVALID_DATA]. Inside a rollback loop it returns [constant ERR_UNAVAILABLE]. Server only: returns [constant ERR_UNAVAILABLE] on a client or when the AOI endpoint is missing, and [constant ERR_DOES_NOT_EXIST] when [param entity] is not a member of this map.
func publish(entity: int, event: StringName, payload: Dictionary = {}) -> Error:
	var move_sync := _move_sync()
	var runtime: Node = move_sync.call("instance") if move_sync != null else null
	if runtime == null or not runtime.multiplayer.is_server():
		return ERR_UNAVAILABLE
	if runtime.member_map(entity) != map_name:
		return ERR_DOES_NOT_EXIST
	var endpoint: Node = runtime.get_node_or_null(^"Aoi")
	if endpoint == null:
		return ERR_UNAVAILABLE
	return endpoint.publish(entity, event, payload)


## The peers that see `entity` (its owner included), as of the last boundary.
func observers_of(entity: int) -> PackedInt32Array:
	var relation := _relation()
	return relation.observers_of(entity) if relation != null else PackedInt32Array()


## The entities `observer` sees (its own included), as of the last boundary.
func visible_to(observer: int) -> PackedInt32Array:
	var relation := _relation()
	return relation.visible_to(observer) if relation != null else PackedInt32Array()


func _relation() -> RefCounted:
	var anchor: Node = _anchor.get_ref()
	if anchor == null or not anchor.is_inside_tree():
		return null
	var maps := _maps()
	var registry: Node = maps.call("find", anchor) if maps != null else null
	if registry == null:
		return null
	var host: RefCounted = registry.host(map_name)
	return host.relation if host != null else null

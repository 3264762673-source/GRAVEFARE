extends SceneTree
const Fixture := preload("player_fixture.gd")

class Peer extends MultiplayerPeerExtension:
	var status := MultiplayerPeer.CONNECTION_CONNECTED
	func _get_unique_id() -> int: return 2
	func _is_server() -> bool: return false
	func _get_connection_status() -> MultiplayerPeer.ConnectionStatus: return status
	func _get_available_packet_count() -> int: return 0
	func _set_target_peer(_id: int) -> void: pass
	func _set_transfer_mode(_mode: MultiplayerPeer.TransferMode) -> void: pass
	func _set_transfer_channel(_channel: int) -> void: pass
	func _get_max_packet_size() -> int: return 65535
	func _put_packet_script(_packet: PackedByteArray) -> Error: return OK
	func _poll() -> void: pass
	func _close() -> void: status = MultiplayerPeer.CONNECTION_DISCONNECTED

class Sync extends Node:
	var actors: Dictionary[int, Node] = {}
	func of(peer: int) -> Node: return actors.get(peer)
	func presentation_tick() -> float: return 0
	func entity_period(_peer: int) -> int: return -1

var sync: Sync
var next_generation := 0
func _initialize() -> void: run.call_deferred()

func body(peer := 2, fixed := false) -> Player3D:
	var actor := Fixture.create()
	actor.definition = CharacterDefinition.new()
	if fixed: actor.definition.use_fixed_appearance()
	next_generation += 1
	actor.set_meta(&"_gamewave_move_sync_peer", peer)
	actor.set_meta(&"_gamewave_move_sync_generation", next_generation)
	root.add_child(actor)
	# This fixture covers local visual caching, not entry RPCs on its fake peer.
	actor._entry.set_process(false)
	sync.actors[peer] = actor
	return actor

func baseline(actor: Player3D, description: CharacterDescription, phase := CharacterEntry.Phase.LOADING) -> void:
	var state := CharacterState.new()
	state.entry_phase = phase
	state.description = description.copy()
	state.profile_status = "ready"
	state.revision = "1"
	state.action = "gw:idle"
	actor.accept_state(state)

func run() -> void:
	root.multiplayer.multiplayer_peer = Peer.new()
	root.multiplayer.multiplayer_peer.peer_connected.emit(1)
	sync = Sync.new(); sync.name = "MoveSync"; root.add_child(sync)
	var first := body()
	assert(first._appearance._view == null and not first.is_gameplay_ready())
	baseline(first, CharacterDescription.default_avatar())
	assert(await wait_view(first))
	var channel := first._replication.channel
	assert(channel.local_appearance(first) != null)
	var detached := channel.local_appearance(first)
	detached.model_id = "changed"
	assert(channel.local_appearance(first).model_id == CharacterDescription.DEFAULT_MODEL_ID)
	first.queue_free(); await process_frame
	var second := body()
	assert(await wait_view(second))
	assert(second._appearance._view != null and not second._appearance.visible and not second.is_gameplay_ready())
	assert(second.profile_status == "loading" and not second._appearance_requested)
	assert(not second.dead and second.action_id == "gw:idle")
	var restored := second._appearance._view
	baseline(second, CharacterDescription.default_avatar())
	assert(second._appearance._view == restored)
	var changed := CharacterDescription.from_wire({"kind":"factory","model_id":"gw.tank.v1","parameters":{"body_color":"ff0000"}})
	var previous_id := restored.get_instance_id()
	baseline(second, changed)
	assert(await wait_view(second,previous_id))
	assert(second._appearance._view != restored)
	assert(channel.local_appearance(second).parameters == changed.parameters)
	var remote := body(3)
	assert(remote._appearance._view == null and channel.local_appearance(remote) == null)
	baseline(remote, CharacterDescription.default_avatar())
	assert(not remote._appearance.visible and channel.local_appearance(remote) == null)
	baseline(remote, CharacterDescription.default_avatar(), CharacterEntry.Phase.ACTIVE)
	assert(await wait_view(remote))
	assert(channel.local_appearance(second).parameters == changed.parameters)
	var fixed := body(2, true)
	assert(fixed._restored_appearance == null)
	# A detached old body completing late cannot overwrite the current cache.
	channel.remember_local_appearance(second, CharacterDescription.default_avatar())
	assert(channel.local_appearance(fixed).parameters == changed.parameters)
	root.multiplayer.server_disconnected.emit()
	assert(channel.local_appearance(fixed) == null)
	baseline(fixed, changed)
	assert(await wait_view(fixed))
	assert(channel.local_appearance(fixed) == null)
	var third := body()
	baseline(third, changed)
	assert(await wait_view(third))
	root.multiplayer.multiplayer_peer = Peer.new()
	root.multiplayer.multiplayer_peer.peer_connected.emit(1)
	assert(channel.local_appearance(third) == null)
	var replacement := body()
	assert(replacement._appearance._view == null)
	for actor in [second, remote, fixed, third, replacement]: actor.queue_free()
	sync.queue_free(); await process_frame
	root.multiplayer.multiplayer_peer = null
	print("CHARACTER_CLIENT_CACHE_PASS cold restore matching changed detached remote fixed late disconnect peer_reuse")
	quit()

func wait_view(actor: Player3D, previous_id := 0) -> bool:
	var deadline := Time.get_ticks_msec()+5000
	while Time.get_ticks_msec()<deadline:
		var view: Node = actor._appearance._view
		if is_instance_valid(view) and view.get_instance_id()!=previous_id: return true
		await process_frame
	push_error("Prepared appearance did not complete")
	quit(1)
	return false

extends Node
## Same-process protocol endpoint. Owns no avatar, map replica or prediction loop.
const MemoryPeer := preload("./memory_peer.gd")
const TypedChannel := preload("res://addons/gamewave_sdk/move_sync/move_sync_typed_channel.gd")

var _profile := TypedChannel.OLD_PROFILE
var _delivery: SessionTransport
var _reliable: TransportChannel
var _input: TransportChannel
var peer_id: int
var transfer_epoch := 0
var failed := false
var _api: SceneMultiplayer
var _client: MultiplayerPeerExtension
var _server: MultiplayerPeerExtension
var _composite: MultiTransportPeer
var _route := ""
var _credential := ""
var _name := ""
var _nonce := Crypto.new().generate_random_bytes(16).hex_encode()
var _run := ""
var _hello_at := 0
var _closed := false
var _deadline_ms: int
var _sequence := 0
var _action_sequence := 0
var _action_tick := -1
var _actions_in_tick := 0
var _kind: SimulationKind
var _controls: Array = []
var _entity_key := ""
var _entity_suffix := ""
var _entity_generation := 0
var _period := -1
var _baseline_at := 0
var entry_ready := false
var _visible: Dictionary[String, int] = {}
var _catalog: SimulationCatalog
var _controls_schema: SimulationSchema

func extend_deadline(deadline_ms: int) -> void:
	_deadline_ms = deadline_ms


func start(server: SessionServer, identity: Dictionary, deadline_ms: int, scene: PackedScene) -> Error:
	_composite = server.multiplayer.multiplayer_peer as MultiTransportPeer
	_catalog = SimulationCatalog.load_packaged()
	var kind := _catalog.for_scene(scene) if _catalog != null else null
	if _composite == null or kind == null or kind.controls_schema == null:
		return ERR_UNAVAILABLE
	_kind = kind
	_controls_schema = kind.controls_schema
	_deadline_ms = deadline_ms
	_name = str(identity.profile.display_name)
	_credential = JSON.stringify(identity.get("admission", {}))
	if "--local-direct" in OS.get_cmdline_user_args():
		_credential = JSON.stringify({"local_user_id":identity.user_id, "local_client_instance_id":_nonce})
	peer_id = _composite.generate_unique_id()
	while peer_id <= 1 or peer_id in server.multiplayer.get_peers(): peer_id = _composite.generate_unique_id()
	_route = "internal-%s" % _nonce
	_client = MemoryPeer.new()
	_server = MemoryPeer.new()
	_client.own_id = peer_id
	_client.other = _server
	_server.other = _client
	_api = SceneMultiplayer.new()
	_api.root_path = get_path()
	get_tree().set_multiplayer(_api, get_path())
	var clock := preload("./clock_endpoint.gd").new()
	clock.name = "NetworkTime"
	add_child(clock)
	var platform := Node.new()
	platform.name = "Platform"
	add_child(platform)
	var protocol := PlatformRuntimeProtocol.new()
	protocol.name = "RuntimeProtocol"
	platform.add_child(protocol)
	var sync := Node.new()
	sync.name = "MoveSync"
	add_child(sync)
	var transfer := preload("./transfer_endpoint.gd").new()
	transfer.name = "Transfer"
	sync.add_child(transfer)
	var character := preload("./character_endpoint.gd").new()
	character.name = "CharacterChannel"
	sync.add_child(character)
	if server.transport.is_enabled():
		var status := _attach_delivery(server.transport)
		if status != OK: return status
	else:
		_api.peer_packet.connect(_receive)
	_api.server_disconnected.connect(func() -> void: failed = true)
	_api.connection_failed.connect(func() -> void: failed = true)
	_api.connected_to_server.connect(func() -> void: protocol.request_admission(_name, _credential))
	_api.multiplayer_peer = _client
	var error := _composite.add_transport(_route, _server)
	if error != OK: shutdown()
	return error

# The Bot has its own SceneMultiplayer scope. Mirror the authority's effective SDK
# stream policies (including game-configured codecs) on that scope only.
func _attach_delivery(authority: SessionTransport) -> Error:
	_delivery = SessionTransport._ensure(self)
	if _delivery == null: return ERR_UNAVAILABLE
	for key: String in ["sdk.reliable", "sdk.controls", "sdk.state", "sdk.recovery", "sdk.installation"]:
		var source: TransportChannel = authority._channels.get(key)
		if source == null: return ERR_UNCONFIGURED
		var channel := _delivery.register_channel(key, source._policy)
		if channel == null: return _delivery.registration_error
		if key == "sdk.reliable":
			_reliable = channel
			channel.received.connect(_receive)
		elif key == "sdk.controls":
			_input = channel
	_profile = TypedChannel.PROFILE
	return OK

func _process(_delta: float) -> void:
	if _closed or _api == null or failed or Time.get_ticks_msec() >= _deadline_ms: return
	if not 1 in _api.get_peers(): return
	if not _run.is_empty():
		if not entry_ready and _period >= 0 and Time.get_ticks_msec() >= _baseline_at:
			_baseline_at = Time.get_ticks_msec() + 500
			get_node("MoveSync/CharacterChannel").request_state(peer_id,_entity_generation,_period)
		return
	if _delivery != null and not _delivery.is_ready(1): return
	if Time.get_ticks_msec() < _hello_at: return
	_hello_at = Time.get_ticks_msec() + 500
	_send({"type":"hello", "nonce":_nonce,"version":SimulationCatalog.PROTOCOL_VERSION,
		"catalog":_catalog.fingerprint,"profile":_profile,"probe":TypedChannel._probe_for_profile(_profile)})

func bind_entity(reference: EntityRef) -> void:
	var suffix := ":%d:%d" % [reference.id,reference.generation]
	if suffix == _entity_suffix: return
	_entity_key = ""
	_entity_suffix = suffix
	_entity_generation = reference.generation
	_period = -1
	entry_ready = false
	for key: String in _visible:
		if key.ends_with(_entity_suffix): _entity_key = key; _period = _visible[key]

func set_controls(value: SimInput) -> Error:
	if _closed or failed or SimulationCodec.validate(value,_controls_schema) != OK: return ERR_INVALID_DATA
	var encoded := SimulationCodec.encode(value,_controls_schema)
	var values: Array = []
	for field: SimulationField in _controls_schema.fields:
		values.append(encoded.fields[field.field_name] if field.variant_type in [TYPE_OBJECT, TYPE_ARRAY] else value.get(field.field_name))
	_controls = values
	return OK

func queue_action(value: SimAction) -> Error:
	if _closed or failed or not entry_ready or _kind == null or _run.is_empty() or _entity_key.is_empty() or _sequence <= 0 or Time.get_ticks_msec() >= _deadline_ms: return ERR_UNAVAILABLE
	var tick := int(get_node("/root/NetworkTime").get("tick"))
	if tick != _action_tick: _action_tick=tick; _actions_in_tick=0
	if _actions_in_tick >= 16: return ERR_BUSY
	var schema := _kind.command_schema(value)
	var action := SimulationCodec.copy_record(value, schema) as SimAction
	if action == null: return ERR_INVALID_DATA
	if _action_sequence >= 2147483647: return ERR_OUT_OF_MEMORY
	_action_sequence += 1
	_actions_in_tick += 1
	return _send({"type":"action","run":_run,"recipient":_nonce,"data":{
		"entity":_entity_key,"sequence":_action_sequence,"controls":_sequence,
		"tick":tick + 1,
		"type":schema.type_id,"value":SimulationCodec.encode(action,schema)}})

func _physics_process(_delta: float) -> void:
	if _closed or failed or Time.get_ticks_msec() >= _deadline_ms or _run.is_empty() or _entity_key.is_empty() or _controls.is_empty(): return
	_sequence += 1
	_send({"type":"controls","run":_run,"recipient":_nonce,"data":{
		"entity":_entity_key,"sequence":_sequence,"tick":int(get_node("/root/NetworkTime").get("tick")) + 1,"value":_controls}})

func _send(envelope: Dictionary) -> Error:
	if _closed or _api == null or not 1 in _api.get_peers(): return ERR_UNAVAILABLE
	var bytes := TypedChannel._encode_packet(envelope, -1)
	if bytes.is_empty():
		failed = true
		return ERR_INVALID_DATA
	var status: Error
	if _delivery != null:
		var controls: bool = envelope.type == "controls"
		var channel := _input if controls else _reliable
		status = channel.send(1, bytes)
		if status != OK and not (controls and status == ERR_BUSY): failed = true
	else:
		status = _api.send_bytes(bytes, 1, MultiplayerPeer.TRANSFER_MODE_RELIABLE)
		if status != OK: failed = true
	return status


func _receive(peer: int, packet: PackedByteArray) -> void:
	if _closed or peer != 1: return
	var value: Variant = TypedChannel._decode_packet(packet)
	if not value is Dictionary: return
	if value.get("type") == "welcome":
		if value.get("nonce") != _nonce or value.get("catalog") != _catalog.fingerprint or value.get("profile") != _profile: return
		_run = str(value.get("run", ""))
		get_node("NetworkTime").announce()
		_send({"type":"ready","run":_run,"recipient":_nonce,"data":{}})
	elif value.get("type") == "refused": failed = true
	elif value.get("type") == "lifecycle" and value.get("run") == _run and value.get("recipient") == _nonce:
		var data: Dictionary = value.get("data",{})
		for entry: Variant in data.get("visible",[]):
			if entry is Array and entry.size() == 3 and entry[0] is String:
				if _visible.size() < 4096: _visible[entry[0]] = int(entry[1])
				if not _entity_suffix.is_empty() and entry[0].ends_with(_entity_suffix): _entity_key = entry[0]; _period = int(entry[1])
		for key: Variant in data.get("retired",[]): _visible.erase(key)

func shutdown() -> void:
	if _closed: return
	_closed = true
	_controls.clear()
	set_process(false)
	set_physics_process(false)
	if _delivery != null:
		_delivery._release(get_instance_id())
		_delivery = null
	if _composite != null and not _route.is_empty(): _composite.remove_transport(_route)
	if _api != null: _api.multiplayer_peer = null
	if _client != null: _client.close(); _client.other = null
	if _server != null: _server.other = null
	if is_inside_tree(): get_tree().set_multiplayer(null,get_path())
	queue_free()

func _exit_tree() -> void:
	shutdown()


func prepare_transfer() -> void:
	_visible.clear()
	_entity_key = ""
	_period = -1
	entry_ready = false

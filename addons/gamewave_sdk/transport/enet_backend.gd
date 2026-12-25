extends RefCounted

# Runtime-owned public ABI. No path or native factory is accepted from game
# connect options. Historical runtimes keep Godot's built-in peer unchanged.
const CONTRACT := "gw.enet/1"
const NATIVE_CLASS := "GameWaveENetPeer"
const LEGACY_CONTROLLED_META := &"gamewave_controlled_legacy_enet"
const LEGACY_ENGINE_HASH := "ed1daf0bf001b61586d9930840f2f1394092c079"
const LEGACY_PLAYER_SHA256 := "2d4f1513450ae1c9557bed78b46a66a92dbbe2d6944d17df913f3a62690a7b7f"

static func is_enet(peer: MultiplayerPeer) -> bool:
	return peer is ENetMultiplayerPeer or (peer != null and (
		peer.get_meta(LEGACY_CONTROLLED_META, false) == true
		or (peer.has_method("get_enet_transport_contract") and peer.call("get_enet_transport_contract") == CONTRACT)))

static func create_with_grant(host: Variant, connection_ref: Variant) -> MultiplayerPeer:
	if not is_instance_valid(host) or not host.has_method("create_enet_peer"):
		return _unavailable(&"capability_factory", &"missing_factory")
	if not connection_ref is String or connection_ref.is_empty():
		return _unavailable(&"capability_factory", &"missing_grant")
	return _modern_peer(host.call("create_enet_peer", connection_ref) as MultiplayerPeer, &"capability_factory")

static func _modern_peer(peer: MultiplayerPeer, route: StringName) -> MultiplayerPeer:
	if peer == null:
		return _unavailable(route, &"factory_refused")
	if peer.has_meta(LEGACY_CONTROLLED_META):
		peer.remove_meta(LEGACY_CONTROLLED_META)
	if not is_enet(peer):
		peer.close()
		return _unavailable(route, &"invalid_peer")
	return peer

static func create_controlled(host: Object, channels: int) -> MultiplayerPeer:
	# A present factory owns admission. Its refusal must never try another path.
	if host.has_method("create_enet_peer"):
		return _modern_peer(host.call("create_enet_peer") as MultiplayerPeer, &"modern_factory")
	if host.has_method("create_multiplayer_peer"):
		var peer := host.call("create_multiplayer_peer") as MultiplayerPeer
		if peer == null: return _unavailable(&"historical_factory", &"factory_refused")
		var legacy := peer is ENetMultiplayerPeer or peer.get_class() == "GameWavePeer"
		if peer.has_method("get_enet_transport_contract"):
			legacy = peer.call("get_enet_transport_contract") == "gw.enet/legacy-1200"
		if not legacy:
			peer.close()
			return _unavailable(&"historical_factory", &"invalid_peer")
		peer.set_meta(LEGACY_CONTROLLED_META, true)
		return peer
	# The historical patched Player has no factory. Its engine intercepts this
	# exact virtual endpoint and consumes only the inherited, generation-fenced
	# private FD. Never create a built-in socket on an unknown protocol-2 host.
	if host.get_class() != "GameWaveHost" or not _legacy_fd_runtime(Engine.get_version_info(), OS.get_cmdline_user_args()):
		return _unavailable(&"historical_fd", &"missing_factory")
	# The upstream engine revision does not identify its downstream native patches.
	if FileAccess.get_sha256(OS.get_executable_path()) != LEGACY_PLAYER_SHA256:
		return _unavailable(&"historical_fd", &"unverified_player")
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client("127.0.0.1", 1, channels)
	if error != OK:
		peer.close()
		return _unavailable(&"historical_fd", &"enet_create_failed", error)
	peer.set_meta(LEGACY_CONTROLLED_META, true)
	return peer

static func _unavailable(route: StringName, reason: StringName, error: Error = ERR_UNAUTHORIZED) -> MultiplayerPeer:
	# One bounded record per failed attempt; no identity, endpoint, path or payload.
	GameWaveLog.event(GameWaveLog.Level.WARN, "native_enet", {
		"event": "native_enet_peer_unavailable", "route": route, "reason": reason, "error": error,
	})
	return null

static func _legacy_fd_runtime(engine: Dictionary, arguments: PackedStringArray) -> bool:
	if OS.get_name() != "macOS" or engine.get("hash") != LEGACY_ENGINE_HASH or engine.get("build") != "custom_build": return false
	for expected: String in ["--gamewave-bridge=2", "--gamewave-fd=3", "--gamewave-enet-fd=4", "--gamewave-policy-fd=5"]:
		var prefix := expected.substr(0, expected.find("=") + 1)
		var count := 0
		for argument: String in arguments:
			if argument.begins_with(prefix):
				if argument != expected: return false
				count += 1
		if count != 1: return false
	return true

static func is_unreliable_fragment(peer: MultiplayerPeer) -> bool:
	if peer == null: return false
	if peer.has_method("_enet_is_unreliable_fragment"): return bool(peer.call("_enet_is_unreliable_fragment"))
	# A buffering wrapper must forward metadata for its own queued packet;
	# unwrap() alone does not prove its front packet is the inner front packet.
	return false

static func create() -> MultiplayerPeer:
	var extension := OS.get_environment("GAMEWAVE_ENET_EXTENSION")
	if not extension.is_empty():
		if not FileAccess.file_exists(extension): return null
		var status := GDExtensionManager.load_extension(extension)
		if status not in [GDExtensionManager.LOAD_STATUS_OK, GDExtensionManager.LOAD_STATUS_ALREADY_LOADED]: return null
		if not ClassDB.class_exists(NATIVE_CLASS): return null
	if ClassDB.class_exists(NATIVE_CLASS):
		var peer := ClassDB.instantiate(NATIVE_CLASS) as MultiplayerPeer
		if is_enet(peer): return peer
		if peer != null: peer.close()
		return null
	return ENetMultiplayerPeer.new()

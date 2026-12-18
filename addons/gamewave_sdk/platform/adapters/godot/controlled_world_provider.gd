extends RefCounted

## Internal provider for the existing WorldService. The shared host adapter owns
## the single RPC slot; WorldService continues owning membership/generation.
const LobbyClient := preload("res://addons/gamewave_sdk/platform/protocol/clients/lobby_client.gd")
var _host: Node
var _profile: RefCounted

func _init(host_adapter: Node, client: PlatformClient) -> void:
	_host = host_adapter
	_profile = LobbyClient.new(client)

func connect_socket() -> SdkDataResult:
	if not is_instance_valid(_host): return SdkDataResult.failure("HOST_CLOSED", "Controlled host is unavailable", 409)
	return await _host.open_control()

func resolve_world_entry(game_id: String, release_id: String = "") -> SdkWorldEntryResult:
	return await _profile.resolve_world_entry(game_id, release_id)

func send_world_command(operation: String, payload: Dictionary) -> SdkDataResult:
	if not is_instance_valid(_host): return SdkDataResult.failure("HOST_CLOSED", "Controlled host is unavailable", 409)
	return await _host.world_command(operation, payload)

func close_socket(_code: int = 1000, _reason: String = "closed") -> SdkDataResult:
	if is_instance_valid(_host): _host.close()
	return SdkDataResult.success()

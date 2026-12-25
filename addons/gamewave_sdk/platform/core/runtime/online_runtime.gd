class_name PlatformOnlineRuntime
extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const _WorldService := preload("res://addons/gamewave_sdk/platform/services/world/world_service.gd")
const WorldEntryResult := preload("res://addons/gamewave_sdk/platform/contracts/world/world_entry_result.gd")

signal disconnected()
signal recovery_required()
signal control_diagnostic(properties: Dictionary)

var provider: Variant
var owns_provider := false
var server_runtime: Variant
var _provider_generation := 0

func set_provider(value: Variant, take_ownership: bool = false) -> void:
	_provider_generation += 1
	if provider != value:
		close_provider("provider_replaced")
	provider = value
	owns_provider = take_ownership
	if is_instance_valid(provider) and provider.has_signal("disconnected") and not provider.disconnected.is_connected(_on_disconnected):
		provider.disconnected.connect(_on_disconnected)
	if is_instance_valid(provider) and provider.has_signal("recovery_required") and not provider.recovery_required.is_connected(recovery_required.emit):
		provider.recovery_required.connect(recovery_required.emit)
	if is_instance_valid(provider) and provider.has_signal("control_diagnostic") and not provider.control_diagnostic.is_connected(control_diagnostic.emit):
		provider.control_diagnostic.connect(control_diagnostic.emit)

func connect_socket() -> SdkDataResult:
	if not is_instance_valid(provider) or not provider.has_method("connect_socket"):
		return Result.failure("ONLINE_PROVIDER_UNSUPPORTED", "Lobby service does not support connecting")
	return Result.normalize(await provider.connect_socket())

func _connect_world_control(deadline_msec: int) -> SdkDataResult:
	if is_instance_valid(provider) and provider.has_method("_connect_world_control"):
		return Result.normalize(await provider._connect_world_control(deadline_msec))
	return await connect_socket()

func send_world_command(op: String, payload: Dictionary, response_key: String = "world_snapshot") -> SdkDataResult:
	if not is_instance_valid(provider) or not provider.has_method("send_world_command"):
		return Result.failure("ONLINE_PROVIDER_UNSUPPORTED", "Lobby service does not support World commands", 501)
	# Preserve the retained two-argument provider contract for ordinary Worlds.
	if response_key == "world_snapshot":
		return Result.normalize(await provider.send_world_command(op, payload))
	# Placement replies need an explicit response shape. An old provider must
	# reject this opt-in before dispatch, rather than misdecode or throw.
	if not _WorldService._provider_supports_response_key(provider):
		return Result.failure("ONLINE_PROVIDER_UNSUPPORTED", "Online provider does not support alternate World responses", 501)
	return Result.normalize(await provider.send_world_command(op, payload, response_key))

func _supports_world_response_key() -> bool:
	# World entry checks the retained provider before changing request ownership.
	return _WorldService._provider_supports_response_key(provider)

func _restore_world_control_before(world_id: String, deadline_msec: int) -> SdkDataResult:
	var owner: Variant = provider
	var generation := _provider_generation
	if not is_instance_valid(owner) or not owner.has_method("send_world_command"):
		return Result.failure("ONLINE_PROVIDER_UNSUPPORTED", "Lobby service does not support World commands", 501)
	var result: Variant
	if owner.has_method("_restore_world_control_before"):
		result = await owner._restore_world_control_before(world_id, deadline_msec)
	elif owner.has_method("_restore_world_control"):
		result = await owner._restore_world_control(world_id)
	else:
		result = await owner.send_world_command("world_refresh", {"world_shard_id":world_id})
	if owner != provider or generation != _provider_generation:
		return Result.failure("CONNECTION_CANCELLED", "World control provider was replaced", 409)
	return Result.normalize(result)

func resolve_world_entry(game_id: String, release_id: String = "") -> SdkWorldEntryResult:
	var owner: Variant = provider
	var generation := _provider_generation
	if not is_instance_valid(owner) or not owner.has_method("resolve_world_entry"):
		return WorldEntryResult.failure("ONLINE_PROVIDER_UNSUPPORTED", "Online provider does not support World target resolution", 501)
	var result: Variant = await owner.resolve_world_entry(game_id, release_id)
	if owner != provider or generation != _provider_generation:
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target provider was replaced", 409)
	if not result is SdkWorldEntryResult:
		return WorldEntryResult.failure("RESULT_INVALID", "World target resolution requires a typed result", 502)
	return result.copy()

func _resolve_world_entry_guarded(game_id: String, release_id: String = "", deadline_msec: int = 0, cancelled: Callable = Callable()) -> SdkWorldEntryResult:
	var owner: Variant = provider
	var generation := _provider_generation
	if not is_instance_valid(owner) or not owner.has_method("resolve_world_entry"):
		return WorldEntryResult.failure("ONLINE_PROVIDER_UNSUPPORTED", "Online provider does not support World target resolution", 501)
	var request_cancelled := func() -> bool:
		return owner != provider or generation != _provider_generation or (cancelled.is_valid() and cancelled.call())
	var result: Variant
	if owner.has_method("_resolve_world_entry_guarded"):
		result = await owner._resolve_world_entry_guarded(game_id, release_id, deadline_msec, request_cancelled)
	else:
		result = await owner.resolve_world_entry(game_id, release_id)
	if request_cancelled.call():
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target provider was replaced", 409)
	if not result is SdkWorldEntryResult:
		return WorldEntryResult.failure("RESULT_INVALID", "World target resolution requires a typed result", 502)
	return result.copy()

func _prefetch_world_entry(game_id: String, release_id: String, options: Dictionary) -> SdkWorldEntryResult:
	var owner: Variant = provider
	var generation := _provider_generation
	if not is_instance_valid(owner) or not owner.has_method("_prefetch_world_entry"):
		return WorldEntryResult.failure("ONLINE_PROVIDER_UNSUPPORTED", "Online provider does not support initial World target reads", 501)
	var result: Variant = await owner._prefetch_world_entry(game_id, release_id, options)
	if owner != provider or generation != _provider_generation:
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target provider was replaced", 409)
	if not result is SdkWorldEntryResult:
		return WorldEntryResult.failure("RESULT_INVALID", "World target resolution requires a typed result", 502)
	return result.copy()

func _complete_world_entry_upgrade(target: WorldEntryTarget, deadline_msec: int = 0, cancelled: Callable = Callable()) -> SdkWorldEntryResult:
	var owner: Variant = provider
	var generation := _provider_generation
	if not is_instance_valid(owner) or not owner.has_method("_complete_world_entry_upgrade"):
		return WorldEntryResult.failure("ONLINE_PROVIDER_UNSUPPORTED", "Online provider does not support World save upgrades", 501)
	var request_cancelled := func() -> bool:
		return owner != provider or generation != _provider_generation or (cancelled.is_valid() and cancelled.call())
	var result: Variant = await owner._complete_world_entry_upgrade(target, deadline_msec, request_cancelled)
	if request_cancelled.call():
		return WorldEntryResult.failure("CONNECTION_CANCELLED", "World target provider was replaced", 409)
	if not result is SdkWorldEntryResult:
		return WorldEntryResult.failure("RESULT_INVALID", "World save upgrade requires a typed result", 502)
	return result.copy()

## Binds the platform-owned lobby socket to signaling options without requiring
## games to reach into `Platform.online.provider`.
func prepare_lobby_rtc_options(options: Dictionary = {}) -> SdkDataResult:
	if not is_instance_valid(provider) or not provider.has_method("send_rtc_command") \
			or not provider.has_method("take_rtc_backlog") or not provider.has_signal("rtc_event_received"):
		return Result.failure("LOBBY_SIGNALING_UNAVAILABLE", "Lobby provider does not support WebRTC signaling", 409)
	var resolved := options.duplicate(true)
	resolved["provider"] = provider
	return Result.success({"options": resolved})

func close_provider(reason: String = "shutdown") -> void:
	_provider_generation += 1
	var previous: Variant = provider
	provider = null
	if is_instance_valid(previous):
		if previous.has_signal("control_diagnostic") and previous.control_diagnostic.is_connected(control_diagnostic.emit):
			previous.control_diagnostic.disconnect(control_diagnostic.emit)
		if previous.has_signal("recovery_required") and previous.recovery_required.is_connected(recovery_required.emit):
			previous.recovery_required.disconnect(recovery_required.emit)
		if previous.has_signal("disconnected") and previous.disconnected.is_connected(_on_disconnected):
			previous.disconnected.disconnect(_on_disconnected)
		if owns_provider and previous.has_method("close_socket"):
			previous.close_socket(1000, reason)
	owns_provider = false

func _on_disconnected() -> void:
	disconnected.emit()

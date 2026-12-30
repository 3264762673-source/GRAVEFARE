class_name PlatformWorldService
extends RefCounted

const RetryAfter := preload("res://addons/gamewave_sdk/platform/contracts/common/retry_after.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

signal snapshot_changed(snapshot: WorldSnapshot)
signal placement_changed(receipt: WorldPlacementReceipt)
signal world_error(result: SdkResult)
## Ends a local World scope. Backend departure is confirmed only by a successful
## non-skipped leave result; a degraded local departure stays WORLD_LEAVE_UNCONFIRMED.
signal left(world_shard_id: String)

## Internal one-shot read; it cannot publish membership or outlive its scope.
class EntryPrefetch extends RefCounted:
	var game_id: String
	var release_id: String
	var generation: int
	var provider_generation := -1
	var source: RefCounted
	var owner: WeakRef
	var current: Callable
	var started := false
	var accepted := false
	var retired := false
	var result: SdkWorldEntryResult
	func is_cancelled() -> bool:
		var service: RefCounted = owner.get_ref() if owner != null else null
		return retired or service == null or service._generation != generation \
			or service._provider != source or not current.is_valid() or not current.call()

var _entry_prefetch: EntryPrefetch
var _provider: RefCounted
var _generation := 0
var _last_enter_generation := -1
var _snapshot: WorldSnapshot
var current_snapshot: WorldSnapshot:
	get: return _snapshot.copy() if _snapshot != null else null
var current: WorldSnapshot:
	get: return current_snapshot

# Internal lifecycle identity read. Keep the full detached view off tick paths.
func _current_shard_id() -> String:
	return _snapshot.world_shard_id if _snapshot != null else ""

# Read cancellation preserves this identity. A newly accepted snapshot, even
# for the same shard, belongs to a different observation.
func _current_snapshot_id() -> int:
	return _snapshot.get_instance_id() if _snapshot != null else 0

func _init(provider: RefCounted = null) -> void:
	_provider = provider

func configure(provider: RefCounted) -> void:
	cancel_pending()
	_provider = provider

func cancel_pending() -> void:
	# Discard late responses while retaining the last confirmed snapshot.
	_generation += 1
	_retire_entry_prefetch(_entry_prefetch)
	_entry_prefetch = null

func _prepare_entry_prefetch(game_id: String, release_id: String, current: Callable) -> EntryPrefetch:
	_retire_entry_prefetch(_entry_prefetch)
	_entry_prefetch = null
	if _snapshot != null or _provider == null or not _provider.has_method("_prefetch_world_entry") \
			or game_id.strip_edges().is_empty() or release_id.strip_edges().is_empty() or not current.is_valid() or not current.call():
		return null
	var pending := EntryPrefetch.new()
	pending.game_id = game_id
	pending.release_id = release_id
	pending.generation = _generation
	pending.provider_generation = _current_provider_generation(_provider)
	pending.source = _provider
	pending.owner = weakref(self)
	pending.current = current
	_entry_prefetch = pending
	return pending

func _start_entry_prefetch(pending: EntryPrefetch) -> void:
	if pending == null or pending.started or pending.is_cancelled(): return
	pending.started = true
	_run_entry_prefetch(pending)

func _run_entry_prefetch(pending: EntryPrefetch) -> void:
	var result: SdkWorldEntryResult = await pending.source._prefetch_world_entry(pending.game_id, pending.release_id,
		{"cancelled": pending.is_cancelled, "retry_realtime_auth": false})
	if not pending.is_cancelled(): pending.result = result.copy()

func _finish_entry_prefetch(pending: EntryPrefetch, accept: bool) -> void:
	if pending == null: return
	if accept and pending == _entry_prefetch and pending.started and not pending.is_cancelled():
		pending.accepted = true
	else:
		_retire_entry_prefetch(pending)
		if pending == _entry_prefetch: _entry_prefetch = null

func _retire_entry_prefetch(pending: EntryPrefetch) -> void:
	if pending != null: pending.retired = true

static func _current_provider_generation(source: RefCounted) -> int:
	if source == null: return -1
	var value: Variant = source.get("_provider_generation")
	return int(value) if value is int else -1

func _take_entry_prefetch(game_id: String, requested_release: String) -> EntryPrefetch:
	# Transfer a matching one-shot read into this demand operation before
	# advancing ownership. Every other retained read is retired normally.
	var prefetch := _entry_prefetch
	if prefetch == null or not prefetch.accepted or prefetch.is_cancelled() \
			or prefetch.provider_generation != _current_provider_generation(_provider) \
			or prefetch.game_id != game_id or prefetch.release_id != requested_release:
		return null
	_entry_prefetch = null
	return prefetch

func _resolve_entry(game_id: String, release_id: String, pending: EntryPrefetch, generation: int, deadline_msec: int = 0) -> SdkWorldEntryResult:
	if pending != null:
		while pending.result == null and not pending.is_cancelled():
			if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
				_retire_entry_prefetch(pending)
				return SdkWorldEntryResult.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
			await (Engine.get_main_loop() as SceneTree).process_frame
		var result := pending.result
		var current := not pending.is_cancelled()
		var same_provider_generation := pending.provider_generation == _current_provider_generation(_provider)
		_retire_entry_prefetch(pending)
		if generation != _generation: return SdkWorldEntryResult.failure("WORLD_REQUEST_CANCELLED", "World target resolution was cancelled", 409)
		if not current: return SdkWorldEntryResult.failure("WORLD_REQUEST_CANCELLED", "Initial World profile owner changed", 409)
		if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
			return SdkWorldEntryResult.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
		if result != null and result.ok and same_provider_generation: return result.copy()
	if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
		return SdkWorldEntryResult.failure("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)
	if _provider != null and _provider.has_method("_resolve_world_entry_guarded"):
		var cancelled := func() -> bool: return generation != _generation
		var fallback: SdkWorldEntryResult = await _provider._resolve_world_entry_guarded(game_id, release_id, deadline_msec, cancelled)
		if generation != _generation:
			return SdkWorldEntryResult.failure("WORLD_REQUEST_CANCELLED", "World target resolution was cancelled", 409)
		return fallback
	return await _provider.resolve_world_entry(game_id, release_id)

func _complete_entry_upgrade(target: WorldEntryTarget, generation: int, deadline_msec: int = 0, scope_current: Callable = Callable()) -> SdkWorldEntryResult:
	if _provider != null and _provider.has_method("_complete_world_entry_upgrade"):
		# Formal entry submits save upgrade once without repeating the read-only
		# profile GET; failures never fall back to resolve_world_entry.
		var cancelled := func() -> bool:
			return generation != _generation or (scope_current.is_valid() and not scope_current.call())
		var upgraded: SdkWorldEntryResult = await _provider._complete_world_entry_upgrade(target, deadline_msec, cancelled)
		if generation != _generation:
			return SdkWorldEntryResult.failure("WORLD_REQUEST_CANCELLED", "World target resolution was cancelled", 409)
		if scope_current.is_valid() and not scope_current.call():
			return SdkWorldEntryResult.failure("WORLD_REQUEST_CANCELLED", "Initial World profile owner changed", 409)
		return upgraded
	return await _provider.resolve_world_entry(target.game_id, target.release_id)

func context_generation() -> int:
	return _generation

func enter(world_shard_id: String, options: Dictionary = {}) -> SdkWorldResult:
	if _provider == null or world_shard_id.strip_edges().is_empty():
		return _error("WORLD_ARGUMENT_INVALID", "world_shard_id is required", 400)
	cancel_pending()
	var generation := _generation
	var payload := options.duplicate(true)
	payload["world_shard_id"] = world_shard_id
	var target: WorldEntryTarget
	if payload.has("game_id") or payload.has("release_id"):
		if not payload.get("game_id") is String or str(payload.game_id).strip_edges().is_empty() or not payload.get("release_id") is String or str(payload.release_id).strip_edges().is_empty():
			return _error("WORLD_ARGUMENT_INVALID", "Explicit World entry requires game_id and release_id", 400)
		target = WorldEntryTarget.new(payload.game_id, payload.release_id, world_shard_id)
		var epoch: Variant = payload.get("expected_runtime_epoch", 0)
		var wake: Variant = payload.get("wake_if_dormant", false)
		if not epoch is int or epoch < 0 or epoch > 9007199254740991 or (payload.has("expected_runtime_epoch") and epoch == 0) or not wake is bool or (wake and epoch == 0):
			return _error("WORLD_ARGUMENT_INVALID", "Explicit World selection has invalid epoch or wake intent", 400)
		target.expected_runtime_epoch = epoch
		target.wake_if_dormant = wake
	return await _enter(payload, generation, target)

## Enter the game's persistent default World for the requested release.
## Resolution is a provider contract; membership and cancellation stay here.
func enter_game(game_id: String, options: Dictionary = {}) -> SdkWorldResult:
	# A host that asks for placement (desktop "auto place") enters through the
	# placement pool instead of selecting a shard. Map routing is orthogonal:
	# the platform resolves the map group from MapLocations.
	var placement_policy := str(options.get("shard_policy", options.get("placement", "")))
	if not placement_policy.is_empty():
		var placement := options.duplicate(true)
		placement["shard_policy"] = placement_policy
		return await enter_placement(game_id, placement)
	if _provider == null or not _provider.has_method("resolve_world_entry"):
		return _error("ONLINE_PROVIDER_UNSUPPORTED", "Provider does not support default World entry", 501)
	if game_id.strip_edges().is_empty() or not options.get("release_id", "") is String or not options.get("world_shard_id", "") is String:
		return _error("WORLD_ARGUMENT_INVALID", "A game ID and string target options are required", 400)
	var epoch: Variant = options.get("expected_runtime_epoch", 0)
	var wake: Variant = options.get("wake_if_dormant", false)
	if not wake is bool or (wake and (not epoch is int or epoch <= 0)):
		return _error("WORLD_ARGUMENT_INVALID", "Wake requires an explicitly selected runtime epoch", 400)
	if not epoch is int or epoch < 0 or (options.has("expected_runtime_epoch") and (epoch == 0 or str(options.get("world_shard_id", "")).strip_edges().is_empty())):
		return _error("WORLD_ARGUMENT_INVALID", "Selected servers require a shard and positive runtime epoch", 400)
	var requested_release: String = options.get("release_id", "")
	if epoch > 0 and requested_release.strip_edges().is_empty():
		return _error("WORLD_ARGUMENT_INVALID", "Selected servers require an explicit release", 400)
	var explicit_shard: String = options.get("world_shard_id", "").strip_edges()
	var prefetch := _take_entry_prefetch(game_id, requested_release)
	var scope_current := prefetch.current if prefetch != null else Callable()
	cancel_pending()
	_last_enter_generation = -1
	var generation := _generation
	if prefetch != null: prefetch.generation = generation
	var resolved: SdkWorldEntryResult = await _resolve_entry(game_id, requested_release, prefetch, generation)
	if generation != _generation:
		return _cancelled_world()
	if not resolved.ok:
		var emit_generation := _generation
		world_error.emit(resolved.copy())
		_last_enter_generation = emit_generation
		return SdkWorldResult.new(null, resolved.status_code, resolved.error)
	var target: WorldEntryTarget = resolved.data.copy() if resolved.data != null else null
	if target == null or target.game_id != game_id or target.world_shard_id.strip_edges().is_empty() or target.release_id.is_empty():
		return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the game", 502)
	if not requested_release.is_empty() and target.release_id != requested_release:
		return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the requested release", 502)
	if options.get("map_routing", false) and not target.map_routing:
		return _error("WORLD_MAP_ROUTING_UNSUPPORTED", "Selected World requires map routing", 422)
	if target._player_upgrade_required:
		resolved = await _complete_entry_upgrade(target, generation, 0, scope_current)
		if generation != _generation:
			return _cancelled_world()
		if not resolved.ok:
			var emit_generation := _generation
			world_error.emit(resolved.copy())
			_last_enter_generation = emit_generation
			return SdkWorldResult.new(null, resolved.status_code, resolved.error)
		target = resolved.data.copy() if resolved.data != null else null
		if target == null or target.game_id != game_id or target.world_shard_id.strip_edges().is_empty() or target.release_id.is_empty():
			return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the game", 502)
		if not requested_release.is_empty() and target.release_id != requested_release:
			return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the requested release", 502)
	if not explicit_shard.is_empty() and explicit_shard in target.upgrade_source_worlds and explicit_shard != target.world_shard_id:
		epoch = 0
		wake = false
	elif not explicit_shard.is_empty():
		target.world_shard_id = explicit_shard
	target.expected_runtime_epoch = epoch
	target.wake_if_dormant = wake
	var payload := {"game_id": target.game_id, "release_id": target.release_id, "world_shard_id": target.world_shard_id}
	if epoch > 0: payload["expected_runtime_epoch"] = epoch
	if wake: payload["wake_if_dormant"] = true
	return await _enter(payload, generation, target)

## Enters a logical World through platform placement. [param options] accepts
## [code]shard_policy[/code] ([code]idle[/code] or [code]fixed[/code]),
## [code]world_id[/code] and [code]world_shard_id[/code] (fixed only),
## [code]client_request_id[/code], [code]release_id[/code] and
## [code]timeout_msec[/code]. A PENDING receipt is polled with the same request
## id until the platform returns a snapshot; the returned snapshot carries the
## bound membership. Map-routed Worlds support idle placement only: the platform
## resolves the player's map group before it reserves a seat.
func enter_placement(game_id: String, options: Dictionary = {}) -> SdkWorldResult:
	if _provider == null or not _provider.has_method("send_world_command") or not _provider.has_method("resolve_world_entry"):
		return _error("ONLINE_PROVIDER_UNSUPPORTED", "Provider does not support World placement", 501)
	if not _provider_supports_response_key(_provider):
		return _error("ONLINE_PROVIDER_UNSUPPORTED", "Provider does not support placement response shapes", 501)
	if game_id.strip_edges().is_empty():
		return _error("WORLD_ARGUMENT_INVALID", "A game ID is required", 400)
	var policy := str(options.get("shard_policy", "idle"))
	if policy not in ["idle", "fixed"]:
		return _error("WORLD_ARGUMENT_INVALID", "shard_policy must be idle or fixed", 400)
	var requested_release := str(options.get("release_id", ""))
	var explicit_world := str(options.get("world_id", "")).strip_edges()
	var explicit_shard := str(options.get("world_shard_id", "")).strip_edges()
	if policy == "fixed" and explicit_shard.is_empty():
		return _error("WORLD_ARGUMENT_INVALID", "A fixed placement requires world_shard_id", 400)
	var request_id := str(options.get("client_request_id", ""))
	if request_id.is_empty():
		request_id = "enter-%d-%s" % [Time.get_ticks_usec(), str(randi()).sha256_text().substr(0, 16)]
	if not _valid_request_id(request_id):
		return _error("WORLD_ARGUMENT_INVALID", "client_request_id is invalid", 400)
	var deadline_msec := Time.get_ticks_msec() + maxi(int(options.get("timeout_msec", 300000)), 1000)
	var prefetch := _take_entry_prefetch(game_id, requested_release)
	var scope_current := prefetch.current if prefetch != null else Callable()
	cancel_pending()
	_last_enter_generation = -1
	var generation := _generation
	if prefetch != null: prefetch.generation = generation
	var resolved: SdkWorldEntryResult = await _resolve_entry(game_id, requested_release, prefetch, generation, deadline_msec)
	if generation != _generation:
		return _cancelled_world()
	if Time.get_ticks_msec() >= deadline_msec:
		return _placement_timeout()
	if not resolved.ok:
		var emit_generation := _generation
		world_error.emit(resolved.copy())
		_last_enter_generation = emit_generation
		return SdkWorldResult.new(null, resolved.status_code, resolved.error)
	var target: WorldEntryTarget = resolved.data.copy() if resolved.data != null else null
	if target == null or target.game_id != game_id or target.release_id.is_empty():
		return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the game", 502)
	if not requested_release.is_empty() and target.release_id != requested_release:
		return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the requested release", 502)
	if target.map_routing and policy == "fixed":
		return _error("WORLD_PLACEMENT_MAP_ROUTING_UNSUPPORTED", "Fixed placement does not support map-routed Worlds", 422)
	if target._player_upgrade_required:
		resolved = await _complete_entry_upgrade(target, generation, deadline_msec, scope_current)
		if generation != _generation:
			return _cancelled_world()
		if Time.get_ticks_msec() >= deadline_msec:
			return _placement_timeout()
		if not resolved.ok:
			var emit_generation := _generation
			world_error.emit(resolved.copy())
			_last_enter_generation = emit_generation
			return SdkWorldResult.new(null, resolved.status_code, resolved.error)
		target = resolved.data.copy() if resolved.data != null else null
		if target == null or target.game_id != game_id or target.world_shard_id.strip_edges().is_empty() or target.release_id.is_empty():
			return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the game", 502)
		if not requested_release.is_empty() and target.release_id != requested_release:
			return _error("WORLD_RESPONSE_INVALID", "Resolved World target does not match the requested release", 502)
		if target.map_routing and policy == "fixed":
			return _error("WORLD_PLACEMENT_MAP_ROUTING_UNSUPPORTED", "Fixed placement does not support map-routed Worlds", 422)
	var payload := {
		"game_id": target.game_id, "release_id": target.release_id,
		"shard_policy": policy, "client_request_id": request_id,
	}
	if policy == "fixed":
		# Preserve the fixed contract: callers may name the logical World, while
		# the shard remains mandatory. Idle sends neither target to the server.
		payload["world_id"] = explicit_world if not explicit_world.is_empty() else target.game_id
		payload["world_shard_id"] = explicit_shard
	while Time.get_ticks_msec() < deadline_msec:
		var result: SdkDataResult = await _provider.send_world_command("world_enter", payload, "")
		if generation != _generation:
			return _cancelled_world()
		if Time.get_ticks_msec() >= deadline_msec:
			return _placement_timeout()
		if not result.ok:
			var emit_generation := _generation
			world_error.emit(result.copy())
			_last_enter_generation = emit_generation
			return SdkWorldResult.new(null, result.status_code, result.error)
		var data: Variant = result.data
		if not data is Dictionary:
			return _error("WORLD_RESPONSE_INVALID", "World response is not a dictionary", 502)
		if data.has("world_snapshot"):
			# Idle placement delegates shard selection to MPS. Fixed placement
			# must match the requested shard before any observer can see it.
			var snapshot := WorldSnapshot.from_wire(data.world_snapshot)
			if snapshot == null or snapshot.game_id != target.game_id or snapshot.release_id != target.release_id \
					or (policy == "fixed" and snapshot.world_shard_id != explicit_shard):
				return _error("WORLD_RESPONSE_INVALID", "Placed World does not match the resolved target", 502)
			if Time.get_ticks_msec() >= deadline_msec:
				return _placement_timeout()
			return _publish_snapshot(snapshot, result.status_code)
		if not data.has("world_placement"):
			return _error("WORLD_RESPONSE_INVALID", "World response has no snapshot or placement receipt", 502)
		var receipt := WorldPlacementReceipt.from_wire(data.world_placement)
		if receipt == null or receipt.client_request_id != request_id \
					or (not receipt.shard_policy.is_empty() and receipt.shard_policy != policy) \
					or (policy == "fixed" and not receipt.world_shard_id.is_empty() and receipt.world_shard_id != explicit_shard):
			return _error("WORLD_RESPONSE_INVALID", "Placement receipt does not match the request", 502)
		var terminal := receipt.terminal()
		var state := receipt.state
		var code := receipt.error_code if not receipt.error_code.is_empty() else "WORLD_PLACEMENT_FAILED"
		var wait_msec := maxi(receipt.retry_after_ms, 100)
		placement_changed.emit(receipt)
		if generation != _generation:
			return _cancelled_world()
		if terminal:
			return _error(code, "Placement ended in %s" % state, 409)
		if Time.get_ticks_msec() + wait_msec >= deadline_msec:
			return _placement_timeout()
		await _wait_msec(wait_msec)
		if generation != _generation:
			return _cancelled_world()
	return _placement_timeout()

func _placement_timeout() -> SdkWorldResult:
	return _error("WORLD_PLACEMENT_TIMEOUT", "Placement did not bind before the deadline", 504)

## Request ids are bounded and restricted so a retry can never smuggle a wire
## separator; the platform applies the same rule.
func _valid_request_id(value: String) -> bool:
	if value.is_empty() or value.length() > 96 or value != value.strip_edges():
		return false
	for i in value.length():
		var code := value.unicode_at(i)
		var ok := (code >= 0x30 and code <= 0x39) or (code >= 0x41 and code <= 0x5a) or (code >= 0x61 and code <= 0x7a)
		ok = ok or code == 0x2d or code == 0x5f or code == 0x2e or code == 0x3a
		if not ok:
			return false
	return true

func _wait_msec(msec: int) -> void:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		await (loop as SceneTree).create_timer(float(msec) / 1000.0, true, false, true).timeout
	else:
		OS.delay_msec(msec)

func _enter(payload: Dictionary, generation: int, target: WorldEntryTarget = null) -> SdkWorldResult:
	var command := "world_join" if payload.has("expected_runtime_epoch") else "world_enter"
	if target != null and target.map_routing:
		command = "world_resume"
		payload.erase("expected_runtime_epoch")
		payload.erase("wake_if_dormant")
	var result: SdkDataResult = await _provider.send_world_command(command, payload)
	if generation != _generation:
		return _cancelled_world()
	# Refreshes started against the previous snapshot during enter are obsolete.
	cancel_pending()
	return _accept(result, target)

func refresh_snapshot() -> SdkWorldResult:
	if _provider == null or _snapshot == null:
		return _error("WORLD_NOT_ENTERED", "Enter a WorldShard before refreshing", 409)
	var generation := _generation
	return _accept_current(await _provider.send_world_command("world_refresh", {
		"world_shard_id": _snapshot.world_shard_id,
	}), generation)

## Internal recovery read; ordinary World commands remain paused until lifecycle
## accepts a snapshot for the frozen World, release and runtime epoch.
## Returns [code]WORLD_NOT_ENTERED[/code] without a confirmed World, or
## [code]WORLD_CONTROL_SCOPE_MISMATCH[/code] when the runtime or admitted Visit changed.
func _restore_control_snapshot(current: Callable = Callable(), user_id := "", client_id := "", deadline_msec: int = 0) -> SdkWorldResult:
	if _provider == null or _snapshot == null:
		return _error("WORLD_NOT_ENTERED", "Enter a WorldShard before restoring control", 409)
	var generation := _generation
	var frozen := _snapshot.copy()
	var guarded := current.is_valid()
	var target := WorldEntryTarget.new(_snapshot.game_id, _snapshot.release_id, _snapshot.world_shard_id)
	target.expected_runtime_epoch = _snapshot.runtime_epoch
	var result: SdkDataResult
	if _provider.has_method("_restore_world_control_before"):
		result = await _provider._restore_world_control_before(target.world_shard_id, deadline_msec)
	elif _provider.has_method("_restore_world_control"):
		result = await _provider._restore_world_control(target.world_shard_id)
	else:
		result = await _provider.send_world_command("world_refresh", {"world_shard_id":target.world_shard_id})
	if generation != _generation: return _cancelled_world()
	if guarded and (not current.is_valid() or not current.call()):
		# A timed-out read cannot install state. Only its retry floor can
		# reach a still-current recovery owner before that owner's timer.
		var cancelled := _cancelled_world()
		cancelled.error._http_retry_after_ms = RetryAfter.from_result(result)
		return cancelled
	if result.ok:
		var observed := WorldSnapshot.from_wire(result.data.get("world_snapshot"))
		if observed != null:
			var member := observed.members.get(user_id) as WorldMember
			var previous := frozen.members.get(user_id) as WorldMember
			if (frozen.runtime_ready and not observed.runtime_ready) or (not frozen.runtime_id.is_empty() and observed.runtime_id != frozen.runtime_id) or (not frozen.world_instance_id.is_empty() and observed.world_instance_id != frozen.world_instance_id) or (not user_id.is_empty() and (member == null or member.user_id != user_id or member.client_instance_id != client_id or member.reenter or (previous != null and not previous.visit_id.is_empty() and member.visit_id != previous.visit_id))):
				return _error("WORLD_CONTROL_SCOPE_MISMATCH", "The original World runtime or admitted membership is no longer current", 409)
	return _accept(result, target)

## Lifecycle-only adoption of membership already reserved by a transfer. This
## performs an observation, never an ordinary enter or implicit second create.
## [code]WORLD_TRANSFER_TARGET_INVALID[/code] rejects a missing or mismatched frozen binding.
func observe_transfer_target(world_id: String, release_id: String, epoch: int, runtime_id := "", current: Callable = Callable(), deadline_msec: int = 0) -> SdkWorldResult:
	if _provider == null or _snapshot == null or world_id.is_empty() or epoch <= 0 or _snapshot.release_id != release_id:
		return _error("WORLD_TRANSFER_TARGET_INVALID", "A frozen current release and target binding are required", 409)
	cancel_pending()
	var generation := _generation
	var target := WorldEntryTarget.new(_snapshot.game_id, release_id, world_id)
	target.expected_runtime_epoch = epoch
	var result: SdkDataResult
	if current.is_valid() and _provider.has_method("_restore_world_control_before"):
		if not current.call(): return _cancelled_world()
		# Transfer-owned read only: ordinary mutations remain fenced until arrival.
		result = await _provider._restore_world_control_before(world_id, deadline_msec)
	else:
		result = await _provider.send_world_command("world_refresh", {"world_shard_id": world_id})
	if generation != _generation or (current.is_valid() and not current.call()): return _cancelled_world()
	if result.ok and not runtime_id.is_empty():
		var observed := WorldSnapshot.from_wire(result.data.get("world_snapshot"))
		if observed == null or observed.runtime_id != runtime_id or observed.release_id != release_id:
			return _error("WORLD_TRANSFER_TARGET_INVALID", "World observation does not match the frozen transfer binding", 409)
	return _accept(result, target)

func _adopt_transfer_world(world: Dictionary, world_id: String, release_id: String, epoch: int) -> SdkWorldResult:
	if _provider == null or _snapshot == null or world_id.is_empty() or epoch <= 0:
		return _error("WORLD_TRANSFER_TARGET_INVALID", "A current World and frozen target binding are required", 409)
	var target := WorldEntryTarget.new(_snapshot.game_id, release_id, world_id)
	target.expected_runtime_epoch = epoch
	cancel_pending()
	return _accept(Result.success({"world_snapshot": world}), target)

func leave() -> SdkDataResult:
	return await _leave_guarded(Callable())

# The service owns request generations. A retired entry also owns the account,
# session and confirmed snapshot to which a late acknowledgement may apply.
func _leave_guarded(current: Callable) -> SdkDataResult:
	var guarded := not current.is_null()
	cancel_pending()
	var generation := _generation
	var world_id: String = _snapshot.world_shard_id if _snapshot != null else ""
	if _provider == null or _snapshot == null:
		_snapshot = null
		left.emit(world_id)
		if generation == _generation: snapshot_changed.emit(null)
		return Result.success({"status": "skipped", "reason": "not_entered"})
	var result: SdkDataResult = await _provider.send_world_command("world_leave", {
		"world_shard_id": world_id,
	})
	if generation != _generation or (guarded and (not current.is_valid() or not current.call())):
		return _cancelled()
	# Also invalidate refreshes started while leave was awaiting its response.
	cancel_pending()
	generation = _generation
	var unsent: bool = not result.ok and result.error != null and (
		(result.error.code == "LOBBY_CONTROL_RECOVERING" and result.error.details.get("outcome") == "NOT_SENT")
		or result.error.code == "CONTROL_RECOVERING"
		or (result.error.code == "WORLD_LEAVE_UNCONFIRMED" and result.error.details.get("local_left") == true))
	if unsent:
		# A known unsent leave ends local play. It does not acknowledge server
		# membership departure and is never queued for replay after recovery.
		result = Result.failure("WORLD_LEAVE_UNCONFIRMED", "Left the local World; server departure is not confirmed", 409,
			{"local_left": true, "departure_confirmed": false, "outcome": "NOT_SENT", "cause": result.error.code})
	if result.ok or unsent:
		_snapshot = null
		left.emit(world_id)
		if generation == _generation: snapshot_changed.emit(null)
	if not result.ok and generation == _generation:
		world_error.emit(result.copy())
	return result

func _cancelled() -> SdkDataResult:
	return Result.failure("WORLD_REQUEST_CANCELLED", "World context changed while the request was pending", 409)

func _cancelled_world() -> SdkWorldResult:
	return SdkWorldResult.failure("WORLD_REQUEST_CANCELLED", "World context changed while the request was pending", 409)

func _accept_current(result: SdkDataResult, generation: int) -> SdkWorldResult:
	if generation != _generation:
		return SdkWorldResult.failure("WORLD_REQUEST_CANCELLED", "World context changed while the request was pending", 409)
	var target := WorldEntryTarget.new(_snapshot.game_id, _snapshot.release_id, _snapshot.world_shard_id) if _snapshot != null else null
	return _accept(result, target)

func _accept_world_control_entry(result: SdkDataResult, game_id: String, release_id: String) -> SdkWorldResult:
	var snapshot := WorldSnapshot.from_wire(result.data.get("world_snapshot"))
	if snapshot == null or snapshot.world_shard_id.is_empty() or snapshot.runtime_epoch <= 0 or not snapshot.runtime_ready:
		return _error("WORLD_RESPONSE_INVALID", "World entry did not return a ready World", 502)
	cancel_pending()
	return _accept(result, WorldEntryTarget.new(game_id, release_id, snapshot.world_shard_id))

func _accept(result: SdkDataResult, target: WorldEntryTarget = null) -> SdkWorldResult:
	if not result.ok:
		var emit_generation := _generation
		world_error.emit(result.copy())
		_last_enter_generation = emit_generation
		return SdkWorldResult.new(null, result.status_code, result.error)
	var data: Variant = result.data
	if not data is Dictionary or not (data as Dictionary).has("world_snapshot"):
		return _error("WORLD_RESPONSE_INVALID", "World response is missing world_snapshot", 502)
	var snapshot := WorldSnapshot.from_wire(data.world_snapshot)
	if snapshot == null:
		return _error("WORLD_RESPONSE_INVALID", "World response has an invalid world_snapshot", 502)
	var epoch_matches := target == null or target.map_routing or target.expected_runtime_epoch == 0 or snapshot.runtime_epoch == target.expected_runtime_epoch or (target.wake_if_dormant and snapshot.runtime_epoch == target.expected_runtime_epoch + 1)
	var identity_matches := target == null or (snapshot.world_instance_id == target.world_shard_id if target.map_routing else snapshot.world_shard_id == target.world_shard_id)
	if target != null and (not identity_matches or snapshot.game_id != target.game_id or not epoch_matches):
		return _error("WORLD_RESPONSE_INVALID", "World snapshot does not match the resolved target", 502)
	# The platform protocol and release diagnostics do not prove game RPC ABI.
	# Reject before publishing membership or preparing a gameplay connection,
	# including while a newer SDK is talking to an older backend.
	if target != null and not snapshot.accepts_client(target.release_id):
		var mismatch := SdkWorldResult.failure("WORLD_CLIENT_RELEASE_MISMATCH", "The client and World versions differ. Refresh after the World has been updated.", 409, {"action":"refresh_after_world_update", "client_release_id":target.release_id, "runtime_release_id":snapshot.release_id})
		world_error.emit(mismatch.copy())
		return mismatch
	return _publish_snapshot(snapshot, result.status_code)

func _publish_snapshot(snapshot: WorldSnapshot, status_code: int) -> SdkWorldResult:
	var generation := _generation
	_snapshot = snapshot
	snapshot_changed.emit(snapshot.copy())
	# Signal observers can leave, replace the provider or start another entry.
	if generation != _generation:
		return _cancelled_world()
	return SdkWorldResult.new(snapshot, status_code)

func _error(code: String, message: String, status: int) -> SdkWorldResult:
	var result := SdkWorldResult.failure(code, message, status)
	world_error.emit(result.copy())
	return result

static func _provider_supports_response_key(source: Object) -> bool:
	if not is_instance_valid(source): return false
	# A runtime adapter's own arity does not imply its retained provider supports
	# this opt-in. Ask that owner before any lookup or generation change.
	if source.has_method("_supports_world_response_key"):
		return source.call("_supports_world_response_key") == true
	for method: Dictionary in source.get_method_list():
		if method.name == "send_world_command":
			return method.args.size() >= 3 or (int(method.flags) & METHOD_FLAG_VARARG) != 0
	return false

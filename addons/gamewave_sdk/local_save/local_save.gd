## Client-side persistence bridge. Reports the state of the scoped local save backend and confirms staged FileAccess writes. Without a supported Runtime Host it reports [code]UNSUPPORTED[/code]. The host binds this capability to the current game, player and storage backend.
class_name GameLocalSave
extends RefCounted

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Snapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")
const _TIMEOUT_USEC := 30_000_000

static var _save_state := Snapshot.new("save.state")

## Backend state returned by [method status].
class Status extends RefCounted:
	## Current backend availability, or [code]UNSUPPORTED[/code] when no supported host exists.
	var state := "UNSUPPORTED"
	## Storage backend reported by the selected host.
	var backend := "UNKNOWN"
	## Whether this host currently owns save writes for the scoped storage.
	var writer := false
	## Whether the host is retiring and pending waits must stop.
	var retiring := false
	## Backend failure code, or an empty string when no error is reported.
	var error := ""

## Outcome of [method flush].
class FlushResult extends RefCounted:
	## Completion status; unconfirmed persistence remains [code]UNKNOWN[/code].
	var state := "UNSUPPORTED"
	## Submission or completion error reported by the selected save path.
	var error := ""
	## True only when this operation returned a confirmed [code]PERSISTED[/code] receipt.
	var persisted: bool:
		get: return state == "PERSISTED"
	var _submit_usec := 0
	var _wait_usec := 0

static func _has_app_context() -> bool:
	return Launch.view() != null

static func _legacy_call(operation: String, payload: Dictionary) -> Dictionary:
	if not OS.has_feature("web"):
		return {"status": "UNSUPPORTED", "error": "FIXED_SAVE_ADAPTER_UNAVAILABLE"}
	return _WebHost.call_json(operation, payload)

## Queries the save backend and returns its [GameLocalSave.Status].
func status() -> Status:
	var result := Status.new()
	if not _has_app_context():
		_save_state.close()
		var legacy := _legacy_call("save.status", {})
		result.state = str(legacy.get("status", "UNKNOWN"))
		result.backend = str(legacy.get("backend", "UNKNOWN"))
		result.writer = bool(legacy.get("writer", false))
		result.retiring = bool(legacy.get("retiring", false))
		result.error = str(legacy.get("error", ""))
		return result
	var host := Launch.host()
	if not is_instance_valid(host) or not host.has_method("flush_save"):
		_save_state.close()
		result.error = "FIXED_SAVE_ADAPTER_UNAVAILABLE"
		return result
	var value := _save_state.current()
	result.state = str(value.get("status", "UNKNOWN"))
	result.backend = str(value.get("backend", "UNKNOWN"))
	result.writer = value.get("writer") == true
	result.retiring = value.get("retiring") == true
	result.error = str(value.get("error", ""))
	return result

## Asks the backend to persist staged writes and waits up to 30 seconds. Awaitable. The result state is [code]PERSISTED[/code], [code]FAILED[/code] or [code]UNAVAILABLE[/code] as reported by the backend, [code]UNSUPPORTED[/code] when no bridge exists, or [code]UNKNOWN[/code] if completion could not be confirmed.
func flush() -> FlushResult:
	# Select before dispatch. An advertised ABI's failure cannot replay a write.
	if not _has_app_context():
		return await _legacy_flush()
	var result := FlushResult.new()
	if Launch.is_unsupported_host():
		result.error = Launch.unsupported_host_code()
		return result
	var host: Variant = Launch.host()
	if not is_instance_valid(host) or not host.has_method("flush_save"):
		result.error = "FIXED_SAVE_ADAPTER_UNAVAILABLE"
		return result
	var generation: Variant = Launch.context().get("generation")
	var submitted_at := Time.get_ticks_usec()
	var task: Variant = host.call("flush_save")
	var accepted_at := Time.get_ticks_usec()
	result._submit_usec = accepted_at - submitted_at
	if not is_instance_valid(task) or not task.has_method("is_completed") \
			or not task.has_method("get_result") or not task.has_method("cancel"):
		result.state = "UNAVAILABLE"
		result.error = "SAVE_TASK_UNAVAILABLE"
		return result
	result.state = "UNKNOWN"
	result.error = "SAVE_RESULT_UNCONFIRMED"
	var tree := Engine.get_main_loop() as SceneTree
	var deadline := accepted_at + _TIMEOUT_USEC
	while is_instance_valid(task) and Launch.matches(host, generation) and Time.get_ticks_usec() < deadline:
		if task.call("is_completed"):
			var receipt: Variant = task.call("get_result")
			if Launch.matches(host, generation) and receipt is Dictionary \
					and receipt.get("status") in ["PERSISTED", "FAILED", "UNAVAILABLE", "UNKNOWN"]:
				result.state = receipt.status
				result.error = str(receipt.get("error", "" if receipt.status != "UNKNOWN" else "SAVE_RESULT_UNCONFIRMED"))
			break
		if tree == null or status().retiring:
			break
		await tree.process_frame
	if is_instance_valid(task) and (not Launch.matches(host, generation) or not task.call("is_completed")):
		task.call("cancel")
	result._wait_usec = Time.get_ticks_usec() - accepted_at
	return result

func _legacy_flush() -> FlushResult:
	var result := FlushResult.new()
	var submitted_at := Time.get_ticks_usec()
	var accepted := _legacy_call("save.flush", {})
	var accepted_at := Time.get_ticks_usec()
	result._submit_usec = accepted_at - submitted_at
	if accepted.get("status") != "ACCEPTED":
		result.state = str(accepted.get("status", "UNKNOWN"))
		result.error = str(accepted.get("error", ""))
		return result
	result.state = "UNKNOWN"
	result.error = "SAVE_RESULT_UNCONFIRMED"
	var deadline := accepted_at + _TIMEOUT_USEC
	while Time.get_ticks_usec() < deadline:
		var value := _legacy_call("operation.poll", {"handle": str(accepted.get("handle", ""))})
		if value.get("status") == "COMPLETED":
			var terminal: Variant = value.get("result")
			if terminal is Dictionary and terminal.get("status") in ["PERSISTED", "FAILED", "UNAVAILABLE"]:
				result.state = str(terminal.status)
				result.error = str(terminal.get("error", ""))
			break
		if value.get("status") != "PENDING" or status().retiring:
			break
		await Engine.get_main_loop().process_frame
	result._wait_usec = Time.get_ticks_usec() - accepted_at
	return result

extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
var provider: Variant
var _pending: Array = []
var _generation := 0

func configure(value: Variant) -> void:
	if provider != value:
		cancel()
	provider = value

func cancel() -> void:
	_generation += 1
	var pending := _pending.duplicate()
	_pending.clear()
	for operation in pending:
		operation.complete(Result.failure("CONNECTION_CANCELLED", "Service request was cancelled", 409))

func invoke(method: String, args: Array = []) -> SdkDataResult:
	return await _invoke(provider, method, args, true)

# The caller owns this binding and must cancel before retiring its operations.
# Pending work retains its source, never a second configured-provider copy.
func invoke_from(source: Variant, method: String, args: Array = []) -> SdkDataResult:
	return await _invoke(source, method, args, false)

func _invoke(source: Variant, method: String, args: Array, require_configured_source: bool) -> SdkDataResult:
	if not is_instance_valid(source):
		return Result.failure("ONLINE_PROVIDER_NOT_CONFIGURED", "Online service is not configured")
	if not source.has_method(method):
		return Result.failure("ONLINE_PROVIDER_UNSUPPORTED", "Online service does not support %s" % method)
	var operation := Pending.new()
	_pending.append(operation)
	_run(source, method, args, _generation, operation, require_configured_source)
	if operation.result == null:
		await operation.finished
	return operation.result

func _run(source: Variant, method: String, args: Array, generation: int, operation: RefCounted, require_configured_source: bool) -> void:
	var value: Variant = await source.callv(method, args)
	_pending.erase(operation)
	if generation == _generation and (not require_configured_source or source == provider):
		operation.complete(Result.normalize(value))

func wait_pending() -> bool:
	var generation := _generation
	var pending := _pending.duplicate()
	for operation in pending:
		if operation.result == null:
			await operation.finished
	return generation == _generation

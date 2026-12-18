extends Node
## Reads a local developer's CLI credential for one configured platform URL.
## Configuration without a CLI path returns DEVELOPER_CREDENTIAL_CONFIGURATION_MISSING.

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
var _cli := ""
var _origin := ""
var _token := ""
var _expires := 0.0
var _worker: Thread
var _worker_result: SdkDataResult
var _generation := 0
signal credential_finished


func configure(origin: String, cli_path: String) -> SdkDataResult:
	reset()
	if cli_path.is_empty():
		return Result.failure("DEVELOPER_CREDENTIAL_CONFIGURATION_MISSING", "Configure platform_sdk/gamewave_cli_path or --gamewave-cli-path")
	if not cli_path.is_absolute_path() or not FileAccess.file_exists(cli_path):
		return Result.failure("INVALID_ARGUMENT", "Unified launch configuration must select an absolute CLI executable path")
	_cli = cli_path
	_origin = origin
	return Result.success()


func reset() -> void:
	_generation += 1
	_cli = ""
	_origin = ""
	invalidate()


func invalidate() -> void:
	_token = ""
	_expires = 0.0


func credential() -> SdkDataResult:
	var generation := _generation
	if _cli.is_empty():
		return Result.failure("UNAUTHENTICATED", "CLI credential source is unavailable")
	if _expires > Time.get_unix_time_from_system() and not _token.is_empty():
		return Result.success({"token": _token})
	if _worker != null:
		await credential_finished
		if generation != _generation:
			return Result.failure("CONNECTION_CANCELLED", "Credential configuration changed")
		return Result.success({"token": _token}) if _worker_result.ok else _worker_result.copy()
	var worker := Thread.new()
	if worker.start(_read_cli.bind(_cli, _origin)) != OK:
		return Result.failure("UNAUTHENTICATED", "Cannot start credential worker")
	_worker = worker
	while worker.is_alive():
		await get_tree().process_frame
	if _worker != worker:
		return Result.failure("CONNECTION_CANCELLED", "Credential owner left the tree")
	_worker_result = worker.wait_to_finish()
	_worker = null
	if generation != _generation:
		_worker_result = Result.failure("CONNECTION_CANCELLED", "Credential configuration changed")
	if _worker_result.ok:
		_token = _worker_result.data.access_token
		_expires = _worker_result.data.expires
	var result := Result.success({"token": _token}) if _worker_result.ok else _worker_result.copy()
	credential_finished.emit()
	return result


func _read_cli(cli: String, origin: String) -> SdkDataResult:
	var args := PackedStringArray(["auth", "credential", "--format", "json", "--server", origin])
	var process := OS.execute_with_pipe(cli, args, false)
	if process.is_empty(): return Result.failure("UNAUTHENTICATED", "Cannot start credential helper")
	var output := PackedByteArray()
	var deadline := Time.get_ticks_msec() + 10000
	while true:
		output.append_array(process.stdio.get_buffer(16385 - output.size()))
		# Drain but never forward helper diagnostics into SDK logs or stdout.
		process.stderr.get_buffer(4096)
		if output.size() > 16384 or Time.get_ticks_msec() >= deadline:
			OS.kill(process.pid)
			process.stdio.close()
			process.stderr.close()
			return Result.failure("UNAUTHENTICATED", "Credential helper deadline or output limit exceeded")
		if not OS.is_process_running(process.pid): break
		OS.delay_msec(10)
	var status := OS.get_process_exit_code(process.pid)
	output.append_array(process.stdio.get_buffer(16385 - output.size()))
	process.stdio.close()
	process.stderr.close()
	if status != 0 or output.is_empty() or output.size() > 16384: return Result.failure("UNAUTHENTICATED", "Run gamewave_cli auth login for the configured platform")
	var text := output.get_string_from_utf8()
	var parser := JSON.new()
	var parsed: Variant = parser.data if parser.parse(text) == OK else null
	if not parsed is Dictionary or parsed.get("source") != origin \
			or not parsed.get("access_token") is String or parsed.access_token.is_empty():
		return Result.failure("UNAUTHENTICATED", "CLI credential source does not match")
	if not parsed.get("expires_at") is String:
		return Result.failure("UNAUTHENTICATED", "CLI credential has no expiry")
	var expires := Time.get_unix_time_from_datetime_string(parsed.expires_at)
	if expires <= Time.get_unix_time_from_system(): return Result.failure("UNAUTHENTICATED", "CLI credential has expired")
	return Result.success({"access_token": parsed.access_token, "expires": expires})

func _exit_tree() -> void:
	reset()
	if _worker != null:
		_worker.wait_to_finish()
		_worker = null
		credential_finished.emit()

extends Node
## Internal. Resolves the account's selected look through authenticated MPS reads.
## Each runtime owns one catalog index for its own environment.

const WardrobeCatalog := preload("res://addons/gamewave_sdk/platform/contracts/profile/wardrobe_catalog.gd")
const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")
const CATALOG_TTL := 300000
const RETRY_DELAY := 3000
const RESOLVED_RETRY_DELAY := 60000
const _UNSUPPORTED_REASONS := [
	"UNSUPPORTED_APPEARANCE",
	"UNSUPPORTED_RESOURCE",
	"NOT_IMPLEMENTED",
	"ROUTE_NOT_FOUND",
]
const _UNSUPPORTED_CODES := [
	"NOT_IMPLEMENTED",
	"UNSUPPORTED_APPEARANCE",
	"UNSUPPORTED_RESOURCE",
	"ROUTE_NOT_FOUND",
]

signal _catalog_loaded

class AppearanceRead extends RefCounted:
	signal completed
	var result: UserProfileResult

var _retired := false
var _request: Callable
var _catalog: WardrobeCatalog
var _expires_at := 0
var _retry_at := 0
var _refreshing := false
var _resolved_supported := true
var _resolved_confirmed := false
var _resolved_retry_at := 0
var _requests: Dictionary[String, AppearanceRead] = {}

func _init(request: Callable) -> void:
	_request = request
	_catalog = WardrobeCatalog.new()

func retire() -> void:
	_retired = true
	if _requests.is_empty(): queue_free()

## Heimdall stores canonical positive int64 user IDs, while game-player-v1 opaque aliases resolve through MPS.
static func supports_account(account: String) -> bool:
	if PlayerIdentity._opaque_id_pattern.search(account) != null:
		return true
	if not account.is_valid_int(): return false
	var uid := account.to_int()
	return uid > 0 and str(uid) == account

func read(account: String) -> UserProfileResult:
	if not supports_account(account):
		return _failure("APPEARANCE_ACCOUNT_INVALID")
	var pending: AppearanceRead = _requests.get(account)
	if pending != null:
		await pending.completed
		return pending.result.copy()
	if _requests.size() >= 64:
		return _failure("APPEARANCE_BUSY")
	pending = AppearanceRead.new()
	_requests[account] = pending
	pending.result = await _resolve(account)
	_requests.erase(account)
	pending.completed.emit()
	if _retired and _requests.is_empty(): queue_free()
	return pending.result.copy()

func _resolve(account: String) -> UserProfileResult:
	var try_resolved := _resolved_supported or (_resolved_retry_at > 0 and Time.get_ticks_msec() >= _resolved_retry_at)
	if try_resolved:
		var resolved := await _fetch_result("resolved", account)
		if resolved != null and resolved.ok and resolved.data is Dictionary and resolved.data.has("kind"):
			_resolved_confirmed = true
			_resolved_supported = true
			_resolved_retry_at = 0
			var data: Dictionary = resolved.data
			var description := WardrobeCatalog.describe_resolved(data)
			if description == null:
				return _failure("APPEARANCE_UNSUPPORTED")
			if data.get("kind") != "default":
				description._mark_catalog_assets()
			return _profile(description, _revision(data.get("revision")))
		if _is_resolved_unsupported(resolved):
			# Legacy MPS deployments only expose "current" and "catalog".
			# Retry after a cooldown window so transient/rollout mismatches recover automatically.
			_resolved_supported = false
			_resolved_retry_at = Time.get_ticks_msec() + RESOLVED_RETRY_DELAY
		elif not _resolved_confirmed and _is_legacy_invalid_argument(resolved):
			# Older MPS rejects unknown appearance="resolved" with HTTP 400 INVALID_ARGUMENT.
			# Keep compatibility fallback scoped to this account without mutating shared state,
			# so a single account's generic parameter error never degrades other accounts.
			return await _resolve_legacy(account)
		elif resolved == null or not resolved.ok:
			return _failure("APPEARANCE_LOOKUP_FAILED")
		elif not _request.is_valid():
			# Test fixtures overriding _fetch_json("current"/"catalog") fall through to legacy path.
			_resolved_supported = false
			_resolved_retry_at = 0
		else:
			return _failure("APPEARANCE_LOOKUP_FAILED")
	return await _resolve_legacy(account)

static func _has_transport_error(err: SdkError) -> bool:
	if err == null or not err.details is Dictionary:
		return false
	if err.details.has("request_error"):
		return true
	return err.details.has("transport_result") and int(err.details.get("transport_result", HTTPRequest.RESULT_SUCCESS)) != HTTPRequest.RESULT_SUCCESS

static func _is_legacy_invalid_argument(result: SdkDataResult) -> bool:
	if result == null or result.ok or result.error == null:
		return false
	var err := result.error
	if _has_transport_error(err):
		return false
	var status := err.http_status if err.http_status > 0 else result.status_code
	return status == 400 and err.reason == "INVALID_ARGUMENT"

static func _is_resolved_unsupported(result: SdkDataResult) -> bool:
	if result == null or result.ok:
		return false
	var err := result.error
	var status := result.status_code
	if err != null:
		if _has_transport_error(err):
			return false
		if err.http_status > 0:
			status = err.http_status
		if status == 501:
			return true
		if err.reason in _UNSUPPORTED_REASONS:
			return status in [0, 400, 404, 422, 501]
		if err.code in _UNSUPPORTED_CODES:
			return true
		if status in [400, 404, 422]:
			var message := err.message.to_lower()
			if "unsupported resource" in message or "unsupported appearance" in message \
					or "route not found" in message or "not implemented" in message:
				return true
		return false
	return status == 501

func _resolve_legacy(account: String) -> UserProfileResult:
	var response := await _fetch_json("current", account)
	if not response.has("avatar"):
		return _failure("APPEARANCE_LOOKUP_FAILED")
	var avatar: Variant = response.avatar
	if avatar == null:
		return _profile(CharacterDescription.default_avatar())
	if not avatar is Dictionary or avatar.get("source") != "official" \
			or not avatar.get("catalog_version") is String or not avatar.get("selections") is Dictionary:
		return _failure("APPEARANCE_UNSUPPORTED")
	var version: String = avatar.catalog_version
	var selections: Dictionary = avatar.selections
	var needs_assets := not _catalog.contains_selections(selections)
	if version != _catalog.version or needs_assets or Time.get_ticks_msec() >= _expires_at:
		await _refresh_catalog(account)
	if version != _catalog.version:
		return _failure("APPEARANCE_CATALOG_VERSION_UNAVAILABLE")
	var description := _catalog.describe(selections)
	if description == null:
		return _failure("APPEARANCE_MATERIAL_UNAVAILABLE")
	description._mark_catalog_assets()
	return _profile(description, _revision(avatar.get("revision")))

static func _revision(value: Variant) -> String:
	if value is float:
		# JSON numbers are floats. Convert only exactly representable integers.
		if not is_finite(value) or value < 0 or value > 9007199254740991.0 or value != floorf(value):
			return "0"
		value = int(value)
	var revision := str(value)
	return revision if GameConfigSnapshot.valid_revision(revision) else "0"

func _refresh_catalog(account: String) -> void:
	if _refreshing:
		await _catalog_loaded
		return
	if Time.get_ticks_msec() < _retry_at:
		return
	_refreshing = true
	var catalog := await _fetch_json("catalog", account)
	if _catalog.load_catalog(catalog):
		_expires_at = Time.get_ticks_msec() + CATALOG_TTL
		_retry_at = 0
	else:
		_retry_at = Time.get_ticks_msec() + RETRY_DELAY
	_refreshing = false
	_catalog_loaded.emit()

func _fetch_json(resource: String, account: String) -> Dictionary:
	for timeout_seconds: int in [6, 8]:
		var result: SdkDataResult = await _request.call(resource, account, timeout_seconds)
		if result != null and result.ok and result.data is Dictionary:
			return result.data
		if result == null or result.error == null or not result.error.retryable:
			break
	return {}

func _fetch_result(resource: String, account: String) -> SdkDataResult:
	if not _request.is_valid():
		var data := await _fetch_json(resource, account)
		return SdkDataResult.success(data) if not data.is_empty() else SdkDataResult.failure("APPEARANCE_LOOKUP_FAILED", "Appearance lookup failed", 503)
	var last_result := SdkDataResult.failure("APPEARANCE_LOOKUP_FAILED", "Appearance lookup failed", 503)
	for timeout_seconds: int in [6, 8]:
		var result: SdkDataResult = await _request.call(resource, account, timeout_seconds)
		if result != null:
			last_result = result
		if result != null and result.ok and result.data is Dictionary:
			return result
		if result == null or result.error == null or not result.error.retryable:
			break
	return last_result

func _profile(description: CharacterDescription, revision := "0") -> UserProfileResult:
	var profile := UserProfile.new()
	profile.character = description
	profile.revision = revision
	return UserProfileResult.new(profile)

func _failure(code: String) -> UserProfileResult:
	return UserProfileResult.new(null, 503, SdkError.new(code, "The account appearance is unavailable"))

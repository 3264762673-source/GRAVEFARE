extends Node
## Internal. Resolves the account's selected look through authenticated MPS reads.
## Each runtime owns one catalog index for its own environment.

const WardrobeCatalog := preload("res://addons/gamewave_sdk/platform/contracts/profile/wardrobe_catalog.gd")
const CATALOG_TTL := 300000
const RETRY_DELAY := 3000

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
var _requests: Dictionary[String, AppearanceRead] = {}

func _init(request: Callable) -> void:
	_request = request
	_catalog = WardrobeCatalog.new()

func retire() -> void:
	_retired = true
	if _requests.is_empty(): queue_free()

## Heimdall stores canonical positive int64 user IDs. Other platform IDs are opaque.
static func supports_account(account: String) -> bool:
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
	var response := await _fetch_json("current", account)
	if not response.has("avatar"):
		return _failure("APPEARANCE_LOOKUP_FAILED")
	var avatar: Variant = response.avatar
	if avatar == null:
		return _profile(CharacterDescription.default_avatar())
	if not avatar is Dictionary or avatar.get("source") != "official" 			or not avatar.get("catalog_version") is String or not avatar.get("selections") is Dictionary:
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
		if result.ok and result.data is Dictionary:
			return result.data
		if not result.error.retryable:
			break
	return {}

func _profile(description: CharacterDescription, revision := "0") -> UserProfileResult:
	var profile := UserProfile.new()
	profile.character = description
	profile.revision = revision
	return UserProfileResult.new(profile)

func _failure(code: String) -> UserProfileResult:
	return UserProfileResult.new(null, 503, SdkError.new(code, "The account appearance is unavailable"))

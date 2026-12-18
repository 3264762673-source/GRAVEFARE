extends RefCounted

## Host-only protocol; ordinary games never coordinate takeover or ownership.
class TakeoverResult extends SdkResult:
	var status: String
	func _init(value: String = "", http_status: int = 200, issue: SdkError = null) -> void:
		status = value
		super(http_status, issue)

class OwnershipResult extends SdkResult:
	var replaced: bool
	func _init(value: bool = false, http_status: int = 200, issue: SdkError = null) -> void:
		replaced = value
		super(http_status, issue)

static func confirm(client: PlatformClient, operation: String, scope: String, owner: String, release: bool = false) -> TakeoverResult:
	var body := {"operation_id": operation, "scope": scope, "expected_owner": owner}
	if release:
		body["release"] = true
	var result := await client.request(HTTPClient.METHOD_POST, "/v1/client-takeovers", body, {"timeout_seconds": 5.0})
	if not result.ok: return TakeoverResult.new("", result.status_code, result.error.copy())
	var state: Variant = result.data.get("status")
	if not state is String or state not in ["pending", "ready", "failed"]:
		return TakeoverResult.new("", 502, SdkError.new("CLIENT_TAKEOVER_RESPONSE_INVALID", "Invalid takeover status"))
	return TakeoverResult.new(state)

static func ownership(client: PlatformClient, scope: String) -> OwnershipResult:
	var result := await client.request(HTTPClient.METHOD_GET, "/v1/client-ownership?scope=" + scope.uri_encode(), null, {"timeout_seconds": 3.0})
	if not result.ok: return OwnershipResult.new(false, result.status_code, result.error.copy())
	var replaced: Variant = result.data.get("replaced")
	if not replaced is bool:
		return OwnershipResult.new(false, 502, SdkError.new("CLIENT_OWNERSHIP_RESPONSE_INVALID", "Invalid ownership status"))
	return OwnershipResult.new(replaced)

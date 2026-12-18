extends RefCounted

const Requests := preload("res://addons/gamewave_sdk/platform/services/common/provider_requests.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
signal party_changed(party: Dictionary)
signal domain_event(type: String, properties: Dictionary)
var current_party: Dictionary = {}
var _requests := Requests.new()

func _init(provider: Variant = null) -> void:
	set_provider(provider)

func set_provider(provider: Variant) -> void:
	var old: Variant = _requests.provider
	if old == provider:
		return
	if is_instance_valid(old) and old.has_signal("party_changed") and old.party_changed.is_connected(_receive):
		old.party_changed.disconnect(_receive)
	_requests.configure(provider)
	reset()
	if is_instance_valid(provider) and provider.has_signal("party_changed"):
		provider.party_changed.connect(_receive)

func cancel_pending() -> void:
	_requests.cancel()

func reset() -> void:
	cancel_pending()
	current_party = {}
	party_changed.emit(current_party)

func create_party(open: bool = true, max_size: int = 4) -> SdkDataResult:
	return _apply(await _requests.invoke("create_party", [open, max_size]), "party_created")

func join_party(party_id: String) -> SdkDataResult:
	return _apply(await _requests.invoke("join_party", [party_id]), "party_joined")

func leave_party() -> SdkDataResult:
	if current_party.is_empty():
		return Result.success({"status": "skipped", "reason": "no_party"})
	var party_id := str(current_party.get("party_id", ""))
	var result: SdkDataResult = await _requests.invoke("leave_party", [party_id])
	if result.ok:
		reset()
		domain_event.emit("party_left", {"party_id": party_id})
	return result

func _apply(result: SdkDataResult, event: String) -> SdkDataResult:
	if result.ok:
		var data: Dictionary = result.data
		var party: Variant = data.get("party", data.get("party_snapshot", data))
		_receive(party if party is Dictionary else {})
		domain_event.emit(event, {"party_id": current_party.get("party_id", "")})
		result = result.copy()
		result.data = {"party": current_party}
	return result

func _receive(party: Dictionary) -> void:
	if party.get("party_id") == current_party.get("party_id") and int(party.get("revision", 0)) < int(current_party.get("revision", 0)):
		return
	current_party = party.duplicate(true) if not party.is_empty() else {}
	party_changed.emit(current_party)

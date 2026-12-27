extends RefCounted
## Isolated local identity fixture. Leases survive until the corresponding body retires.

var _available: Array[int] = []
var _leased: Dictionary[String, int] = {}
var _profiles: Array[Dictionary]


func _init(profiles: Array[Dictionary] = [{"display_name":"Walker"}, {"display_name":"Scout"}]) -> void:
	_profiles = profiles.duplicate(true)
	for index in _profiles.size(): _available.append(index)


func claim() -> Dictionary:
	if _available.is_empty():
		return {}
	var index: int = _available.pop_front()
	var account := str(2001 + index)
	_leased[account] = index
	return {"user_id": account, "profile": _profiles[index].duplicate(true), "local_fixture": true}


func renew(identity: Dictionary, _generation: int) -> Dictionary:
	if not _leased.has(str(identity.user_id)):
		return {}
	return {"remaining_ms": 1200000, "expires_unix": Time.get_unix_time_from_system() + 1200.0}


func release(account: String, _lease_id := "") -> bool:
	if _leased.has(account):
		_available.append(_leased[account])
		_leased.erase(account)

	return true

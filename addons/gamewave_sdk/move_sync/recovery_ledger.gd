extends RefCounted
## Internal proof of native submission for scoped baseline installation receipts.
## Contains identity/ticks only. Byte ownership, ACKs and retries belong to DeliveryWindow.

## Internal submitted scope and watermark, without cached payloads.
class Sent extends RefCounted:
	var submitted_tick := -1
	var period: int
	var view: String
	var map_epoch: int
	var visit: int

var _peers: Dictionary[int, Dictionary] = {}

func clear() -> void:
	_peers.clear()

func forget(peer: int) -> void:
	_peers.erase(peer)

func mark_submitted(peer: int, key: String, period: int, tick: int, view: String, map_epoch: int, visit: int) -> void:
	if not _peers.has(peer): _peers[peer] = {}
	var sent: Sent = _peers[peer].get(key)
	if sent == null or sent.period != period or sent.view != view or sent.map_epoch != map_epoch or sent.visit != visit:
		sent = Sent.new()
		sent.period = period; sent.view = view; sent.map_epoch = map_epoch; sent.visit = visit
		_peers[peer][key] = sent
	sent.submitted_tick = maxi(sent.submitted_tick, tick)

func was_sent(peer: int, key: String, period: int, tick: int, view: String, map_epoch: int, visit: int) -> bool:
	var sent: Sent = _peers.get(peer, {}).get(key)
	return sent != null and sent.period == period and tick <= sent.submitted_tick and sent.view == view and sent.map_epoch == map_epoch and sent.visit == visit

func installed(peer: int, key: String) -> void:
	if _peers.has(peer): _peers[peer].erase(key)

func prune(peer: int, periods: Dictionary) -> void:
	if not _peers.has(peer): return
	for key: String in _peers[peer].keys():
		if periods.get(key, -1) != _peers[peer][key].period: _peers[peer].erase(key)

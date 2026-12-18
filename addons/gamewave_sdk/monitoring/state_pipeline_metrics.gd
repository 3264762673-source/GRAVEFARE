extends RefCounted
## Internal opt-in bounded trace. Ticks correlate endpoints; monotonic times do not.
const MAX_PEERS := 64
const MAX_EVENTS := 32
const MAX_PENDING := 512
class Event extends RefCounted:
	var stage: String
	var tick: int
	var epoch: int
	var local_tick: int
	var at_ms: int
	var stream: String
	var batch: int
	var reason: String
	var queue_ms := -1
	var fingerprint := ""
	func wire() -> Dictionary:
		return {"stage":stage,"tick":tick,"map_epoch":epoch,"local_tick":local_tick,
			"at_ms":at_ms,"stream":stream,"batch":batch,"reason":reason,
			"fingerprint":fingerprint, "queue_ms":queue_ms if queue_ms>=0 else null}
class Peer extends RefCounted:
	var events: Array[Event] = []
	var counts: Dictionary[String,int] = {}
	var latest: Dictionary[String,Event] = {}
var enabled := bool(ProjectSettings.get_setting("gamewave_sdk/diagnostics/state_pipeline",false))
var _peers: Dictionary[int,Peer] = {}
var _pending: Dictionary[String,Event] = {}
var omitted := 0
func record(peer: int, stage: String, tick: int, epoch: int, local_tick: int, at_ms: int,
		stream: String = "", batch: int = -1, reason: String = "", queue_ms: int = -1, fingerprint: String = "") -> void:
	if not enabled: return
	if not _peers.has(peer):
		if _peers.size()>=MAX_PEERS: omitted+=1;return
		_peers[peer]=Peer.new()
	var event:=Event.new()
	event.stage=stage;event.tick=tick;event.epoch=epoch;event.local_tick=local_tick;event.at_ms=at_ms
	event.stream=stream;event.batch=batch;event.reason=reason;event.queue_ms=queue_ms;event.fingerprint=fingerprint
	var owner:=_peers[peer]
	if fingerprint.is_empty() and stage in ["applied", "prediction_installed", "rejected"]:
		var received: Event=owner.latest.get("received")
		if received!=null and received.tick==tick and received.epoch==epoch: event.fingerprint=received.fingerprint
	owner.events.append(event)
	if owner.events.size()>MAX_EVENTS:owner.events.pop_front()
	owner.counts[stage+":"+reason]=owner.counts.get(stage+":"+reason,0)+1
	owner.latest[stage]=event
	if stage=="staged" and batch>=0:
		if _pending.size()>=MAX_PENDING: _pending.erase(_pending.keys()[0]);omitted+=1
		_pending[_key(peer,stream,batch)]=event
func submitted(peer: int, stream: String, batch: int, local_tick: int, at_ms: int) -> void:
	if not enabled:return
	var key:=_key(peer,stream,batch)
	var event: Event=_pending.get(key)
	if event==null:return
	_pending.erase(key)
	record(peer,"submitted",event.tick,event.epoch,local_tick,at_ms,stream,batch,"",maxi(0,at_ms-event.at_ms),event.fingerprint)
func snapshot(peer: int) -> Dictionary:
	var result: Dictionary={"enabled":enabled,"omitted":omitted,"counts":{},"latest":{},"events":[]}
	var owner: Peer=_peers.get(peer)
	if owner==null:return result
	result.counts=owner.counts.duplicate()
	for stage: String in owner.latest:result.latest[stage]=owner.latest[stage].wire()
	for event: Event in owner.events:result.events.append(event.wire())
	return result
func forget(peer: int) -> void:
	_peers.erase(peer)
	for key: String in _pending.keys():
		if key.begins_with(str(peer)+":"):_pending.erase(key)
func clear() -> void:
	_peers.clear();_pending.clear();omitted=0
func _key(peer: int, stream: String, batch: int) -> String:
	return "%d:%s:%d" % [peer,stream,batch]

func fingerprint(bytes: PackedByteArray) -> String:
	if not enabled:return ""
	var context:=HashingContext.new()
	context.start(HashingContext.HASH_SHA256);context.update(bytes)
	return context.finish().hex_encode()

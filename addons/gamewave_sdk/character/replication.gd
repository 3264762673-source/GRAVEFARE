## Reliable state baseline/increments scoped to existing MoveSync generation/view.
class_name CharacterReplication
extends Node
var actor: Player3D
var channel: CharacterChannel
var _sequence := 0
var _accepted := -1
var _period := -2
var _poll := 0.0
var _pending: Array[CharacterState] = []
var _last_request: Dictionary[int, int] = {}
func _ready() -> void:
	actor = get_parent() as Player3D
	var sync:=MoveSync.instance()
	if sync!=null:channel=CharacterChannel.ensure(sync)
func _process(delta: float) -> void:
	if actor == null or not MoveSync.has_live_peer(multiplayer): return
	var sync := MoveSync.instance()
	if sync == null: return
	if multiplayer.is_server(): return
	var peer := MoveSync.peer_of(actor)
	var period: int = sync.entity_period(peer)
	if period < 0: return
	while not _pending.is_empty() and _pending[0].tick <= sync.presentation_tick():
		var state := _pending.pop_front() as CharacterState
		if sync.live_view(peer,state.generation,state.period) and state.map_epoch==sync.current_map_epoch(): actor.accept_state(state)
	_poll -= delta
	if period != _period or ((_accepted < 0 or actor.profile_status == "loading") and _poll <= 0):
		if period != _period: _accepted = -1; _pending.clear()
		_period = period
		_poll = 1.0
		channel.request_state(peer,sync.entity_generation(actor),period)
## Server: sends the current character state to every observer of the entity.
func publish() -> void:
	if not multiplayer.is_server(): return
	_sequence += 1
	var sync := MoveSync.instance()
	if sync == null: return
	for observer: int in sync.entity_audience(MoveSync.peer_of(actor)): _send(observer)
# The initial baseline may precede the capability announcement.
func send_catalog_baseline(observer: int) -> void:
	if actor.description == null or not actor.description._has_catalog_assets(): return
	_sequence += 1
	_send(observer)

func _send(observer: int) -> void:
	var sync := MoveSync.instance()
	if sync == null: return
	var peer := MoveSync.peer_of(actor)
	var period: int = sync.view_period(observer,peer)
	if period < 0: return
	var state := {"version":CharacterState.VERSION,"generation":sync.entity_generation(actor),"map_epoch":sync.map_epoch(sync.member_map(peer)),"period":period,"sequence":_sequence,"tick":actor.network_tick(),"description":actor.description.to_wire(channel.supports_brotli(observer)),"revision":actor.profile_revision,"profile_status":actor.profile_status,"grounded":actor.grounded,"dead":actor.dead,"life":actor.life_epoch,"action":actor.action_id,"action_instance":actor.action_instance,"action_start":actor.action_start_tick,"duration":actor.action_duration,"entry_phase":actor._entry.phase,"entry_fallback":actor._entry.fallback_allowed}
	if channel.supports_catalog_assets(observer) and actor.description._has_catalog_assets():
		state.catalog_assets = true
	channel.send_state(observer, peer, state)
## Server: answers a client's baseline request when [param generation] and [param period] match the observer's view; requests from the same sender within 250 ms are ignored.
func request_state(sender: int, generation: int, period: int) -> void:
	if not multiplayer.is_server(): return
	var sync := MoveSync.instance()
	if sync == null or generation != sync.entity_generation(actor) or period != sync.view_period(sender,MoveSync.peer_of(actor)): return
	var now := Time.get_ticks_msec()
	if now-int(_last_request.get(sender,-1000))<250: return
	_last_request[sender]=now
	_send(sender)
## Client: validates a state dictionary and queues it until the presentation clock reaches its tick; the first baseline is applied immediately.
func receive_state(raw: Dictionary) -> void:
	if multiplayer.is_server(): return
	var sync := MoveSync.instance()
	var state := CharacterState.decode(raw,actor.definition)
	if sync==null or state==null or state.map_epoch!=sync.current_map_epoch() or not sync.live_view(MoveSync.peer_of(actor),state.generation,state.period): return
	if state.period!=_period: _accepted=-1; _period=state.period; _pending.clear()
	if state.sequence<=_accepted: return
	var initial := _accepted < 0 or actor.profile_status == "loading" or not actor.is_gameplay_ready()
	_accepted=state.sequence
	# A new body has no visible pose to align. Its owned baseline must not wait
	# for an unrelated movement cursor (which may still be uninitialized).
	if initial:
		_pending.clear()
		actor.accept_state(state)
		return
	# Reliable messages are ordered; keep a bounded window until the movement
	# interpolator reaches the same simulation time.
	_pending.append(state)
	if _pending.size()>64: _pending.pop_front()

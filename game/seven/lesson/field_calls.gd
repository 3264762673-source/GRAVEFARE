extends RefCounted
## Per-level receiver. Observe the live lesson or mechanism, never enqueue a
## route instruction. A checkpoint in the same level keeps the heard set.

# The gesture strip remains immediate. Brief aim crossings and reflex
# inputs should not spend a spoken take on a single frame.
const DELAY: Dictionary[StringName, float] = {
	&"fire": 0.65, &"blade": 0.18, &"armor": 0.12, &"reload": 0.22,
	&"lever": 2.5, &"scope": 0.65, &"dash": 0.55,
	&"valve": 0.25, &"valve_back": 0.35, &"heat": 3.8,
	&"escort": 2.6, &"catch_up": 0.8, &"points": 1.4,
	&"archive": 0.65, &"extract": 0.45, &"guard": 0.8,
	&"socket": 3.0, &"board": 0.8, &"rejoin": 0.6,
}
const SHORT: Array[StringName] = [&"blade", &"armor", &"reload", &"dash"]
const URGENT: Array[StringName] = [&"blade", &"armor", &"reload", &"valve_back", &"catch_up", &"extract", &"rejoin"]
var _heard: Dictionary[StringName, bool] = {}
var _candidate: StringName
var _delay := 0.0
var _quiet := 0.0
var _gap := 0.0
var _armor := false


func interrupt() -> void:
	_candidate = &""
	_delay = 0.0
	_quiet = 0.0
	_armor = false


func observe_result(result: StringName) -> void:
	if result == &"armor" and not _heard.has(result):
		_armor = true


func choose(orders: Node, mission: Node, current: StringName, dt: float) -> StringName:
	_quiet += dt
	_gap = maxf(0.0, _gap - dt)
	# The existing mint confirmation and its sound finish first.
	if orders._result != &"":
		_candidate = &""
		return &""
	if _armor and _heard.has(&"armor") and current != &"armor":
		_armor = false
	# The rail hint is only useful before the northwest turn. Once spoken,
	# let it run through the descent, even if a shot or waypoint intervenes.
	# Orders still gives a transmission or a new objective immediate priority.
	if current == &"archive" and orders.index == 40 and mission.stage == &"descend" and not mission.grate_seen:
		return current
	var pick := _wanted(orders, mission)
	if pick in [&"heat", &"archive", &"escort"] and (orders._player.intent.fire
			or not orders._game.hud._arcs.is_empty() or orders._game.hud.prompt_label.visible):
		pick = &""
	if pick != _candidate:
		_candidate = pick
		_delay = 0.0
	_delay += dt
	if pick == &"" or pick == current:
		return pick
	if _heard.has(pick) or _delay < DELAY[pick]:
		return &""
	if _quiet < 0.45 or (_gap > 0.0 and pick not in URGENT):
		return &""
	_heard[pick] = true
	_gap = 5.5 if orders.index < 20 else 10.0
	return pick


func _wanted(orders: Node, m: Node) -> StringName:
	var index: int = orders.index
	var guide: Control = orders._guide
	if index < 20:
		if index in [1, 2, 3] and _armor:
			return &"armor"
		if index == 4:
			return &"lever"
		if not guide.visible:
			return &""
		# Eligibility is owned by Orders, including occlusion, weapon choice,
		# a successful dodge, a full magazine and a scope already used.
		match guide.action:
			&"melee": return &"blade" if orders._close_range else &""
			&"fire": return &"fire" if index == 1 else &""
			&"reload": return &"reload"
			&"dodge": return &"dash"
			&"swap", &"aim": return &"scope" if index == 6 else &""
	elif index < 23 and not m.gate_held:
		if m.active_valve != &"":
			return &"valve_back" if m.valves[m.active_valve].paused else &"valve"
		if guide.visible and guide.action == &"interact":
			return &"valve"
		if m.shut_order.size() == 1 and not guide.visible and not orders._game.hud.prompt_label.visible:
			return &"heat"
	elif index in [30, 31, 32]:
		var cart: Node3D = m.cart
		if cart.is_disabled() or cart.at_end() or cart.state == &"blocked":
			return &""
		if cart.waiting_at() == &"" and m._start_left <= 0.0 and not cart.is_running():
			return &"catch_up"
		if _locked_nearby(m.lever_s1, m.player) or _locked_nearby(m.lever_s2, m.player):
			return &"points"
		if index == 30 and cart.waiting_at() == &"":
			return &"escort"
	elif index in [40, 41, 42, 43]:
		if m.extract_progress >= 0.0 and m.extract_paused and not m.core_taken:
			return &"extract"
		if m.stage == &"lift_ready" and m.current_step() == &"d54_m4_brute":
			return &"guard"
		if index == 40 and m.stage == &"descend" and m.route_index < 2 and not m.grate_seen:
			return &"archive"
	elif index in [50, 51, 52]:
		if not m.core_loaded:
			return &"socket" if orders._game.hud.field_offer == null else &""
		if m.bridge_down and not m.departed and not m.is_aboard():
			return &"rejoin" if m._seat_reported else &"board"
	return &""


func _locked_nearby(lever: D54LeverSwitch, actor: FpsPlayer) -> bool:
	return not lever.enabled and not lever.used and actor.global_position.distance_squared_to(lever.global_position) < 100.0

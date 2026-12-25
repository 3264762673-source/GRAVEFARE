extends Node
## One passive observer for the single-player route. A request may be
## cancelled while the previous map is still mounted. Only a playable draw
## turns a request into an eligible attempt. A revive keeps its attempt.

const Line = preload("res://game/greyline/through/grey_line.gd")
const Counts = preload("field_counters.gd")
const Output = preload("campaign_output.gd")
const STEPS := [
	&"d54_m1_gallery",
	&"d54_m1_gallery_fight",
	&"d54_m1_lever",
	&"d54_m1_bridge",
	&"d54_m1_cross",
	&"d54_m1_relay",
	&"d54_m1_hold",
	&"d54_m1_return",
	&"d54_m1_bell",
	&"d54_m1_clear",
	&"d54_m1_exit",
	&"d54_m2_valves",
	&"d54_m2_valve",
	&"d54_m2_second",
	&"d54_m2_core",
	&"d54_m2_exit",
	&"m3_escort",
	&"m3_switch1",
	&"m3_switch2",
	&"m3_door",
	&"m3_lift",
	&"m3_repair",
	&"d54_m4_descend",
	&"d54_m4_clear",
	&"d54_m4_core",
	&"d54_m4_extract",
	&"d54_m4_power",
	&"d54_m4_brute",
	&"d54_m4_lift",
	&"d54_m4_ride",
	&"d54_m4_lever",
	&"d54_m4_evac",
	&"m5_core",
	&"m5_lever",
	&"m5_bridge",
	&"m5_board",
	&"m5_ride",
]
const STOPS := [
	&"bridge",
	&"relay",
	&"m2_valve_low",
	&"m2_valve_high",
	&"m3_s1",
	&"m3_s2",
	&"grate",
	&"core",
	&"top",
]
const FILMS := ["opening", "ending", "replay", "transit2", "transit3", "transit4", "transit5"]

# PlayState belongs to the latest client entry, including its asynchronous
# mount. A retiring campaign may still receive notifications in this frame.
static var _owner: int = 0

var output := Output.new()
var play_state := GameWave.PlayState.WAITING
var _game: Node
var _mission: Node
var _orders: Node
var _shutter: ColorRect
var _counts := Counts.new()
var _serial: int = 0
var _pending: Dictionary = {}
var _attempt: Dictionary = {}
var _victory: Dictionary = {}
var _wins: Dictionary = {}
var _started: int = 0
var _loading: int = 0
var _ticket_at: int = 0
var _visible := false
var _eligible := false
var _dead := false
var _reviving := false
var _life: int = 0
var _deaths: int = 0
var _checkpoint: StringName = &"none"
var _step: StringName = &"none"
var _acted := false
var _focus_requests: int = 0
var _last_frame: int = 0
var _active_ms: int = 0
var _frames: int = 0
var _hitches: int = 0
var _gaps: int = 0
var _focused := true
var _window_active := true
var _awake := true
var _campaign := true
var _film := ""
var _film_first := false
var _film_context: Dictionary = {}
var _film_at: int = 0


## Listen before the first asynchronous scene load. An embedded Host can
## forward input while its child window has no native focus. Respect explicit
## focus changes without polling that window or inspecting Host state.
func watch(host: Node) -> void:
	_owner = get_instance_id()
	name = &"CampaignReview"
	process_mode = PROCESS_MODE_ALWAYS
	host.add_child(self)


func attach(game: Node) -> void:
	_game = game
	add_to_group(&"campaign_review")
	_game.tree_exiting.connect(queue_free, CONNECT_ONE_SHOT)
	output.begin(get_parent())
	_counts.bind(get_node("/root/CombatEvents"))
	_game.objective.changed.connect(_objective)
	_game.player_died.connect(_death)
	RenderingServer.frame_post_draw.connect(_drawn)
	output.record("launch", {})


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_drawn):
		RenderingServer.frame_post_draw.disconnect(_drawn)
	# Scene disposal alone carries no reason. Leave unfinished attempts open.
	output.record(
			"stop",
			{},
			{
				"admitted": output.admitted,
				"declined": output.declined,
				"limited": output.limited,
			}
	)
	output.close()
	if _owner == get_instance_id():
		_owner = 0


func _notification(what: int) -> void:
	if _owner != get_instance_id() or is_queued_for_deletion():
		return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
		NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_window_active = false
		NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_window_active = true
		NOTIFICATION_APPLICATION_PAUSED:
			_awake = false
		NOTIFICATION_APPLICATION_RESUMED:
			_awake = true
		NOTIFICATION_WM_CLOSE_REQUEST:
			if is_inside_tree():
				finish("quit")
				_owner = 0
		_:
			return
	if not _focused or not _window_active or not _awake:
		_last_frame = 0
		_counts.active = false
		if _campaign and is_inside_tree():
			_state(GameWave.PlayState.PAUSED if not _awake else GameWave.PlayState.INPUT_BLOCKED)


func _state(value: GameWave.PlayState) -> void:
	if _owner == get_instance_id() and not is_queued_for_deletion() and value != play_state:
		play_state = value
		GameWave.set_play_state(value)


func request(chapter: int, source: String) -> void:
	if chapter < 1 or chapter > 5 or source not in ["select", "next", "restart"]:
		return
	_campaign = true
	_serial += 1
	_started = Time.get_ticks_msec()
	_loading = _started
	if source == "select" and _wins.has(chapter):
		source = "replay"
	_pending = { "chapter": chapter, "attempt": _serial, "source": source }
	if source == "next" and _victory.get("chapter", 0) == chapter - 1:
		_pending["prior"] = _victory.attempt
	output.record("request", _pending)
	_counts.active = false
	_last_frame = 0
	_state(GameWave.PlayState.WAITING)


func cancel(reason: String) -> void:
	if not _pending.is_empty() and reason in ["back", "load_error", "blocked"]:
		output.record("cancel", _pending, { "reason": reason })
		_pending = {}


func loading() -> void:
	if not _pending.is_empty():
		_loading = Time.get_ticks_msec()
		_state(GameWave.PlayState.WAITING)
		output.record("load", _pending, { "wait": _since(_started) })


func choosing(choice: StringName) -> void:
	if _pending.is_empty():
		return
	if choice == &"return":
		_pending.source = "restored"
	elif choice == &"start":
		_pending.source = "replay"
	else:
		cancel("back")


func leave_map() -> void:
	if _pending.get("source") == "restart":
		finish("restart")
	else:
		finish("replace")


func menu() -> void:
	finish("menu")
	_campaign = true
	_victory = {}
	_state(GameWave.PlayState.PAUSED)


func mounted(chapter: int, reused: bool = false) -> void:
	if chapter < 1 or chapter > 5 or _game.level.level_id != Line.IDS[chapter - 1]:
		_campaign = false
		_state(GameWave.PlayState.PLAYING)
		return
	if _pending.get("chapter") != chapter:
		request(chapter, "select")
	_attempt = _pending
	_pending = {}
	_victory = {}
	_mission = _game.level.get_node("Mission")
	_orders = _game.level.get_node("Orders")
	_shutter = _orders.get_node_or_null("HudLayer/Film/Shutter") as ColorRect
	if chapter == 5:
		_mission.roll_call_started.connect(_roll_call, CONNECT_ONE_SHOT)
	_counts.reset()
	_eligible = false
	_visible = false
	_acted = false
	_dead = false
	_reviving = false
	_life = 1
	_deaths = 0
	_checkpoint = &"none"
	_step = &"none"
	_focus_requests = 0
	_last_frame = 0
	_active_ms = 0
	_frames = 0
	_hitches = 0
	_gaps = 0
	output.record("reuse" if reused else "mount", _attempt, { "wait": _since(_started) })


func gate(chapter: int, result: String, origin: String = "first") -> void:
	var context := _attempt if chapter == 2 else _pending
	if context.get("chapter") != chapter:
		return
	if result == "present":
		_ticket_at = Time.get_ticks_msec()
		_state(GameWave.PlayState.INPUT_BLOCKED)
		_counts.active = false
		_last_frame = 0
	if result not in ["present", "preview", "approved", "unresolved", "back"]:
		return
	if origin not in ["first", "retry", "recheck"]:
		return
	var site := "wheels" if chapter == 2 else "entry"
	var data := { "site": site, "result": result, "origin": origin }
	if result not in ["present", "preview"]:
		data["wait"] = _since(_ticket_at)
		data["sdk"] = output.sample(
				Output.GATE,
				context,
				{
					"site": site,
					"result": result,
					"origin": origin,
				}
		)
	output.record("gate", context, data)


func _drawn() -> void:
	if _owner != get_instance_id() or not _campaign or not is_instance_valid(_game) or is_queued_for_deletion():
		return
	_counts.active = false
	var state := _draw_state()
	_state(state)
	if state != GameWave.PlayState.PLAYING:
		_last_frame = 0
		return
	var now := Time.get_ticks_msec()
	if not _eligible:
		_ready_attempt()
	elif _reviving:
		_reviving = false
		_dead = false
		_life += 1
		output.record("continue", _attempt, _location())
		_objective(_game.objective.step_id, "")
	_counts.active = true
	_frames += 1
	if _last_frame > 0:
		var delta := now - _last_frame
		if delta > 5000:
			_gaps += 1
		else:
			_active_ms += delta
			if delta >= 100:
				_hitches += 1
	_last_frame = now
	if not _acted:
		var actor: Node = _game.player
		if actor.intent.move.length_squared() > 0.01 and actor.velocity.length_squared() > 0.01:
			if _counts.first.is_empty():
				_counts.first = "move"
		if not _counts.first.is_empty():
			_acted = true
			output.record("action", _attempt, { "action": _counts.first, "active": _tenths() })


func _draw_state() -> GameWave.PlayState:
	if not _awake:
		return GameWave.PlayState.PAUSED
	if not _focused or not _window_active or _game.ticket.visible:
		return GameWave.PlayState.INPUT_BLOCKED
	if not _pending.is_empty() or is_instance_valid(_game._field_cover) or _game._booting:
		return GameWave.PlayState.WAITING
	if _attempt.is_empty():
		return GameWave.PlayState.PAUSED
	return _field_state()


func _field_state() -> GameWave.PlayState:
	if _orders.preparing or _orders.waiting_for_surfaces:
		return GameWave.PlayState.WAITING
	if _orders.blocks_play():
		if (
				not _film_first
				and _film == ("opening" if _orders.index == 0 else "ending")
				and _orders.index in [0, 53]
				and _orders.active
				and not _orders._rotation_hold
		):
			if (
					is_instance_valid(_shutter)
					and _shutter.color.a < 0.999
					and _orders._camera.is_current()
			):
				film(_film, "first")
		return GameWave.PlayState.INPUT_BLOCKED
	if _game.is_paused() or get_tree().paused or (_dead and not _reviving):
		return GameWave.PlayState.PAUSED
	return _actor_state()


func _actor_state() -> GameWave.PlayState:
	var actor: Node = _game.player
	if not actor.alive or not actor.camera.is_current() or not _game.gameplay_hud_visible():
		return GameWave.PlayState.WAITING
	if not _visible:
		_visible = true
		output.record("visible", _attempt, { "wait": _since(_started), "load": _since(_loading) })
	if _game.desktop_input.blocked or _game.touch._blocked():
		return GameWave.PlayState.INPUT_BLOCKED
	if actor.input_owner != &"desktop" and actor.input_owner != &"touch":
		return GameWave.PlayState.INPUT_BLOCKED
	# A live melee animation can lock the hands without suspending combat.
	if actor.locked:
		_counts.active = _eligible and not _dead
		return GameWave.PlayState.INPUT_BLOCKED
	return GameWave.PlayState.PLAYING


func _ready_attempt() -> void:
	_eligible = true
	# Use a restored wheel only to locate later deaths. The checkpoint
	# belongs to earlier play and must never earn a new reach event.
	if _attempt.source == "restored" and _attempt.chapter == 2:
		var prior: StringName = _mission.checkpoint_id
		if prior in [&"m2_valve_high", &"m2_valve_low"]:
			_checkpoint = prior
	var quality: StringName = _game.settings.quality
	var data := {
		"wait": _since(_started),
		"load": _since(_loading),
		"control": _game.player.input_owner,
		"assist": bool(_game.settings.easy_fire),
		"quality": quality if quality in [&"auto", &"high", &"medium", &"low"] else &"other",
	}
	data["sdk"] = output.sample(
			Output.READY,
			_attempt,
			{
				"wait_s": mini(255, int(data.wait / 10.0)),
				"control": data.control,
				"assist": data.assist,
			}
	)
	output.record("ready", _attempt, data)
	_objective(_game.objective.step_id, "")


func _objective(id: StringName, _text: String) -> void:
	if _attempt.is_empty() or not _eligible or _dead or _reviving or id == _step or id not in STEPS:
		return
	_step = id
	output.record("step", _attempt, _location())


func _roll_call() -> void:
	if not _attempt.is_empty() and _eligible:
		output.record("roll_call", _attempt, _location())


func checkpoint(id: StringName) -> void:
	# Cold bookmark reconstruction deliberately emits a historical checkpoint.
	if _attempt.is_empty() or not _eligible or _dead or id not in STOPS or id == _checkpoint:
		return
	_checkpoint = id
	output.record("checkpoint", _attempt, _location())


func guidance() -> void:
	if _eligible and _counts.active:
		_focus_requests += 1
		if not _acted:
			_counts.first = "guide"


func _death(killer: StringName) -> void:
	if _attempt.is_empty() or not _eligible or _dead:
		return
	_dead = true
	_counts.active = false
	_last_frame = 0
	_deaths += 1
	var facts := _snapshot()
	facts.merge(Counts.death(killer, _attempt.chapter, _mission, _game.player))
	output.record("death", _attempt, facts)


func restored() -> void:
	# This callback follows a real checkpoint restore. Count the new life only
	# when control actually returns on an unobstructed draw.
	if not _attempt.is_empty() and _eligible and _dead and _game.player.alive:
		_reviving = true
		output.record("revive", _attempt, _location())


func finish(reason: String) -> void:
	if _attempt.is_empty() or reason not in ["win", "failed", "menu", "quit", "restart", "replace"]:
		return
	_counts.active = false
	var data := _snapshot()
	data["reason"] = reason
	if _eligible:
		data["sdk"] = output.sample(
				Output.OUTCOME,
				_attempt,
				{
					"outcome": reason,
					"stage": _step,
					"deaths": mini(_deaths, 99),
					"active_s": mini(int(_active_ms / 1000.0), 9999),
					"kills": mini(int(_counts.counts.get("kills", 0)), 999),
					"hitches": mini(_hitches, 255),
				}
		)
	if reason == "win":
		_victory = _attempt
		_wins[_attempt.chapter] = true
	output.record("end", _attempt, data)
	_attempt = {}
	_eligible = false
	_last_frame = 0
	_state(GameWave.PlayState.PAUSED)


func _location() -> Dictionary:
	return {
		"active": _tenths(),
		"step": _step,
		"checkpoint": _checkpoint,
		"life": _life,
		"hints": _focus_requests,
	}


func _snapshot() -> Dictionary:
	var data := _location()
	data.merge(
			{
				"deaths": _deaths,
				"frames": _frames,
				"hitches": _hitches,
				"gaps": _gaps,
				"combat": _counts.counts,
				"fire": _counts.fire,
				"route": Counts.route(_attempt.chapter, _mission),
			}
	)
	return data


## A film is optional. Only its actual playback owner can open or close it.
## For a transition, call after request() and before the new chapter draws.
func film(kind: String, phase: String) -> void:
	if kind not in FILMS:
		return
	if phase == "start":
		if not _film.is_empty():
			return
		if kind.begins_with("transit") and kind != "transit%d" % _pending.get("chapter", 0):
			return
		_film_context = _pending if kind.begins_with("transit") else _attempt
		if kind == "replay":
			_film_context = _victory
		if _film_context.is_empty():
			return
		_film = kind
		_film_at = Time.get_ticks_msec()
		_film_first = false
	elif _film != kind:
		return
	elif phase == "first":
		if _film_first:
			return
		_film_first = true
	elif phase not in ["skip", "finish", "close", "fail"]:
		return
	output.record(
			"film",
			_film_context,
			{
				"film": kind,
				"phase": phase,
				"elapsed": _since(_film_at),
				"wait": _since(_started),
				"load": _since(_loading),
			}
	)
	if phase not in ["start", "first"]:
		_film = ""
		_film_context = {}


func _tenths() -> int:
	return int(_active_ms / 100.0)


func _since(start: int) -> int:
	return maxi(0, int((Time.get_ticks_msec() - start) / 100.0))

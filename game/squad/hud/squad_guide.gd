class_name SquadGuide
extends Control
## New-player guidance of hero-squad mode (docs/design.md §2 teaching ledger;
## references/guidance-and-quests.md §1-3). One short prompt at a time, short text + vector icon
## (D-22 language), each fired once per run from real state only: SquadEvents, CombatEvents,
## SquadRunState and the authoritative SquadObjectiveState. It never gates gameplay, never writes
## gameplay state and never copies the objective text or coordinates.
## `fired` records every ledger entry shown, so sq_m2_check can assert the ledger is wired.
## Independent node under HudLayer (SQ-M2); HUD slot looks stay with SQ-HUD.

## Seconds a prompt stays readable once it is shown.
@export var hold_seconds: float = 3.6
## Minimum time a prompt stays before the next queued one replaces it (guidance §2 feedback rule).
@export var min_seconds: float = 2.0
## How close (m) an unopened chest must be for its world-price prompt.
@export var chest_prompt_range: float = 25.0

## Ledger id -> true once shown this run.
var fired: Dictionary = {}
var _queue: Array[Dictionary] = []
var _current_id: StringName = &""
var _current_text: String = ""
var _elapsed: float = 0.0
var _shown: bool = false
var _first_kill: bool = false
var _circle_seen: bool = false
## True from the moment the run ends (ending / failure screen): no prompt may be shown again.
var _ended: bool = false
var _hero: Node3D
var _run_state: Node
var _objective: SquadObjectiveState

@onready var _card: PanelContainer = %Card
@onready var _icon: HintIcon = %Icon
@onready var _text: Label = %Text

## Telegraph kinds that draw a ground danger circle the player must step out of.
const CIRCLE_TELEGRAPHS: Array[String] = [
	"colossus_slam", "trending_slam", "trending_landing", "trending_rings", "keyboard_slam",
]
## Health ratio below which the first landed 修复芯 triggers the push-core prompt (D-36).
const PUSH_PROMPT_HEALTH: float = 0.9
## Health ratio below which the one-shot low-health prompt fires (D36-READ item 2).
## PT-D36B: at 40 % the prompt came at about 33 / 201 health with the station 70 m away, too late
## to act on; it now fires at half health (the supply marker uses the same threshold).
const LOW_HEALTH: float = 0.5
## Mint of the 修复芯 core (game/squad/run/PushCore.tscn) for the `heal` icon.
const HEAL_TINT := Color(0.42, 1.0, 0.68)


func _enter_tree() -> void:
	add_to_group(&"squad_guide")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	_icon.set_kind(&"info")
	SquadEvents.run_started.connect(_on_run_started)
	SquadEvents.objective_changed.connect(_on_objective_changed)
	SquadEvents.coins_changed.connect(_on_coins_changed)
	SquadEvents.upgrade_gained.connect(_on_upgrade_gained)
	SquadEvents.hero_downed.connect(_on_hero_downed)
	SquadEvents.burst_changed.connect(_on_burst_changed)
	SquadEvents.burst_started.connect(_on_burst_started)
	SquadEvents.threat_changed.connect(_on_threat_changed)
	SquadEvents.telegraph.connect(_on_telegraph)
	SquadEvents.run_won.connect(_on_run_end)
	SquadEvents.run_failed.connect(_on_run_end)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	SquadEvents.pickup_spawned.connect(_on_pickup_spawned)


# --- Public read model (checks) -----------------------------------------------------------------

func fired_ids() -> Array:
	return fired.keys()


func has_fired(id: StringName) -> bool:
	return fired.has(id)


func current_id() -> StringName:
	return _current_id if _shown else &""


func current_text() -> String:
	return _current_text if _shown else ""


func card_shown() -> bool:
	return _card.visible


func ledger_size() -> int:
	return LEDGER.size()


## Every ledger id the teaching table expects (design §2), for the run check.
const LEDGER: Array[StringName] = [
	&"move_attack", &"skills", &"burst", &"coins", &"chest", &"upgrade", &"threat",
	&"node", &"revive", &"circle", &"ending",
]


# --- Ledger triggers (real state only) ----------------------------------------------------------

func _on_run_started(_ids: Array[StringName], _difficulty: StringName) -> void:
	fired.clear()
	_queue.clear()
	_current_id = &""
	_current_text = ""
	_shown = false
	_elapsed = 0.0
	_first_kill = false
	_circle_seen = false
	_ended = false
	_hero = null
	_run_state = null
	_objective = null
	_card.visible = false


func _on_objective_changed(step: StringName, _target: Node3D) -> void:
	if step == SquadObjectiveState.STEP_FIND and _map_index() == 1:
		if _touch_layout():
			_fire(&"move_attack", "squad.guide.move.touch", "Stick to move · attack button to fire", &"move")
		else:
			_fire(&"move_attack", "squad.guide.move", "WASD to move · click to attack", &"move")
	elif step == SquadObjectiveState.STEP_CHARGE:
		_fire(&"node", "squad.guide.node", "Hold the charge circle and defeat the guardian", &"token")


func _on_enemy_killed(_enemy: Node3D, _info: HitInfo) -> void:
	if _first_kill:
		return
	_first_kill = true
	_fire(&"skills", "squad.guide.skills", "Three skills: RMB / Shift / E · cooldown rings", &"info")


func _on_coins_changed(_total: int, delta: int) -> void:
	if delta > 0:
		_fire(&"coins", "squad.guide.coins", "Data coins drop from kills", &"token")


func _on_upgrade_gained(_id: StringName, _stacks: int) -> void:
	_fire(&"upgrade", "squad.guide.upgrade", "Upgrade stacked: top upgrade bar", &"token")


func _on_hero_downed(hero: Node3D) -> void:
	if bool(hero.get(&"is_bot")):
		_fire(&"revive", "squad.guide.revive", "Teammate downed: get close and press F to revive", &"health")
	else:
		# PT-D36B: a downed player saw only the small party-row countdown and thought the game had
		# frozen. One urgent card says what happens next (crawl, wait for a teammate, or the next map).
		_fire(&"self_downed", "squad.guide.self_downed", "You are down: crawl and wait for a teammate to revive you; if you die, you return on the next map", &"health", {}, true, true)


func _on_burst_changed(hero: Node3D, value: float) -> void:
	if not bool(hero.get(&"is_bot")) and value >= 100.0:
		# D36-READ: when both are due, the low-health prompt goes first and overclock queues behind.
		_check_low_health()
		_fire(&"burst", "squad.guide.burst", "Overclock ready: Q for infinite ammo", &"overclock")


func _on_burst_started(hero: Node3D) -> void:
	if not bool(hero.get(&"is_bot")):
		_check_low_health()
		_fire(&"burst", "squad.guide.burst", "Overclock ready: Q for infinite ammo", &"overclock")


func _on_threat_changed(tier: int, _coeff: float) -> void:
	if tier >= 1:
		_fire(&"threat", "squad.guide.threat", "Threat rising: {tier} (it climbs over time; stalling makes it harder)", &"warning", {"tier": _tier_name(tier)})


## First 修复芯 on the ground while the player is hurt (D-36 push drops). Not in LEDGER: a run
## at full health never sees it, so the teaching-ledger check must not require it.
func _on_pickup_spawned(pickup: Node3D, _id: StringName, kind: StringName, _value: float, _pos: Vector3) -> void:
	if pickup == null or kind != &"health" or fired.has(&"push_core"):
		return
	var hero: Node3D = _player_hero()
	if hero == null or float(hero.get(&"health")) >= float(hero.call(&"max_health")) * PUSH_PROMPT_HEALTH:
		return
	_fire(&"push_core", "squad.guide.push_core", "Kills drop repair cores: walk over them to heal", &"heal")


func _on_telegraph(_enemy: Node3D, kind: StringName, _pos: Vector3, _radius: float, _duration: float) -> void:
	if _circle_seen or not CIRCLE_TELEGRAPHS.has(String(kind)):
		return
	_circle_seen = true
	_fire(&"circle", "squad.guide.circle", "Step out of the red ground circle", &"warning")


func _on_run_end(_stats: Dictionary) -> void:
	# The failure / ending screen itself teaches the end of a run: record the entry, no card.
	_fire(&"ending", "squad.guide.ending", "Run over", &"info", {}, false)
	# Do not leave a prompt over the ending / failure screen.
	_ended = true
	_queue.clear()
	_hide_card()


# --- Prompt queue and state polling -------------------------------------------------------------

func _process(delta: float) -> void:
	_poll()
	if _ended:
		# Any late signal must not put a prompt back over the ending / failure screen.
		if _card.visible:
			_card.visible = false
		_shown = false
		return
	if not _shown:
		return
	_elapsed += delta
	var swap: bool = _elapsed >= min_seconds and not _queue.is_empty()
	if _elapsed >= hold_seconds or swap:
		if _queue.is_empty():
			_hide_card()
		else:
			var next: Dictionary = _queue.pop_front()
			_present(StringName(next["id"]), String(next["text"]), StringName(next["icon"]))


func _poll() -> void:
	# The run is over (failure / ending screen is up): do not raise any further prompt.
	if fired.has(&"ending"):
		return
	if _hero == null or not is_instance_valid(_hero):
		_hero = _player_hero()
	if _run_state == null or not is_instance_valid(_run_state):
		_run_state = get_tree().get_first_node_in_group(&"run_state")
	if _objective == null or not is_instance_valid(_objective):
		_objective = get_tree().get_first_node_in_group(&"squad_objective")
	_check_low_health()
	if _hero == null or fired.has(&"chest"):
		return
	if _chest_near():
		_fire(&"chest", "squad.guide.chest", "Get close and press F to open the chest", &"token")


## D36-READ item 2 (PT-D36 problem 2: low health only ever suggested the overclock). First time the
## player's hero drops below LOW_HEALTH this run: point at the supply station while an unused one
## is on the map, otherwise only at the green 修复芯 drops. It jumps ahead of queued prompts.
func _check_low_health() -> void:
	if fired.has(&"low_health") or _ended:
		return
	if _hero == null or not is_instance_valid(_hero):
		_hero = _player_hero()
	if _hero == null or not bool(_hero.call(&"is_alive")) or bool(_hero.call(&"is_downed")):
		return
	var max_hp: float = maxf(1.0, float(_hero.call(&"max_health")))
	if float(_hero.get(&"health")) >= max_hp * LOW_HEALTH:
		return
	if _unused_supply():
		_fire(&"low_health", "squad.guide.low_health", "Low health: use a supply station or grab green repair cores", &"heal", {}, true, true)
	else:
		_fire(&"low_health", "squad.guide.low_health_core", "Low health: grab green repair cores to heal", &"heal", {}, true, true)


func _unused_supply() -> bool:
	for node in get_tree().get_nodes_in_group(&"squad_supply"):
		if node is Node3D and not bool(node.get(&"used")):
			return true
	return false


func _fire(id: StringName, key: String, default_text: String, icon: StringName,
		params: Dictionary = {}, show_card: bool = true, urgent: bool = false) -> void:
	if fired.has(id):
		return
	fired[id] = true
	if not show_card or _ended:
		return
	var text: String = GameText.text(key, default_text, params)
	if _shown and _elapsed < min_seconds:
		if urgent:
			_queue.push_front({"id": id, "text": text, "icon": icon})
		else:
			_queue.append({"id": id, "text": text, "icon": icon})
		return
	_present(id, text, icon)


func _present(id: StringName, text: String, icon: StringName) -> void:
	_current_id = id
	_current_text = text
	_icon.set_kind(&"health" if icon == &"heal" else icon)
	_icon.set_tint(_icon_color(icon))
	_text.text = text
	_card.visible = true
	_shown = true
	_elapsed = 0.0


func _hide_card() -> void:
	_card.visible = false
	_shown = false
	_current_id = &""
	_current_text = ""


func _icon_color(icon: StringName) -> Color:
	if icon == &"warning":
		return HintIcon.DANGER
	if icon == &"overclock":
		return HintIcon.SOFT_GOLD
	if icon == &"heal":
		return HEAL_TINT
	return HintIcon.CYAN


func _map_index() -> int:
	if _run_state != null and is_instance_valid(_run_state):
		return int(_run_state.get(&"map_index"))
	return 1


func _player_hero() -> Node3D:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero: Node3D = node as Node3D
		if hero != null and not bool(hero.get(&"is_bot")):
			return hero
	return null


func _chest_near() -> bool:
	if _hero == null or not is_instance_valid(_hero):
		return false
	var origin: Vector3 = _hero.global_position
	for node in get_tree().get_nodes_in_group(&"squad_chest"):
		var chest: Node3D = node as Node3D
		if chest == null or bool(chest.get(&"opened")):
			continue
		if origin.distance_to(chest.global_position) <= chest_prompt_range:
			return true
	return false


func _tier_name(tier: int) -> String:
	match tier:
		1:
			return GameText.text("squad.threat.hard", "Hard", {})
		2:
			return GameText.text("squad.threat.nightmare", "Nightmare", {})
		3:
			return GameText.text("squad.threat.chaos", "Runaway", {})
	return GameText.text("squad.threat.normal", "Normal", {})


## Touch wording for hints (mobile layout); the guidance text still names the real action.
func _touch_layout() -> bool:
	if DisplayServer.is_touchscreen_available() or OS.has_feature("mobile"):
		return true
	var view: Vector2 = get_viewport_rect().size
	return view.y < 500.0 and view.x / maxf(view.y, 1.0) >= 1.9

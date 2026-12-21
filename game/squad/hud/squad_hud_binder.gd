class_name SquadHudBinder
extends Node
## Presentation binder for the hero-squad HUDs (SQ-HUD, replacing the SQ-INT minimal binding).
##
## It reads RunState / SquadObjectiveState / SquadHero and the shared `SquadEvents` / `CombatEvents`
## buses and writes every widget tagged `metadata/hud_field` in the loaded HUD scenes: labels, the
## HP / shield / burst / skill-cooldown bars, the three party rows and the HeroPortrait expressions
## (bottom-centre player portrait + party portraits). The mobile and PC scenes use the same field
## names, so one pass fills both. It also keeps the composed per-slot text (`slot_text`, used by the
## M1 loop check) and draws the objective world marker / off-screen arrow.
##
## Presentation only: it never writes gameplay state. `bind()` keeps the SquadRoot contract (state,
## objective, player, squad, camera) unchanged.
##
## SQ-UIART adds optional art fields (filled only when a HUD scene has them): `skill_icon_<slot>`
## (SkillIcon: radial cooldown / burst charge), `threat_gauge` (three-tier gauge), `res_coins`,
## `res_level`, `res_upgrades` (icon chips), `objective_main`, `objective_count`, `objective_ring`,
## `objective_progress`, `run_tag`, `hp_value` and `shield_value` (numbers inside the bars).

const SquadIcons = preload("res://game/squad/hud/art/squad_icons.gd")
const ICON_SLOTS: Array[StringName] = [&"primary", &"secondary", &"mobility", &"utility", &"burst"]

@export var hud_paths: Array[NodePath] = []
## Control that hosts the world marker and the off-screen arrow (full-screen, mouse ignored).
@export var marker_layer_path: NodePath
@export var refresh_interval: float = 0.1
## Screen margin (px) of the off-screen arrow.
@export var arrow_margin: float = 48.0

var run_state: Node
var objective: SquadObjectiveState
var player: Node3D
var heroes: Array[Node3D] = []
var camera: Camera3D
## Per HUD: {"nodes": field name -> widget, "texts": slot id -> composed string}.
var _huds: Array[Dictionary] = []
var _marker: Label
var _arrow: Label
var _left: float = 0.0
## Marker/arrow tint follows the objective step: red while a downed teammate must be revived.
var _marker_revive: bool = false
## Brightness boost and seconds of the HP / burst bar flash when the player takes a push core.
@export var pickup_flash_boost: float = 1.8
@export var pickup_flash_seconds: float = 0.35


func _ready() -> void:
	for path in hud_paths:
		var hud: Node = get_node_or_null(path)
		if hud == null:
			continue
		var nodes: Dictionary = {}
		_collect(hud, nodes)
		_huds.append({"nodes": nodes, "texts": {}})
	var layer: Control = get_node_or_null(marker_layer_path) as Control
	if layer != null:
		_marker = _make_label(layer, "◆", 26)
		_marker.name = "ObjectiveMarker"
		_arrow = _make_label(layer, "➤", 34)
		_arrow.name = "ObjectiveArrow"
		_arrow.pivot_offset = Vector2(17, 17)
		_marker.visible = false
		_arrow.visible = false
	SquadEvents.pickup_taken.connect(_on_pickup_taken)


## D-36: the player took a 修复芯 / 超频芯: briefly brighten the matching bar on every HUD.
func _on_pickup_taken(_id: StringName, kind: StringName, hero: Node3D, credited: float, _mode: StringName) -> void:
	if hero == null or hero != player or credited <= 0.0:
		return
	var field: StringName = &"burst_bar" if kind == &"burst" else &"hp_bar"
	for entry in _huds:
		var bar: CanvasItem = (entry["nodes"] as Dictionary).get(field) as CanvasItem
		if bar == null:
			continue
		bar.self_modulate = Color(pickup_flash_boost, pickup_flash_boost, pickup_flash_boost, 1.0)
		bar.create_tween().tween_property(bar, ^"self_modulate", Color.WHITE, pickup_flash_seconds)


func bind(state: Node, objective_state: SquadObjectiveState, player_hero: Node3D, squad: Array[Node3D], cam: Camera3D) -> void:
	run_state = state
	objective = objective_state
	player = player_hero
	heroes = squad
	camera = cam
	_left = 0.0
	_bind_portraits()


func unbind() -> void:
	player = null
	heroes = []


func _process(delta: float) -> void:
	if objective == null or not is_instance_valid(objective):
		return
	_update_marker()
	_left -= delta
	if _left > 0.0:
		return
	_left = refresh_interval
	for entry in _huds:
		_fill(entry)


func _collect(node: Node, out: Dictionary) -> void:
	if node.has_meta(&"hud_field"):
		out[StringName(str(node.get_meta(&"hud_field")))] = node
	for child in node.get_children():
		_collect(child, out)


func _bind_portraits() -> void:
	for entry in _huds:
		var nodes: Dictionary = entry["nodes"]
		var big: Node = nodes.get(&"player_portrait")
		if big != null and big.has_method(&"bind_hero"):
			big.call(&"bind_hero", player)
		for i in 3:
			var p: Node = nodes.get(StringName("party_portrait_%d" % i))
			if p != null and p.has_method(&"bind_hero"):
				p.call(&"bind_hero", heroes[i] if i < heroes.size() else null)


# --- Fill --------------------------------------------------------------------------------------

func _fill(entry: Dictionary) -> void:
	var nodes: Dictionary = entry["nodes"]
	var texts: Dictionary = entry["texts"]
	var timer: String = "--:--"
	var threat: String = ""
	var coins: String = ""
	if run_state != null and is_instance_valid(run_state):
		var seconds: int = int(float(run_state.get(&"elapsed")))
		timer = "%02d:%02d" % [seconds / 60, seconds % 60]
		threat = GameText.text("squad.hud.threat", "Threat: {tier}", {"tier": threat_name(int(run_state.call(&"threat_tier")))})
		coins = GameText.text("squad.hud.coins", "Data coins {coins} · Lv {level}", {"coins": int(run_state.get(&"coins")), "level": int(run_state.get(&"level"))})

	texts[&"timer"] = timer
	texts[&"threat"] = threat
	texts[&"objective"] = objective_text()
	texts[&"party"] = party_text()
	_set_label(nodes, &"timer", timer)
	_set_label(nodes, &"threat", threat)
	_set_label(nodes, &"objective", texts[&"objective"])
	_set_label(nodes, &"objective_title", GameText.text("squad.hud.objective_title", "Objective", {}))
	_set_label(nodes, &"resources", "%s\n%s" % [coins, upgrades_text()])
	_set_label(nodes, &"currency", coins)
	texts[&"resources"] = "%s\n%s" % [coins, upgrades_text()]
	texts[&"currency"] = coins

	var status: String = status_text()
	var wallet: String = "%s · %s" % [coins, upgrades_text()]
	var status_line: String = status if nodes.has(&"resources") else "%s\n%s" % [wallet, status]
	texts[&"player_status"] = status_line
	_set_label(nodes, &"player_status", status_line)
	_set_label(nodes, &"upgrades", upgrades_text())
	_fill_art(nodes)
	_fill_party(nodes)
	_fill_player(nodes)


## SQ-UIART art fields: threat gauge, resource chips and the objective capsule / card.
func _fill_art(nodes: Dictionary) -> void:
	if run_state != null and is_instance_valid(run_state):
		var gauge: Node = nodes.get(&"threat_gauge")
		if gauge != null:
			gauge.call(&"set_tier", int(run_state.call(&"threat_tier")),
				PackedStringArray([threat_name(0), threat_name(1), threat_name(2), threat_name(3)]))
			# D36-READ: 「威胁」 caption so the tiers are not mistaken for the chosen difficulty.
			if gauge.has_method(&"set_caption"):
				gauge.call(&"set_caption", GameText.text("squad.hud.threat_label", "Threat↑", {}))
		_set_label(nodes, &"run_difficulty", difficulty_text(StringName(str(run_state.get(&"difficulty")))))
		_set_label(nodes, &"res_coins", str(int(run_state.get(&"coins"))))
		_set_label(nodes, &"res_level", GameText.text("squad.hud.level_chip", "Lv {level}", {"level": int(run_state.get(&"level"))}))
		_set_label(nodes, &"res_upgrades", str(upgrade_count()))
	_set_label(nodes, &"run_tag", GameText.text("squad.hud.run_tag", "RUN", {}))
	_set_label(nodes, &"objective_main", objective.text())
	var total: int = SquadObjectiveState.PANEL_STEPS.size()
	var done: int = 0
	for step in SquadObjectiveState.PANEL_STEPS:
		if objective.done_steps.has(step):
			done += 1
	var ratio: float = (float(done) + (objective.progress if objective.step == SquadObjectiveState.STEP_CHARGE else 0.0)) / float(total)
	var count: String = "%d/%d" % [done, total]
	_set_label(nodes, &"objective_count", count)
	_set_value(nodes, &"objective_progress", ratio * 100.0)
	var ring: Node = nodes.get(&"objective_ring")
	if ring != null:
		ring.call(&"set_progress", ratio, count)


func _fill_party(nodes: Dictionary) -> void:
	for i in 3:
		var hero: Node3D = heroes[i] if i < heroes.size() and is_instance_valid(heroes[i]) else null
		_set_label(nodes, StringName("party_name_%d" % i), _hero_name_state(hero))
		_set_label(nodes, StringName("party_bot_%d" % i), GameText.text("squad.hud.bot_mark", "[AI]", {}).strip_edges() + " " if hero != null and bool(hero.get(&"is_bot")) else "")
		_set_value(nodes, StringName("party_hp_%d" % i), _health_pct(hero))
		_set_value(nodes, StringName("party_shield_%d" % i), _shield_pct(hero))
		# SQ-HUD2: party badge (optional field): AI teammates and, on mobile, the player's own row.
		var badge: Node = nodes.get(StringName("party_badge_%d" % i))
		if badge != null and badge.has_method(&"show_for"):
			badge.call(&"show_for", hero != null and bool(hero.get(&"is_bot")), hero != null and hero == player)


func _fill_player(nodes: Dictionary) -> void:
	_set_value(nodes, &"hp_bar", _health_pct(player if player != null else null))
	_set_value(nodes, &"shield_bar", _shield_pct(player if player != null else null))
	if player != null and is_instance_valid(player):
		_set_label(nodes, &"hp_value", "%d/%d" % [int(float(player.get(&"health"))), int(float(player.call(&"max_health")))])
		var cap: float = float(player.call(&"max_health")) * float(player.call(&"stat", &"shield"))
		_set_label(nodes, &"shield_value", "%d/%d" % [int(float(player.get(&"shield"))), int(cap)])
	var burst: float = 0.0
	if player != null and is_instance_valid(player):
		burst = float(player.call(&"burst_value"))
	_set_value(nodes, &"burst_bar", burst)
	_set_label(nodes, &"burst_text", "%d%%" % int(round(burst)))
	var slots: Array[StringName] = [&"secondary", &"mobility", &"utility"]
	for i in slots.size():
		var ready: float = 100.0
		if player != null and is_instance_valid(player):
			var cd: Vector2 = player.call(&"skill_cooldown", slots[i])
			if cd.y > 0.0:
				ready = clampf(1.0 - cd.x / cd.y, 0.0, 1.0) * 100.0
		_set_value(nodes, StringName("skill_cd_%d" % i), ready)
		_set_label(nodes, StringName("skill_key_%d" % i), skill_key(slots[i]))
		var icon: Node = nodes.get(StringName("skill_icon_%s" % slots[i]))
		if icon != null and player != null and is_instance_valid(player):
			var cdv: Vector2 = player.call(&"skill_cooldown", slots[i])
			icon.call(&"set_cooldown", cdv.x, cdv.y)
	_set_label(nodes, &"skill_key_3", skill_key(&"burst"))
	var burst_icon: Node = nodes.get(&"skill_icon_burst")
	if burst_icon != null:
		burst_icon.call(&"set_charge", burst / 100.0)
	_fill_skill_icons(nodes)


## Skill art follows the bound player hero; jump / interact use fixed icons.
func _fill_skill_icons(nodes: Dictionary) -> void:
	for slot in ICON_SLOTS:
		var node: Node = nodes.get(StringName("skill_icon_%s" % slot))
		if node != null:
			node.call(&"set_icon", SquadIcons.skill_icon(player, slot))
	for fixed in [&"jump", &"interact"]:
		var node: Node = nodes.get(StringName("skill_icon_%s" % fixed))
		if node != null:
			node.call(&"set_icon", SquadIcons.icon(fixed))


func _health_pct(hero: Node) -> float:
	if hero == null or not is_instance_valid(hero):
		return 0.0
	return clampf(float(hero.get(&"health")) / maxf(float(hero.call(&"max_health")), 1.0), 0.0, 1.0) * 100.0


func _shield_pct(hero: Node) -> float:
	if hero == null or not is_instance_valid(hero):
		return 0.0
	var cap: float = maxf(float(hero.call(&"max_health")) * float(hero.call(&"stat", &"shield")), 1.0)
	return clampf(float(hero.get(&"shield")) / cap, 0.0, 1.0) * 100.0


func _hero_line(hero: Node) -> String:
	if hero == null or not is_instance_valid(hero):
		return ""
	var mark: String = GameText.text("squad.hud.bot_mark", "[AI]", {}).strip_edges() + " " if bool(hero.get(&"is_bot")) else ""
	return "%s%s" % [mark, _hero_name_state(hero)]


## Name and state of a hero row without the bot marker (that is a separate badge in both HUDs).
func _hero_name_state(hero: Node) -> String:
	if hero == null or not is_instance_valid(hero):
		return ""
	var data: Resource = hero.get(&"data") as Resource
	var name_text: String = String(data.call(&"display_text")) if data != null else String(hero.get(&"hero_id"))
	var state: String = "%d%%" % int(round(_health_pct(hero)))
	if bool(hero.call(&"is_downed")):
		state = GameText.text("squad.hud.downed", "Down {seconds}s", {"seconds": int(ceil(float(hero.get(&"downed_left"))))})
	elif not bool(hero.call(&"is_alive")):
		state = GameText.text("squad.hud.dead", "Dead", {})
	return "%s  %s" % [name_text, state]


func _set_label(nodes: Dictionary, name: StringName, value: String) -> void:
	var node: Node = nodes.get(name)
	if node is Label:
		(node as Label).text = value


func _set_value(nodes: Dictionary, name: StringName, value: float) -> void:
	var node: Node = nodes.get(name)
	if node is ProgressBar:
		(node as ProgressBar).value = value


## Composed text of a bound slot on HUD `index` (0 mobile, 1 PC), for checks.
func slot_text(index: int, id: StringName) -> String:
	if index < 0 or index >= _huds.size():
		return ""
	var texts: Dictionary = _huds[index]["texts"]
	return String(texts.get(id, ""))


# --- Text composition --------------------------------------------------------------------------

## Upgrade count summary ("强化 N"), from the run state's upgrade stacks.
func upgrades_text() -> String:
	return GameText.text("squad.hud.upgrades", "Upgrades {count}", {"count": upgrade_count()})


## Total upgrade stacks of the run.
func upgrade_count() -> int:
	var total: int = 0
	if run_state != null and is_instance_valid(run_state):
		var stacks: Dictionary = run_state.get(&"upgrades") as Dictionary
		for id in stacks.keys():
			total += int(stacks[id])
	return total


static func threat_name(tier: int) -> String:
	match tier:
		1:
			return GameText.text("squad.threat.hard", "Hard", {})
		2:
			return GameText.text("squad.threat.nightmare", "Nightmare", {})
		3:
			return GameText.text("squad.threat.chaos", "Runaway", {})
	return GameText.text("squad.threat.normal", "Normal", {})


## D36-READ: the run difficulty picked on the hero select screen (same names as there).
static func difficulty_text(id: StringName) -> String:
	var name: String = GameText.text("squad.difficulty.standard", "Standard", {})
	match id:
		&"casual":
			name = GameText.text("squad.difficulty.casual", "Casual", {})
		&"hardcore":
			name = GameText.text("squad.difficulty.hardcore", "Hardcore", {})
	return GameText.text("squad.hud.run_difficulty", "Difficulty {name}", {"name": name})


func objective_text() -> String:
	var lines: PackedStringArray = [objective.text()]
	var done: Array[StringName] = objective.done_steps
	var main: StringName = objective.main_step()
	if SquadObjectiveState.PANEL_STEPS.has(main) or main == SquadObjectiveState.STEP_ENTER:
		for step in SquadObjectiveState.PANEL_STEPS:
			var mark: String = "✓" if done.has(step) else ("▶" if step == main else "·")
			lines.append("%s %s" % [mark, SquadObjectiveState.panel_text(step)])
	return "\n".join(lines)


func party_text() -> String:
	var lines: PackedStringArray = []
	for hero in heroes:
		if hero == null or not is_instance_valid(hero):
			continue
		lines.append(_hero_line(hero))
	return "\n".join(lines)


func status_text() -> String:
	if player == null or not is_instance_valid(player):
		return ""
	return GameText.text("squad.hud.status", "HP {hp}/{max}  Shield {shield}  Burst {burst}%", {
		"hp": int(float(player.get(&"health"))), "max": int(float(player.call(&"max_health"))),
		"shield": int(float(player.get(&"shield"))), "burst": int(float(player.call(&"burst_value")))})


func skills_text() -> String:
	if player == null or not is_instance_valid(player):
		return ""
	var parts: PackedStringArray = []
	for slot in [&"secondary", &"mobility", &"utility"]:
		var cd: Vector2 = player.call(&"skill_cooldown", slot)
		parts.append("%s %s" % [skill_key(slot), "✓" if cd.x <= 0.0 else "%.1f" % cd.x])
	var burst: float = float(player.call(&"burst_value"))
	parts.append("%s %s" % [skill_key(&"burst"), "✓" if burst >= 100.0 else "%d%%" % int(burst)])
	return "  ".join(parts)


static func skill_key(slot: StringName) -> String:
	match slot:
		&"secondary":
			return GameText.text("squad.key.secondary", "RMB", {})
		&"mobility":
			return "Shift"
		&"utility":
			return "E"
		&"burst":
			return "Q"
	return ""


# --- World marker and off-screen arrow ---------------------------------------------------------

func _update_marker() -> void:
	if _marker == null:
		return
	var has_target: bool = objective.has_target() and camera != null and is_instance_valid(camera)
	if not has_target:
		_marker.visible = false
		_arrow.visible = false
		return
	_apply_marker_tint(objective.step == SquadObjectiveState.STEP_REVIVE)
	var world: Vector3 = objective.target_position() + Vector3.UP * 3.0
	var view: Rect2 = _marker.get_parent().get_viewport().get_visible_rect()
	var behind: bool = camera.is_position_behind(world)
	var screen: Vector2 = camera.unproject_position(world)
	var on_screen: bool = not behind and view.grow(-arrow_margin).has_point(screen)
	if on_screen:
		_marker.visible = true
		_arrow.visible = false
		_marker.position = screen - _marker.size * 0.5
		var dist: float = camera.global_position.distance_to(world)
		_marker.text = "◆ %dm" % int(dist)
		return
	_marker.visible = false
	_arrow.visible = true
	var center: Vector2 = view.size * 0.5
	var dir: Vector2 = screen - center
	if behind:
		dir = -dir
	if dir.length() < 0.01:
		dir = Vector2.DOWN
	dir = dir.normalized()
	var half: Vector2 = center - Vector2(arrow_margin, arrow_margin)
	var scale: float = minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	_arrow.position = center + dir * scale - _arrow.size * 0.5
	_arrow.rotation = dir.angle()


## Recruit / danger tint for the world marker and off-screen arrow (D-22: only danger is red).
func _apply_marker_tint(revive: bool) -> void:
	if revive == _marker_revive:
		return
	_marker_revive = revive
	var color: Color = Color("#e85663") if revive else Color("#d9f4f6")
	_marker.add_theme_color_override(&"font_color", color)
	_arrow.add_theme_color_override(&"font_color", color)


## Screen-space direction of the off-screen arrow (checks), or Vector2.ZERO when hidden.
func arrow_direction() -> Vector2:
	return Vector2.from_angle(_arrow.rotation) if _arrow != null and _arrow.visible else Vector2.ZERO


## True while the marker and arrow use the red revive tint (checks).
func marker_is_revive() -> bool:
	return _marker_revive


func marker_visible() -> bool:
	return _marker != null and _marker.visible


func arrow_visible() -> bool:
	return _arrow != null and _arrow.visible


static func _make_label(parent: Node, text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override(&"outline_size", 6)
	parent.add_child(label)
	return label

extends Control
class_name HeroPortrait
## Round hero portrait with an expression state machine (SQ-HUD), used by the party rows and the
## bottom-centre player status. Presentation only: it reads the hero node and the shared event buses
## and never writes gameplay state.
##
## Expressions come from `res://assets/portraits/<hero>/<name>.png` (露特 root / 魅影 sudo shipped;
## 代蒙 daemon / 帕琪 patch by SQ-PORT). Missing files downgrade to the hero's class colour on the
## disc with no art, and the result section records it.
##
## State priority: 阵亡 dead > 倒地 pain > 胜利 victory > 爆发 berserk > 击杀 kill (1.2 s) >
## 受击 hit (0.35 s) > 低血 low (HP < 35%) > 瞄准 focus (aiming) > 待机 idle (+ blink).
## The damage overlay dmg_1..dmg_4 follows portrait.json health_tiers.

const EXPRESSION_DIR := "res://assets/portraits/"
const BLINK_MIN := 2.6
const BLINK_MAX := 5.2
const BLINK_TIME := 0.12
const HIT_TIME := 0.35
const KILL_TIME := 1.2
const LOW_RATIO := 0.35
## HP ratio band -> overlay file (highest band whose threshold the ratio is at or above).
const DMG_TIERS: Array = [[0.8, ""], [0.6, "dmg_1"], [0.4, "dmg_2"], [0.2, "dmg_3"], [-1.0, "dmg_4"]]

@export var ring_color: Color = Color("#fcd01b")
@export var ring_width: float = 3.0
@export var fallback_color: Color = Color("#3a3f47")

var hero: Node = null
var hero_id: StringName = &""
var _state: StringName = &"idle"
var _blink_left: float = 3.0
var _blink_on: bool = false
var _blink_hold: float = 0.0
var _flash_expr: StringName = &""
var _flash_left: float = 0.0
var _victory: bool = false
var _cache: Dictionary = {}
## Applied (hero id, expression, damage tier) so the art is set once per change (and once after the
## first bind, when the initial idle key still matches).
var _applied_key: String = ""
## Event buses resolved at runtime: autoload names are not available when check scripts precompile
## the project (see AGENTS.md), so reach them through the tree instead of by global identifier.
var _squad_events: Node = null
var _combat_events: Node = null

@onready var _disc: Panel = $Disc
@onready var _art: TextureRect = $Art
@onready var _overlay: TextureRect = $Overlay
@onready var _ring: Panel = $Ring


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blink_left = randf_range(BLINK_MIN, BLINK_MAX)
	_style_disc()
	_squad_events = get_node_or_null("/root/SquadEvents")
	_combat_events = get_node_or_null("/root/CombatEvents")
	_wire(_squad_events, &"hero_damaged", _on_damaged)
	_wire(_squad_events, &"hero_downed", _on_downed)
	_wire(_squad_events, &"hero_revived", _on_revived)
	_wire(_squad_events, &"hero_died", _on_died)
	_wire(_squad_events, &"burst_started", _on_burst)
	_wire(_squad_events, &"run_won", _on_run_won)
	_wire(_combat_events, &"enemy_killed", _on_enemy_killed)
	_refresh()


func _exit_tree() -> void:
	_unwire(_squad_events, &"hero_damaged", _on_damaged)
	_unwire(_squad_events, &"hero_downed", _on_downed)
	_unwire(_squad_events, &"hero_revived", _on_revived)
	_unwire(_squad_events, &"hero_died", _on_died)
	_unwire(_squad_events, &"burst_started", _on_burst)
	_unwire(_squad_events, &"run_won", _on_run_won)
	_unwire(_combat_events, &"enemy_killed", _on_enemy_killed)


## Connect a bus signal found by name (autoload members are not reachable as typed properties).
func _wire(node: Node, sig_name: StringName, cb: Callable) -> void:
	if node == null:
		return
	var sig: Variant = node.get(sig_name)
	if sig is Signal:
		(sig as Signal).connect(cb)


func _unwire(node: Node, sig_name: StringName, cb: Callable) -> void:
	if node == null:
		return
	var sig: Variant = node.get(sig_name)
	if sig is Signal and (sig as Signal).is_connected(cb):
		(sig as Signal).disconnect(cb)


## Attach a SquadHero (expression source and class colour), or null to clear.
func bind_hero(h: Node) -> void:
	hero = h
	hero_id = &""
	if h != null and is_instance_valid(h):
		hero_id = StringName(str(h.get(&"hero_id")))
		var data: Resource = h.get(&"data") as Resource
		if data != null:
			fallback_color = data.get(&"color")
	_refresh()


func _process(delta: float) -> void:
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_flash_expr = &""
	if _blink_hold > 0.0:
		_blink_hold -= delta
		if _blink_hold <= 0.0:
			_blink_on = false
			_blink_left = randf_range(BLINK_MIN, BLINK_MAX)
	elif _state == &"idle" and _flash_expr == &"":
		_blink_left -= delta
		if _blink_left <= 0.0:
			_blink_on = true
			_blink_hold = BLINK_TIME
	_refresh()


func _refresh() -> void:
	var expr: StringName = _expression()
	_state = expr
	var tier: String = _tier_file(_hp_ratio())
	var key: String = "%s|%s|%s" % [hero_id, expr, tier]
	if key == _applied_key:
		return
	_applied_key = key
	_apply_expression()
	_apply_overlay(tier)


func _expression() -> StringName:
	if hero == null or not is_instance_valid(hero):
		return _flash_expr if _flash_expr != &"" else &"idle"
	if not bool(hero.call(&"is_alive")):
		return &"dead"
	if bool(hero.call(&"is_downed")):
		return &"pain"
	if _victory:
		return &"victory"
	if bool(hero.call(&"is_overclocked")):
		return &"berserk"
	if _flash_expr != &"":
		return _flash_expr
	if _hp_ratio() < LOW_RATIO:
		return &"low"
	if bool(hero.call(&"is_aiming")):
		return &"focus"
	return &"idle_blink" if _blink_on else &"idle"


func _hp_ratio() -> float:
	if hero == null or not is_instance_valid(hero):
		return 1.0
	return clampf(float(hero.get(&"health")) / maxf(float(hero.call(&"max_health")), 1.0), 0.0, 1.0)


func _apply_expression() -> void:
	var tex: Texture2D = _tex(String(_state))
	_art.texture = tex
	_art.visible = tex != null
	_set_disc_color(fallback_color if tex == null else Color(0.06, 0.07, 0.09, 0.9))


## Damage-overlay file for a HP ratio (portrait.json health_tiers).
func _tier_file(ratio: float) -> String:
	for band in DMG_TIERS:
		if ratio >= float(band[0]):
			return String(band[1])
	return ""


func _apply_overlay(name_file: String) -> void:
	var tex: Texture2D = _tex(name_file) if name_file != "" else null
	_overlay.texture = tex
	_overlay.visible = tex != null


func _tex(name: String) -> Texture2D:
	if name == "" or hero_id == &"":
		return null
	var path: String = "%s%s/%s.png" % [EXPRESSION_DIR, hero_id, name]
	if _cache.has(path):
		return _cache[path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		tex = res as Texture2D
	_cache[path] = tex
	return tex


func _style_disc() -> void:
	var disc := StyleBoxFlat.new()
	disc.bg_color = Color(0.06, 0.07, 0.09, 0.9)
	disc.set_corner_radius_all(64)
	disc.anti_aliasing = true
	_disc.add_theme_stylebox_override("panel", disc)
	var ring := StyleBoxFlat.new()
	ring.bg_color = Color(0, 0, 0, 0)
	ring.border_color = ring_color
	ring.set_border_width_all(int(ring_width))
	ring.set_corner_radius_all(64)
	ring.anti_aliasing = true
	_ring.add_theme_stylebox_override("panel", ring)


func _set_disc_color(color: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(64)
	sb.anti_aliasing = true
	_disc.add_theme_stylebox_override("panel", sb)


func _flash(name: StringName, seconds: float) -> void:
	_flash_expr = name
	_flash_left = seconds


func _is_mine(node: Node) -> bool:
	return hero != null and is_instance_valid(hero) and node == hero


func _on_damaged(h: Node3D, _amount: float, _from: Vector3) -> void:
	if _is_mine(h):
		_flash(&"hit", HIT_TIME)


func _on_downed(h: Node3D) -> void:
	if _is_mine(h):
		_flash(&"", 0.0)


func _on_revived(_h: Node3D, _by: Node3D) -> void:
	pass


func _on_died(h: Node3D) -> void:
	if _is_mine(h):
		_flash(&"", 0.0)


func _on_burst(h: Node3D) -> void:
	if _is_mine(h):
		_flash(&"berserk", 0.5)


func _on_run_won(_stats: Dictionary) -> void:
	_victory = true


func _on_enemy_killed(_enemy: Node3D, info: HitInfo) -> void:
	if info != null and info.attacker != null and _is_mine(info.attacker):
		_flash(&"kill", KILL_TIME)

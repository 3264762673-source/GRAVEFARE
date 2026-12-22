extends Control
## Hero selection for hero-squad mode (minimum usable version; SQ-HUD refines the look).
## Four hero cards (name, class, portrait or class colour block), three difficulties, two AI
## teammates (defaults from BotBrain.default_bot_ids, each can be cycled), and 「开始清理」.
## Emits `confirmed(hero_ids, difficulty)`; SquadRoot spawns the heroes and starts the run.
## Layout lives in HeroSelect.tscn; this script fills texts and reacts to presses.

signal confirmed(hero_ids: Array[StringName], difficulty: StringName)

const HERO_IDS: Array[StringName] = [&"root", &"sudo", &"daemon", &"patch"]
const DIFFICULTIES: Array[StringName] = [&"casual", &"standard", &"hardcore"]
const BOT_BRAIN_PATH := "res://game/squad/bots/bot_brain.gd"

## hero id -> HeroData (names, colours).
@export var hero_data: Dictionary = {}
## hero id -> portrait texture (heroes without one show their class colour block).
@export var portraits: Dictionary = {}

var selected: StringName = &"root"
var difficulty: StringName = &"standard"
var teammates: Array[StringName] = [&"patch", &"daemon"]

@onready var _cards: HBoxContainer = %Cards
@onready var _difficulty_row: HBoxContainer = %DifficultyRow
@onready var _mate_buttons: Array[Button] = [%Mate1, %Mate2]
@onready var _start: Button = %StartButton
@onready var _title: Label = %Title
@onready var _detail: Label = %Detail


func _ready() -> void:
	_title.text = GameText.text("squad.select.title", "Choose your cleaner", {})
	_start.text = GameText.text("squad.select.start", "Start cleanup", {})
	_load_missing_portraits()
	_start.pressed.connect(_on_start)
	for i in _mate_buttons.size():
		_mate_buttons[i].pressed.connect(_cycle_mate.bind(i))
	for i in HERO_IDS.size():
		var card: Button = _cards.get_child(i) as Button
		card.pressed.connect(select_hero.bind(HERO_IDS[i]))
	for i in DIFFICULTIES.size():
		var b: Button = _difficulty_row.get_child(i) as Button
		b.pressed.connect(select_difficulty.bind(DIFFICULTIES[i]))
	GameText.language_changed.connect(_refresh)
	select_hero(selected)
	_start.grab_focus.call_deferred()


## Fill any hero card without a scene-wired portrait: prefer the SQ-PORT selection bust
## `assets/portraits/<id>/select.png`, fall back to the full `idle.png` (root/sudo), then to the
## hero's class colour block. Portrait paths: root `assets/portraits/root/idle.png`,
## sudo `assets/portraits/sudo/idle.png`, daemon/patch `assets/portraits/{daemon,patch}/select.png`.
func _load_missing_portraits() -> void:
	for id in HERO_IDS:
		if portraits.get(id) != null:
			continue
		for candidate in ["select", "idle"]:
			var path: String = "res://assets/portraits/%s/%s.png" % [id, candidate]
			if not ResourceLoader.exists(path):
				continue
			var res: Resource = load(path)
			if res is Texture2D:
				portraits[id] = res
				break


func select_hero(id: StringName) -> void:
	selected = id
	var script: Script = load(BOT_BRAIN_PATH)
	var defaults: Array = script.call(&"default_bot_ids", id)
	teammates.clear()
	for mate in defaults:
		teammates.append(StringName(mate))
	_refresh()


func select_difficulty(id: StringName) -> void:
	difficulty = id
	_refresh()


func hero_ids() -> Array[StringName]:
	var ids: Array[StringName] = [selected]
	ids.append_array(teammates)
	return ids


func _cycle_mate(index: int) -> void:
	var current: int = HERO_IDS.find(teammates[index])
	for step in range(1, HERO_IDS.size() + 1):
		var candidate: StringName = HERO_IDS[(current + step) % HERO_IDS.size()]
		if candidate != selected and not teammates.has(candidate):
			teammates[index] = candidate
			break
	_refresh()


func _on_start() -> void:
	confirmed.emit(hero_ids(), difficulty)


static func hero_name(id: StringName, data: Resource) -> String:
	# One default per key: HeroData owns the name, its key and its default text.
	return String(data.call(&"display_text")) if data != null else String(id)


static func class_name_of(id: StringName) -> String:
	match id:
		&"root":
			return GameText.text("squad.class.root", "Firewall warrior", {})
		&"sudo":
			return GameText.text("squad.class.sudo", "Agile hunter", {})
		&"daemon":
			return GameText.text("squad.class.daemon", "Heavy gunner", {})
		&"patch":
			return GameText.text("squad.class.patch", "Battle medic", {})
	return ""


static func difficulty_name(id: StringName) -> String:
	match id:
		&"casual":
			return GameText.text("squad.difficulty.casual", "Casual", {})
		&"hardcore":
			return GameText.text("squad.difficulty.hardcore", "Hardcore", {})
	return GameText.text("squad.difficulty.standard", "Standard", {})


func _refresh(_lang: String = "") -> void:
	for i in HERO_IDS.size():
		var id: StringName = HERO_IDS[i]
		var card: Button = _cards.get_child(i) as Button
		var data: Resource = hero_data.get(id) as Resource
		(card.get_node("Box/Name") as Label).text = hero_name(id, data)
		(card.get_node("Box/Class") as Label).text = class_name_of(id)
		var art: TextureRect = card.get_node("Box/Art/Portrait") as TextureRect
		var block: ColorRect = card.get_node("Box/Art/ColorBlock") as ColorRect
		var tex: Texture2D = portraits.get(id) as Texture2D
		art.texture = tex
		art.visible = tex != null
		block.visible = tex == null
		if data != null:
			block.color = data.get(&"color")
		card.button_pressed = id == selected
		card.modulate = Color.WHITE if id == selected else Color(0.75, 0.75, 0.8)
	for i in DIFFICULTIES.size():
		var b: Button = _difficulty_row.get_child(i) as Button
		b.text = difficulty_name(DIFFICULTIES[i])
		b.button_pressed = DIFFICULTIES[i] == difficulty
	for i in _mate_buttons.size():
		var mate: StringName = teammates[i]
		_mate_buttons[i].text = GameText.text("squad.select.mate", "Teammate {index}: {name} (AI)", {"index": i + 1, "name": hero_name(mate, hero_data.get(mate) as Resource)})
	_detail.text = GameText.text("squad.select.detail", "{name} · {klass} · Difficulty: {difficulty}", {"name": hero_name(selected, hero_data.get(selected) as Resource), "klass": class_name_of(selected), "difficulty": difficulty_name(difficulty)})

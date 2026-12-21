extends Node
## Run-wide state (Autoload "GameState"): chosen protagonist, current level and run statistics.
## Gameplay code writes it; presentation (HUD, portrait, results) reads it and never writes back.

signal protagonist_changed(id: StringName)
signal stats_changed()
signal keys_changed()
signal chapter_changed(chapter: int)
## Short player-facing notices (secret found, access denied, tutorial hints). The HUD shows them.
signal notice(key: StringName, text: String)
## The HUD retains the template while a card is visible or queued.
signal notice_requested(key: StringName, default_text: String, params: Dictionary)

## Per-protagonist presentation. Both share identical gameplay numbers (design.md D-07).
const PROTAGONISTS: Dictionary = {
	&"root": {
		"name": "ROOT",
		"portrait_dir": "res://assets/portraits/root/",
		"hand_scene": "res://assets/models/HAND-ROOT/HAND-ROOT.tscn",
	},
	&"sudo": {
		"name": "SUDO",
		"portrait_dir": "res://assets/portraits/sudo/",
		"hand_scene": "res://assets/models/HAND-SUDO/HAND-SUDO.tscn",
	},
}

var protagonist: StringName = &"root"
var level_id: StringName = &"c1_m1"
var chapter: int = 1
## Presentation preset of the current chapter (ChapterTheme); HUD and menus read it.
var chapter_theme: Resource

var kills: int = 0
var kills_total: int = 0
var secrets: int = 0
var secrets_total: int = 0
var treasure: int = 0
var treasure_total: int = 0
var run_time: float = 0.0
## Score shown in the chapter-2 status bar and on the results (kills, treasure, secrets).
var score: int = 0
## Access tokens held in the current level: {&"red": true}.
var keys: Dictionary = {}
## One-time tutorial hints already shown this session ({&"close_kill": true}).
var hints_seen: Dictionary = {}


func set_protagonist(id: StringName) -> void:
	if not PROTAGONISTS.has(id):
		push_warning("GameState: unknown protagonist %s" % id)
		return
	protagonist = id
	protagonist_changed.emit(id)


func protagonist_info() -> Dictionary:
	return PROTAGONISTS[protagonist]


## Called by the game root when a level loads; announces chapter changes to presentation.
func set_chapter_theme(theme: Resource) -> void:
	chapter_theme = theme
	var new_chapter: int = int(theme.get("chapter")) if theme != null else chapter
	chapter = new_chapter
	chapter_changed.emit(new_chapter)


## Called by the game root when a level (re)starts; totals come from the loaded level.
func reset_run(level: StringName, chapter_index: int, kills_in_level: int, secrets_in_level: int, treasure_in_level: int) -> void:
	level_id = level
	chapter = chapter_index
	kills = 0
	secrets = 0
	treasure = 0
	run_time = 0.0
	score = 0
	kills_total = kills_in_level
	secrets_total = secrets_in_level
	treasure_total = treasure_in_level
	keys = {}
	keys_changed.emit()
	stats_changed.emit()


func add_kill() -> void:
	kills += 1
	score += 100
	stats_changed.emit()


func add_secret() -> void:
	secrets += 1
	score += 1000
	stats_changed.emit()


func add_treasure() -> void:
	treasure += 1
	stats_changed.emit()


## Optional encounters add their budgets only when entered or unlocked.
func register_enemies(amount: int) -> void:
	kills_total += maxi(0, amount)
	stats_changed.emit()


func register_treasure(amount: int) -> void:
	treasure_total += maxi(0, amount)
	stats_changed.emit()


func add_score(amount: int) -> void:
	score += amount
	stats_changed.emit()


func give_key(color: StringName) -> void:
	keys[color] = true
	keys_changed.emit()


func has_key(color: StringName) -> bool:
	return bool(keys.get(color, false))


func has_seen_hint(hint: StringName) -> bool:
	return bool(hints_seen.get(hint, false))


func mark_hint(hint: StringName) -> void:
	hints_seen[hint] = true


## Show a localized notice. `params` fills {placeholders} in the text.
func notify(key: StringName, default_text: String, params: Dictionary) -> void:
	notice_requested.emit(key, default_text, params)
	notice.emit(key, GameText.notice_text(key, default_text, params))


func snapshot() -> Dictionary:
	return {
		"level_id": level_id,
		"kills": kills, "kills_total": kills_total,
		"secrets": secrets, "secrets_total": secrets_total,
		"treasure": treasure, "treasure_total": treasure_total,
		"time": run_time,
		"score": score,
	}

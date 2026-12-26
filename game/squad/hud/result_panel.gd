extends Control
## Minimal failure / ending summary (SQ-INT; SQ-HUD refines). Reads the stats dictionaries of
## SquadEvents.run_failed / run_won and offers 「再来一次」(same squad and difficulty from map 1,
## D-36; keyboard focus starts here) and 「返回主菜单」. Layout lives in ResultPanel.tscn.

signal menu_requested
signal retry_requested

@onready var _title: Label = %ResultTitle
@onready var _body: Label = %ResultBody
@onready var _menu: Button = %MenuButton
@onready var _retry: Button = %RetryButton


func _ready() -> void:
	visible = false
	_menu.text = GameText.text("squad.result.menu", "Main menu", {})
	_menu.pressed.connect(func() -> void: menu_requested.emit())
	_retry.text = GameText.text("squad.result.retry", "Try again", {})
	_retry.pressed.connect(func() -> void: retry_requested.emit())
	SquadEvents.run_failed.connect(show_failed)
	SquadEvents.run_won.connect(show_won)


func show_failed(stats: Dictionary) -> void:
	_title.text = GameText.text("squad.result.failed", "Squad wiped out", {})
	var lines: PackedStringArray = []
	var killer: String = String(stats.get("killer_name", ""))
	if killer != "":
		lines.append(GameText.text("squad.result.killer", "Downed by: {name}", {"name": killer}))
	lines.append(_common(stats))
	var upgrades: String = _upgrades_line(stats)
	if upgrades != "":
		lines.append(upgrades)
	lines.append(String(stats.get("advice", "")))
	_body.text = "\n".join(lines)
	_open()


func show_won(stats: Dictionary) -> void:
	_title.text = GameText.text("squad.result.won", "Cleanup complete!", {})
	var lines: PackedStringArray = [_common(stats)]
	lines.append_array(_map_lines(stats))
	var mvp: String = String(stats.get("mvp_hero", ""))
	if mvp != "":
		lines.append(GameText.text("squad.result.mvp", "MVP: {name}", {"name": _hero_label(mvp)}))
	lines.append(GameText.text("squad.result.closing", "All four maps and the Algorithm Core are cleared; the network is quiet again, for a while.", {}))
	_body.text = "\n".join(lines)
	_open()


func _common(stats: Dictionary) -> String:
	var seconds: int = int(float(stats.get("elapsed", 0.0)))
	return GameText.text("squad.result.summary", "Reached map {map} · Time {time} · Kills {kills} · Upgrades {upgrades}", {
		"map": int(stats.get("map_index", 1)), "time": "%02d:%02d" % [seconds / 60, seconds % 60],
		"kills": int(stats.get("kills", 0)), "upgrades": int(stats.get("upgrade_count", 0))})


## One line per finished map (design §6 ending: 逐图记录).
func _map_lines(stats: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	var maps: Array = stats.get("maps", []) as Array
	for entry in maps:
		var row: Dictionary = entry as Dictionary
		var seconds: int = int(float(row.get("seconds", 0.0)))
		out.append(GameText.text("squad.result.map_line", "Map {index} {name} · Time {time} · Chests {chests}", {
			"index": int(row.get("index", 0)), "name": _map_name(String(row.get("map_id", ""))),
			"time": "%02d:%02d" % [seconds / 60, seconds % 60], "chests": int(row.get("chests", 0))}))
	return out


## Acquired upgrades for the failure screen (design §6: 获得的强化).
func _upgrades_line(stats: Dictionary) -> String:
	var stacks: Dictionary = stats.get("upgrades", {}) as Dictionary
	if stacks.is_empty():
		return ""
	var parts: PackedStringArray = []
	for id in stacks.keys():
		var count: int = int(stacks[id])
		var name_text: String = UpgradeCatalog.display_name(StringName(id))
		parts.append(name_text if count <= 1 else "%s x%d" % [name_text, count])
	return GameText.text("squad.result.upgrades", "Upgrades: {list}", {"list": ", ".join(parts)})


## Hero name plus class for the MVP line (design §6: MVP 职业).
func _hero_label(hero_id: String) -> String:
	var data: Resource = load("res://game/squad/data/heroes/%s.tres" % hero_id) if ResourceLoader.exists("res://game/squad/data/heroes/%s.tres" % hero_id) else null
	var name_text: String = String(data.call(&"display_text")) if data != null else hero_id
	var klass: String = _hero_class(hero_id)
	return "%s（%s）" % [name_text, klass] if klass != "" else name_text


static func _hero_class(hero_id: String) -> String:
	match hero_id:
		"root":
			return GameText.text("squad.class.root", "Firewall warrior", {})
		"sudo":
			return GameText.text("squad.class.sudo", "Agile hunter", {})
		"daemon":
			return GameText.text("squad.class.daemon", "Heavy gunner", {})
		"patch":
			return GameText.text("squad.class.patch", "Battle medic", {})
	return ""


static func _map_name(map_id: String) -> String:
	match map_id:
		# Map01Neon.tscn carries no map_id, so RunFlow falls back to the sequence id map01_neon.
		"neon_city", "map01_neon":
			return GameText.text("squad.map01", "Neon Net City", {})
		"data_port":
			return GameText.text("squad.map02", "Industrial Data Port", {})
		"forum_garden", "garden":
			return GameText.text("squad.map03", "Fairy Forum Garden", {})
		"junkyard":
			return GameText.text("squad.map04", "Wasteland Junkyard", {})
		"arena_core":
			return GameText.text("squad.arena", "Algorithm Core", {})
	return map_id


func _open() -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_retry.grab_focus.call_deferred()

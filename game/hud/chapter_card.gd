extends Button
## One chapter card in the main menu: chapter title, art theme, a one-line mission brief and the
## par time. The layout lives in ChapterCard.tscn so it stays editable; this script only fills
## data and exposes read-only accessors for the menu and checks. Gameplay never reads this node.

var entry: Dictionary = {}

@onready var _title: Label = %CardTitle
@onready var _theme: Label = %CardTheme
@onready var _brief: Label = %CardBrief
@onready var _par: Label = %CardPar


func _ready() -> void:
	GameText.language_changed.connect(_apply)
	if not entry.is_empty():
		_apply()


## Fill the card from one entry of the menu's exported `maps` array.
func setup(map_entry: Dictionary) -> void:
	entry = map_entry
	if is_node_ready():
		_apply()


func _apply() -> void:
	if entry.is_empty():
		return
	var prefix: String = "classic." + String(entry.get("id", "map")) + "."
	name = "Card_%s" % String(entry.get("id", "map"))
	text = ""
	_title.text = GameText.text(prefix + "title", String(entry.get("title", "")))
	(
			_theme.text
	) = GameText.text("menu.card_theme", "Theme: {theme}", { "theme": GameText.text(prefix + "theme", String(entry.get("theme", "—"))) })
	_brief.text = GameText.text(prefix + "brief", String(entry.get("brief", "")))
	(
			_par.text
	) = GameText.text(
			"menu.card_par",
			"Par {time}",
			{ "time": format_time(float(entry.get("par", 0.0))) }
	)
	theme_type_variation = &"PrimaryButton" if bool(entry.get("enabled", true)) else &""


func map_id() -> String:
	return String(entry.get("id", ""))


func title_text() -> String:
	return _title.text


func theme_text() -> String:
	return _theme.text


func brief_text() -> String:
	return _brief.text


func par_text() -> String:
	return _par.text


func par_seconds() -> float:
	return float(entry.get("par", 0.0))


func start_mark() -> Control:
	return get_node_or_null("StartMark") as Control


## Same mm:ss formatting as the results screen; kept local so the card never depends on menus.gd.
static func format_time(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]

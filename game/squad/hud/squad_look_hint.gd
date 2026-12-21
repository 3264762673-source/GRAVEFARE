class_name SquadLookHint
extends Control
## "Click to look" hint of the desktop squad HUD (D36-READ item 5, PT-D36: four mouse-look shots were
## identical because desktop look needs the pointer captured first — squad_desktop_input.gd
## `_pointer_ready()` — and clicking 「开始清理」 is consumed by the menu, so the pointer is still free
## when the run starts). While a run is on, the PC HUD is the visible variant, desktop input is not
## blocked and the mouse is not captured, a small SquadGuide-style card under the screen centre says
## 「点击画面锁定鼠标以转动视角」. Capturing hides it; Esc releases the pointer and it shows again.
## Never shown on mobile or headless. Independent node under HudLayer, mouse ignored, no focus.

@export var desktop_input_path: NodePath = ^"../../Input/DesktopInput"
@export var pc_hud_path: NodePath = ^"../SquadHudPc"

@onready var _card: PanelContainer = %Card
@onready var _icon: HintIcon = %Icon
@onready var _text: Label = %Text


func _enter_tree() -> void:
	add_to_group(&"squad_look_hint")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	_icon.set_kind(&"look")
	_icon.set_tint(HintIcon.CYAN)
	_card.visible = false
	GameText.language_changed.connect(_refresh_text)
	_refresh_text()


func _exit_tree() -> void:
	if GameText.language_changed.is_connected(_refresh_text):
		GameText.language_changed.disconnect(_refresh_text)


## True when the platform can show the hint at all (desktop with a real display).
static func display_allows() -> bool:
	return DisplayServer.get_name() != "headless" and not OS.has_feature("mobile")


func showing() -> bool:
	return _card.visible and is_visible_in_tree()


func text() -> String:
	return _text.text


func _process(_delta: float) -> void:
	var want: bool = _wanted()
	if _card.visible != want:
		_card.visible = want


func _wanted() -> bool:
	if not display_allows() or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return false
	var pc: CanvasItem = get_node_or_null(pc_hud_path) as CanvasItem
	if pc != null and not pc.is_visible_in_tree():
		return false
	var desk: Node = get_node_or_null(desktop_input_path)
	if desk == null or bool(desk.get(&"blocked")):
		return false
	var hero: Node = desk.get(&"hero") as Node
	if hero == null or not is_instance_valid(hero) or not hero.is_inside_tree():
		return false
	return StringName(str(hero.get(&"input_owner"))) == &"desktop"


func _refresh_text() -> void:
	_text.text = GameText.text("squad.hud.click_to_look", "Click the screen to lock the mouse and look around", {})

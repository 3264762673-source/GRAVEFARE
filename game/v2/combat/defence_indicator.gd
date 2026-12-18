extends Control
## Small defence status under the crosshair (docs/design_v2.md §16.5): shield while blocking,
## bright shield flash during the parry window, a thin ring while the dodge cools down. Reads the
## player (group "player") every frame; hidden outside V2 missions (defence_enabled false).

const DefenceIcons = preload("res://game/v2/combat/defence_icons.gd")

@export var icon_px: int = 26
@export var ring_radius: float = 17.0
@export var block_color: Color = Color(0.85, 0.9, 1.0, 0.85)
@export var parry_color: Color = Color(0.45, 0.8, 1.0, 1.0)
@export var ring_color: Color = Color(0.55, 0.95, 1.0, 0.85)
@export var ready_color: Color = Color(1, 1, 1, 0.18)

var player: Node
## Last drawn state, for checks: "idle", "block", "parry"; dodge ring fraction 0..1.
var shown_state: StringName = &"idle"
var shown_ring: float = 0.0
var _parry_flash: float = 0.0
var _was_window: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(&"player")
	var enabled := (
			player != null
			and bool(player.get(&"defence_enabled"))
			and bool(player.get(&"alive"))
	)
	if not enabled:
		if shown_state != &"idle" or shown_ring > 0.0:
			shown_state = &"idle"
			shown_ring = 0.0
			queue_redraw()
		modulate.a = 0.0
		return
	modulate.a = 1.0
	var window := bool(player.call(&"in_parry_window"))
	if window and not _was_window:
		_parry_flash = 1.0
	_was_window = window
	_parry_flash = maxf(0.0, _parry_flash - delta * 4.0)
	var state: StringName = &"idle"
	if window:
		state = &"parry"
	elif bool(player.call(&"is_blocking")):
		state = &"block"
	shown_state = state
	shown_ring = float(player.call(&"dodge_cooldown_fraction"))
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	if shown_ring > 0.0:
		draw_arc(
				center,
				ring_radius,
				-PI * 0.5,
				-PI * 0.5 + TAU * shown_ring,
				40,
				ring_color,
				2.5,
				true
		)
	if shown_state == &"idle":
		return
	var color := parry_color if shown_state == &"parry" else block_color
	var px := float(icon_px) * (1.0 + 0.25 * _parry_flash)
	if shown_state == &"parry":
		draw_circle(center, px * 0.62, Color(parry_color, 0.25 + 0.35 * _parry_flash))
	var tex := DefenceIcons.texture("shield", icon_px * 2, Color.WHITE)
	draw_texture_rect(tex, Rect2(center - Vector2(px, px) * 0.5, Vector2(px, px)), false, color)

extends Node
## D40-AIMREAD V2 crosshair aim read (docs/execution/D40-AIMREAD.md; playtest PT-D40D): while the
## V2 HUD shows and a firearm is held, the classic crosshair (HudLayer/Hud/Crosshair) turns red and
## grows slightly when the weapon's own ray (WeaponSystem.aim_query: camera centre, weapon range,
## hit_mask, no spread) rests on a live enemy, yellow on a weak point (head); white otherwise. Dead
## targets, walls and props never tint. Presentation only: reads the player's weapons, never writes
## gameplay state. A plain Node so it keeps running while the V2 HUD is hidden and can restore the
## classic crosshair untouched for classic chapters.

@export var enemy_color: Color = Color(1.0, 0.24, 0.18)
@export var weak_color: Color = Color(1.0, 0.84, 0.2)
## Crosshair scale while on an enemy (the arms reach about 15 px instead of 11 px).
@export var enemy_scale: float = 1.35
## Tint weak points (heads) yellow instead of red.
@export var tint_weak_points: bool = true

var player: FpsPlayer
var crosshair: CanvasItem
## &"" (nothing), &"enemy" or &"weak": what the crosshair centre rests on (checks, training ring).
var state: StringName = &""
var _applied: bool = false


func bind(new_player: FpsPlayer, classic_crosshair: CanvasItem) -> void:
	_restore()
	player = new_player
	crosshair = classic_crosshair


func on_enemy() -> bool:
	return state != &""


func _process(_delta: float) -> void:
	var hud := get_parent() as CanvasItem
	var shown := (
			hud != null
			and hud.is_visible_in_tree()
			and player != null
			and is_instance_valid(player)
	)
	state = _aim_state() if shown else &""
	if crosshair == null or not is_instance_valid(crosshair):
		return
	if not shown:
		_restore()
		return
	_applied = true
	var color := Color.WHITE
	if state == &"weak":
		color = weak_color
	elif state == &"enemy":
		color = enemy_color
	crosshair.modulate = color
	if crosshair is Control:
		(crosshair as Control).scale = Vector2.ONE * (enemy_scale if state != &"" else 1.0)


func _aim_state() -> StringName:
	var weapons := player.weapons
	if (
			weapons == null
			or weapons.current == null
			or weapons.current.kind != WeaponData.Kind.FIREARM
	):
		return &""
	var aim: Dictionary = weapons.aim_query()
	if aim.get("enemy") == null:
		return &""
	return &"weak" if tint_weak_points and bool(aim.get("weak", false)) else &"enemy"


## Put the classic crosshair back exactly as authored (classic chapters, hidden V2 HUD).
func _restore() -> void:
	if not _applied:
		return
	_applied = false
	if crosshair != null and is_instance_valid(crosshair):
		crosshair.modulate = Color.WHITE
		if crosshair is Control:
			(crosshair as Control).scale = Vector2.ONE

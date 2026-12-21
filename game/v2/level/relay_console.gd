class_name RelayConsole
extends StaticBody3D
## V2 relay pad (docs/design_v2.md §4). The player presses interact (E) on it to start the restart.
## The mission owns the countdown; this node only presents the progress (status glyph and fill)
## and forwards the interaction. Group `interactable` so the shared prompt and E key work.
## D54-HALL: the screen is a dark, non-emissive panel inside an iron bezel; only the status glyph
## (texture: restart / pause / check) and the thin progress strip are lit. Waiting for the player:
## the restart glyph breathes slowly. Restarting: steady glyph, strip fills. Paused: pause glyph
## blinks red. Done: the check glyph stays on.

signal activated()

@export var idle_color: Color = Color(0.3, 1.0, 0.6)
@export var paused_color: Color = Color(1.0, 0.2, 0.15)
@export var done_color: Color = Color(0.85, 1.0, 1.0)
## Status glyph textures (white on alpha, tinted by the state colour).
@export var symbol_idle: Texture2D
@export var symbol_done: Texture2D
@export var symbol_paused: Texture2D
## Breathing period (seconds) of the waiting glyph, and its dimmest level (0-1).
@export var breathe_period: float = 2.4
@export var breathe_floor: float = 0.25
@export var glow_energy: float = 0.8
## Standing this close (metres, from the console centre) and roughly facing it is enough for E.
## PT-V2R: a tester stopped at "4 m" and pressed E with no effect; 4.5 m covers the dais front.
@export var interact_radius: float = 4.5


## True when `player` stands where E restarts the relay (same rule as FpsPlayer proximity).
func in_reach(player: Node3D) -> bool:
	var to := global_position - player.global_position
	to.y = 0.0
	return to.length() <= interact_radius

var started: bool = false
var progress: float = 0.0
var paused: bool = false
var _t: float = 0.0

@onready var _symbol: MeshInstance3D = get_node_or_null("Symbol") as MeshInstance3D
@onready var _fill: MeshInstance3D = get_node_or_null("Fill") as MeshInstance3D
@onready var _light: OmniLight3D = get_node_or_null("Glow") as OmniLight3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	add_to_group(&"relay")


func interact(actor: Node) -> bool:
	if started or not actor is FpsPlayer:
		return false
	started = true
	activated.emit()
	return true


func interact_prompt() -> String:
	if started:
		return ""
	return GameText.text("v2.prompt.relay", "Restart the relay", {})


func aim_point() -> Vector3:
	return global_position + Vector3(0, 2.2, 0)


func set_state(new_progress: float, is_paused: bool) -> void:
	progress = clampf(new_progress, 0.0, 1.0)
	paused = is_paused


## Presentation state: &"waiting", &"running", &"paused" or &"done".
func display_state() -> StringName:
	if progress >= 1.0:
		return &"done"
	if started and paused:
		return &"paused"
	if started:
		return &"running"
	return &"waiting"


func _process(delta: float) -> void:
	_t += delta
	var state := display_state()
	var color := idle_color
	var level := 1.0
	var glyph := symbol_idle
	match state:
		&"done":
			color = done_color
			glyph = symbol_done
		&"paused":
			color = paused_color
			glyph = symbol_paused
			level = 1.0 if fmod(_t, 0.8) < 0.5 else 0.35
		&"waiting":
			# Slow breathing restart glyph (readable from the entrance, never a full-screen flash).
			var phase := 0.5 + 0.5 * sin(_t * TAU / maxf(breathe_period, 0.1))
			level = lerpf(breathe_floor, 1.0, phase)
	if _symbol != null:
		var mat := _symbol.get_surface_override_material(0) as StandardMaterial3D
		if mat != null:
			mat.albedo_color = Color(color * level, 1.0)
			if glyph != null and mat.albedo_texture != glyph:
				mat.albedo_texture = glyph
	if _fill != null:
		_fill.scale.x = maxf(0.001, progress)
		_fill.position.x = -0.9 * (1.0 - progress)
		var fill_mat := _fill.get_surface_override_material(0) as StandardMaterial3D
		if fill_mat != null:
			fill_mat.albedo_color = color
	if _light != null:
		_light.light_color = color
		_light.light_energy = glow_energy * level

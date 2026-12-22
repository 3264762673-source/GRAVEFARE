class_name BastionTerminal
extends StaticBody3D
## M3 data terminal (docs/design_v2.md §15.4 segment 3). The marine starts the upload with E
## (proximity interact like the M1 relay) once the mission arms it; xenos bite it while the upload
## runs (`take_bite`). The mission owns the upload clock and failure; this node owns durability and
## presents both values on a world-space bar pair above the console (upload cyan, durability
## green -> red). Group `interactable` / `proximity_interactable` for the shared prompt and E key.

signal activated()
signal destroyed()
signal bitten(amount: float)

@export var max_health: float = 100.0
## Standing this close (metres, from the console centre) is enough for E.
@export var interact_radius: float = 3.6
@export var screen_idle_color: Color = Color(0.25, 0.75, 1.0)
@export var screen_hurt_color: Color = Color(1.0, 0.25, 0.12)

var health: float = 100.0
## The mission allows the upload to start (plaza cleared).
var armed: bool = false
var started: bool = false
var progress: float = 0.0
var _hurt_flash: float = 0.0

@onready var _bars: Node3D = $Bars
@onready var _health_bar: MeshInstance3D = $Bars/Health
@onready var _upload_bar: MeshInstance3D = $Bars/Upload
@onready var _glow: OmniLight3D = $Glow


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	add_to_group(&"v2b_terminal")
	reset_terminal()


## Fresh terminal: full durability, upload not started, bars hidden.
func reset_terminal() -> void:
	health = max_health
	armed = false
	started = false
	progress = 0.0
	_hurt_flash = 0.0
	_refresh()


func interact(actor: Node) -> bool:
	if not armed or started or not actor is FpsPlayer:
		return false
	started = true
	_refresh()
	activated.emit()
	return true


func interact_prompt() -> String:
	if not armed or started:
		return ""
	return GameText.text("v2.m3.prompt.terminal", "Start data upload", {})


func aim_point() -> Vector3:
	return global_position + Vector3(0, 2.0, 0)


func is_intact() -> bool:
	return health > 0.0


## Raiders bite only while the upload runs.
func accepts_bites() -> bool:
	return started and progress < 1.0 and health > 0.0


func take_bite(amount: float, _from: Node3D) -> void:
	if not accepts_bites():
		return
	health = maxf(0.0, health - amount)
	_hurt_flash = 0.25
	bitten.emit(amount)
	_refresh()
	if health <= 0.0:
		destroyed.emit()


func health_ratio() -> float:
	return clampf(health / maxf(max_health, 0.01), 0.0, 1.0)


func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)
	_refresh()


func _process(delta: float) -> void:
	if _hurt_flash > 0.0:
		_hurt_flash -= delta
		_glow.light_color = screen_hurt_color if _hurt_flash > 0.0 else screen_idle_color


func _refresh() -> void:
	if not is_node_ready():
		return
	_bars.visible = started
	(_health_bar.material_override as ShaderMaterial).set_shader_parameter(&"ratio", health_ratio())
	(_upload_bar.material_override as ShaderMaterial).set_shader_parameter(&"ratio", progress)
	_glow.light_color = screen_idle_color
	_glow.light_energy = 2.2 if started else 1.2

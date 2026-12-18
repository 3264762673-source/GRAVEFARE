class_name DamageScreen
extends CanvasLayer
## Damage edge redness (FX-02). CombatEvents.player_damaged(amount, ...) adds a red edge flash
## scaled by amount; the player's health_changed signal (group "player", read only) drives a slow
## pulse below `low_health_fraction`. No direction arcs (the HUD has them). Layer 0: below HUD.

## Damage that gives a full-strength flash.
@export var full_hit_damage: float = 30.0
@export var min_hit: float = 0.25
@export var decay_per_second: float = 1.6
@export var low_health_fraction: float = 0.3
@export var pulse_rate_hz: float = 1.1

var hit: float = 0.0
var low: float = 0.0
var _pulse_t: float = 0.0
var _contact_limit: float = 1.0
var _director: Node = null
var _player: Node = null
var _last_ms: int = 0

@onready var _rect: ColorRect = $Effect
@onready var _mat: ShaderMaterial = _rect.material as ShaderMaterial


func _ready() -> void:
	_rect.visible = false
	_last_ms = Time.get_ticks_msec()
	add_to_group(&"effects_module")
	var dir_script: Script = load("res://effects/effects_director.gd") as Script
	var director: Node = dir_script.call(&"find", self) if dir_script != null else null
	if director != null:
		effects_director_ready(director)
	else:
		var bus: Node = get_node_or_null(^"/root/CombatEvents")
		if bus != null:
			bus.connect(&"player_damaged", _on_player_damaged)


func _exit_tree() -> void:
	if _director != null and is_instance_valid(_director):
		_director.call(&"unregister_owner", self)


func effects_director_ready(director: Node) -> void:
	if _director == director:
		return
	_director = director
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus != null and bus.is_connected(&"player_damaged", _on_player_damaged):
		bus.disconnect(&"player_damaged", _on_player_damaged)
	director.call(&"register_handler", &"player_damaged", _on_player_damaged)
	director.connect(&"cleared", reset)


func _on_player_damaged(amount: float, _from_direction: Vector3, _source_id: StringName) -> void:
	_bind_player()
	if _in_field():
		# Armour contacts use the directional notch alone. Red means actual HP loss.
		var loss: float = _player.health_loss
		if loss <= 0.0:
			return
		var flashes: float = _player.get_parent().settings.flash_strength
		var peak: float = minf(0.44, 0.12 + loss * 0.011) * flashes
		if peak >= hit:
			_contact_limit = flashes
			hit = peak
		_rect.visible = hit > 0.0 or low > 0.0
		return
	hit = clampf(maxf(hit, min_hit + (1.0 - min_hit) * amount / maxf(full_hit_damage, 1.0)), 0.0, 1.0)
	_rect.visible = true


## Health input for the low-health pulse (also connected automatically to the player).
func set_health(health: float, max_health: float) -> void:
	var frac: float = health / maxf(max_health, 1.0)
	low = clampf(1.0 - frac / maxf(low_health_fraction, 0.01), 0.0, 1.0) if health > 0.0 else 0.0
	if low > 0.0:
		_rect.visible = true


## Only the impact that won the max above sets this edge's gain. A second
## contact can arrive before the first edge has finished decaying.
func limit_field_contact(value: float) -> void:
	if hit > 0.0 and value < _contact_limit:
		hit *= value / _contact_limit
		_contact_limit = value
		_mat.set_shader_parameter(&"hit", hit)


## Drop the transient edge even while paused. Preserve the current health warning.
func clear_field_contact() -> void:
	hit = 0.0
	_mat.set_shader_parameter(&"hit", 0.0)
	_mat.set_shader_parameter(&"low_health", low * 0.45)
	_mat.set_shader_parameter(&"pulse", 0.0)
	_rect.visible = low > 0.0


func reset() -> void:
	hit = 0.0
	low = 0.0
	_rect.visible = false


func _bind_player() -> void:
	if _player != null and is_instance_valid(_player):
		return
	_player = get_tree().get_first_node_in_group(&"player")
	if _player != null and _player.has_signal(&"health_changed"):
		_player.connect(&"health_changed", set_health)


func _in_field() -> bool:
	return is_instance_valid(_player) and _player.get(&"field_mode") == true


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var dt: float = minf(float(now - _last_ms) / 1000.0, 0.1)
	_last_ms = now
	if Engine.get_process_frames() % 30 == 0:
		_bind_player()
	if not _rect.visible or get_tree().paused:
		return
	var local: bool = _in_field()
	if local:
		dt = _delta / maxf(Engine.time_scale, 0.001)
	hit = maxf(0.0, hit - dt * (1.46 if local else decay_per_second))
	_pulse_t += dt
	var pulse: float = pow(0.5 + 0.5 * sin(_pulse_t * TAU * pulse_rate_hz), 2.0)
	_mat.set_shader_parameter(&"hit", hit)
	_mat.set_shader_parameter(&"low_health", low * 0.45 if local else low)
	_mat.set_shader_parameter(&"pulse", 0.0 if local else pulse)
	if hit <= 0.0 and low <= 0.0:
		_rect.visible = false

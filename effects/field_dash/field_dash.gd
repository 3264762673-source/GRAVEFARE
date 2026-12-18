extends CanvasLayer
## The player owns all timing and defence outcomes. This layer only accents
## the start of a real dash and the first perfect result of that same dash.

@export_range(0.08, 0.36, 0.01) var dash_seconds: float = 0.22
@export_range(0.12, 0.45, 0.01) var perfect_seconds: float = 0.32

@onready var _player: FpsPlayer = get_node_or_null("../../../Player") as FpsPlayer
@onready var _feel: FeedbackDirector = get_node_or_null("../../../FeedbackDirector") as FeedbackDirector
@onready var _fx: EffectsDirector = EffectsDirector.find(self)
@onready var _wings: ShaderMaterial = $Left.material as ShaderMaterial

var phase: StringName = &"idle"
var _moving: bool = false
var _awarded: bool = false
var _elapsed: float = 0.0
var _heading: Vector2 = Vector2.ZERO


func _ready() -> void:
	if _player == null or _feel == null or _fx == null:
		set_process(false)
		return
	_player.defence_event.connect(_on_defence)
	_fx.quality_changed.connect(_set_quality)
	_set_quality(_fx.quality_level, _fx.budget_scale)


func _set_quality(tier: StringName, _budget: float) -> void:
	var reduced: bool = tier == &"low"
	$Left.anchor_right = 0.105 if reduced else 0.17
	$Right.anchor_left = 0.895 if reduced else 0.83
	_wings.set_shader_parameter(&"reduced", reduced)


func _allowed() -> bool:
	return is_inside_tree() and not get_tree().paused and _feel.camera_strength > 0.0 \
			and _player.field_mode and _player.alive and not _player.locked and _player.camera.is_current()


func _on_defence(result: StringName, _attacker: Node3D) -> void:
	if result != &"perfect_dodge" or _awarded or not _allowed() or not _player.is_dodging():
		return
	# A result can arrive on the first physics tick, before the first render.
	_moving = true
	_awarded = true
	_begin(&"perfect")


func _begin(next: StringName) -> void:
	var local: Vector3 = _player.global_basis.inverse() * _player.velocity
	_heading = Vector2(local.x, -local.z).normalized()
	_elapsed = 0.0
	phase = next
	_wings.set_shader_parameter(&"perfect", next == &"perfect")
	_sample(0.0)
	show()


func _sample(t: float) -> void:
	var amount: float = _feel.camera_strength * (1.0 - smoothstep(0.38, 1.0, t))
	_wings.set_shader_parameter(&"motion", Vector4(t, amount, _heading.x, _heading.y))


func _process(delta: float) -> void:
	var active: bool = _player.is_dodging()
	var onset: bool = active and not _moving
	_moving = active
	if not active:
		_awarded = false
	if not onset and phase == &"idle":
		return
	if not _allowed():
		_end()
		return
	if onset:
		_begin(&"dash")
		return
	# Perfect evasion can slow the simulation. Keep this accent on display time.
	_elapsed += minf(0.05, delta / maxf(Engine.time_scale, 0.001))
	var lifetime: float = perfect_seconds if phase == &"perfect" else dash_seconds
	if _elapsed >= lifetime or (not active and phase == &"dash"):
		_end()
		return
	_sample(_elapsed / lifetime)


func _end() -> void:
	phase = &"idle"
	hide()

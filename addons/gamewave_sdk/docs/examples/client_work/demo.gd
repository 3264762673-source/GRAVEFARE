extends Node2D
## Render-only stress example. No identity, network or gameplay state is created.

var _until_burst := 0.0
var _burst := 0
@onready var _effects = $LocalEffects


func _process(delta: float) -> void:
	_until_burst -= delta
	if _until_burst > 0.0:
		return
	_until_burst = 0.125
	for index in 12:
		var column := (_burst * 4 + index) % 12
		# Both operands are integers: GDScript / performs integer division here.
		var row := ((_burst * 4 + index) / 12) % 5
		_effects.try_emit(Vector2(48 + column * 48, 72 + row * 48))
	_burst += 1

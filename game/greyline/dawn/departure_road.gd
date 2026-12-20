extends Node3D
## Only live interaction states illuminate a wayfinding strip.
## The last train reveals two rows of twenty-four ceramic windows.

# Light the last pane on the same clock as Seven's spoken reply.
var answer_seconds: float
@export_range(0.1, 2.0, 0.01) var light_seconds: float = 0.62
@onready var _glass: MultiMesh = $Passage/SouthGlass.multimesh
@onready var _pane: ShaderMaterial = $Passage/SouthGlass.material_override
@onready var _light: OmniLight3D = $LastPane
var _state: int = -1
var _orders: Node3D


func _ready() -> void:
	set_process(false)


func roll_call(orders: Node3D) -> void:
	_orders = orders
	answer_seconds = 1.5
	for part in orders._story.sequences[53]:
		if part.id == "fortyeight":
			break
		answer_seconds += part.duration
	set_process(true)


func _process(_delta: float) -> void:
	if _orders == null or not _orders.active:
		return
	var age: float = _orders.elapsed - answer_seconds
	if age >= 0.0:
		_glass.visible_instance_count = _glass.instance_count
		if age >= light_seconds:
			confirm_seat()
		else:
			_illuminate(smoothstep(0.0, light_seconds, age))


func _illuminate(amount: float) -> void:
	_pane.set_shader_parameter(&"answer", amount)
	_light.light_energy = 1.5 * amount


func confirm_seat() -> void:
	set_process(false)
	_orders = null
	_glass.visible_instance_count = _glass.instance_count
	_illuminate(1.0)


func pose(loaded: bool, clear: bool, pulled: bool, down: bool, running: bool) -> void:
	var state: int = int(loaded) + 2 * int(clear) + 4 * int(pulled) + 8 * int(down) + 16 * int(running)
	if state == _state:
		return
	_state = state
	$Fork.visible = not loaded
	$Load.visible = not loaded
	$East.visible = loaded and not pulled
	$Pull.visible = clear and not pulled
	$Return.visible = pulled and not running
	$Board.visible = down and not running
	$Passage.visible = running
	if not running:
		_glass.visible_instance_count = _glass.instance_count - 1
		_illuminate(0.0)

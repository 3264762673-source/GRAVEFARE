extends MeshInstance3D
## Fixed ring of post-animation poses. Old points keep their distance to
## the lens when the player turns, so looking around never paints a slash.

const CAPACITY: int = 16

@export_range(0.06, 0.10, 0.001) var lifetime: float = 0.080
@export_range(0.0, 0.5, 0.01) var drift_gain: float = 0.27
@export_range(0.0, 0.8, 0.01) var contact_gain: float = 0.56

var count: int = 0
var newest: int = 0
var knots: PackedVector4Array
var elapsed: float = 0.0
var _last: float = 0.0
var _frame: int = -1
@onready var _ink: ShaderMaterial = material_override


func _ready() -> void:
	knots.resize(CAPACITY * 2)
	_ink.set_shader_parameter(&"life_s", lifetime)
	clear()


func clear() -> void:
	hide()
	count = 0
	newest = 0
	elapsed = 0.0
	_last = 0.0
	_frame = -1


func advance(step: float, strength: float) -> void:
	elapsed += step
	if count == 0:
		return
	if elapsed - _last >= lifetime or strength <= 0.0:
		clear()
		return
	# Retain one expired point so the final segment still interpolates
	# smoothly to zero. Collapse older triangles before rasterization.
	var kept: int = count
	while kept > 2:
		var before_last: int = (newest + CAPACITY + 2 - kept) % CAPACITY
		if elapsed - knots[before_last * 2].w < lifetime:
			break
		kept -= 1
	if kept != count:
		count = kept
		_ink.set_shader_parameter(&"count", count)
	_ink.set_shader_parameter(&"clock_s", elapsed)
	_ink.set_shader_parameter(&"strength", strength)


func sample(base: Vector3, tip: Vector3, contact: bool, strength: float) -> void:
	if minf(-base.z, -tip.z) < 0.06 or strength <= 0.0:
		clear()
		return
	var frame: int = Engine.get_process_frames()
	if count > 0:
		var last_tip: Vector4 = knots[newest * 2 + 1]
		var previous := Vector3(last_tip.x, last_tip.y, last_tip.z)
		if tip.distance_squared_to(previous) > 0.68 * 0.68:
			clear()
		elif _frame != frame:
			newest = (newest + 1) % CAPACITY
	if frame != _frame:
		count = mini(CAPACITY, count + 1)
		_frame = frame
	_last = elapsed
	knots[newest * 2] = Vector4(base.x, base.y, base.z, elapsed)
	knots[newest * 2 + 1] = Vector4(tip.x, tip.y, tip.z, contact_gain if contact else drift_gain)
	if count < 2:
		return
	_ink.set_shader_parameter(&"knots", knots)
	_ink.set_shader_parameter(&"newest", newest)
	_ink.set_shader_parameter(&"count", count)
	_ink.set_shader_parameter(&"strength", strength)
	_ink.set_shader_parameter(&"clock_s", elapsed)
	show()

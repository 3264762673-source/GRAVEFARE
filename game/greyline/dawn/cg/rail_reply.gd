extends Node3D
## Presentation only. A clamp on the ninth slot of the left rail. The same
## local coordinates serve both the moving carriage and the isolated insert.

const FIRST := 0.080
const SECOND := 1.090
const END := 1.900
const VELOCITY: Array[Vector3] = [
	Vector3(0.353, 0.59, 0.18),
	Vector3(-0.211, 0.52, 0.312),
	Vector3(0.318, 0.46, -0.226),
]

@export var show_water: bool = true
var clock_s: float = -1.0
var warmth: float = 0.0
var _density: int = 3

@onready var finish: ShaderMaterial = $Cap.material_override
@onready var water: MultiMesh = $Water.multimesh
@onready var contact: Marker3D = $Contact


func _ready() -> void:
	water.instance_count = VELOCITY.size()
	reset()
	var director: EffectsDirector = EffectsDirector.find(self)
	if director:
		director.quality_changed.connect(_set_quality)
		_set_quality(director.quality_level, director.budget_scale)


func _set_quality(_level: StringName, budget: float) -> void:
	_density = clampi(roundi(VELOCITY.size() * budget), 1, VELOCITY.size())


func reset() -> void:
	set_process(false)
	sample(-1.0)


func depart() -> void:
	if clock_s < 0.0:
		sample(0.0)
		set_process(true)


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	# Match the live radio tick including its slow-motion compensation.
	sample(minf(END, clock_s + minf(delta / maxf(Engine.time_scale, 0.001), 0.075)))
	if clock_s >= END:
		set_process(false)


func sample(t: float) -> void:
	clock_s = t
	var age: float = t - (SECOND if t >= SECOND else FIRST)
	warmth = smoothstep(0.225, 1.815, t)
	finish.set_shader_parameter(&"warmth", warmth)
	finish.set_shader_parameter(&"point", Vector2(contact.position.x, contact.position.z))
	finish.set_shader_parameter(&"age", age if show_water else -1.0)
	var count: int = 0
	if show_water and age > 0.0 and age < 0.154:
		for i: int in _density:
			var v: Vector3 = VELOCITY[i]
			if t >= SECOND:
				v = v.rotated(Vector3.UP, -0.362) * 0.88
			var p: Vector3 = v * age + Vector3.DOWN * (4.905 * age * age)
			if p.y <= 0.0:
				continue
			var s: float = smoothstep(0.0, 0.003, p.y) * (1.12 - 0.115 * i)
			var basis_drop: Basis = Basis.looking_at(v + Vector3.DOWN * (9.81 * age))
			water.set_instance_transform(
					count,
					Transform3D(
							basis_drop.scaled_local(Vector3(1, 1, 1.32) * s),
							contact.position + p
					)
			)
			count += 1
	if count != water.visible_instance_count:
		water.visible_instance_count = count

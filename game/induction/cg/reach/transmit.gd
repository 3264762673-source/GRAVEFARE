extends Node3D
## Pressure is the mechanical stroke only. Orders retains the radio,
## message delivery and both PTT intervals. All dimensions are in metres.

const REST := 0.048
const TRAVEL := 0.011
const WIDTH := 0.029
const THICKNESS := 0.004
var stroke: float = 0.0
@onready var shoe: MeshInstance3D = $Push
@onready var key: Marker3D = $Push/InteractPoint
@onready var lead: Marker3D = $SlingGuide
@onready var tail: Marker3D = $ChestGuide
@onready var body: ShaderMaterial = $Housing.material_override
@onready var sling: ShaderMaterial = $SlingGuide/Web.material_override
@onready var chest: ShaderMaterial = $ChestGuide/Web.material_override


func press(amount: float) -> void:
	if is_equal_approx(stroke, amount):
		return
	stroke = clampf(amount, 0.0, 1.0)
	shoe.position.y = REST - stroke * TRAVEL
	body.set_shader_parameter(&"compression", stroke)


func review_mode(neutral: bool) -> void:
	body.set_shader_parameter(&"neutral", neutral)
	sling.set_shader_parameter(&"neutral", neutral)
	chest.set_shader_parameter(&"neutral", neutral)


func web(material: ShaderMaterial, bend: Vector3, turn: Vector3, socket: Vector3) -> void:
	material.set_shader_parameter(&"bend", bend)
	material.set_shader_parameter(&"turn", turn)
	material.set_shader_parameter(&"socket", socket)

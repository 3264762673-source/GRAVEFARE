extends RefCounted
## Each insert owns one isolated world. Only the film clock runs after warm-up.

const WARD = preload("res://tests/cinematics/transit/stride.gd")
const SETS := {
	"station": "res://game/induction/last_train/LastTrain.tscn",
	"works": "res://game/greyline/foundry/FieldFoundry.tscn",
	"coach": "res://tests/cinematics/mercer/coach/Coach.tscn",
	"yard": "res://game/greyline/yard/FieldRailyard.tscn",
	"well": "res://game/greyline/archive/FieldReliquary.tscn",
	"tower": "res://game/greyline/dawn/FieldDawn.tscn",
}

var root: Node3D
var eye: Camera3D
var scene: PackedScene
var field: Node3D
var player: WARD
var shot: int
var out: String
var marks: Dictionary = {}
var issues: Array[String] = []
var measured := Vector3.ZERO
var key := ""
var lens := 0.0
var loop := 0.0


func set_up(stage: Node3D, camera: Camera3D, part: int, folder: String) -> void:
	root = stage
	eye = camera
	shot = part
	out = folder
	eye.keep_aspect = Camera3D.KEEP_WIDTH
	eye.near = 0.023
	eye.far = 155.0


func mount(name: String) -> void:
	scene = load(SETS[name])
	field = scene.instantiate()
	if name == "coach":
		field.set(&"autoplay", false)
	var minimap: Node = field.get_node_or_null("Orders/HudLayer/Minimap")
	if minimap != null:
		minimap.free()
	root.add_child(field)
	eye.make_current()


func hold() -> void:
	field.process_mode = Node.PROCESS_MODE_DISABLED
	for n: Node in field.find_children("*", "", true, false):
		if n.process_mode != Node.PROCESS_MODE_INHERIT:
			n.process_mode = Node.PROCESS_MODE_DISABLED
		if n is GPUParticles3D or n is CPUParticles3D:
			n.hide()
			n.set(&"emitting", false)
		if n is CanvasLayer:
			n.hide()
	eye.make_current()


func camera_at(at: Vector3, toward: Vector3, mm: float) -> void:
	eye.look_at_from_position(at, toward, Vector3.UP)
	if lens != mm:
		lens = mm
		eye.fov = rad_to_deg(2.0 * atan(18.0 / mm))


func fill(position: Vector3, rgb: Color, power: float, radius: float) -> OmniLight3D:
	var node := OmniLight3D.new()
	node.position = position
	node.light_color = rgb
	node.light_energy = power
	node.omni_range = radius
	node.omni_attenuation = 0.72
	root.add_child(node)
	return node


func settle() -> void:
	hold()


func frame(f: int) -> void:
	loop = TAU * float(f % 60) / 60.0


func done() -> Dictionary:
	if player != null:
		marks["person"] = player.finish()
	marks["source"] = scene.resource_path
	marks["mm"] = lens
	return marks

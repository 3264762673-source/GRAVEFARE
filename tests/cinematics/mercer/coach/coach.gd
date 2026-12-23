extends Node3D
## Independent, silent, actor-only studies on the cue-24 clock.
const INSERTS := { "F08": [111, 55.0, 0.0] }
const VIEWS := {
	"beauty": 511,
	"fixed": 383,
	"clay": 383,
	"side": 86,
	"no_fx": 383,
	"pane": 32,
	"cloth": 16,
	"cabin": 63,
	"ward": 64,
	"rail": 256,
}
@export var autoplay := true
@export var proof: StandardMaterial3D
@export_enum("F08") var shot: String = "F08"
var mode := "beauty"
var clock: float = 0.0
var stop: float
var lens: float
var focus: float
var seconds: float
var binding: Dictionary = {}
@onready var camera: Camera3D = $Camera
@onready var pane: ShaderMaterial = $Pane.material_override
@onready var optic: ShaderMaterial = $Camera/Lens.material_override
@onready var motion: Node3D = $Crossing


func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_4X
	for node in find_children("*", "MeshInstance3D", true, false):
		var item := node as MeshInstance3D
		if motion.is_ancestor_of(item):
			item.layers = 64
		if item != $Pane and item != $Camera/Lens:
			binding[item] = item.material_override
	$Bag/Shoulder.pose(Vector3(0.0092, 0.068, 0.221), 0.0, 0.0, 0.0, 0.0)
	configure(shot)
	set_process(autoplay)


func _process(delta: float) -> void:
	_apply(minf(stop, clock + delta))
	if clock >= stop:
		set_process(false)


func configure(id: String) -> void:
	if not INSERTS.has(id):
		return
	shot = id
	stop = INSERTS[shot][0] / 30.0
	lens = INSERTS[shot][1]
	camera.fov = rad_to_deg(2.0 * atan(18.0 / lens))
	optic.set_shader_parameter("mm", lens * 0.001)
	$Bag.visible = shot == "F08"
	$Seat0.material_override.set_shader_parameter("shelter", 1.0 if $Bag.visible else 0.0)
	_apply(0.0)


func review_mode(view: String) -> void:
	mode = view
	$Camera/Inspection.visible = mode in ["side", "cloth", "ward", "rail"]
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.cull_mask = VIEWS[mode]
	pane.set_shader_parameter("dry_pass", mode in ["no_fx", "clay"])
	pane.set_shader_parameter("proof", mode == "clay")
	for item: MeshInstance3D in binding:
		item.material_override = proof if mode == "clay" else binding[item]
	_apply(clock)


func sample(t: float) -> void:
	set_process(false)
	_apply(clampf(t, 0.0, stop))


func _apply(t: float) -> void:
	clock = t
	seconds = INSERTS[shot][2] + t
	pane.set_shader_parameter("clock", seconds - 3.7)
	$Binding.sway(seconds)
	motion.call("sample", shot, t, seconds)
	var head: Transform3D = motion.get("head_anchor")
	var point := head.origin + Vector3.UP * 0.12
	if shot == "F08":
		var s := smoothstep(0.22, 3.54, t)
		camera.position = Vector3(-1.837 + 1.29 * s, 1.295 + 0.039 * s, 1.813 + 0.51 * s)
		var sight := Vector3(-1.853 + 0.36 * s, 1.226, -0.1)
		sight = sight.lerp(point + Vector3(0.101, 0.0, 0.0), smoothstep(0.0, 0.78, t))
		sight.x -= 0.278 * smoothstep(2.14, 3.66, t)
		camera.look_at(sight)
	if mode == "fixed":
		camera.position = Vector3(-1.11, 1.258, 2.662)
		camera.look_at(Vector3(-1.01, 1.094, -0.11))
	if mode == "side":
		camera.position = Vector3(-1.04, 0.23, 5.85)
		camera.look_at(Vector3(-1.04, 0.21, -0.76))
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 4.75
	focus = -(camera.to_local(point)).z
	optic.set_shader_parameter("focus", focus)

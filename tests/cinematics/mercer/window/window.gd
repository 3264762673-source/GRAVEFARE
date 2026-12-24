extends Node3D
## Local lead-in only. There is no connection to the campaign or dialogue system.
const RUN := 4.1
const VIEWS := {
	"beauty": 255,
	"fixed": 127,
	"no_fx": 95,
	"clay": 95,
	"side": 30,
	"hook":24,
	"front": 30,
	"cloth": 16,
	"strap": 8,
	"bag": 4,
	"bench": 2,
	"pane": 32,
	"reflection": 64,
}
@export var proof: StandardMaterial3D
@export var autoplay: bool = true
var assembly: Dictionary = {}
var support := ArrayMesh.new()
var mode := "beauty"
var clock: float = 0.0
var press: float = 0.0
var nod: float = 0.0
var focus: float = 0.0
var weight: float = 0.0
var anchor := Vector3.ZERO
var swing: float = 0.0

@onready var camera: Camera3D = $Camera
@onready var bag: MeshInstance3D = $Bag
@onready var ribbon: MeshInstance3D = $Bag/Shoulder
@onready var glove: MeshInstance3D = $Bag/Glove
@onready var seat: MeshInstance3D = $Seat0
@onready var head: Node3D = $Ward/Head
@onready var bind: Transform3D = head.transform
@onready var eye: Vector3 = camera.position
@onready var start: Vector3 = bag.position
@onready var seat_source: Array = seat.mesh.surface_get_arrays(0)
@onready var cushion: PackedVector3Array = seat_source[Mesh.ARRAY_VERTEX]


func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_4X
	seat.mesh = support
	$Ward/Head/Enamel.layers = 64
	$Ward/Chest/Enamel.layers = 64
	$Ward/Marine/Model/Armature/Skeleton3D/Gorget/Enamel.layers = 64
	_apply(0.0)
	set_process(autoplay)
	for object in $Ward.find_children("*", "MeshInstance3D", true, false):
		var item := object as MeshInstance3D
		assembly[item] = item.material_override


func _process(delta: float) -> void:
	_apply(minf(RUN, clock + delta))
	if clock >= RUN:
		set_process(false)


func sample(time_s: float) -> void:
	set_process(false)
	_apply(clampf(time_s, 0.0, RUN))


func review_mode(view: String) -> void:
	mode = view
	$Camera/Inspection.visible = mode in ["hook", "side", "front", "bag", "cloth", "strap", "bench"]
	camera.cull_mask = VIEWS[mode]
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	if mode == "side" or mode == "front":
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 2.05
		(
				camera.position
		) = Vector3(0.545, 0.705, 3.8) if mode == "front" else Vector3(-3.0, 0.705, 0.688)
		if mode == "side":
			camera.look_at(Vector3(0.545, 0.705, 0.688))
		else:
			camera.rotation = Vector3.ZERO
	for item: MeshInstance3D in assembly:
		item.material_override = proof if mode == "clay" else assembly[item]
	for piece in [seat, bag, ribbon, glove, $Bay0, $Viaduct]:
		piece.material_override.set_shader_parameter("clay", mode == "clay")
	_apply(clock)


func _pad(amount: float) -> void:
	var vertices := cushion.duplicate()
	for i in vertices.size():
		var p := cushion[i]
		if p.x < 0.007 or p.x > 0.55 or p.z < 0.269 or p.y < 0.4 or p.y > 0.47:
			continue
		var q := Vector2(p.x - 0.293, p.z - 0.391)
		(
				vertices[i].y
		) -= (
				amount
				* (1.0 - 0.25 * smoothstep(0.145, 0.25, q.length()))
				* smoothstep(0.40, 0.45, p.y)
		)
	seat_source[Mesh.ARRAY_VERTEX] = vertices
	support.clear_surfaces()
	support.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, seat_source)


func _apply(t: float) -> void:
	clock = t
	weight = smoothstep(1.28, 1.73, t)
	var lift := smoothstep(1.69, 2.50, t)
	var gather := smoothstep(2.08, 3.26, t)
	var stop := maxf(0.0, t - 2.54)
	var lag := sin(13.0 * stop) * exp(-3.9 * stop)
	var tail := maxf(0.0, t - 1.69)
	(
			press
	) = (
			0.012 * (1.0 - smoothstep(1.57, 1.69, t))
			- 0.0024 * smoothstep(1.69, 1.79, t) * sin(32.0 * tail) * exp(-11.0 * tail)
	)
	_pad(press)
	(
			bag.position
	) = (
			start
			+ Vector3(
					0.716 * gather + 0.031 * lag,
					0.244 * lift - 0.037 * gather - 0.009 * lag,
					0.439 * lift + 0.151 * gather
			)
	)
	bag.position.y -= maxf(0, press)
	(
			bag.rotation
	) = Vector3(
			-0.145 * lift + 0.063 * gather,
			0.26 * gather - 0.085 * lag,
			-0.11 * lift + 0.127 * gather + 0.065 * lag
	)
	var slip := smoothstep(1.18, 1.58, t)
	swing = 0.011 * sin(12.8 * tail) * exp(-1.12 * tail) + 0.014 * lag
	var loaded := smoothstep(1.61, 1.97, t)
	var rise := 0.068 + 0.335 * weight + 0.128 * loaded
	var reach := 0.221 + 0.052 * slip - 0.080 * weight + swing
	anchor = Vector3(0.0092 - 0.0082 * loaded, rise, lerpf(reach, 0.050 + swing, loaded))
	var bunch := smoothstep(1.05, 1.13, t)
	ribbon.call("pose", anchor, weight, bunch, swing, loaded)
	glove.call("pose", t, anchor, 0.016 * (1.0 - 0.59 * bunch), 0.075 * lag)
	seat.material_override.set_shader_parameter("shelter", 1.0 - lift)
	nod = smoothstep(2.84, 3.52, t)
	var breath := sin(t * 2.85) * 0.003
	(
			head.transform
	) = Transform3D(
			Basis(Vector3.RIGHT, -nod * 0.164) * bind.basis,
			bind.origin + Vector3(0, breath - 0.018 * nod, -0.031 * nod)
	)
	$Ward.position.x = 0.003 + 0.006 * sin(t * 1.87)
	if mode=="hook":
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = .209
		var center := bag.to_global(anchor)+Vector3.UP*.009
		camera.position = center + bag.basis*Vector3(-.59,-.087,.246)
		camera.look_at(center)
	elif mode != "side" and mode != "front":
		var travel := smoothstep(0.46, 3.58, t) if mode != "fixed" else 0.0
		camera.position = eye + Vector3(0.054, -0.009, -0.058) * travel
		camera.look_at(Vector3(0.027 + 0.026 * travel, 0.849, 0.38))
		var target := Vector3(
				0.299,
				0.53,
				0.601
		).lerp(Vector3(0.293, 0.463, 0.368), smoothstep(1.93, 3.34, t))
		focus = -(camera.to_local(target)).z
	$Pane.material_override.set_shader_parameter("clock", t)
	$Camera/Lens.material_override.set_shader_parameter("focus", focus)

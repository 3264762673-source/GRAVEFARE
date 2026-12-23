extends Node3D
## Independent, silent, actor-only studies on the cue-24 clock.
const INSERTS := { "F08": [111, 55.0, 0.0], "F10": [120, 40.0, 7.8], "F11": [90, 75.0, 11.8] }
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
@export_enum("F08", "F10", "F11") var shot: String = "F08"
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
		if item != $Pane and item != $Camera/Lens and item != $Dust:
			binding[item] = item.material_override
	$Bag/Shoulder.pose(Vector3(0.0092, 0.068, 0.221), 0.0, 0.0, 0.0, 0.0)
	camera.cull_mask = 511
	configure(shot)
	set_process(autoplay)


func _process(delta: float) -> void:
	var next := clock + delta
	# Avoid spending an extra frame on a floating point remainder.
	_apply(stop if next >= stop - 0.000000001 else next)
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
		camera.position = Vector3(-1.837 + 1.29 * s, 1.342 + 0.016 * s, 2.035 + 0.519 * s)
		var sight := Vector3(-1.853 + 0.36 * s, 1.226, -0.1)
		sight = sight.lerp(point + Vector3(0.101, 0.0, 0.0), smoothstep(0.0, 0.78, t))
		sight.x -= 0.278 * smoothstep(2.14, 3.66, t)
		camera.look_at(sight)
	elif shot == "F10":
		_outside(t, point)
	else:
		_farewell(t, point)
	if mode == "fixed":
		camera.position = Vector3(-1.11, 1.258, 2.662)
		camera.look_at(Vector3(-1.01, 1.094, -0.11))
	if mode == "side":
		camera.position = Vector3(-1.04, 0.23, 5.85)
		camera.look_at(Vector3(-1.04, 0.21, -0.76))
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 4.75
	$Dust.material_override.set_shader_parameter("seconds", seconds)
	_glass()
	var rack := point
	if shot == "F10":
		var rear := Vector3(point.x, point.y, 0.028 - point.z)
		rack = rear.lerp(point, smoothstep(0.03, 1.326, t))
		rack = rack.lerp(Vector3(4.47, 0.017, -2.705), smoothstep(2.35, 3.46, t))
	elif shot == "F11":
		rack = rack.lerp(Vector3(0.29, 0.468, 0.388), smoothstep(1.612, 2.714, t))
	focus = maxf(0.21, -camera.to_local(rack).z)
	optic.set_shader_parameter("focus", focus)


func _glass() -> void:
	var mirror: SubViewport = $Mirror
	var showing: bool = (
			shot == "F10"
			and mode in ["beauty", "fixed", "pane", "cabin"]
			and clock < 2.704
	)
	pane.set_shader_parameter("outside", showing)
	pane.set_shader_parameter("silver", 1.0 - smoothstep(1.913, 2.704, clock))
	(
			mirror.render_target_update_mode
	) = SubViewport.UPDATE_ALWAYS if showing else SubViewport.UPDATE_DISABLED
	if not showing:
		return
	var film := Vector2i(get_viewport().get_visible_rect().size)
	if mirror.size != film:
		mirror.size = film
	var silver: Camera3D = $Mirror/Silver
	var at := camera.position
	at.z = 2.0 * $Pane.position.z - at.z
	var flip := Vector3(1.0, 1.0, -1.0)
	var turn := Basis(-camera.basis.x * flip, camera.basis.y * flip, camera.basis.z * flip)
	silver.transform = Transform3D(turn, at)
	silver.fov = camera.fov
	pane.set_shader_parameter("reflection", mirror.get_texture())


func _outside(t: float, point: Vector3) -> void:
	var theta: float = lerpf(-0.44, 2.675, t / 4.0)
	var radius: float = 0.63 + 1.204 * smoothstep(0.12, 1.73, t)
	var height: float = 2.042 - 0.431 * sin(PI * t / 4.0)
	camera.position = Vector3(cos(theta) * radius, height, -0.72 - sin(theta) * radius)
	var at := Vector3(0.111, 0.846, 0.512)
	var handoff := smoothstep(0.051, 1.392, t)
	at = at.lerp(point - Vector3.UP * 0.029, handoff)
	var hero := at - camera.position
	var line := Vector3(4.89, -0.47, -2.898) - camera.position
	var look := hero.normalized().slerp(line.normalized(), smoothstep(2.372, 4.0, t))
	camera.look_at(camera.position + look)


func _farewell(t: float, point: Vector3) -> void:
	var pivot := smoothstep(1.584, 2.814, t)
	camera.position = Vector3(0.222, 1.343, 2.737)
	var mark := Vector3(0.039 + 0.281 * smoothstep(0.47, 1.77, t), 1.09, -0.221)
	mark.y += clampf(point.y - 1.16, -0.022, 0.022) * 0.14
	camera.look_at(mark.lerp(Vector3(0.287, 0.618, 0.314), pivot))

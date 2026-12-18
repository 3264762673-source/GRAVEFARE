extends Node3D
## An isolated, seekable rail insert. All times and positions are local to this
## set. A skip or a replay carries no playback state to the next insert.

const CAB_CUT: float = 0.54

@export_range(0.0, 0.4) var flood_height: float = 0.28
@export_range(7.0, 12.0) var initial_travel: float = 9.8
@export_range(22.0, 31.0) var exit_travel: float = 28.7
@export var flood_voice: Curve
@export var escape_voice: Curve
@onready var _coach: MeshInstance3D = $Coach
@onready var _water: MeshInstance3D = $Water
@onready var _solid: ShaderMaterial = $Nave.material_override
@onready var _reflection: ShaderMaterial = $Nave/Mirror.material_override
@onready var _surface: ShaderMaterial = $Water.material_override
@onready var _stop: ShaderMaterial = $Signal/Red.material_override
@onready var _pass: ShaderMaterial = $Signal/Blue.material_override
@onready var _steam: ShaderMaterial = $Coach/Steam.material_override


func frame(lens: Camera3D, shot: int, t: float) -> void:
	var u: float = clampf(t, 0.0, 1.0)
	var glide: float = 0.62 * u + 0.38 * smoothstep(0.0, 1.0, u)
	var clock: float = 4.5 * u
	var released: float = 0.0
	var distance: float = 0.0
	var tide: float = 0.018 + 0.033 * u
	var jaw: float = 0.0
	var eye: Vector3
	var point: Vector3
	var zoom: float
	match shot:
		5:
			clock = 4.5 + 2.5 * u
			tide = lerpf(0.124, flood_height, glide)
			eye = Vector3(3.98, 0.66, 0.14).lerp(Vector3(3.69, 0.89, -0.51), glide)
			point = Vector3(1.53, 0.65, -0.75 - 0.20 * u)
			zoom = 38.0 - 3.0 * glide
		9:
			jaw = escape_voice.sample(u)
			clock = 7.0 + 3.9 * u
			tide = flood_height + 0.012 * u
			released = smoothstep(0.11, 0.15, u)
			distance = initial_travel * pow(maxf((u - 0.18) / 0.82, 0.0), 2.0)
			eye = Vector3(4.24, 1.21, 6.01).lerp(Vector3(4.65, 1.49, 7.83), glide)
			point = Vector3(-0.62, 2.24, -0.67).lerp(Vector3(0.22, 2.34, 4.09), glide)
			zoom = 43.0 + 8.0 * glide
		12:
			clock = 10.9 + 3.6 * u
			tide = flood_height + 0.012
			released = 1.0
			# Match the exit velocity of the preceding acceleration.
			var speed: float = 2.0 * initial_travel / (0.82 * 3.9) * 3.6
			distance = initial_travel + speed * u + (exit_travel - speed) * u * u
			eye = Vector3(-3.08, 1.03, -16.69).lerp(Vector3(-1.87, 1.83, -13.38), glide)
			point = Vector3(1.81, 2.32, -7.99).lerp(Vector3(2.56, 2.45, 6.32), glide)
			zoom = 41.0 - 15.0 * glide
		_:
			jaw = flood_voice.sample(u)
			eye = Vector3(4.25, 1.43, 9.48).lerp(Vector3(4.61, 1.05, 7.48), glide)
			point = Vector3(-1.18, 2.38, -0.99).lerp(Vector3(-0.69, 2.29, -0.41), glide)
			zoom = 39.0 - 2.0 * glide
			# Cut in on the second half of the line, under the whistle.
			if u >= CAB_CUT:
				var dolly: float = smoothstep(CAB_CUT, 1.0, u)
				eye = Vector3(1.24, 2.74, 3.54).lerp(Vector3(1.04, 2.956, 2.9), dolly)
				point = Vector3(0.203, 3.024, 0.18)
				zoom = 27.0 - dolly * 2.0
	_coach.position.z = distance
	_water.position.y = tide
	for skin: ShaderMaterial in [_solid, _reflection]:
		skin.set_shader_parameter(&"jaw", jaw)
		skin.set_shader_parameter(&"distance_run", distance)
		skin.set_shader_parameter(&"water", tide)
	for sheet: ShaderMaterial in [_surface, _reflection, _steam, _solid]:
		sheet.set_shader_parameter(&"clock", clock)
	for glow: ShaderMaterial in [_solid, _reflection, _stop, _pass, _surface]:
		glow.set_shader_parameter(&"go", released)
	_surface.set_shader_parameter(&"nose", distance)
	_surface.set_shader_parameter(&"signal_x", $Signal.position.x)
	lens.fov = zoom
	lens.look_at_from_position(to_global(eye), to_global(point), global_basis.y)

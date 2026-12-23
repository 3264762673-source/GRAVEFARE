extends Node3D
## Sample the carriage and window on the same clock as the seat and visor.

const HANDLE_REST := Vector3(0.294, 0.794, 0.385)

@export_range(9.0, 25.0) var brake_distance: float = 17.4
@export_range(0.0, 1.0) var rain_light: float = 0.94
@export_range(0.0, 1.0) var reflection_density: float = 0.87
@onready var _cab: ShaderMaterial = $Saloon.material_override
@onready var _riders: ShaderMaterial = $Passengers.material_override
@onready var _strap: ShaderMaterial = $Bag/Shoulder.material_override
@onready var _paper: ShaderMaterial = $Ticket.material_override
@onready var _leather: ShaderMaterial = $Seat0.material_override
@onready var _arrival: ShaderMaterial = $Viaduct.material_override
@onready var _drops: ShaderMaterial = $Pane.material_override
@onready var _silver: ShaderMaterial = $Seventh.material_override
@onready var _bag: MeshInstance3D = $Bag
@onready var _hand: MeshInstance3D = $Hand
@onready var _stub: MeshInstance3D = $Ticket
@onready var _gate_left: MeshInstance3D = $RearLeft
@onready var _gate_right: MeshInstance3D = $RearRight
@onready var _soul: MeshInstance3D = $Seventh
@onready var _hinges: ShaderMaterial = $Straphangers.material_override
@onready var _halo: ShaderMaterial = $LampGlow.material_override
@onready var _pier: Node3D = $Viaduct
@onready var _city: Node3D = $Greyport


func frame(lens: Camera3D, view: StringName, t: float) -> void:
	var u: float = clampf(t, 0.0, 1.0)
	var glide: float = 0.72 * smoothstep(0.0, 1.0, u) + 0.28 * u
	var cab_time: float = 0.0
	var rain_time: float = 0.0
	var light: float = 0.0
	var glow: float = 0.0
	var sun: float = 0.0
	var gate: float = 0.0
	var reflection: float = 0.0
	var eye: Vector3
	var aim: Vector3
	var zoom: float
	var roll: float = 0.0
	var travel: float = 0.0
	match view:
		&"tunnel":
			rain_time = 4.8 * u
			cab_time = -1.0
			var speed: float = 1.0 - smoothstep(0.0, 0.82, u)
			travel = -brake_distance * pow(maxf(0.0, 1.0 - u / 0.84), 1.9)
			var jerk: float = _spring(rain_time - 3.3, 11.2, 3.5)
			roll = 0.026 * speed * sin(14.0 * u) + jerk * 0.018
			glow = 0.72 * (1.0 - smoothstep(0.09, 0.32, u)) + 0.374 * exp(-sq((u - 0.40) * 63.0))
			light = 0.68 * (1.0 - smoothstep(0.16, 0.34, u))
			gate = 0.71 * smoothstep(0.73, 0.999, u)
			eye = Vector3(-1.78, 1.34, 1.98).lerp(Vector3(-0.24, 1.12, 1.52), glide)
			eye.x += jerk * 0.054
			aim = Vector3(-0.34, 1.43, 0.18).lerp(Vector3(0.083, 1.027, 0.35), glide)
			zoom = lerpf(47.0, 42.0, glide)
		&"reserved":
			# Travel from the rain-streaked window to the seat Ellie frees.
			cab_time = 8.6 * u
			rain_time = 6.0 + 14.8 * u
			light = lerpf(0.193, 1.0, smoothstep(0.34, 0.85, u))
			glow = 0.78 + 0.22 * glide
			gate = 0.88 * (1.0 - smoothstep(0.68, 0.96, u))
			sun = 0.22 + 0.232 * glide
			eye = Vector3(-0.33, 1.29, 1.72).lerp(Vector3(-1.65, 1.22, 2.32), glide)
			aim = Vector3(0.007, 0.85, 0.337).lerp(Vector3(0.58, 1.04, 0.23), glide)
			zoom = lerpf(40.0, 44.0, glide)
			roll = 0.005 * sin(14.0 * u)
		&"window":
			cab_time = 4.1 * u
			rain_time = cab_time + 6.0
			light = 0.193
			glow = 0.78
			gate = 0.88
			sun = 0.22 + 0.095 * glide
			eye = Vector3(-0.33, 1.29, 1.72).lerp(Vector3(-0.054, 1.156, 1.48), glide)
			aim = Vector3(0.007, 0.787, 0.337).lerp(Vector3(0.103, 0.596, 0.41), glide)
			zoom = lerpf(37.0, 35.0, glide)
			# Follow the token as the satchel releases it. Ease back to the
			# original seat mark before the cut to the wide view.
			var read: float = smoothstep(0.25, 0.51, u) * (1.0 - smoothstep(0.74, 1.0, u))
			eye += Vector3(0.085, -0.055, -0.325) * read
			aim = aim.lerp(Vector3(0.176, 0.566, 0.446), read)
			zoom -= 3.5 * read
		&"seat":
			cab_time = 4.1 + 4.5 * u
			rain_time = cab_time + 6.0
			light = 0.193 + 0.807 * smoothstep(0.045, 0.795, u)
			glow = 0.78 + 0.22 * glide
			gate = 0.88 * (1.0 - smoothstep(0.39, 0.86, u))
			sun = 0.315 + 0.137 * glide
			eye = Vector3(-2.21, 1.31, 2.26).lerp(Vector3(-0.87, 1.09, 2.28), glide)
			aim = Vector3(0.627, 1.26, 0.221).lerp(Vector3(0.835, 1.008, 0.24), glide)
			zoom = lerpf(45.0, 32.5, glide)
			roll = 0.0076 * sin(PI * u)
		_:
			cab_time = 8.6 + 5.2 * u
			rain_time = cab_time + 6.0
			light = 1.0
			glow = 1.0
			sun = 0.452 + 0.548 * smoothstep(0.0, 0.78, u)
			reflection = smoothstep(0.035, 0.417, u)
			eye = Vector3(-0.278, 1.005, 1.37).lerp(Vector3(0.05, 1.241, 1.053), glide)
			aim = Vector3(-0.098, 1.311, 0.03).lerp(Vector3(-0.024, 1.357, 0.05), glide)
			zoom = lerpf(39.0, 34.5, glide)
	var seated: bool = view == &"passenger"
	$Morning.visible = seated
	_city.visible = not seated
	_pier.visible = not seated
	if seated:
		# The carriage keeps moving long after Seven has sat down.
		sun = 0.29 + 0.71 * smoothstep(0.615, 0.909, u)
		rain_time = 14.6 + 16.7 * u
		reflection = 0.0
		var lower: float = smoothstep(0.0, 0.102, u)
		var ease: float = smoothstep(0.23, 0.91, u)
		eye = Vector3(-0.39 - 0.24 * ease, 1.56 - 0.22 * lower, 2.15 + 0.54 * ease)
		# Keep the gloved salute above the caption while the seat yields.
		var salute: float = smoothstep(0.0, 0.07, u) * (1.0 - smoothstep(0.15, 0.25, u))
		aim = Vector3(0.016 - 0.22 * ease, 1.34 - 0.275 * lower - 0.079 * salute, 0.39)
		zoom = 38.0 + 3.5 * ease
		roll = 0.005 * sin(9.6 * u) + 0.0019 * sin(25.4 * u)
	var sway: float = roll * 3.83 + 0.031 * sin(3.5 * rain_time)
	if view == &"tunnel":
		sway += 0.27 * _spring(rain_time - 3.27, 6.1, 1.57)
	_hinges.set_shader_parameter(&"swing", sway)
	# The silent reaction belongs to the wider angle, after the lift.
	# Keep the close insert clear of the neighbouring passenger's sleeve.
	$Passengers.visible = view == &"tunnel" or view == &"seat"
	_riders.set_shader_parameter(&"clock", cab_time - 4.1 if view == &"seat" else rain_time - 5.0)
	_riders.set_shader_parameter(&"sway", sway)
	_riders.set_shader_parameter(&"arrival", 1.0 if view == &"seat" else 0.0)
	_riders.set_shader_parameter(&"current", light)
	_riders.set_shader_parameter(&"dawn", sun)
	_riders.set_shader_parameter(&"eye", eye)
	_halo.set_shader_parameter(&"current", light)
	_pier.position.x = travel
	_city.position.x = travel
	_gate_left.position.x = 3.17 - 0.333 - 0.645 * gate
	_gate_right.position.x = 3.17 + 0.333 + 0.645 * gate
	_soul.visible = reflection > 0.001
	var settling: float = smoothstep(0.0, 0.47, u)
	_soul.position = Vector3(0.273, 1.56, -0.537).lerp(Vector3(0.131, 1.296, -0.514), settling)
	_soul.position.y += 0.018 * sin(7.0 * u) + 0.082 * _spring(5.2 * u - 1.78, 6.7, 2.72)
	_soul.basis = Basis(Vector3.BACK, lerpf(0.13, -0.053, glide))
	_silver.set_shader_parameter(&"arrival", reflection * reflection_density)
	_silver.set_shader_parameter(&"glance", smoothstep(0.24, 0.82, u))
	if cab_time <= 0.0:
		_stub.show()
	if not seated:
		load_cushion(0.0)
	_lift(cab_time)
	var mount: Transform3D = global_transform.affine_inverse()
	for layer: ShaderMaterial in [_cab, _strap, _paper, _leather, _hinges, _drops, _arrival]:
		layer.set_shader_parameter(&"mount", mount)
		layer.set_shader_parameter(&"eye", eye)
	for skin: ShaderMaterial in [_cab, _strap, _paper, _leather, _hinges]:
		skin.set_shader_parameter(&"current", light)
		skin.set_shader_parameter(&"buzz", glow)
		skin.set_shader_parameter(&"sun", sun)
		skin.set_shader_parameter(&"echo", absf(sin(travel * 0.877)) * 0.37)
	for layer: ShaderMaterial in [_drops, _arrival]:
		layer.set_shader_parameter(&"clock", rain_time)
		layer.set_shader_parameter(&"sunrise", sun * rain_light)
		layer.set_shader_parameter(&"voltage", glow)
	_arrival.set_shader_parameter(&"platform", light)
	lens.fov = zoom
	# Construct the basis without inheriting the previous shot's floating-point
	# scale. Repeated reverse seeks must not change the subpixel alignment.
	var origin: Vector3 = to_global(eye)
	var look: Basis = Basis.looking_at(to_global(aim) - origin, global_basis.y)
	lens.global_transform = Transform3D(look * Basis(Vector3.BACK, roll), origin)


func sq(value: float) -> float:
	return value * value


func _spring(time: float, frequency: float, decay: float) -> float:
	if time <= 0.0:
		return 0.0
	return sin(time * frequency) * exp(-time * decay)


# This scene-local material is unique to the original double bench.
func load_cushion(depth: float) -> void:
	_leather.set_shader_parameter(&"rider_depth", depth)


func _lift(seconds: float) -> void:
	var reach: float = smoothstep(0.14, 1.10, seconds)
	var pull: float = smoothstep(1.18, 1.81, seconds)
	var carry: float = smoothstep(1.44, 2.995, seconds)
	var bend: float = smoothstep(2.24, 3.18, seconds)
	var free: float = 1.0 - smoothstep(1.23, 1.57, seconds)
	var sway: float = (
			_spring(seconds - 1.32, 8.28, 1.99)
			- 0.72 * _spring(seconds - 2.17, 7.9, 2.08)
	)
	var grip: Vector3 = HANDLE_REST
	grip += Vector3(
			0.021 * pull + 0.889 * carry,
			0.315 * pull - 0.18 * bend + 0.025 * sway,
			0.236 * carry + 0.03 * sway + 0.11 * sin(PI * carry)
	)
	var orient: Basis = Basis.from_euler(
			Vector3(
					-0.09 * pull + 0.061 * sway,
					0.072 - 0.219 * carry,
					0.075 * pull - 0.26 * sin(carry * PI) + 0.088 * sway
			)
	)
	_bag.transform = Transform3D(orient, grip - orient * Vector3(0, 0.33, 0))
	var offset: Vector3 = Vector3(0.929, 0.17, 0.383) * (1.0 - reach)
	_hand.position = grip + offset + Vector3.UP * 0.137 * sin(PI * reach)
	var turn: float = -0.105 + 0.35 * sin(PI * reach)
	_hand.basis = Basis.from_euler(Vector3(0.24 * (1.0 - reach), 0.073 - 0.385 * carry, turn))
	_hand.visible = seconds > 0.07 and seconds < 3.12
	_cab.set_shader_parameter(&"grasp", smoothstep(0.868, 1.146, seconds))
	_bag.visible = seconds < 3.62
	_strap.set_shader_parameter(&"swing", sway)
	_strap.set_shader_parameter(&"pull", pull)
	_leather.set_shader_parameter(&"pressure", free)
	var slide: float = smoothstep(1.25, 2.41, seconds)
	var wave: float = sin(PI * slide)
	# The edge catches on the leather welt, rocks upright, then drops
	# back onto the seat. A short second bounce dies out on the cushion.
	var catch: float = smoothstep(1.31, 1.93, seconds) * (1.0 - smoothstep(2.15, 2.82, seconds))
	var tip: float = _spring(seconds - 2.78, 23.0, 9.6)
	_stub.position = Vector3(0.307, 0.472, 0.39).lerp(Vector3(0.333, 0.471, 0.497), slide)
	_stub.position += Vector3(-0.095, 0.048, 0.034) * catch
	_stub.position.y += wave * 0.119 + 0.01 * absf(tip)
	var pitch: float = -PI * 0.5 + 0.58 * catch + 0.22 * wave + 0.136 * absf(tip)
	_stub.basis = Basis.from_euler(Vector3(pitch, 0.23 - 0.66 * slide, 0.13 * wave - 0.13 * catch))
	# Track the fare's centre, height and long edge in cushion space.
	_leather.set_shader_parameter(
			&"fare_shadow",
			Vector4(_stub.position.x, _stub.position.z, _stub.position.y - 0.47, _stub.basis.x.z)
	)
	_paper.set_shader_parameter(&"flutter", wave * sin(16.7 * seconds) + 0.36 * tip)
	_paper.set_shader_parameter(&"slip", slide)


func pass_fare(hand: Node3D, id: StringName, t: float) -> void:
	var lift: float = hand.receive_fare(_stub, id, t)
	_stub.visible = lift <= 0.0
	if _stub.visible:
		return
	var shade: Vector4 = _leather.get_shader_parameter(&"fare_shadow")
	shade.z += lift * 0.17
	_leather.set_shader_parameter(&"fare_shadow", shade)
